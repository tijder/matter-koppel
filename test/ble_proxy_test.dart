import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_koppel/src/proxy/ble_backend.dart';
import 'package:matter_koppel/src/proxy/ble_proxy.dart';
import 'package:matter_koppel/src/proxy/protocol.dart';

import 'support/fakes.dart';

void main() {
  late FakeBleBackend backend;
  late Peer server;
  late BleProxy proxy;
  late List<ProxyActivity> activities;

  /// Starts the proxy and answers its hello.
  Future<void> start() async {
    final started = proxy.start();
    await pump();
    expect(server.json.single, {'type': 'hello', 'version': 1});
    server.send({'type': 'hello_response', 'version': 1});
    await started;
    server.received.clear();
  }

  Future<Map<String, dynamic>> command(
    int id,
    String name, [
    Map<String, Object?> args = const {},
  ]) async {
    server.send({'id': id, 'command': name, 'args': args});
    await pump();
    return server.response(id);
  }

  Future<int> connect() async {
    final response = await command(1, 'connect', {'address': 'aa:bb:cc:dd:ee:ff'});
    expect(response['success'], true);
    return response['result']['connection_handle'] as int;
  }

  setUp(() {
    backend = FakeBleBackend();
    server = Peer();
    activities = [];
    proxy = BleProxy(
      server.channel,
      backend,
      onActivity: (activity, _) => activities.add(activity),
    );
  });

  tearDown(() => proxy.close());

  test('handshake rejects an unsupported version', () async {
    final started = proxy.start();
    await pump();
    server.send({
      'type': 'hello_response',
      'version': 1,
      'error': 'unsupported_version',
      'message': 'nope',
    });
    await expectLater(started, throwsA(isA<ProxyHandshakeException>()));
  });

  test('scan forwards only advertisements of the wanted service, once', () async {
    await start();
    final response = await command(1, 'start_scan', {
      'service_uuids': ['fff6'],
      'allow_duplicates': false,
    });
    expect(response['success'], true);

    backend.onAdvertisement!(matterAdvertisement(rssi: -50));
    backend.onAdvertisement!(matterAdvertisement(rssi: -60));
    backend.onAdvertisement!(
      BleAdvertisement(
        address: '11:22:33:44:55:66',
        name: 'Headphones',
        serviceUuids: const ['180f'],
      ),
    );
    await pump();

    final events = server.json.where((message) => message['event'] == 'device_discovered').toList();
    expect(events, hasLength(1));
    final data = events.single['data'] as Map<String, dynamic>;
    expect(data['address'], 'aa:bb:cc:dd:ee:ff');
    expect(data['connectable'], true);
    expect(base64Decode(data['service_data'][matterService] as String), hasLength(8));
    expect(activities, [ProxyActivity.scanning, ProxyActivity.deviceDiscovered]);

    // The same parameters again do not restart the scan.
    await command(2, 'start_scan', {
      'service_uuids': ['fff6'],
      'allow_duplicates': false,
    });
    expect(backend.scanStarts, 1);

    expect((await command(3, 'stop_scan'))['success'], true);
    expect((await command(4, 'stop_scan'))['error'], 'not_scanning');
  });

  test('connect reports handle and MTU, a failure becomes connection_failed', () async {
    await start();
    final response = await command(1, 'connect', {'address': 'aa:bb:cc:dd:ee:ff'});
    expect(response['result'], {'connection_handle': 1, 'mtu': 247});

    backend.connectError = 'out of range';
    final failed = await command(2, 'connect', {'address': 'aa:bb:cc:dd:ee:ff'});
    expect(failed['success'], false);
    expect(failed['error'], 'connection_failed');
  });

  test('a BTP session: discover, write and subscribe, data both ways', () async {
    await start();
    final handle = await connect();

    final services = await command(2, 'discover_services', {'connection_handle': handle});
    expect(services['result']['services'], [
      {'uuid': matterService},
    ]);
    final characteristics = await command(3, 'discover_characteristics', {
      'connection_handle': handle,
      'service_uuid': matterService,
    });
    expect(characteristics['result']['characteristics'], [
      {
        'uuid': c1,
        'properties': ['write'],
      },
      {
        'uuid': c2,
        'properties': ['indicate'],
      },
    ]);

    final handshake = await command(4, 'write_and_subscribe', {
      'connection_handle': handle,
      'write_uuid': c1,
      'write_value': base64Encode([0x65, 0x6c, 4]),
      'write_response': true,
      'subscribe_uuid': c2,
    });
    expect(handshake['success'], true);
    expect(backend.writes.single.value, [0x65, 0x6c, 4]);
    expect(backend.writes.single.withResponse, true);
    expect(backend.subscriptions[c2]!.indicate, true);

    // Peripheral -> server.
    backend.subscriptions[c2]!.onValue(Uint8List.fromList([0x65, 0x6c, 4, 0, 244, 5]));
    await pump();
    expect(server.binary.single, [opcodeNotification, 0, handle, 0x65, 0x6c, 4, 0, 244, 5]);

    // Server -> peripheral: binary frames go to C1 with response, in order.
    server.send(encodeBinaryFrame(opcodeWriteData, handle, [1]));
    server.send(encodeBinaryFrame(opcodeWriteData, handle, [2]));
    await pump();
    expect(backend.writes.skip(1).map((write) => write.value), [
      [1],
      [2],
    ]);
    expect(backend.writes.every((write) => write.characteristic == c1 && write.withResponse), true);

    expect(
      (await command(5, 'unsubscribe_characteristic', {
        'connection_handle': handle,
        'characteristic_uuid': c2,
      }))['success'],
      true,
    );
    expect(backend.unsubscribed, [c2]);

    expect((await command(6, 'request_mtu', {'connection_handle': handle}))['result'], {
      'mtu': 247,
    });
    expect((await command(7, 'disconnect', {'connection_handle': handle}))['success'], true);
    expect(backend.disconnected, ['aa:bb:cc:dd:ee:ff']);
    expect(
      (await command(8, 'disconnect', {'connection_handle': handle}))['error'],
      'not_connected',
    );
  });

  test('a dropped link is reported once and frees the handle', () async {
    await start();
    final handle = await connect();
    backend.onDisconnected['aa:bb:cc:dd:ee:ff']!();
    await pump();
    expect(server.json.last, {
      'event': 'disconnected',
      'data': {'connection_handle': handle},
    });
    expect(
      (await command(2, 'request_mtu', {'connection_handle': handle}))['error'],
      'not_connected',
    );
  });

  test('unknown characteristics and commands answer with an error', () async {
    await start();
    final handle = await connect();
    final missing = await command(2, 'read_characteristic', {
      'connection_handle': handle,
      'characteristic_uuid': '2a00',
    });
    expect(missing['error'], 'characteristic_not_found');
    expect((await command(3, 'reboot'))['error'], 'internal_error');
  });

  test('a closing server releases the adapter', () async {
    await start();
    await command(1, 'start_scan');
    await command(2, 'connect', {'address': 'aa:bb:cc:dd:ee:ff'});
    await server.close();
    await proxy.done;
    expect(backend.scanStops, 1);
    expect(backend.disconnected, ['aa:bb:cc:dd:ee:ff']);
  });
}
