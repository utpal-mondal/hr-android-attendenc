import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

/// A photo taken with [CameraCaptureScreen].
class CapturedPhoto {
  const CapturedPhoto(this.bytes, this.name);
  final Uint8List bytes;
  final String name;
}

/// Full-screen in-app camera. Used instead of the phone's camera app, which
/// crashes after capture on some phones (e.g. Xiaomi / MIUI) and then
/// returns nothing. Pops with a [CapturedPhoto], or null if cancelled.
///
/// Throws [CameraException] from [open] when no camera can be started, so the
/// caller can fall back to the system camera.
class CameraCaptureScreen extends StatefulWidget {
  const CameraCaptureScreen._(this.cameras);
  final List<CameraDescription> cameras;

  static Future<CapturedPhoto?> open(BuildContext context) async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) throw CameraException('noCamera', 'No camera found on this device.');
    if (!context.mounted) return null;
    return Navigator.of(context, rootNavigator: true).push<CapturedPhoto>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => CameraCaptureScreen._(cameras)),
    );
  }

  @override
  State<CameraCaptureScreen> createState() => _CameraCaptureScreenState();
}

class _CameraCaptureScreenState extends State<CameraCaptureScreen> with WidgetsBindingObserver {
  CameraController? _controller;
  late int _index;
  String? _error;
  bool _taking = false;
  FlashMode _flash = FlashMode.off;
  CapturedPhoto? _shot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final back = widget.cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
    _index = back < 0 ? 0 : back;
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (state == AppLifecycleState.inactive) {
      _controller = null;
      c?.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed && c == null && _shot == null) {
      _start();
    }
  }

  Future<void> _start() async {
    final old = _controller;
    _controller = null;
    await old?.dispose();
    final c = CameraController(widget.cameras[_index], ResolutionPreset.high, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
    try {
      await c.initialize();
      await c.setFlashMode(_flash).catchError((_) {});
    } on CameraException catch (e) {
      await c.dispose();
      if (mounted) {
        setState(() => _error = e.code == 'CameraAccessDenied' ? 'Camera permission was denied.' : 'Could not start the camera (${e.description ?? e.code}).');
      }
      return;
    }
    if (!mounted) {
      await c.dispose();
      return;
    }
    setState(() {
      _controller = c;
      _error = null;
    });
  }

  Future<void> _take() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _taking) return;
    setState(() => _taking = true);
    try {
      final file = await c.takePicture();
      final bytes = await file.readAsBytes();
      final name = 'asset_${DateTime.now().millisecondsSinceEpoch}.jpg';
      if (mounted) setState(() => _shot = CapturedPhoto(bytes, name));
    } on CameraException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not take the photo (${e.description ?? e.code}).')));
      }
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  void _switch() {
    if (widget.cameras.length < 2) return;
    _index = (_index + 1) % widget.cameras.length;
    _start();
  }

  Future<void> _toggleFlash() async {
    final next = _flash == FlashMode.off ? FlashMode.auto : (_flash == FlashMode.auto ? FlashMode.always : FlashMode.off);
    try {
      await _controller?.setFlashMode(next);
      setState(() => _flash = next);
    } on CameraException {
      // Front cameras often have no flash.
    }
  }

  @override
  Widget build(BuildContext context) {
    final shot = _shot;
    final c = _controller;
    final Widget body;
    if (shot != null) {
      body = Center(child: Image.memory(shot.bytes, fit: BoxFit.contain));
    } else if (_error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 48),
            const SizedBox(height: 12),
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: _start, child: const Text('Try again')),
          ]),
        ),
      );
    } else if (c == null || !c.value.isInitialized) {
      body = const Center(child: CircularProgressIndicator(color: Colors.white));
    } else {
      body = Center(child: CameraPreview(c));
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(shot == null ? 'Take asset photo' : 'Use this photo?'),
        actions: [
          if (shot == null && c != null)
            IconButton(
              tooltip: 'Flash',
              onPressed: _toggleFlash,
              icon: Icon(switch (_flash) { FlashMode.auto => Icons.flash_auto, FlashMode.always => Icons.flash_on, _ => Icons.flash_off }),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(child: body),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: shot != null
                ? Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
                        onPressed: () {
                          setState(() => _shot = null);
                          if (_controller == null) _start();
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retake'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(onPressed: () => Navigator.pop(context, shot), icon: const Icon(Icons.check), label: const Text('Use photo')),
                    ),
                  ])
                : Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    const SizedBox(width: 48),
                    GestureDetector(
                      onTap: _take,
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
                        padding: const EdgeInsets.all(4),
                        child: DecoratedBox(
                          decoration: BoxDecoration(shape: BoxShape.circle, color: _taking ? Colors.white54 : Colors.white),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 48,
                      child: widget.cameras.length > 1
                          ? IconButton(tooltip: 'Switch camera', onPressed: _switch, icon: const Icon(Icons.cameraswitch_outlined, color: Colors.white))
                          : null,
                    ),
                  ]),
          ),
        ]),
      ),
    );
  }
}
