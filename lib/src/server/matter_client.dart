import 'dart:async';
import 'dart:convert';

import 'package:stream_channel/stream_channel.dart';

/// The `server_info` message a matter-server sends when a client connects.
class ServerInfo {
  const ServerInfo({
    required this.sdkVersion,
    required this.schemaVersion,
    required this.bleProxyEnabled,
    required this.bluetoothEnabled,
    required this.threadCredentialsSet,
    required this.wifiCredentialsSet,
  });

  factory ServerInfo.fromJson(Map<String, dynamic> json) => ServerInfo(
    sdkVersion: '${json['sdk_version'] ?? ''}',
    schemaVersion: json['schema_version'] is int ? json['schema_version'] as int : 0,
    bleProxyEnabled: json['ble_proxy_enabled'] == true,
    bluetoothEnabled: json['bluetooth_enabled'] == true,
    threadCredentialsSet: json['thread_credentials_set'] == true,
    wifiCredentialsSet: json['wifi_credentials_set'] == true,
  );

  final String sdkVersion;
  final int schemaVersion;

  /// The server offers `/ble` (`BLE_PROXY=true`).
  final bool bleProxyEnabled;
  final bool bluetoothEnabled;

  /// The server holds a Thread dataset to hand to a device during commissioning.
  final bool threadCredentialsSet;
  final bool wifiCredentialsSet;
}

/// An error response to a command.
class MatterServerException implements Exception {
  MatterServerException(this.command, this.errorCode, this.details);

  final String command;
  final Object? errorCode;
  final String? details;

  @override
  String toString() => '$command failed: $errorCode${details == null ? '' : ' $details'}';
}

class MatterConnectionException implements Exception {
  MatterConnectionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Minimal client for the matter-server `/ws` API: the server info and commands.
///
/// The WebSocket has no authentication; whoever reaches it controls the fabric.
class MatterClient {
  MatterClient(this._channel);

  final StreamChannel<dynamic> _channel;
  final Map<String, Completer<Object?>> _pending = {};
  final Map<String, String> _commands = {};
  final Completer<ServerInfo> _info = Completer<ServerInfo>();
  StreamSubscription<dynamic>? _subscription;
  int _nextId = 1;
  bool _closed = false;

  /// Starts listening and waits for the server's greeting.
  Future<ServerInfo> connect({Duration timeout = const Duration(seconds: 10)}) {
    _subscription = _channel.stream.listen(
      _onMessage,
      onError: (Object error) => _fail(MatterConnectionException('Connection failed: $error')),
      onDone: () => _fail(MatterConnectionException('Connection closed by the server')),
    );
    return _info.future.timeout(
      timeout,
      onTimeout: () => throw MatterConnectionException('No server info received'),
    );
  }

  void _onMessage(dynamic message) {
    if (message is! String) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;

    final id = decoded['message_id'];
    if (id is String && id.isNotEmpty) {
      final completer = _pending.remove(id);
      final command = _commands.remove(id) ?? '';
      if (completer == null) return;
      if (decoded.containsKey('error_code')) {
        completer.completeError(
          MatterServerException(command, decoded['error_code'], decoded['details'] as String?),
        );
      } else {
        completer.complete(decoded['result']);
      }
      return;
    }
    // The greeting is the only message without a message id or an event name.
    if (!decoded.containsKey('event') && decoded.containsKey('schema_version')) {
      if (!_info.isCompleted) _info.complete(ServerInfo.fromJson(decoded));
    }
  }

  void _fail(Object error) {
    if (!_info.isCompleted) {
      _info.completeError(error);
      // Nobody may be listening when the connection drops after a timeout.
      _info.future.ignore();
    }
    final pending = _pending.values.toList();
    _pending.clear();
    _commands.clear();
    for (final completer in pending) {
      completer.completeError(error);
    }
  }

  /// Sends [command] and returns its `result`.
  ///
  /// Throws [MatterServerException] on an error response and
  /// [MatterConnectionException] when the connection drops or [timeout] passes.
  Future<Object?> call(
    String command, {
    Map<String, Object?> args = const {},
    Duration timeout = const Duration(seconds: 30),
  }) {
    if (_closed) return Future.error(MatterConnectionException('Connection is closed'));
    final id = '${_nextId++}';
    final completer = _pending[id] = Completer<Object?>();
    _commands[id] = command;
    _channel.sink.add(jsonEncode({'message_id': id, 'command': command, 'args': args}));
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        _commands.remove(id);
        throw MatterConnectionException('$command: no answer within ${timeout.inSeconds} s');
      },
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _fail(MatterConnectionException('Connection is closed'));
    await _subscription?.cancel();
    unawaited(_channel.sink.close().catchError((Object _) {}));
  }
}
