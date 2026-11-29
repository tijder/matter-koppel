import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:matter_koppel/src/ui/qr_decoder.dart';
import 'package:zxing2/qrcode.dart';

/// Draws [text] as a QR code into a camera-like luminance plane.
LuminanceFrame render(String text, {int scale = 6, int border = 30, int rowPadding = 0}) {
  final matrix = Encoder.encode(text, ErrorCorrectionLevel.m).matrix!;
  final width = matrix.width * scale + 2 * border;
  final height = matrix.height * scale + 2 * border;
  final bytesPerRow = width + rowPadding;
  final bytes = Uint8List(bytesPerRow * height)..fillRange(0, bytesPerRow * height, 235);
  for (var y = 0; y < matrix.height * scale; y++) {
    for (var x = 0; x < matrix.width * scale; x++) {
      if (matrix.get(x ~/ scale, y ~/ scale) == 1) {
        bytes[(y + border) * bytesPerRow + x + border] = 20;
      }
    }
  }
  return (bytes: bytes, width: width, height: height, bytesPerRow: bytesPerRow);
}

void main() {
  const payload = 'MT:Y.K9042C00KA0648G00';

  test('reads a Matter QR code from a luminance plane', () {
    expect(decodeQr(render(payload)), payload);
  });

  test('copes with rows padded beyond the image width', () {
    expect(decodeQr(render(payload, rowPadding: 16)), payload);
  });

  test('a frame without a code, or a truncated one, gives null', () {
    final blank = Uint8List(320 * 240)..fillRange(0, 320 * 240, 128);
    expect(decodeQr((bytes: blank, width: 320, height: 240, bytesPerRow: 320)), isNull);
    expect(decodeQr((bytes: Uint8List(10), width: 320, height: 240, bytesPerRow: 320)), isNull);
  });
}
