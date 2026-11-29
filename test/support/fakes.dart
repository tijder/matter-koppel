import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:matter_koppel/src/proxy/ble_backend.dart';
import 'package:stream_channel/stream_channel.dart';

const matterService = '0000fff6-0000-1000-8000-00805f9b34fb';
const c1 = '18ee2ef5-263d-4559-959f-4f9c429f9d11';
const c2 = '18ee2ef5-263d-4559-959f-4f9c429f9d12';

/// A [BleBackend] that records what it is asked and lets a test play peripheral.
class FakeBleBackend implements BleBackend {
  BluetoothUnavailable? unavailable;
  Object? connectError;
  int attMtu = 247;

  void Function(BleAdvertisement)? onAdvertisement;
  int scanStarts = 0;
  int scanStops = 0;
  final Map<String, void Function()> onDisconnected = {};
  final List<String> disconnected = [];
  final List<({String characteristic, List<int> value, bool withResponse})> writes = [];
  final Map<String, ({void Function(Uint8List) onValue, bool indicate})> subscriptions = {};
  final List<String> unsubscribed = [];

  List<GattService> services = const [
    GattService(matterService, [
      GattCharacteristic(c1, ['write']),
      GattCharacteristic(c2, ['indicate']),
    ]),
  ];

  @override
  Future<void> ensureReady() async {
    if (unavailable != null) throw unavailable!;
  }

  @override
  Future<void> startScan(void Function(BleAdvertisement advertisement) onAdvertisement) async {
    scanStarts++;
    this.onAdvertisement = onAdvertisement;
  }

  @override
  Future<void> stopScan() async {
    scanStops++;
    onAdvertisement = null;
  }

  @override
  Future<int> connect(String address, Duration timeout, void Function() onDisconnected) async {
    if (connectError != null) throw connectError!;
    this.onDisconnected[address] = onDisconnected;
    return attMtu;
  }

  @override
  Future<void> disconnect(String address) async => disconnected.add(address);

  @override
  Future<List<GattService>> discoverServices(String address) async => services;

  @override
  Future<Uint8List> read(String address, String serviceUuid, String characteristicUuid) async =>
      Uint8List.fromList([1, 2, 3]);

  @override
  Future<void> write(
    String address,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    required bool withResponse,
  }) async {
    writes.add((characteristic: characteristicUuid, value: value, withResponse: withResponse));
  }

  @override
  Future<void> subscribe(
    String address,
    String serviceUuid,
    String characteristicUuid,
    void Function(Uint8List value) onValue, {
    required bool indicate,
  }) async {
    subscriptions[characteristicUuid] = (onValue: onValue, indicate: indicate);
  }

  @override
  Future<void> unsubscribe(String address, String serviceUuid, String characteristicUuid) async {
    unsubscribed.add(characteristicUuid);
  }

  @override
  Future<int> mtu(String address) async => attMtu;
}

BleAdvertisement matterAdvertisement({String address = 'aa:bb:cc:dd:ee:ff', int rssi = -50}) =>
    BleAdvertisement(
      address: address,
      name: 'MATTER-3840',
      rssi: rssi,
      serviceData: {
        matterService: Uint8List.fromList([0, 0, 15, 241, 255, 1, 128, 0]),
      },
    );

/// The far end of a channel handed to the code under test.
class Peer {
  Peer() {
    _controller.foreign.stream.listen(received.add, onDone: () => closed = true);
  }

  final _controller = StreamChannelController<dynamic>(sync: true);
  final List<dynamic> received = [];
  bool closed = false;

  StreamChannel<dynamic> get channel => _controller.local;

  void send(Object message) =>
      _controller.foreign.sink.add(message is Map ? jsonEncode(message) : message);

  Future<void> close() => _controller.foreign.sink.close();

  /// The JSON text messages received so far.
  List<Map<String, dynamic>> get json => [
    for (final message in received)
      if (message is String) jsonDecode(message) as Map<String, dynamic>,
  ];

  List<Uint8List> get binary => [
    for (final message in received)
      if (message is List<int>) Uint8List.fromList(message),
  ];

  Map<String, dynamic> response(Object id) => json.lastWhere((message) => message['id'] == id);
}

/// Lets queued microtasks and zero-duration timers run.
Future<void> pump() => Future<void>.delayed(Duration.zero);
