import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matter_koppel/src/pairing/pairing_controller.dart';
import 'package:matter_koppel/src/proxy/ble_backend.dart';
import 'package:matter_koppel/src/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

const _serverInfo = {
  'fabric_id': 1,
  'schema_version': 11,
  'sdk_version': 'matter-server/1.6.1',
  'thread_credentials_set': true,
  'bluetooth_enabled': false,
  'ble_proxy_enabled': true,
};

void main() {
  late FakeBleBackend backend;
  late Peer commands;
  late Peer ble;
  late List<Uri> opened;
  late List<bool> awake;
  late List<Object?> knownNodes;
  late ProviderContainer container;
  Object? openError;

  Future<void> setUpContainer({String serverUrl = 'ws://server:5580'}) async {
    SharedPreferences.setMockInitialValues({'server_url': serverUrl});
    final preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        bleBackendProvider.overrideWithValue(backend),
        keepAwakeProvider.overrideWithValue((enable) async => awake.add(enable)),
        channelOpenerProvider.overrideWithValue((uri) async {
          if (openError != null) throw openError!;
          opened.add(uri);
          return uri.path.endsWith('/ble') ? ble.channel : commands.channel;
        }),
      ],
    );
    addTearDown(container.dispose);
  }

  PairingState state() => container.read(pairingProvider);

  /// Plays the server until the commissioning command has arrived.
  Future<Map<String, dynamic>> untilCommissioning(Map<String, Object?> info) async {
    await pump();
    commands.send(info);
    await pump();
    ble.send({'type': 'hello_response', 'version': 1});
    await pump();
    // The node list is asked first, to recognise the new node afterwards.
    final listing = commands.json.single;
    expect(listing['command'], 'get_nodes');
    commands.send({'message_id': listing['message_id'], 'result': knownNodes});
    await pump();
    return commands.json.last;
  }

  setUp(() {
    backend = FakeBleBackend();
    commands = Peer();
    ble = Peer();
    opened = [];
    awake = [];
    knownNodes = [
      {'node_id': 1},
    ];
    openError = null;
  });

  test('pairs a device and reports the node id', () async {
    await setUpContainer();
    final run = container.read(pairingProvider.notifier).start('3497-011-2332');

    final request = await untilCommissioning(_serverInfo);
    expect(opened.map((uri) => '$uri'), ['ws://server:5580/ws', 'ws://server:5580/ble']);
    expect(request['command'], 'commission_with_code');
    expect(request['args'], {'code': '34970112332'});
    expect(state().step, PairingStep.scanning);

    // The server drives the adapter through the proxy.
    ble.send({
      'id': 1,
      'command': 'start_scan',
      'args': {
        'service_uuids': ['fff6'],
        'allow_duplicates': false,
      },
    });
    await pump();
    backend.onAdvertisement!(matterAdvertisement());
    await pump();
    expect(state().step, PairingStep.deviceFound);
    expect(state().identityMismatch, isNull);
    ble.send({
      'id': 2,
      'command': 'connect',
      'args': {'address': 'aa:bb:cc:dd:ee:ff'},
    });
    await pump();
    expect(state().step, PairingStep.commissioning);
    expect(state().phase, PairingPhase.running);

    commands.send({
      'message_id': request['message_id'],
      'result': {'node_id': 7, 'available': true},
    });
    await run;

    expect(state().phase, PairingPhase.success);
    expect(state().nodeId, '7');
    expect(state().threadDatasetMissing, false);
    // Both sockets are closed and the adapter is released.
    expect(commands.closed, true);
    expect(ble.closed, true);
    expect(backend.disconnected, ['aa:bb:cc:dd:ee:ff']);
    // The screen was kept on for the run only.
    expect(awake, [true, false]);
  });

  test('a device that advertises another product than the code names is pointed out', () async {
    await setUpContainer();
    // The long manual code names vendor 0xFFF1, product 0x8000; the device says 0x8001.
    final run = container.read(pairingProvider.notifier).start('749701123365521327680');
    final request = await untilCommissioning(_serverInfo);
    ble.send({
      'id': 1,
      'command': 'start_scan',
      'args': {
        'service_uuids': ['fff6'],
        'allow_duplicates': false,
      },
    });
    await pump();
    backend.onAdvertisement!(matterAdvertisement());
    await pump();

    final mismatch = state().identityMismatch!;
    expect(mismatch.device, 'MATTER-3840');
    expect(mismatch.advertised, 'FFF1:8001');
    expect(mismatch.expected, 'FFF1:8000');
    expect(state().phase, PairingPhase.running);
    expect(state().log.last, contains('the server passes it over'));

    // The explanation outlives the server's own, vaguer error.
    commands.send({
      'message_id': request['message_id'],
      'error_code': 2,
      'details': 'No commissionable device was discovered',
    });
    await run;
    expect(state().phase, PairingPhase.failure);
    expect(state().identityMismatch, isNotNull);
  });

  test('an error answer after the device was added still counts as paired', () async {
    await setUpContainer();
    final run = container.read(pairingProvider.notifier).start('34970112332');
    final request = await untilCommissioning(_serverInfo);
    ble.send({
      'id': 1,
      'command': 'connect',
      'args': {'address': 'aa:bb:cc:dd:ee:ff'},
    });
    await pump();

    commands.send({
      'message_id': request['message_id'],
      'error_code': 1,
      'details': 'No device could be commissioned',
    });
    await pump();
    final listing = commands.json.last;
    expect(listing['command'], 'get_nodes');
    commands.send({
      'message_id': listing['message_id'],
      'result': [
        {'node_id': 1},
        {'node_id': 21},
      ],
    });
    await run;

    expect(state().phase, PairingPhase.success);
    expect(state().nodeId, '21');
    expect(state().confirmedAfterError, true);
  });

  test('an error answer without a new node stays a failure', () async {
    await setUpContainer();
    final run = container.read(pairingProvider.notifier).start('34970112332');
    final request = await untilCommissioning(_serverInfo);
    ble.send({
      'id': 1,
      'command': 'connect',
      'args': {'address': 'aa:bb:cc:dd:ee:ff'},
    });
    await pump();
    commands.send({'message_id': request['message_id'], 'error_code': 1, 'details': 'PASE failed'});
    await pump();
    commands.send({'message_id': commands.json.last['message_id'], 'result': knownNodes});
    await run;

    expect(state().phase, PairingPhase.failure);
    expect(state().failureDetail, 'PASE failed');
  });

  test('a server error ends in a failure with the server message', () async {
    await setUpContainer();
    final run = container.read(pairingProvider.notifier).start('34970112332');
    final request = await untilCommissioning({..._serverInfo, 'thread_credentials_set': false});
    expect(state().threadDatasetMissing, true);

    commands.send({
      'message_id': request['message_id'],
      'error_code': 1,
      'details': 'Commission failed: no device found',
    });
    await run;

    expect(state().phase, PairingPhase.failure);
    expect(state().failure, PairingFailure.commissionFailed);
    expect(state().failureDetail, 'Commission failed: no device found');
    expect(state().threadDatasetMissing, true);
  });

  test('refuses a server without BLE proxy', () async {
    await setUpContainer();
    final run = container.read(pairingProvider.notifier).start('34970112332');
    await pump();
    commands.send({..._serverInfo, 'ble_proxy_enabled': false});
    await run;
    expect(state().failure, PairingFailure.proxyDisabled);
    expect(opened, hasLength(1));
  });

  test('fails early on a bad code, a missing address, Bluetooth off or no server', () async {
    await setUpContainer();
    final controller = container.read(pairingProvider.notifier);
    await controller.start('12345');
    expect(state().failure, PairingFailure.invalidCode);

    backend.unavailable = const BluetoothUnavailable(BluetoothProblem.poweredOff);
    await controller.start('34970112332');
    expect(state().failure, PairingFailure.bluetoothOff);

    backend.unavailable = null;
    openError = 'Connection refused';
    await controller.start('34970112332');
    expect(state().failure, PairingFailure.serverUnreachable);
    expect(state().failureDetail, 'Connection refused');
    expect(opened, isEmpty);

    await setUpContainer(serverUrl: '');
    await container.read(pairingProvider.notifier).start('34970112332');
    expect(state().failure, PairingFailure.noServer);
  });

  test('cancel closes the connections and reports cancelled', () async {
    await setUpContainer();
    final controller = container.read(pairingProvider.notifier);
    final run = controller.start('34970112332');
    await untilCommissioning(_serverInfo);

    await controller.cancel();
    await run;
    expect(state().phase, PairingPhase.failure);
    expect(state().failure, PairingFailure.cancelled);
    expect(state().failureDetail, isNull);
    expect(commands.closed, true);
    expect(ble.closed, true);
  });
}
