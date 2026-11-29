/// Constants and codec for the matter-server BLE proxy WebSocket protocol.
///
/// Mirrors `packages/ble-proxy/src/BleProxyProtocol.ts` of matter-js/matterjs-server
/// and the `matter-ble-proxy` Python client (1.6.1).
library;

import 'dart:typed_data';

/// The server rejects a `hello` that carries another version.
const int bleProxyProtocolVersion = 1;

/// Server -> client: write the payload to the last-written characteristic.
const int opcodeWriteData = 0x01;

/// Client -> server: notification data of a subscribed characteristic.
const int opcodeNotification = 0x02;

/// Opcode (1 byte) + connection handle (2 bytes, big-endian).
const int binaryFrameHeaderSize = 3;

const Duration handshakeTimeout = Duration(seconds: 10);
const Duration defaultConnectTimeout = Duration(seconds: 30);

/// The ATT MTU every BLE link has before anything is negotiated.
const int defaultAttMtu = 23;

/// Commands the server may send. A client must implement all of them.
abstract final class ProxyCommand {
  static const startScan = 'start_scan';
  static const stopScan = 'stop_scan';
  static const connect = 'connect';
  static const disconnect = 'disconnect';
  static const discoverServices = 'discover_services';
  static const discoverCharacteristics = 'discover_characteristics';
  static const readCharacteristic = 'read_characteristic';
  static const writeCharacteristic = 'write_characteristic';
  static const subscribeCharacteristic = 'subscribe_characteristic';
  static const writeAndSubscribe = 'write_and_subscribe';
  static const unsubscribeCharacteristic = 'unsubscribe_characteristic';
  static const requestMtu = 'request_mtu';
}

/// Error codes a client may return in a command response.
abstract final class ProxyError {
  static const notScanning = 'not_scanning';
  static const deviceNotFound = 'device_not_found';
  static const connectionFailed = 'connection_failed';
  static const notConnected = 'not_connected';
  static const serviceNotFound = 'service_not_found';
  static const characteristicNotFound = 'characteristic_not_found';
  static const readFailed = 'read_failed';
  static const writeFailed = 'write_failed';
  static const subscribeFailed = 'subscribe_failed';
  static const notSubscribed = 'not_subscribed';
  static const discoveryFailed = 'discovery_failed';
  static const internalError = 'internal_error';
}

Uint8List encodeBinaryFrame(int opcode, int connectionHandle, List<int> payload) {
  final frame = Uint8List(binaryFrameHeaderSize + payload.length);
  frame[0] = opcode & 0xFF;
  frame[1] = (connectionHandle >> 8) & 0xFF;
  frame[2] = connectionHandle & 0xFF;
  frame.setRange(binaryFrameHeaderSize, frame.length, payload);
  return frame;
}

typedef BinaryFrame = ({int opcode, int connectionHandle, Uint8List payload});

/// Returns null when [data] is too short to hold a header.
BinaryFrame? decodeBinaryFrame(List<int> data) {
  if (data.length < binaryFrameHeaderSize) return null;
  return (
    opcode: data[0],
    connectionHandle: (data[1] << 8) | data[2],
    payload: Uint8List.fromList(data.sublist(binaryFrameHeaderSize)),
  );
}

/// Trailing 24 hex characters of the Bluetooth SIG base UUID.
const _baseUuidTail = '00001000800000805f9b34fb';

/// Collapses a UUID to its shortest comparable form.
///
/// The server spells the Matter service as `fff6`, the platform BLE stacks as
/// `0000fff6-0000-1000-8000-00805f9b34fb`. Equivalent spellings normalize equal.
String normalizeUuid(String uuid) {
  final compact = uuid.toLowerCase().replaceAll('-', '');
  if (compact.length == 32 && compact.substring(8) == _baseUuidTail && compact.startsWith('0000')) {
    return compact.substring(4, 8);
  }
  if (compact.length == 8 && compact.startsWith('0000')) {
    return compact.substring(4);
  }
  return compact;
}
