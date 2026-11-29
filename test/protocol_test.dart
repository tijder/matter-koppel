import 'package:flutter_test/flutter_test.dart';
import 'package:matter_koppel/src/proxy/protocol.dart';
import 'package:matter_koppel/src/settings.dart';

void main() {
  test('equivalent UUID spellings normalize equal', () {
    expect(normalizeUuid('fff6'), 'fff6');
    expect(normalizeUuid('FFF6'), 'fff6');
    expect(normalizeUuid('0000fff6'), 'fff6');
    expect(normalizeUuid('0000FFF6-0000-1000-8000-00805F9B34FB'), 'fff6');
    expect(normalizeUuid('0000fff600001000800000805f9b34fb'), 'fff6');
    expect(
      normalizeUuid('18EE2EF5-263D-4559-959F-4F9C429F9D11'),
      '18ee2ef5263d4559959f4f9c429f9d11',
    );
  });

  test('binary frames carry opcode, big-endian handle and payload', () {
    final frame = encodeBinaryFrame(opcodeNotification, 0x1234, [9, 8, 7]);
    expect(frame, [0x02, 0x12, 0x34, 9, 8, 7]);
    final decoded = decodeBinaryFrame(frame)!;
    expect(decoded.opcode, opcodeNotification);
    expect(decoded.connectionHandle, 0x1234);
    expect(decoded.payload, [9, 8, 7]);
    expect(decodeBinaryFrame([1, 2]), isNull);
  });

  test('server address accepts what people type', () {
    expect('${parseServerUrl('192.0.2.9:5580')}', 'ws://192.0.2.9:5580');
    expect('${parseServerUrl(' ws://host:5580/ws ')}', 'ws://host:5580');
    expect('${parseServerUrl('https://matter.example/base/')}', 'wss://matter.example/base');
    expect('${parseServerUrl('ws://[::1]:5580/ble')}', 'ws://[::1]:5580');
    expect(parseServerUrl(''), isNull);
    expect(parseServerUrl('ftp://host'), isNull);
    expect(parseServerUrl('not a url'), isNull);

    final base = parseServerUrl('wss://matter.example/base')!;
    expect('${commandUri(base)}', 'wss://matter.example/base/ws');
    expect('${bleProxyUri(base)}', 'wss://matter.example/base/ble');
  });

  test('pairing codes are normalized or rejected', () {
    expect(normalizePairingCode('3497-011-2332'), '34970112332');
    expect(normalizePairingCode(' 3497 011 2332 '), '34970112332');
    expect(normalizePairingCode('123456789012345678901'), '123456789012345678901');
    expect(normalizePairingCode('MT:Y.K9042C00KA0648G00'), 'MT:Y.K9042C00KA0648G00');
    expect(normalizePairingCode('mt:Y.K9042C00KA0648G00'), 'MT:Y.K9042C00KA0648G00');
    expect(normalizePairingCode('1234'), isNull);
    expect(normalizePairingCode('MT:short'), isNull);
    expect(normalizePairingCode('hello world'), isNull);
  });
}
