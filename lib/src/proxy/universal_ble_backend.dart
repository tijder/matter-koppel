import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import 'ble_backend.dart';
import 'protocol.dart';

/// The largest ATT MTU a BTP session can use (244 byte segments + 3 header).
const _wantedAttMtu = 247;

class _Link {
  StreamSubscription<bool>? connection;
  final Map<String, StreamSubscription<Uint8List>> values = {};
  int mtu = defaultAttMtu;

  Future<void> cancel() async {
    await connection?.cancel();
    for (final subscription in values.values) {
      await subscription.cancel();
    }
    values.clear();
  }
}

/// [BleBackend] on the `universal_ble` plugin: Android's own BLE API and BlueZ
/// on Linux. Neither needs Google Play services.
class UniversalBleBackend implements BleBackend {
  StreamSubscription<BleDevice>? _scan;
  final Map<String, _Link> _links = {};

  @override
  Future<void> ensureReady() async {
    try {
      await UniversalBle.requestPermissions();
    } catch (error) {
      throw BluetoothUnavailable(BluetoothProblem.permissionDenied, '$error');
    }
    var state = await UniversalBle.getBluetoothAvailabilityState();
    if (state == AvailabilityState.poweredOff && Platform.isAndroid) {
      // Android asks the person; some systems switch Bluetooth off by themselves
      // after a few idle minutes, so this is the common case rather than the rare one.
      try {
        if (await UniversalBle.enableBluetooth()) {
          state = await UniversalBle.getBluetoothAvailabilityState();
        }
      } catch (_) {
        // Declined or not possible: reported as powered off below.
      }
    }
    switch (state) {
      case AvailabilityState.poweredOn:
        return;
      case AvailabilityState.unauthorized:
        throw const BluetoothUnavailable(BluetoothProblem.permissionDenied);
      case AvailabilityState.unsupported:
        throw const BluetoothUnavailable(BluetoothProblem.unsupported);
      default:
        throw BluetoothUnavailable(BluetoothProblem.poweredOff, state.name);
    }
  }

  @override
  Future<void> startScan(void Function(BleAdvertisement advertisement) onAdvertisement) async {
    await _scan?.cancel();
    _scan = UniversalBle.scanStream.listen((device) {
      onAdvertisement(
        BleAdvertisement(
          address: device.deviceId,
          name: device.name,
          rssi: device.rssi,
          // BlueZ does not tell; the server drops anything not connectable.
          connectable: device.connectable ?? true,
          serviceData: device.serviceData,
          manufacturerData: {
            for (final data in device.manufacturerDataList) data.companyId: data.payload,
          },
          serviceUuids: device.services,
        ),
      );
    });
    // No platform filter: Matter puts its service UUID in the service data only,
    // which a service-UUID filter does not match. The proxy filters instead.
    // Low latency: Android's default (low power) listens a tenth of the time and
    // misses a weak peripheral for minutes. A commissioning scan is short.
    await UniversalBle.startScan(
      platformConfig: PlatformConfig(android: AndroidOptions(scanMode: AndroidScanMode.lowLatency)),
    );
  }

  @override
  Future<void> stopScan() async {
    await _scan?.cancel();
    _scan = null;
    await UniversalBle.stopScan();
  }

  @override
  Future<int> connect(String address, Duration timeout, void Function() onDisconnected) async {
    await _links.remove(address)?.cancel();
    final link = _links[address] = _Link();
    try {
      await UniversalBle.connect(address, timeout: timeout);
    } catch (_) {
      _links.remove(address);
      rethrow;
    }
    link.connection = UniversalBle.connectionStream(address).listen((connected) {
      if (connected) return;
      if (_links.remove(address) == null) return;
      unawaited(link.cancel());
      onDisconnected();
    });
    link.mtu = await _negotiateMtu(address);
    return link.mtu;
  }

  Future<int> _negotiateMtu(String address) async {
    try {
      final value = await UniversalBle.requestMtu(address, _wantedAttMtu);
      // On Linux the plugin subtracts the 3-byte ATT header from BlueZ's value.
      final mtu = Platform.isLinux ? value + 3 : value;
      return mtu < defaultAttMtu ? defaultAttMtu : mtu;
    } catch (_) {
      return defaultAttMtu;
    }
  }

  @override
  Future<void> disconnect(String address) async {
    await _links.remove(address)?.cancel();
    await UniversalBle.disconnect(address);
  }

  @override
  Future<List<GattService>> discoverServices(String address) async {
    final services = await UniversalBle.discoverServices(address);
    return [
      for (final service in services)
        GattService(service.uuid, [
          for (final characteristic in service.characteristics)
            GattCharacteristic(characteristic.uuid, [
              for (final property in characteristic.properties) _propertyName(property),
            ]),
        ]),
    ];
  }

  static String _propertyName(CharacteristicProperty property) => switch (property) {
    CharacteristicProperty.broadcast => 'broadcast',
    CharacteristicProperty.read => 'read',
    CharacteristicProperty.writeWithoutResponse => 'write-without-response',
    CharacteristicProperty.write => 'write',
    CharacteristicProperty.notify => 'notify',
    CharacteristicProperty.indicate => 'indicate',
    CharacteristicProperty.authenticatedSignedWrites => 'authenticated-signed-writes',
    CharacteristicProperty.extendedProperties => 'extended-properties',
  };

  @override
  Future<Uint8List> read(String address, String serviceUuid, String characteristicUuid) =>
      UniversalBle.read(address, serviceUuid, characteristicUuid);

  @override
  Future<void> write(
    String address,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    required bool withResponse,
  }) => UniversalBle.write(
    address,
    serviceUuid,
    characteristicUuid,
    value,
    withoutResponse: !withResponse,
  );

  @override
  Future<void> subscribe(
    String address,
    String serviceUuid,
    String characteristicUuid,
    void Function(Uint8List value) onValue, {
    required bool indicate,
  }) async {
    final link = _links[address];
    if (link == null) throw StateError('Not connected to $address');
    final key = normalizeUuid(characteristicUuid);
    await link.values.remove(key)?.cancel();
    // Listen first: the peripheral may indicate right after the CCCD write.
    final values = link.values[key] = UniversalBle.characteristicValueStream(
      address,
      characteristicUuid,
      serviceId: serviceUuid,
    ).listen(onValue);
    try {
      if (indicate) {
        await UniversalBle.subscribeIndications(address, serviceUuid, characteristicUuid);
      } else {
        await UniversalBle.subscribeNotifications(address, serviceUuid, characteristicUuid);
      }
    } catch (_) {
      link.values.remove(key);
      await values.cancel();
      rethrow;
    }
  }

  @override
  Future<void> unsubscribe(String address, String serviceUuid, String characteristicUuid) async {
    await UniversalBle.unsubscribe(address, serviceUuid, characteristicUuid);
    await _links[address]?.values.remove(normalizeUuid(characteristicUuid))?.cancel();
  }

  @override
  Future<int> mtu(String address) async => _links[address]?.mtu ?? defaultAttMtu;
}
