import 'dart:typed_data';

import 'package:zxing2/qrcode.dart';

/// The luminance (Y) plane of a camera frame, as zxing wants it.
class _PlaneLuminanceSource extends LuminanceSource {
  _PlaneLuminanceSource(this._luminance, int width, int height) : super(width, height);

  /// Tightly packed: one byte per pixel, [width] bytes per row.
  final Uint8List _luminance;

  @override
  Int8List getRow(int y, Int8List? row) {
    final target = row != null && row.length >= width ? row : Int8List(width);
    final start = y * width;
    for (var x = 0; x < width; x++) {
      target[x] = _luminance[start + x];
    }
    return target;
  }

  @override
  Int8List getMatrix() =>
      Int8List.view(_luminance.buffer, _luminance.offsetInBytes, _luminance.length);
}

/// A camera frame reduced to what [decodeQr] needs; sendable to an isolate.
typedef LuminanceFrame = ({Uint8List bytes, int width, int height, int bytesPerRow});

/// Returns the text of the QR code in [frame], or null when there is none.
///
/// Pure Dart (zxing), so it runs without ML Kit and Google Play services.
String? decodeQr(LuminanceFrame frame) {
  final width = frame.width;
  final height = frame.height;
  if (width <= 0 || height <= 0 || frame.bytes.length < (height - 1) * frame.bytesPerRow + width) {
    return null;
  }

  // Camera rows are often padded beyond the image width.
  final Uint8List luminance;
  if (frame.bytesPerRow == width) {
    luminance = frame.bytes;
  } else {
    luminance = Uint8List(width * height);
    for (var y = 0; y < height; y++) {
      final start = y * frame.bytesPerRow;
      luminance.setRange(y * width, (y + 1) * width, frame.bytes, start);
    }
  }

  final bitmap = BinaryBitmap(HybridBinarizer(_PlaneLuminanceSource(luminance, width, height)));
  try {
    return QRCodeReader().decode(bitmap).text;
  } on ReaderException {
    return null;
  } on ArgumentError {
    // zxing throws these on some malformed symbols.
    return null;
  }
}
