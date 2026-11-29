import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import 'qr_decoder.dart';

/// Scans a Matter QR code and pops with its text (`MT:…`).
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  CameraController? _camera;
  String? _error;
  bool _decoding = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw CameraException('no_camera', 'No camera found');
      final camera = CameraController(
        cameras.firstWhere(
          (camera) => camera.lensDirection == CameraLensDirection.back,
          orElse: () => cameras.first,
        ),
        // Plenty for a QR code, and small enough to decode several frames a second.
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await camera.initialize();
      if (!mounted) {
        await camera.dispose();
        return;
      }
      setState(() => _camera = camera);
      await camera.startImageStream(_onFrame);
    } on CameraException catch (error) {
      if (mounted) setState(() => _error = error.description ?? error.code);
    }
  }

  void _onFrame(CameraImage image) {
    // One frame at a time; the ones arriving meanwhile are dropped.
    if (_decoding || _done || image.planes.isEmpty) return;
    _decoding = true;
    final plane = image.planes.first;
    final LuminanceFrame frame = (
      // Copied: the camera reuses its buffer once this callback returns.
      bytes: Uint8List.fromList(plane.bytes),
      width: image.width,
      height: image.height,
      bytesPerRow: plane.bytesPerRow,
    );
    unawaited(_decode(frame));
  }

  Future<void> _decode(LuminanceFrame frame) async {
    try {
      final text = (await Isolate.run(() => decodeQr(frame)))?.trim();
      // Other QR codes on the packaging are not what we are after.
      if (text != null && text.toUpperCase().startsWith('MT:') && mounted && !_done) {
        _done = true;
        Navigator.of(context).pop(text);
      }
    } finally {
      _decoding = false;
    }
  }

  @override
  void dispose() {
    _done = true;
    unawaited(_camera?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final camera = _camera;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.scanQr)),
      backgroundColor: Colors.black,
      body: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Center(
            child: _error != null
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '${l10n.cameraUnavailable}\n$_error',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                  )
                : camera == null
                ? const CircularProgressIndicator()
                : CameraPreview(camera),
          ),
          Container(
            width: double.infinity,
            color: Colors.black54,
            padding: const EdgeInsets.all(16),
            child: Text(
              l10n.scanQrHint,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
