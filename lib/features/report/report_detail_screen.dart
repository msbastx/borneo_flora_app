import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'models/report_queue_item.dart';
import 'models/report_entry.dart';
import 'reports_overview.dart';
import 'widgets/report_status_parts.dart';

/// Isi satu laporan dan perjalanan statusnya sampai keputusan akhir.
class ReportDetailScreen extends StatelessWidget {
  const ReportDetailScreen({super.key, required this.reportId, required this.overview});

  final String reportId;
  final ReportsOverview overview;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.base200,
      appBar: AppBar(title: const Text('Detail Laporan')),
      body: ListenableBuilder(
        listenable: overview,
        builder: (context, _) {
          final ReportEntry? entry = overview.byId(reportId);
          if (entry == null) {
            return const Center(child: Text('Laporan tidak ditemukan.'));
          }
          return RefreshIndicator(
            onRefresh: overview.load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                _Photo(path: entry.item.imagePath),
                const SizedBox(height: 14),
                _StatusCard(entry: entry, overview: overview),
                const SizedBox(height: 14),
                _Card(
                  title: 'Perjalanan laporan',
                  child: _Timeline(entry: entry),
                ),
                const SizedBox(height: 14),
                _Card(title: 'Isi laporan', child: _Details(entry: entry)),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final File file = File(path);
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: file.existsSync()
            ? Image.file(file, fit: BoxFit.cover)
            : const ColoredBox(
                color: AppColors.placeholder,
                child: Icon(Icons.image_not_supported_outlined, size: 40, color: AppColors.mutedGrey),
              ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.entry, required this.overview});

  final ReportEntry entry;
  final ReportsOverview overview;

  @override
  Widget build(BuildContext context) {
    final ReportDisplayStatus status = entry.status;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: status.color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: status.color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(status.icon, color: status.color, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  status.label,
                  style: AppText.inter(fontSize: 18, fontWeight: FontWeight.w800, color: status.color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(status.description, style: AppText.inter(fontSize: 13, height: 1.45)),
          if (status == ReportDisplayStatus.failed && entry.item.lastError != null) ...[
            const SizedBox(height: 8),
            Text(
              entry.item.lastError!,
              style: AppText.inter(fontSize: 12, color: status.color),
            ),
          ],
          if (status == ReportDisplayStatus.failed) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => overview.retry(entry.id),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Kirim ulang'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            ),
          ],
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.base100,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppText.inter(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

enum _StepState { done, current, todo, error }

class _Timeline extends StatelessWidget {
  const _Timeline({required this.entry});

  final ReportEntry entry;

  @override
  Widget build(BuildContext context) {
    final ReportDisplayStatus s = entry.status;
    final bool sent = s == ReportDisplayStatus.sent;

    final List<(String, String?, _StepState)> steps = [
      ('Dibuat di perangkat', formatShortDateTime(entry.item.createdAt), _StepState.done),
      (
        'Terkirim ke server',
        s == ReportDisplayStatus.failed ? 'Gagal, perlu dikirim ulang' : null,
        switch (s) {
          ReportDisplayStatus.failed => _StepState.error,
          ReportDisplayStatus.sent => _StepState.done,
          ReportDisplayStatus.queued => _StepState.current,
        },
      ),
      (
        'Ditinjau Kebun Raya dan admin portal',
        sent ? 'Proses peninjauan berlangsung di portal' : null,
        sent ? _StepState.current : _StepState.todo,
      ),
    ];

    return Column(
      children: [
        for (int i = 0; i < steps.length; i++)
          _TimelineRow(
            title: steps[i].$1,
            subtitle: steps[i].$2,
            state: steps[i].$3,
            isLast: i == steps.length - 1,
          ),
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.title,
    required this.subtitle,
    required this.state,
    required this.isLast,
  });

  final String title;
  final String? subtitle;
  final _StepState state;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon) = switch (state) {
      _StepState.done => (AppColors.primary, Icons.check_circle_rounded),
      _StepState.current => (const Color(0xFF1D4ED8), Icons.radio_button_checked_rounded),
      _StepState.todo => (AppColors.base300, Icons.radio_button_unchecked_rounded),
      _StepState.error => (const Color(0xFFB91C1C), Icons.cancel_rounded),
    };
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Icon(icon, size: 22, color: color),
              if (!isLast)
                Expanded(
                  child: Container(width: 2, color: AppColors.base300),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 16, top: 1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppText.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: state == _StepState.todo ? AppColors.mutedGrey : AppColors.baseContent,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(subtitle!, style: AppText.inter(fontSize: 12, color: AppColors.mutedGrey)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.entry});

  final ReportEntry entry;

  @override
  Widget build(BuildContext context) {
    final ReportQueueItem item = entry.item;
    final String? species = entry.speciesName;
    final double? confidence = item.confidence;
    final List<(String, String)> rows = [
      ('Jenis laporan', item.reportType.label),
      if (species != null && species.isNotEmpty) ('Spesies', species),
      if (confidence != null) ('Keyakinan AI', '${(confidence * 100).toStringAsFixed(1)}%'),
      (
        'Lokasi',
        item.hasCoordinates
            ? '${item.latitude!.toStringAsFixed(5)}, ${item.longitude!.toStringAsFixed(5)}'
                '${item.coordinateApproximate ? ' (perkiraan)' : ''}'
            : 'Tidak disertakan',
      ),
      ('Untuk dataset AI', item.allowTraining ? 'Diizinkan' : 'Tidak'),
      if (item.reporterName != null) ('Pelapor', item.reporterName!),
    ];
    return Column(
      children: [
        for (final (String label, String value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 120,
                  child: Text(label, style: AppText.inter(fontSize: 13, color: AppColors.mutedGrey)),
                ),
                Expanded(
                  child: Text(
                    value,
                    style: AppText.inter(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
