import 'dart:typed_data';

/// One BLE advertisement, as forwarded in a `device_discovered` event.
class BleAdvertisement {
  const BleAdvertisement({
    required this.address,
    this.name,
    this.rssi,
    this.connectable = true,
    this.serviceData = const {},
    this.manufacturerData = const {},
    this.serviceUuids = const [],
  });

  /// The id the platform connects by (a MAC address on Android and Linux).
  final String address;
  final String? name;
  final int? rssi;
  final bool connectable;

  /// Keyed by service UUID, in any spelling.
  final Map<String, Uint8List> serviceData;

  /// Keyed by company id.
  final Map<int, Uint8List> manufacturerData;
  final List<String> serviceUuids;
}

class GattCharacteristic {
  const GattCharacteristic(this.uuid, this.properties);

  final String uuid;

  /// Lower-case names: `read`, `write`, `write-without-response`, `notify`, `indicate`.
  final List<String> properties;
}

class GattService {
  const GattService(this.uuid, this.characteristics);

  final String uuid;
  final List<GattCharacteristic> characteristics;
}

/// The local Bluetooth adapter, reduced to what the proxy protocol needs.
///
/// Implementations throw on failure; the proxy turns any exception into the
/// protocol error code that fits the command.
abstract class BleBackend {
  /// Asks for the Bluetooth permissions and checks that the adapter is on.
  ///
  /// Throws [BluetoothUnavailable] otherwise.
  Future<void> ensureReady();

  /// Reports every advertisement seen, unfiltered, until [stopScan].
  Future<void> startScan(void Function(BleAdvertisement advertisement) onAdvertisement);

  Future<void> stopScan();

  /// Connects and returns the ATT MTU of the link (23 when unknown).
  ///
  /// [onDisconnected] is called once when the link drops without [disconnect].
  Future<int> connect(String address, Duration timeout, void Function() onDisconnected);

  Future<void> disconnect(String address);

  Future<List<GattService>> discoverServices(String address);

  Future<Uint8List> read(String address, String serviceUuid, String characteristicUuid);

  Future<void> write(
    String address,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    required bool withResponse,
  });

  /// Enables notifications, or indications when [indicate] is set.
  Future<void> subscribe(
    String address,
    String serviceUuid,
    String characteristicUuid,
    void Function(Uint8List value) onValue, {
    required bool indicate,
  });

  Future<void> unsubscribe(String address, String serviceUuid, String characteristicUuid);

  /// The current ATT MTU of the link.
  Future<int> mtu(String address);
}

enum BluetoothProblem { permissionDenied, poweredOff, unsupported }

class BluetoothUnavailable implements Exception {
  const BluetoothUnavailable(this.problem, [this.detail]);

  final BluetoothProblem problem;
  final String? detail;

  @override
  String toString() =>
      'Bluetooth unavailable: ${problem.name}${detail == null ? '' : ' ($detail)'}';
}
