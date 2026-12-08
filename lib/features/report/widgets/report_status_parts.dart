import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../models/report_entry.dart';

/// Label status berwarna, contoh "Diterima".
class ReportStatusPill extends StatelessWidget {
  const ReportStatusPill({super.key, required this.status, this.compact = false});

  final ReportDisplayStatus status;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 3 : 5),
      decoration: BoxDecoration(
        color: status.color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(status.icon, size: compact ? 12 : 14, color: status.color),
          const SizedBox(width: 4),
          Text(
            status.label,
            style: AppText.inter(
              fontSize: compact ? 10.5 : 12,
              fontWeight: FontWeight.w600,
              color: status.color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Foto laporan dari berkas di perangkat, atau ikon pengganti.
class ReportThumbnail extends StatelessWidget {
  const ReportThumbnail({super.key, required this.path, this.size = 52, this.radius = 12});

  final String path;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final File file = File(path);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: file.existsSync()
            ? Image.file(file, fit: BoxFit.cover, cacheWidth: (size * 3).round())
            : const ColoredBox(
                color: AppColors.placeholder,
                child: Icon(Icons.image_not_supported_outlined, color: AppColors.mutedGrey),
              ),
      ),
    );
  }
}

/// Tanggal pendek, contoh "8 Des 2026, 09.15".
String formatShortDateTime(DateTime value) {
  const List<String> months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];
  final DateTime d = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.day} ${months[d.month - 1]} ${d.year}, ${two(d.hour)}.${two(d.minute)}';
}
