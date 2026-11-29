import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../auth/auth_controller.dart';
import '../proxy/ble_backend.dart';
import '../proxy/ble_proxy.dart';
import '../proxy/protocol.dart';
import '../proxy/universal_ble_backend.dart';
import '../server/connection.dart';
import '../server/matter_client.dart';
import '../settings.dart';
import 'onboarding.dart';

export '../server/connection.dart' show ChannelOpener, channelOpenerProvider;

final bleBackendProvider = Provider<BleBackend>((ref) => UniversalBleBackend());

/// Keeps the screen on while [enable] is true. Android stops an unfiltered
/// scan as soon as the screen goes dark, which would stall a pairing halfway.
final keepAwakeProvider = Provider<Future<void> Function(bool enable)>(
  (ref) =>
      (enable) => WakelockPlus.toggle(enable: enable),
);

/// A matter-server gives up on a commissioning attempt well within this.
const _commissionTimeout = Duration(minutes: 10);

enum PairingPhase { idle, running, success, failure }

/// In the order they happen; the display ticks off everything before [PairingState.step].
enum PairingStep { bluetooth, server, scanning, deviceFound, connected, commissioning }

enum PairingFailure {
  invalidCode,
  noServer,
  bluetoothPermission,
  bluetoothOff,
  bluetoothUnsupported,
  serverUnreachable,
  loginRequired,
  proxyDisabled,
  commissionFailed,
  cancelled,
}

class PairingState {
  const PairingState({
    this.phase = PairingPhase.idle,
    this.step = PairingStep.bluetooth,
    this.failure,
    this.failureDetail,
    this.nodeId,
    this.confirmedAfterError = false,
    this.threadDatasetMissing = false,
    this.identityMismatch,
    this.log = const [],
  });

  final PairingPhase phase;
  final PairingStep step;
  final PairingFailure? failure;

  /// The untranslated message of the server or the platform.
  final String? failureDetail;
  final String? nodeId;

  /// The server answered with an error, yet the node turned out to be added.
  final bool confirmedAfterError;
  final bool threadDatasetMissing;

  /// The device the code points at advertises another vendor or product than
  /// the code names; the server ignores it and keeps searching.
  final IdentityMismatch? identityMismatch;
  final List<String> log;

  PairingState copyWith({
    PairingPhase? phase,
    PairingStep? step,
    PairingFailure? failure,
    String? failureDetail,
    String? nodeId,
    bool? confirmedAfterError,
    bool? threadDatasetMissing,
    IdentityMismatch? identityMismatch,
    List<String>? log,
  }) => PairingState(
    phase: phase ?? this.phase,
    step: step ?? this.step,
    failure: failure ?? this.failure,
    failureDetail: failureDetail ?? this.failureDetail,
    nodeId: nodeId ?? this.nodeId,
    confirmedAfterError: confirmedAfterError ?? this.confirmedAfterError,
    threadDatasetMissing: threadDatasetMissing ?? this.threadDatasetMissing,
    identityMismatch: identityMismatch ?? this.identityMismatch,
    log: log ?? this.log,
  );
}

class _Failed implements Exception {
  _Failed(this.failure, [this.detail]);

  final PairingFailure failure;
  final String? detail;
}

/// Runs one commissioning attempt: bridge the adapter to the server's `/ble`
/// and ask the server to commission with the code.
class PairingController extends Notifier<PairingState> {
  MatterClient? _client;
  BleProxy? _proxy;
  bool _cancelled = false;

  /// Callbacks of an earlier run must not touch the state of the current one.
  int _run = 0;

  @override
  PairingState build() {
    ref.onDispose(() => unawaited(_release()));
    return const PairingState();
  }

  void reset() {
    if (state.phase != PairingPhase.running) state = const PairingState();
  }

  Future<void> cancel() async {
    if (state.phase != PairingPhase.running) return;
    _cancelled = true;
    _log('Cancelled');
    await _release();
  }

  Future<void> start(String rawCode) async {
    if (state.phase == PairingPhase.running) return;
    final run = ++_run;
    _cancelled = false;
    state = const PairingState(phase: PairingPhase.running);
    final keepAwake = ref.read(keepAwakeProvider);
    unawaited(keepAwake(true).catchError((Object _) {}));

    try {
      final code = normalizePairingCode(rawCode);
      if (code == null) throw _Failed(PairingFailure.invalidCode);
      final payload = parseOnboardingCode(code);
      final base = ref.read(settingsProvider).serverUri;
      if (base == null) throw _Failed(PairingFailure.noServer);
      final backend = ref.read(bleBackendProvider);
      final open = ref.read(channelOpenerProvider);

      try {
        await backend.ensureReady();
      } on BluetoothUnavailable catch (error) {
        throw _Failed(switch (error.problem) {
          BluetoothProblem.permissionDenied => PairingFailure.bluetoothPermission,
          BluetoothProblem.poweredOff => PairingFailure.bluetoothOff,
          BluetoothProblem.unsupported => PairingFailure.bluetoothUnsupported,
        }, error.detail);
      }
      _step(run, PairingStep.server);

      final MatterClient client;
      final ServerInfo info;
      try {
        client = _client = MatterClient(await open(commandUri(base)));
        info = await client.connect();
      } on LoginRequired {
        throw _Failed(PairingFailure.loginRequired);
      } catch (error) {
        throw _Failed(PairingFailure.serverUnreachable, '$error');
      }
      _log('Server ${info.sdkVersion}, schema ${info.schemaVersion}');
      if (!info.bleProxyEnabled) throw _Failed(PairingFailure.proxyDisabled);
      if (!info.threadCredentialsSet) {
        _log('Server has no Thread dataset');
        if (run == _run) state = state.copyWith(threadDatasetMissing: true);
      }

      try {
        final proxy = _proxy = BleProxy(
          await open(bleProxyUri(base)),
          backend,
          onActivity: (activity, detail) => _onActivity(run, activity, detail),
          onDiscovered: payload == null
              ? null
              : (advertisement) => _checkIdentity(run, payload, advertisement),
          onLog: _log,
        );
        await proxy.start();
      } catch (error) {
        throw _Failed(PairingFailure.serverUnreachable, '$error');
      }
      _log('BLE proxy connected');
      // What the server knows now, to recognise the new node afterwards.
      final before = await _nodeIds(client);
      _step(run, PairingStep.scanning);

      Object? result;
      try {
        result = await client.call(
          'commission_with_code',
          args: {'code': code},
          timeout: _commissionTimeout,
        );
      } on MatterServerException catch (error) {
        // Seen with matter-server 1.6.1 when two devices were in pairing mode:
        // the device is commissioned and online, and minutes later the command
        // still ends in a discovery error. Trust the node list over the answer.
        final after = before == null || _cancelled || state.step != PairingStep.commissioning
            ? null
            : await _nodeIds(client);
        final added = after?.difference(before!) ?? const <String>{};
        if (added.length != 1) {
          throw _Failed(PairingFailure.commissionFailed, error.details ?? '${error.errorCode}');
        }
        _log(
          'Server answered "${error.details ?? error.errorCode}", but node ${added.single} was added',
        );
        result = {'node_id': added.single};
        if (run == _run) state = state.copyWith(confirmedAfterError: true);
      } on MatterConnectionException catch (error) {
        throw _Failed(PairingFailure.commissionFailed, error.message);
      }

      final nodeId = result is Map ? '${result['node_id']}' : '?';
      _log('Commissioned node $nodeId');
      if (run == _run) state = state.copyWith(phase: PairingPhase.success, nodeId: nodeId);
    } catch (error) {
      // Anything unforeseen still has to end the run with a visible failure.
      final failed = error is _Failed ? error : _Failed(PairingFailure.commissionFailed, '$error');
      final failure = _cancelled ? PairingFailure.cancelled : failed.failure;
      if (failed.detail != null && !_cancelled) _log('Failed: ${failed.detail}');
      if (run == _run) {
        state = PairingState(
          phase: PairingPhase.failure,
          step: state.step,
          failure: failure,
          failureDetail: _cancelled ? null : failed.detail,
          threadDatasetMissing: state.threadDatasetMissing,
          identityMismatch: state.identityMismatch,
          log: state.log,
        );
      }
    } finally {
      unawaited(keepAwake(false).catchError((Object _) {}));
      await _release();
    }
  }

  /// The ids of the nodes the server knows, or null when it does not tell.
  Future<Set<String>?> _nodeIds(MatterClient client) async {
    try {
      final nodes = await client.call('get_nodes', timeout: const Duration(seconds: 15));
      if (nodes is! List) return null;
      return {
        for (final node in nodes)
          if (node is Map) '${node['node_id']}',
      };
    } catch (_) {
      return null;
    }
  }

  void _onActivity(int run, ProxyActivity activity, String detail) {
    switch (activity) {
      case ProxyActivity.scanning:
        _log('Scanning for Matter devices');
        _step(run, PairingStep.scanning);
      case ProxyActivity.deviceDiscovered:
        _log('Discovered $detail');
        _step(run, PairingStep.deviceFound);
      case ProxyActivity.connecting:
        _log('Connecting to $detail');
      case ProxyActivity.connected:
        _log('Connected to $detail');
        _step(run, PairingStep.commissioning);
      case ProxyActivity.disconnected:
        _log('Disconnected from $detail');
    }
  }

  /// The server does not say why it passes a device over, so look ourselves.
  void _checkIdentity(int run, OnboardingPayload payload, BleAdvertisement advertisement) {
    if (run != _run || state.phase != PairingPhase.running) return;
    final data = advertisement.serviceData.entries
        .where((entry) => normalizeUuid(entry.key) == 'fff6')
        .firstOrNull
        ?.value;
    final matter = data == null ? null : parseMatterAdvertisement(data);
    if (matter == null) return;
    final mismatch = identityMismatch(payload, matter, advertisement.name ?? advertisement.address);
    if (mismatch == null) return;
    _log(
      '${mismatch.device} advertises vendor:product ${mismatch.advertised} '
      '(product ${matter.productId ?? '?'}), the code names ${mismatch.expected} '
      '(product ${payload.productId ?? '?'}); the server passes it over',
    );
    state = state.copyWith(identityMismatch: mismatch);
  }

  /// Steps only move forward: the server scans again after it has connected.
  void _step(int run, PairingStep step) {
    if (run != _run || state.phase != PairingPhase.running) return;
    if (step.index > state.step.index) state = state.copyWith(step: step);
  }

  void _log(String line) {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp = '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
    state = state.copyWith(log: [...state.log, '$stamp $line']);
  }

  Future<void> _release() async {
    final proxy = _proxy;
    final client = _client;
    _proxy = null;
    _client = null;
    await proxy?.close();
    await client?.close();
  }
}

final pairingProvider = NotifierProvider<PairingController, PairingState>(PairingController.new);

/// One-off calls to the server from the settings screen.
class ServerActions {
  ServerActions(this._open);

  final ChannelOpener _open;

  Future<T> _with<T>(
    Uri base,
    Future<T> Function(MatterClient client, ServerInfo info) action,
  ) async {
    final client = MatterClient(await _open(commandUri(base)));
    try {
      return await action(client, await client.connect());
    } finally {
      await client.close();
    }
  }

  Future<ServerInfo> info(Uri base) => _with(base, (client, info) async => info);

  /// Stores the active Thread dataset (hex TLVs) on the server, which keeps it.
  Future<void> setThreadDataset(Uri base, String dataset) =>
      _with(base, (client, info) => client.call('set_thread_dataset', args: {'dataset': dataset}));
}

final serverActionsProvider = Provider<ServerActions>(
  (ref) => ServerActions(ref.watch(channelOpenerProvider)),
);
