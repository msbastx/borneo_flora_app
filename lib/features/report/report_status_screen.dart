import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'models/report_entry.dart';
import 'report_detail_screen.dart';
import 'reports_overview.dart';
import 'widgets/report_status_parts.dart';

/// Filter daftar laporan.
enum _ReportFilter {
  all('Semua'),
  queued('Menunggu'),
  sent('Terkirim'),
  failed('Gagal');

  const _ReportFilter(this.label);
  final String label;

  bool matches(ReportDisplayStatus s) => switch (this) {
        _ReportFilter.all => true,
        _ReportFilter.queued => s == ReportDisplayStatus.queued,
        _ReportFilter.sent => s == ReportDisplayStatus.sent,
        _ReportFilter.failed => s == ReportDisplayStatus.failed,
      };
}

/// Semua laporan yang pernah dikirim dari perangkat ini beserta statusnya.
class ReportStatusScreen extends StatefulWidget {
  const ReportStatusScreen({super.key, this.overview});

  /// Bila null, layar membuat dan mengelola overview sendiri.
  final ReportsOverview? overview;

  @override
  State<ReportStatusScreen> createState() => _ReportStatusScreenState();
}

class _ReportStatusScreenState extends State<ReportStatusScreen> {
  late final ReportsOverview _overview = widget.overview ?? ReportsOverview();
  _ReportFilter _filter = _ReportFilter.all;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _overview.load();
  }

  @override
  void dispose() {
    if (widget.overview == null) _overview.dispose();
    super.dispose();
  }

  Future<void> _sendNow() async {
    setState(() => _sending = true);
    await _overview.sendNow();
    if (!mounted) return;
    setState(() => _sending = false);
  }

  void _open(ReportEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReportDetailScreen(reportId: entry.id, overview: _overview),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.base200,
      appBar: AppBar(title: const Text('Status Laporan')),
      body: ListenableBuilder(
        listenable: _overview,
        builder: (context, _) {
          final List<ReportEntry> visible =
              _overview.entries.where((e) => _filter.matches(e.status)).toList();
          final int waitingUpload = _overview.unsentCount;

          return Column(
            children: [
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  children: [
                    for (final _ReportFilter f in _ReportFilter.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(f.label),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f),
                          selectedColor: AppColors.emerald50,
                          side: BorderSide(
                            color: _filter == f ? AppColors.primary : AppColors.base300,
                          ),
                          labelStyle: AppText.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _filter == f ? AppColors.emerald700 : AppColors.baseContent,
                          ),
                          showCheckmark: false,
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: _overview.isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : RefreshIndicator(
                        onRefresh: _overview.load,
                        child: visible.isEmpty
                            ? ListView(
                                children: [_EmptyState(filtered: _filter != _ReportFilter.all)],
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                                itemCount: visible.length,
                                separatorBuilder: (_, _) => const SizedBox(height: 10),
                                itemBuilder: (_, i) => ReportListTile(
                                  entry: visible[i],
                                  onTap: () => _open(visible[i]),
                                ),
                              ),
                      ),
              ),
              if (waitingUpload > 0)
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _sending || _overview.queue.isProcessing ? null : _sendNow,
                        icon: _sending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.cloud_upload_outlined),
                        label: Text(
                          _sending ? 'Mengirim...' : 'Kirim sekarang ($waitingUpload)',
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Satu baris laporan: foto, jenis, tanggal, dan status.
class ReportListTile extends StatelessWidget {
  const ReportListTile({super.key, required this.entry, required this.onTap});

  final ReportEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String? species = entry.speciesName;
    return Material(
      color: AppColors.base100,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ReportThumbnail(path: entry.item.imagePath),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.item.reportType.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.inter(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    if (species != null && species.isNotEmpty)
                      Text(
                        species,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.inter(fontSize: 12, color: AppColors.mutedGrey)
                            .copyWith(fontStyle: FontStyle.italic),
                      ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        ReportStatusPill(status: entry.status, compact: true),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            formatShortDateTime(entry.item.createdAt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.inter(fontSize: 11, color: AppColors.mutedGrey),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.mutedGrey),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.filtered});

  final bool filtered;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 80, 32, 32),
      child: Column(
        children: [
          const Icon(Icons.inbox_outlined, size: 48, color: AppColors.mutedGrey),
          const SizedBox(height: 12),
          Text(
            filtered ? 'Tidak ada laporan dengan status ini.' : 'Belum ada laporan',
            textAlign: TextAlign.center,
            style: AppText.inter(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          if (!filtered) ...[
            const SizedBox(height: 6),
            Text(
              'Laporan yang Anda kirim dari hasil identifikasi akan tampil di sini.',
              textAlign: TextAlign.center,
              style: AppText.inter(fontSize: 13, color: AppColors.mutedGrey),
            ),
          ],
        ],
      ),
    );
  }
}
