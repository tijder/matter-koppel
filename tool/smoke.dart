// Checks the two handshakes against a real matter-server, without Bluetooth:
//
//   kubectl -n thread port-forward deploy/matter-server 5580:5580
//   dart run tool/smoke.dart ws://127.0.0.1:5580
//
// Nothing is commissioned and nothing on the server changes.
import 'dart:io';
import 'dart:typed_data';

import 'package:matter_koppel/src/proxy/ble_backend.dart';
import 'package:matter_koppel/src/proxy/ble_proxy.dart';
import 'package:matter_koppel/src/server/matter_client.dart';
import 'package:matter_koppel/src/server/addresses.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _NoBluetooth implements BleBackend {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('no adapter in the smoke test');

  @override
  Future<void> stopScan() async {}

  @override
  Future<Uint8List> read(String a, String s, String c) => throw UnsupportedError('no adapter');
}

Future<void> main(List<String> arguments) async {
  final base = parseServerUrl(arguments.isEmpty ? '' : arguments.first);
  if (base == null) {
    stderr.writeln('usage: dart run tool/smoke.dart ws://host:5580');
    exit(64);
  }

  final commands = WebSocketChannel.connect(commandUri(base));
  await commands.ready;
  final client = MatterClient(commands);
  final info = await client.connect();
  stdout.writeln('server:          ${info.sdkVersion} (schema ${info.schemaVersion})');
  stdout.writeln('ble proxy:       ${info.bleProxyEnabled}');
  stdout.writeln('thread dataset:  ${info.threadCredentialsSet}');

  final ble = WebSocketChannel.connect(bleProxyUri(base));
  await ble.ready;
  final proxy = BleProxy(ble, _NoBluetooth(), onLog: stdout.writeln);
  await proxy.start();
  stdout.writeln('/ble handshake:  ok');

  await proxy.close();
  await client.close();
  exit(0);
}
