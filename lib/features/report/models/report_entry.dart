import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import 'report_queue_item.dart';

/// Status laporan yang ditampilkan ke pengguna, diambil dari antrean di
/// perangkat. Hasil peninjauan Kebun Raya dan admin dikelola di portal.
enum ReportDisplayStatus {
  queued('Menunggu dikirim', Icons.schedule_rounded, Color(0xFFB45309)),
  failed('Gagal dikirim', Icons.error_outline_rounded, Color(0xFFB91C1C)),
  sent('Terkirim', Icons.check_circle_rounded, AppColors.emerald700);

  const ReportDisplayStatus(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;

  String get description => switch (this) {
        ReportDisplayStatus.queued =>
          'Laporan tersimpan di perangkat dan dikirim otomatis saat ada jaringan.',
        ReportDisplayStatus.failed =>
          'Server menolak laporan ini. Periksa keterangan di bawah lalu kirim ulang.',
        ReportDisplayStatus.sent =>
          'Server sudah menerima laporan ini. Peninjauan dilakukan oleh Kebun Raya '
              'dan admin portal.',
      };
}

/// Satu laporan di antrean perangkat.
class ReportEntry {
  const ReportEntry({required this.item});

  final ReportQueueItem item;

  String get id => item.id;

  ReportDisplayStatus get status => switch (item.uploadStatus) {
        UploadStatus.pending || UploadStatus.sending => ReportDisplayStatus.queued,
        UploadStatus.failed => ReportDisplayStatus.failed,
        UploadStatus.sent => ReportDisplayStatus.sent,
      };

  /// Label model yang ikut dikirim (laporan dataset), bila ada.
  String? get speciesName => item.scientificName;
}
