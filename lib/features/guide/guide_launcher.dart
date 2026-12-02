import 'package:flutter/material.dart';

import '../../core/storage/app_prefs.dart';
import 'capture_guide_screen.dart';

/// Membuka panduan dari menu atau tombol bantuan.
///
/// Pilihan "Jangan tampilkan panduan ini lagi" mengikuti pengaturan terakhir
/// dan disimpan saat panduan ditutup, termasuk lewat tombol Kembali.
Future<void> openCaptureGuide(BuildContext context) async {
  final bool hidden = await AppPrefs.hasSeenGuide();
  if (!context.mounted) return;
  bool dontShowAgain = hidden;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (ctx) => CaptureGuideScreen(
        initialDontShowAgain: hidden,
        onDontShowAgainChanged: (value) => dontShowAgain = value,
        onFinish: () => Navigator.of(ctx).pop(),
        onSkip: () => Navigator.of(ctx).pop(),
      ),
    ),
  );
  if (dontShowAgain != hidden) await AppPrefs.setGuideSeen(dontShowAgain);
}
