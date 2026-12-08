import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/ui/app_messenger.dart';
import '../../guide/guide_launcher.dart';
import '../../history/history_screen.dart';
import '../identification_controller.dart';
import '../identification_theme.dart';
import '../models/identification_status.dart';
import '../services/gallery_saver.dart';

/// Tahap 1: kamera realtime memenuhi layar. Tombol bulat mengambil foto,
/// tombol kiri bawah membuka galeri HP, tombol kanan bawah membalik kamera.
///
/// Kamera hanya menyala saat tab Identifikasi terlihat ([isActive]) dan
/// aplikasi berada di depan, supaya tidak menguras baterai dan supaya
/// aplikasi lain bisa memakai kamera.
class CaptureView extends StatefulWidget {
  const CaptureView({super.key, required this.controller, required this.isActive});

  final IdentificationController controller;
  final bool isActive;

  @override
  State<CaptureView> createState() => _CaptureViewState();
}

class _CaptureViewState extends State<CaptureView> with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = -1;
  CameraController? _camera;
  bool _starting = false;
  bool _capturing = false;
  bool _torchOn = false;
  bool _appInForeground = true;
  String? _cameraError;

  IdentificationController get _ident => widget.controller;

  bool get _shouldRun => widget.isActive && _appInForeground && mounted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isActive) _startCamera();
  }

  @override
  void didUpdateWidget(CaptureView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      _startCamera();
    } else if (!widget.isActive && oldWidget.isActive) {
      _stopCamera();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _appInForeground = true;
      if (widget.isActive) _startCamera();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _appInForeground = false;
      _stopCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final CameraController? camera = _camera;
    _camera = null;
    camera?.dispose();
    super.dispose();
  }

  Future<void> _startCamera() async {
    if (_camera != null || _starting || !_shouldRun) return;
    _starting = true;
    if (mounted) setState(() => _cameraError = null);
    try {
      if (_cameras.isEmpty) _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        throw CameraException('NoCamera', 'Kamera tidak ditemukan di perangkat ini.');
      }
      if (_cameraIndex < 0) {
        final int back = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
        _cameraIndex = back < 0 ? 0 : back;
      }
      final CameraController camera = CameraController(
        _cameras[_cameraIndex],
        // 1280x720: sebanding dengan batas 1024 px foto galeri, inferensi tetap cepat.
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await camera.initialize();
      if (!_shouldRun) {
        await camera.dispose();
        return;
      }
      try {
        await camera.setFlashMode(FlashMode.off);
      } catch (_) {
        // Sebagian kamera depan tidak punya lampu kilat.
      }
      _torchOn = false;
      if (mounted) setState(() => _camera = camera);
    } on CameraException catch (e) {
      debugPrint('[Camera] ${e.code}: ${e.description}');
      if (mounted) setState(() => _cameraError = _messageFor(e));
    } catch (e) {
      debugPrint('[Camera] $e');
      if (mounted) setState(() => _cameraError = 'Kamera tidak dapat dibuka.');
    } finally {
      _starting = false;
    }
  }

  Future<void> _stopCamera() async {
    final CameraController? camera = _camera;
    if (camera == null) return;
    _camera = null;
    if (mounted) setState(() {});
    await camera.dispose();
  }

  String _messageFor(CameraException e) {
    final String code = e.code.toLowerCase();
    if (code.contains('denied') || code.contains('permission') || code.contains('restricted')) {
      return 'Izin kamera belum diberikan. Izinkan kamera untuk memotret flora, '
          'atau pilih foto dari galeri.';
    }
    if (code == 'nocamera') return 'Kamera tidak ditemukan di perangkat ini.';
    return 'Kamera tidak dapat dibuka. Tutup aplikasi lain yang memakai kamera, lalu coba lagi.';
  }

  Future<void> _capture() async {
    final CameraController? camera = _camera;
    if (camera == null ||
        !camera.value.isInitialized ||
        camera.value.isTakingPicture ||
        _capturing ||
        !_ident.canPick) {
      return;
    }
    setState(() => _capturing = true);
    try {
      final XFile shot = await camera.takePicture();
      // Simpan ke galeri HP di latar, tidak menahan identifikasi.
      unawaited(GallerySaver.saveIfEnabled(shot.path));
      await _ident.identifyCapturedPhoto(File(shot.path));
    } on CameraException catch (e) {
      debugPrint('[Camera] Gagal memotret: ${e.code} ${e.description}');
      AppMessenger.show('Foto gagal diambil. Coba lagi.');
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _flip() async {
    if (_cameras.length < 2 || _starting) return;
    final CameraLensDirection current = _cameras[_cameraIndex].lensDirection;
    int next = _cameras.indexWhere((c) => c.lensDirection != current);
    if (next < 0) next = (_cameraIndex + 1) % _cameras.length;
    _cameraIndex = next;
    await _stopCamera();
    await _startCamera();
  }

  Future<void> _toggleTorch() async {
    final CameraController? camera = _camera;
    if (camera == null) return;
    try {
      await camera.setFlashMode(_torchOn ? FlashMode.off : FlashMode.torch);
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {
      AppMessenger.show('Senter tidak tersedia pada kamera ini.');
    }
  }

  void _openHistory() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => HistoryScreen(
          repository: _ident.history,
          resolve: _ident.resolveRecord,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool predicting = _ident.status == IdentificationStatus.predicting;
    final File? still = predicting ? _ident.image : null;
    final String? identError =
        _ident.status == IdentificationStatus.failure ? _ident.errorMessage : null;
    final CameraController? camera = _camera;
    final bool cameraReady = camera != null && camera.value.isInitialized;
    final bool isBackCamera = cameraReady &&
        camera.description.lensDirection == CameraLensDirection.back;

    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (still != null)
            Image.file(still, fit: BoxFit.cover, cacheWidth: 1080)
          else if (cameraReady)
            _CoverPreview(camera: camera)
          else if (_cameraError != null)
            _CameraErrorPanel(
              message: _cameraError!,
              onRetry: _startCamera,
              onOpenSettings: Geolocator.openAppSettings,
            )
          else
            const Center(
              child: CircularProgressIndicator(color: Colors.white70, strokeWidth: 2),
            ),
          if (cameraReady && still == null) const _FocusFrame(),
          if (predicting)
            ColoredBox(
              color: Colors.black.withValues(alpha: 0.45),
              child: Center(
                child: _Busy(
                  text: _ident.isModelLoaded ? 'MENGENALI FLORA...' : 'MEMUAT MODEL...',
                ),
              ),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _TopBar(
              showTorch: isBackCamera,
              torchOn: _torchOn,
              modelLoading: !_ident.isModelLoaded && !predicting,
              onTorch: _toggleTorch,
              onHistory: _openHistory,
              onGuide: () => openCaptureGuide(context),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _BottomControls(
              tip: identError ?? 'Isi bingkai dengan satu helai daun atau bunga.',
              isError: identError != null,
              recentImage: _ident.recentImage,
              canShoot: cameraReady && _ident.canPick && !_capturing,
              canPickGallery: _ident.canPick && !_capturing,
              canFlip: cameraReady && _cameras.length > 1 && !predicting,
              onShutter: _capture,
              onGallery: _ident.identifyFromGallery,
              onFlip: _flip,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pratinjau kamera yang memenuhi layar tanpa gepeng (dipotong seperlunya).
class _CoverPreview extends StatelessWidget {
  const _CoverPreview({required this.camera});

  final CameraController camera;

  @override
  Widget build(BuildContext context) {
    final Size? size = camera.value.previewSize;
    if (size == null) return Center(child: CameraPreview(camera));
    // previewSize dilaporkan dalam orientasi landscape.
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: size.height,
          height: size.width,
          child: CameraPreview(camera),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.showTorch,
    required this.torchOn,
    required this.modelLoading,
    required this.onTorch,
    required this.onHistory,
    required this.onGuide,
  });

  final bool showTorch;
  final bool torchOn;
  final bool modelLoading;
  final VoidCallback onTorch;
  final VoidCallback onHistory;
  final VoidCallback onGuide;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x99000000), Color(0x00000000)],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 24),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'IDENTIFIKASI FLORA',
                      style: IdentText.label(color: Colors.white, size: 11, weight: FontWeight.w700),
                    ),
                    if (modelLoading)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Memuat model AI...',
                          style: IdentText.body(size: 12, color: Colors.white70),
                        ),
                      ),
                  ],
                ),
              ),
              if (showTorch)
                _RoundIcon(
                  icon: torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                  tooltip: torchOn ? 'Matikan senter' : 'Nyalakan senter',
                  onTap: onTorch,
                ),
              _RoundIcon(icon: Icons.history, tooltip: 'Riwayat identifikasi', onTap: onHistory),
              _RoundIcon(icon: Icons.help_outline, tooltip: 'Panduan pengambilan citra', onTap: onGuide),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, color: Colors.white, size: 24),
    );
  }
}

class _BottomControls extends StatelessWidget {
  const _BottomControls({
    required this.tip,
    required this.isError,
    required this.recentImage,
    required this.canShoot,
    required this.canPickGallery,
    required this.canFlip,
    required this.onShutter,
    required this.onGallery,
    required this.onFlip,
  });

  final String tip;
  final bool isError;
  final File? recentImage;
  final bool canShoot;
  final bool canPickGallery;
  final bool canFlip;
  final VoidCallback onShutter;
  final VoidCallback onGallery;
  final VoidCallback onFlip;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Color(0xB3000000), Color(0x00000000)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 32, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: isError ? IdentColors.danger.withValues(alpha: 0.85) : Colors.black45,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                tip,
                textAlign: TextAlign.center,
                style: IdentText.body(size: 12.5, color: Colors.white, height: 1.35),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _GalleryButton(image: recentImage, enabled: canPickGallery, onTap: onGallery),
                _Shutter(enabled: canShoot, onTap: onShutter),
                _SideButton(
                  icon: Icons.flip_camera_android_outlined,
                  label: 'Balik kamera',
                  enabled: canFlip,
                  onTap: onFlip,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GalleryButton extends StatelessWidget {
  const _GalleryButton({required this.image, required this.enabled, required this.onTap});

  final File? image;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final File? image = this.image;
    return Tooltip(
      message: 'Buka galeri',
      child: Semantics(
        button: true,
        enabled: enabled,
        label: 'Buka galeri',
        child: GestureDetector(
          onTap: enabled ? onTap : null,
          child: Opacity(
            opacity: enabled ? 1 : 0.5,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: image != null && image.existsSync()
                      ? Image.file(image, fit: BoxFit.cover, cacheWidth: 200)
                      : const Icon(Icons.photo_library_outlined, color: Colors.white),
                ),
                const SizedBox(height: 4),
                Text('Galeri', style: IdentText.body(size: 11, color: Colors.white)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SideButton extends StatelessWidget {
  const _SideButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(color: Colors.white24, shape: BoxShape.circle),
                  child: Icon(icon, color: Colors.white, size: 26),
                ),
                const SizedBox(height: 4),
                Text('Balik', style: IdentText.body(size: 11, color: Colors.white)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Shutter extends StatelessWidget {
  const _Shutter({required this.enabled, required this.onTap});

  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Ambil foto',
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: enabled ? 1 : 0.45,
          child: Container(
            width: 78,
            height: 78,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 4),
            ),
            child: const DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: IdentColors.lime),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sudut bingkai di tengah layar sebagai panduan posisi daun.
class _FocusFrame extends StatelessWidget {
  const _FocusFrame();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.72,
          child: AspectRatio(
            aspectRatio: 1,
            child: CustomPaint(painter: _CornerPainter()),
          ),
        ),
      ),
    );
  }
}

class _CornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const double l = 28;
    final double w = size.width;
    final double h = size.height;
    canvas
      ..drawLine(Offset.zero, const Offset(l, 0), paint)
      ..drawLine(Offset.zero, const Offset(0, l), paint)
      ..drawLine(Offset(w, 0), Offset(w - l, 0), paint)
      ..drawLine(Offset(w, 0), Offset(w, l), paint)
      ..drawLine(Offset(0, h), Offset(l, h), paint)
      ..drawLine(Offset(0, h), Offset(0, h - l), paint)
      ..drawLine(Offset(w, h), Offset(w - l, h), paint)
      ..drawLine(Offset(w, h), Offset(w, h - l), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Busy extends StatelessWidget {
  const _Busy({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
        ),
        const SizedBox(height: 12),
        Text(text, style: IdentText.label(color: Colors.white, size: 11)),
      ],
    );
  }
}

class _CameraErrorPanel extends StatelessWidget {
  const _CameraErrorPanel({
    required this.message,
    required this.onRetry,
    required this.onOpenSettings,
  });

  final String message;
  final VoidCallback onRetry;
  final Future<bool> Function() onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 0, 32, 160),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 44),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: IdentText.body(size: 14, color: Colors.white),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: onRetry,
                  style: FilledButton.styleFrom(backgroundColor: IdentColors.lime),
                  child: const Text('Coba lagi'),
                ),
                OutlinedButton(
                  onPressed: onOpenSettings,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white70),
                  ),
                  child: const Text('Buka pengaturan'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
