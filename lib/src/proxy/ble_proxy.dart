import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:stream_channel/stream_channel.dart';

import 'ble_backend.dart';
import 'protocol.dart';

/// What the proxy is doing, for a progress display.
enum ProxyActivity { scanning, deviceDiscovered, connecting, connected, disconnected }

class ProxyHandshakeException implements Exception {
  ProxyHandshakeException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _Connection {
  _Connection(this.handle, this.address);

  final int handle;
  final String address;
  List<GattService>? services;

  /// Normalized characteristic UUIDs.
  final Set<String> subscriptions = {};
  ({String service, String characteristic})? lastWrite;
  bool intentionalDisconnect = false;
}

/// Bridges a matter-server `/ble` WebSocket to the local Bluetooth adapter.
///
/// The server drives everything: it sends commands, the proxy executes them on
/// [BleBackend] and answers. Messages are handled strictly one at a time, in
/// arrival order, because BTP segments written to a peripheral must not overtake
/// each other.
class BleProxy {
  BleProxy(this._channel, this._backend, {this.onActivity, this.onDiscovered, this.onLog});

  final StreamChannel<dynamic> _channel;
  final BleBackend _backend;
  final void Function(ProxyActivity activity, String detail)? onActivity;

  /// Each forwarded device once per scan, with what it advertises.
  final void Function(BleAdvertisement advertisement)? onDiscovered;
  final void Function(String line)? onLog;

  final Map<int, _Connection> _connections = {};
  final Completer<void> _done = Completer<void>();
  StreamIterator<dynamic>? _incoming;
  int _nextHandle = 1;
  bool _scanning = false;
  String? _scanKey;
  bool _closed = false;

  /// Completes when the WebSocket has closed and the adapter is released.
  Future<void> get done => _done.future;

  /// Performs the handshake and starts serving commands in the background.
  ///
  /// Throws [ProxyHandshakeException] when the server does not accept us.
  Future<void> start() async {
    final incoming = _incoming = StreamIterator<dynamic>(_channel.stream);
    _channel.sink.add(jsonEncode({'type': 'hello', 'version': bleProxyProtocolVersion}));

    try {
      final bool hasMessage;
      try {
        hasMessage = await incoming.moveNext().timeout(handshakeTimeout);
      } on TimeoutException {
        throw ProxyHandshakeException('BLE proxy handshake timeout');
      }
      if (!hasMessage) throw ProxyHandshakeException('Connection closed during the handshake');
      final message = incoming.current;
      final response = message is String ? _decodeObject(message) : null;
      if (response == null || response['type'] != 'hello_response') {
        throw ProxyHandshakeException('Expected hello_response, got $message');
      }
      if (response.containsKey('error')) {
        throw ProxyHandshakeException(
          'BLE proxy handshake failed: ${response['error']} - ${response['message']}',
        );
      }
    } catch (_) {
      await close();
      rethrow;
    }
    unawaited(_messageLoop(incoming));
  }

  /// Closes the WebSocket, stops scanning and disconnects every peripheral.
  Future<void> close() async {
    if (_closed) return done;
    _closed = true;
    await _releaseBle();
    // Not awaited: the close handshake only completes while the stream is read.
    unawaited(_channel.sink.close().catchError((Object _) {}));
    unawaited(_incoming?.cancel());
    if (!_done.isCompleted) _done.complete();
  }

  Future<void> _messageLoop(StreamIterator<dynamic> incoming) async {
    try {
      while (await incoming.moveNext()) {
        final message = incoming.current;
        if (message is String) {
          final command = _decodeObject(message);
          if (command != null) await _handleCommand(command);
        } else if (message is List<int>) {
          await _handleBinaryFrame(message);
        }
      }
    } catch (error) {
      if (!_closed) onLog?.call('BLE proxy connection failed: $error');
    } finally {
      // An unexpected close must not leave the adapter scanning or connected.
      await _releaseBle();
      if (!_done.isCompleted) _done.complete();
    }
  }

  Future<void> _releaseBle() async {
    if (_scanning) {
      _scanning = false;
      try {
        await _backend.stopScan();
      } catch (_) {}
    }
    final connections = _connections.values.toList();
    _connections.clear();
    for (final connection in connections) {
      connection.intentionalDisconnect = true;
      try {
        await _backend.disconnect(connection.address);
      } catch (_) {}
    }
  }

  Future<void> _handleCommand(Map<String, dynamic> message) async {
    final id = message['id'];
    final command = message['command'];
    if (id == null || command is! String) return;
    final args = (message['args'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};

    try {
      switch (command) {
        case ProxyCommand.startScan:
          await _startScan(id, args);
        case ProxyCommand.stopScan:
          await _stopScan(id);
        case ProxyCommand.connect:
          await _connect(id, args);
        case ProxyCommand.disconnect:
          await _disconnect(id, args);
        case ProxyCommand.discoverServices:
          await _discoverServices(id, args);
        case ProxyCommand.discoverCharacteristics:
          await _discoverCharacteristics(id, args);
        case ProxyCommand.readCharacteristic:
          await _read(id, args);
        case ProxyCommand.writeCharacteristic:
          await _write(id, args);
        case ProxyCommand.subscribeCharacteristic:
          await _subscribe(id, args);
        case ProxyCommand.writeAndSubscribe:
          await _writeAndSubscribe(id, args);
        case ProxyCommand.unsubscribeCharacteristic:
          await _unsubscribe(id, args);
        case ProxyCommand.requestMtu:
          await _requestMtu(id, args);
        default:
          _sendError(id, ProxyError.internalError, 'Unknown command: $command');
      }
    } catch (error) {
      onLog?.call('$command failed: $error');
      _sendError(id, ProxyError.internalError, '$error');
    }
  }

  // --- Scanning ---

  Future<void> _startScan(Object id, Map<String, dynamic> args) async {
    final requested = (args['service_uuids'] as List?)?.cast<String>() ?? const <String>[];
    final wanted = requested.isEmpty ? null : requested.map(normalizeUuid).toSet();
    final allowDuplicates = args['allow_duplicates'] != false;

    // The server may repeat start_scan with other parameters while a scan runs.
    final scanKey =
        '${wanted == null ? '*' : (wanted.toList()..sort()).join(',')}|$allowDuplicates';
    if (_scanning) {
      if (scanKey == _scanKey) return _sendSuccess(id);
      await _backend.stopScan();
      _scanning = false;
    }

    // Matter peripherals advertise at ~10 Hz; without duplicates the server only
    // wants changes. RSSI is deliberately not part of the fingerprint.
    final lastFingerprint = <String, String>{};
    final reported = <String>{};

    await _backend.startScan((advertisement) {
      if (wanted != null) {
        // Matter carries its service UUID only as a service-data key.
        final advertised = {
          ...advertisement.serviceUuids.map(normalizeUuid),
          ...advertisement.serviceData.keys.map(normalizeUuid),
        };
        if (!wanted.any(advertised.contains)) return;
      }

      final serviceData = {
        for (final entry in advertisement.serviceData.entries) entry.key: base64Encode(entry.value),
      };
      if (!allowDuplicates) {
        final fingerprint = jsonEncode([
          advertisement.name,
          advertisement.connectable,
          [...advertisement.serviceUuids]..sort(),
          (serviceData.entries.map((e) => '${e.key}=${e.value}').toList()..sort()),
        ]);
        if (lastFingerprint[advertisement.address] == fingerprint) return;
        lastFingerprint[advertisement.address] = fingerprint;
      }

      if (reported.add(advertisement.address)) {
        onActivity?.call(
          ProxyActivity.deviceDiscovered,
          '${advertisement.name ?? advertisement.address} (rssi ${advertisement.rssi ?? '?'})',
        );
        onDiscovered?.call(advertisement);
      }
      _sendEvent('device_discovered', {
        'address': advertisement.address,
        'name': advertisement.name,
        'rssi': advertisement.rssi,
        'connectable': advertisement.connectable,
        'service_data': serviceData,
        'manufacturer_data': {
          for (final entry in advertisement.manufacturerData.entries)
            '${entry.key}': base64Encode(entry.value),
        },
        'service_uuids': advertisement.serviceUuids,
      });
    });
    _scanning = true;
    _scanKey = scanKey;
    onActivity?.call(ProxyActivity.scanning, '');
    _sendSuccess(id);
  }

  Future<void> _stopScan(Object id) async {
    if (!_scanning) return _sendError(id, ProxyError.notScanning, 'No scan is currently active');
    await _backend.stopScan();
    _scanning = false;
    _sendSuccess(id);
  }

  // --- Connections ---

  Future<void> _connect(Object id, Map<String, dynamic> args) async {
    final address = args['address'] as String;
    final timeoutMs = args['timeout'];
    final timeout = timeoutMs is num
        ? Duration(milliseconds: timeoutMs.toInt())
        : defaultConnectTimeout;

    final handle = _nextHandle;
    _nextHandle = (_nextHandle + 1) & 0xFFFF;
    final connection = _Connection(handle, address);

    onActivity?.call(ProxyActivity.connecting, address);
    final int mtu;
    try {
      mtu = await _backend.connect(address, timeout, () {
        if (connection.intentionalDisconnect) return;
        if (_connections.remove(handle) == null) return;
        onActivity?.call(ProxyActivity.disconnected, address);
        _sendEvent('disconnected', {'connection_handle': handle});
      });
    } catch (error) {
      return _sendError(id, ProxyError.connectionFailed, 'Failed to connect to $address: $error');
    }

    _connections[handle] = connection;
    onActivity?.call(ProxyActivity.connected, '$address (ATT MTU $mtu)');
    _sendSuccess(id, {'connection_handle': handle, 'mtu': mtu});
  }

  Future<void> _disconnect(Object id, Map<String, dynamic> args) async {
    final connection = _connections.remove(args['connection_handle']);
    if (connection == null) return _sendNotConnected(id, args);
    connection.intentionalDisconnect = true;
    await _backend.disconnect(connection.address);
    _sendSuccess(id);
  }

  // --- GATT ---

  Future<void> _discoverServices(Object id, Map<String, dynamic> args) async {
    final connection = _connections[args['connection_handle']];
    if (connection == null) return _sendNotConnected(id, args);
    final List<GattService> services;
    try {
      services = await _backend.discoverServices(connection.address);
    } catch (error) {
      return _sendError(id, ProxyError.discoveryFailed, 'Service discovery failed: $error');
    }
    connection.services = services;
    _sendSuccess(id, {
      'services': [
        for (final service in services) {'uuid': service.uuid},
      ],
    });
  }

  Future<void> _discoverCharacteristics(Object id, Map<String, dynamic> args) async {
    final connection = _connections[args['connection_handle']];
    if (connection == null) return _sendNotConnected(id, args);
    final services = connection.services;
    if (services == null) {
      return _sendError(id, ProxyError.serviceNotFound, 'Services not discovered yet');
    }
    final wanted = normalizeUuid(args['service_uuid'] as String);
    final service = services.where((s) => normalizeUuid(s.uuid) == wanted).firstOrNull;
    if (service == null) {
      return _sendError(
        id,
        ProxyError.serviceNotFound,
        'Service ${args['service_uuid']} not found',
      );
    }
    _sendSuccess(id, {
      'characteristics': [
        for (final characteristic in service.characteristics)
          {'uuid': characteristic.uuid, 'properties': characteristic.properties},
      ],
    });
  }

  /// The server names a characteristic without its service; the platform needs both.
  Future<({String service, GattCharacteristic characteristic})?> _locate(
    _Connection connection,
    String characteristicUuid,
  ) async {
    final services = connection.services ??= await _backend.discoverServices(connection.address);
    final wanted = normalizeUuid(characteristicUuid);
    for (final service in services) {
      for (final characteristic in service.characteristics) {
        if (normalizeUuid(characteristic.uuid) == wanted) {
          return (service: service.uuid, characteristic: characteristic);
        }
      }
    }
    return null;
  }

  Future<void> _read(Object id, Map<String, dynamic> args) async {
    final connection = _connections[args['connection_handle']];
    if (connection == null) return _sendNotConnected(id, args);
    final uuid = args['characteristic_uuid'] as String;
    final target = await _locate(connection, uuid);
    if (target == null) return _sendCharacteristicNotFound(id, uuid);
    final Uint8List value;
    try {
      value = await _backend.read(connection.address, target.service, target.characteristic.uuid);
    } catch (error) {
      return _sendError(id, ProxyError.readFailed, 'read($uuid): $error');
    }
    _sendSuccess(id, {'value': base64Encode(value)});
  }

  /// Returns false after having answered the command with an error.
  Future<bool> _writeTo(
    Object id,
    _Connection connection,
    String uuid,
    Uint8List value,
    bool withResponse,
  ) async {
    final target = await _locate(connection, uuid);
    if (target == null) {
      _sendCharacteristicNotFound(id, uuid);
      return false;
    }
    try {
      await _backend.write(
        connection.address,
        target.service,
        target.characteristic.uuid,
        value,
        withResponse: withResponse,
      );
    } catch (error) {
      _sendError(id, ProxyError.writeFailed, 'write($uuid): $error');
      return false;
    }
    // Later binary WRITE_DATA frames go to the characteristic written last.
    connection.lastWrite = (service: target.service, characteristic: target.characteristic.uuid);
    return true;
  }

  /// Returns false after having answered the command with an error.
  Future<bool> _subscribeTo(Object id, _Connection connection, String uuid) async {
    if (connection.subscriptions.contains(normalizeUuid(uuid))) return true;
    final target = await _locate(connection, uuid);
    if (target == null) {
      _sendCharacteristicNotFound(id, uuid);
      return false;
    }
    final handle = connection.handle;
    final properties = target.characteristic.properties;
    try {
      await _backend.subscribe(
        connection.address,
        target.service,
        target.characteristic.uuid,
        (value) => _channelAdd(encodeBinaryFrame(opcodeNotification, handle, value)),
        // Matter's C2 indicates; prefer notifications only when that is all there is.
        indicate: properties.contains('indicate') || !properties.contains('notify'),
      );
    } catch (error) {
      _sendError(id, ProxyError.subscribeFailed, 'subscribe($uuid): $error');
      return false;
    }
    connection.subscriptions.add(normalizeUuid(uuid));
    return true;
  }

  Future<void> _write(Object id, Map<String, dynamic> args) async {
    final connection = _connections[args['connection_handle']];
    if (connection == null) return _sendNotConnected(id, args);
    final written = await _writeTo(
      id,
      connection,
      args['characteristic_uuid'] as String,
      base64Decode(args['value'] as String),
      args['response'] == true,
    );
    if (written) _sendSuccess(id);
  }

  Future<void> _subscribe(Object id, Map<String, dynamic> args) async {
    final connection = _connections[args['connection_handle']];
    if (connection == null) return _sendNotConnected(id, args);
    if (await _subscribeTo(id, connection, args['characteristic_uuid'] as String)) {
      _sendSuccess(id);
    }
  }

  /// Write, then subscribe, without a WebSocket round trip in between: the
  /// peripheral may answer the BTP handshake right after the write response.
  Future<void> _writeAndSubscribe(Object id, Map<String, dynamic> args) async {
    final connection = _connections[args['connection_handle']];
    if (connection == null) return _sendNotConnected(id, args);
    final written = await _writeTo(
      id,
      connection,
      args['write_uuid'] as String,
      base64Decode(args['write_value'] as String),
      args['write_response'] == true,
    );
    if (!written) return;
    if (await _subscribeTo(id, connection, args['subscribe_uuid'] as String)) {
      _sendSuccess(id);
    }
  }

  Future<void> _unsubscribe(Object id, Map<String, dynamic> args) async {
    final connection = _connections[args['connection_handle']];
    if (connection == null) return _sendNotConnected(id, args);
    final uuid = args['characteristic_uuid'] as String;
    if (!connection.subscriptions.contains(normalizeUuid(uuid))) {
      return _sendError(id, ProxyError.notSubscribed, 'Not subscribed to $uuid');
    }
    final target = await _locate(connection, uuid);
    if (target == null) return _sendCharacteristicNotFound(id, uuid);
    await _backend.unsubscribe(connection.address, target.service, target.characteristic.uuid);
    connection.subscriptions.remove(normalizeUuid(uuid));
    _sendSuccess(id);
  }

  Future<void> _requestMtu(Object id, Map<String, dynamic> args) async {
    final connection = _connections[args['connection_handle']];
    if (connection == null) return _sendNotConnected(id, args);
    _sendSuccess(id, {'mtu': await _backend.mtu(connection.address)});
  }

  Future<void> _handleBinaryFrame(List<int> data) async {
    final frame = decodeBinaryFrame(data);
    if (frame == null || frame.opcode != opcodeWriteData) return;
    final connection = _connections[frame.connectionHandle];
    final target = connection?.lastWrite;
    if (connection == null || target == null) return;
    try {
      // BTP writes on C1 are ATT Write Requests. C1 does not offer
      // write-without-response, so such a write is dropped and the session stalls.
      await _backend.write(
        connection.address,
        target.service,
        target.characteristic,
        frame.payload,
        withResponse: true,
      );
    } catch (error) {
      onLog?.call('Binary write failed: $error');
    }
  }

  // --- Sending ---

  Map<String, dynamic>? _decodeObject(String text) {
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  void _channelAdd(Object message) {
    if (!_closed) _channel.sink.add(message);
  }

  void _sendSuccess(Object id, [Map<String, dynamic> result = const {}]) =>
      _channelAdd(jsonEncode({'id': id, 'success': true, 'result': result}));

  void _sendError(Object id, String error, String message) =>
      _channelAdd(jsonEncode({'id': id, 'success': false, 'error': error, 'message': message}));

  void _sendNotConnected(Object id, Map<String, dynamic> args) => _sendError(
    id,
    ProxyError.notConnected,
    'No connection with handle ${args['connection_handle']}',
  );

  void _sendCharacteristicNotFound(Object id, String uuid) =>
      _sendError(id, ProxyError.characteristicNotFound, 'Characteristic $uuid not found');

  void _sendEvent(String event, Map<String, dynamic> data) =>
      _channelAdd(jsonEncode({'event': event, 'data': data}));
}
