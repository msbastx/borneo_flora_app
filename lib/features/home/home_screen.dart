import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/storage/app_prefs.dart';
import '../../core/theme/app_theme.dart';
import '../../data/history/identification_record.dart';
import '../history/history_controller.dart';
import '../history/history_detail_screen.dart';
import '../history/history_screen.dart';
import '../identification/identification_controller.dart';
import '../identification/models/identified_flora.dart';
import '../profile/reporter_profile.dart';
import '../report/models/report_entry.dart';
import '../report/report_detail_screen.dart';
import '../report/report_status_screen.dart';
import '../report/reports_overview.dart';
import '../../shared/widgets/profile_avatar.dart';

/// Tab Home: dashboard ringkas berisi akses identifikasi, pintasan fitur,
/// status laporan, dan identifikasi terakhir.
class FloraHomeScreen extends StatefulWidget {
  const FloraHomeScreen({
    super.key,
    required this.ident,
    required this.reports,
    required this.onOpenCamera,
    required this.onOpenGallery,
    required this.onOpenCatalog,
    required this.onOpenMap,
    required this.onOpenProfile,
    required this.onOpenGuide,
  });

  final IdentificationController ident;
  final ReportsOverview reports;
  final VoidCallback onOpenCamera;
  final VoidCallback onOpenGallery;
  final VoidCallback onOpenCatalog;
  final VoidCallback onOpenMap;

  /// Membuka profil. Selesai saat pengguna kembali ke Home.
  final Future<void> Function() onOpenProfile;
  final VoidCallback onOpenGuide;

  @override
  State<FloraHomeScreen> createState() => _FloraHomeScreenState();
}

class _FloraHomeScreenState extends State<FloraHomeScreen> {
  static const int _recentCount = 6;
  static const int _reportPreviewCount = 3;

  late final HistoryController _history = HistoryController(widget.ident.history);
  ReporterProfile _profile = const ReporterProfile();
  int? _lastRecordId;

  @override
  void initState() {
    super.initState();
    _lastRecordId = widget.ident.currentRecordId;
    widget.ident.addListener(_onIdentChanged);
    _history.load();
    _loadProfile();
  }

  @override
  void dispose() {
    widget.ident.removeListener(_onIdentChanged);
    _history.dispose();
    super.dispose();
  }

  /// Hasil identifikasi baru tersimpan: muat ulang daftar terakhir.
  void _onIdentChanged() {
    final int? id = widget.ident.currentRecordId;
    if (id != null && id != _lastRecordId) {
      _lastRecordId = id;
      _history.load();
    }
  }

  Future<void> _loadProfile() async {
    final ReporterProfile profile = await AppPrefs.reporterProfile();
    if (mounted) setState(() => _profile = profile);
  }

  Future<void> _refresh() async {
    await Future.wait([_history.load(), widget.reports.load(), _loadProfile()]);
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (!mounted) return;
    _history.load();
    widget.reports.load();
  }

  void _openHistory() => _push(
        HistoryScreen(repository: widget.ident.history, resolve: widget.ident.resolveRecord),
      );

  void _openRecord(IdentificationRecord record) {
    final int? id = record.id;
    if (id == null) return;
    _push(HistoryDetailScreen(recordId: id, history: _history, resolve: widget.ident.resolveRecord));
  }

  void _openReports() => _push(ReportStatusScreen(overview: widget.reports));

  void _openReport(ReportEntry entry) =>
      _push(ReportDetailScreen(reportId: entry.id, overview: widget.reports));

  Future<void> _openProfile() async {
    await widget.onOpenProfile();
    await _loadProfile();
  }

  @override
  Widget build(BuildContext context) {
    final double bottomInset = MediaQuery.paddingOf(context).bottom + 24;
    return ColoredBox(
      color: AppColors.base200,
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset),
            children: [
              _Greeting(
                name: _profile.name,
                onOpenProfile: _openProfile,
                onOpenGuide: widget.onOpenGuide,
              ),
              const SizedBox(height: 16),
              _IdentifyCard(onCamera: widget.onOpenCamera, onGallery: widget.onOpenGallery),
              const SizedBox(height: 16),
              ListenableBuilder(
                listenable: widget.reports,
                builder: (context, _) => _Shortcuts(
                  failedReports: widget.reports.failedCount,
                  onCatalog: widget.onOpenCatalog,
                  onMap: widget.onOpenMap,
                  onHistory: _openHistory,
                  onReports: _openReports,
                ),
              ),
              const SizedBox(height: 20),
              ListenableBuilder(
                listenable: widget.reports,
                builder: (context, _) => _ReportsSection(
                  overview: widget.reports,
                  previewCount: _reportPreviewCount,
                  onSeeAll: _openReports,
                  onOpen: _openReport,
                ),
              ),
              const SizedBox(height: 20),
              ListenableBuilder(
                listenable: _history,
                builder: (context, _) => _RecentSection(
                  records: _history.visible.take(_recentCount).toList(),
                  isLoading: _history.isLoading,
                  resolve: widget.ident.resolveRecord,
                  onSeeAll: _openHistory,
                  onOpen: _openRecord,
                  onStart: widget.onOpenCamera,
                ),
              ),
              const SizedBox(height: 20),
              _CatalogBanner(onTap: widget.onOpenCatalog),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bagian-bagian dashboard

class _Greeting extends StatelessWidget {
  const _Greeting({required this.name, required this.onOpenProfile, required this.onOpenGuide});

  final String name;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenGuide;

  @override
  Widget build(BuildContext context) {
    final String firstName = name.trim().isEmpty ? '' : name.trim().split(' ').first;
    return Row(
      children: [
        Semantics(
          button: true,
          label: 'Profil',
          child: InkWell(
            onTap: onOpenProfile,
            customBorder: const CircleBorder(),
            child: ProfileAvatar(name: name, size: 46),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: InkWell(
            onTap: onOpenProfile,
            borderRadius: BorderRadius.circular(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  firstName.isEmpty ? 'Halo!' : 'Halo, $firstName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.inter(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                Text(
                  'KalimantanBio Mobile',
                  style: AppText.inter(fontSize: 13, color: AppColors.mutedGrey),
                ),
              ],
            ),
          ),
        ),
        IconButton.filledTonal(
          onPressed: onOpenGuide,
          tooltip: 'Panduan',
          style: IconButton.styleFrom(backgroundColor: AppColors.base100),
          icon: const Icon(Icons.help_outline_rounded, color: AppColors.baseContent),
        ),
      ],
    );
  }
}

class _IdentifyCard extends StatelessWidget {
  const _IdentifyCard({required this.onCamera, required this.onGallery});

  final VoidCallback onCamera;
  final VoidCallback onGallery;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.emerald700, AppColors.primary, AppColors.accentTeal],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Identifikasi flora',
                      style: AppText.inter(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Foto tumbuhan, hasil keluar tanpa internet.',
                      style: AppText.inter(
                        fontSize: 13,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.eco_rounded, color: Colors.white, size: 30),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onCamera,
                  icon: const Icon(Icons.photo_camera_rounded),
                  label: const Text('Kamera'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.emerald700,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    textStyle: AppText.inter(fontSize: 14, fontWeight: FontWeight.w700),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onGallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Galeri'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.7)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    textStyle: AppText.inter(fontSize: 14, fontWeight: FontWeight.w700),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Shortcuts extends StatelessWidget {
  const _Shortcuts({
    required this.failedReports,
    required this.onCatalog,
    required this.onMap,
    required this.onHistory,
    required this.onReports,
  });

  final int failedReports;
  final VoidCallback onCatalog;
  final VoidCallback onMap;
  final VoidCallback onHistory;
  final VoidCallback onReports;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      decoration: BoxDecoration(
        color: AppColors.base100,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          _Shortcut(icon: Icons.menu_book_rounded, label: 'Katalog', onTap: onCatalog),
          _Shortcut(icon: Icons.map_rounded, label: 'Peta', onTap: onMap),
          _Shortcut(icon: Icons.history_rounded, label: 'Riwayat', onTap: onHistory),
          _Shortcut(
            icon: Icons.outbox_rounded,
            label: 'Laporan',
            onTap: onReports,
            badge: failedReports,
          ),
        ],
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({required this.icon, required this.label, required this.onTap, this.badge = 0});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Badge(
                isLabelVisible: badge > 0,
                label: Text('$badge'),
                backgroundColor: const Color(0xFFB91C1C),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.emerald50,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(icon, color: AppColors.emerald700, size: 24),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: AppText.inter(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.onSeeAll});

  final String title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: AppText.inter(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
          if (onSeeAll != null)
            TextButton(
              onPressed: onSeeAll,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.emerald700,
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Lihat semua'),
            ),
        ],
      ),
    );
  }
}

class _ReportsSection extends StatelessWidget {
  const _ReportsSection({
    required this.overview,
    required this.previewCount,
    required this.onSeeAll,
    required this.onOpen,
  });

  final ReportsOverview overview;
  final int previewCount;
  final VoidCallback onSeeAll;
  final ValueChanged<ReportEntry> onOpen;

  @override
  Widget build(BuildContext context) {
    final List<ReportEntry> entries = overview.entries;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(title: 'Status laporan', onSeeAll: entries.isEmpty ? null : onSeeAll),
        if (entries.isEmpty)
          _EmptyCard(
            icon: Icons.outbox_outlined,
            text: overview.isLoading ? 'Memuat laporan...' : 'Belum ada laporan terkirim.',
          )
        else ...[
          Row(
            children: [
              _CountTile(
                label: 'Menunggu',
                value: overview.count(ReportDisplayStatus.queued),
                color: ReportDisplayStatus.queued.color,
                onTap: onSeeAll,
              ),
              const SizedBox(width: 8),
              _CountTile(
                label: 'Terkirim',
                value: overview.count(ReportDisplayStatus.sent),
                color: ReportDisplayStatus.sent.color,
                onTap: onSeeAll,
              ),
              const SizedBox(width: 8),
              _CountTile(
                label: 'Gagal',
                value: overview.failedCount,
                color: ReportDisplayStatus.failed.color,
                onTap: onSeeAll,
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final ReportEntry e in entries.take(previewCount)) ...[
            ReportListTile(entry: e, onTap: () => onOpen(e)),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }
}

class _CountTile extends StatelessWidget {
  const _CountTile({
    required this.label,
    required this.value,
    required this.color,
    required this.onTap,
  });

  final String label;
  final int value;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: AppColors.base100,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  style: AppText.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: value == 0 ? AppColors.mutedGrey : color,
                  ),
                ),
                Text(label, style: AppText.inter(fontSize: 12, color: AppColors.mutedGrey)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentSection extends StatelessWidget {
  const _RecentSection({
    required this.records,
    required this.isLoading,
    required this.resolve,
    required this.onSeeAll,
    required this.onOpen,
    required this.onStart,
  });

  final List<IdentificationRecord> records;
  final bool isLoading;
  final RecordResolver resolve;
  final VoidCallback onSeeAll;
  final ValueChanged<IdentificationRecord> onOpen;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          title: 'Identifikasi terakhir',
          onSeeAll: records.isEmpty ? null : onSeeAll,
        ),
        if (records.isEmpty)
          _EmptyCard(
            icon: Icons.image_search_rounded,
            text: isLoading ? 'Memuat riwayat...' : 'Hasil identifikasi Anda tersimpan di sini.',
            actionLabel: isLoading ? null : 'Mulai',
            onAction: onStart,
          )
        else
          SizedBox(
            height: 176,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: records.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final IdentificationRecord r = records[i];
                final List<IdentifiedFlora> resolved = resolve(r);
                return _RecentCard(
                  record: r,
                  title: resolved.isEmpty ? r.predictedLabel : resolved.first.title,
                  onTap: () => onOpen(r),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({required this.record, required this.title, required this.onTap});

  final IdentificationRecord record;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final File file = File(record.imagePath);
    return SizedBox(
      width: 136,
      child: Material(
        color: AppColors.base100,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 104,
                width: double.infinity,
                child: file.existsSync()
                    ? Image.file(file, fit: BoxFit.cover, cacheWidth: 400)
                    : const ColoredBox(
                        color: AppColors.placeholder,
                        child: Icon(Icons.local_florist_outlined, color: AppColors.mutedGrey),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.inter(fontSize: 13, fontWeight: FontWeight.w700, height: 1.2),
                ),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                child: Text(
                  '${(record.confidence * 100).toStringAsFixed(0)}% · ${_shortDate(record.capturedAt)}',
                  style: AppText.inter(fontSize: 11, color: AppColors.mutedGrey),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _shortDate(DateTime value) {
    const List<String> months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    final DateTime d = value.toLocal();
    return '${d.day} ${months[d.month - 1]}';
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.icon, required this.text, this.actionLabel, this.onAction});

  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.base100,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.mutedGrey),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: AppText.inter(fontSize: 13, color: AppColors.mutedGrey)),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: AppColors.emerald700),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

class _CatalogBanner extends StatelessWidget {
  const _CatalogBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.emerald50,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.base100,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.travel_explore_rounded, color: AppColors.emerald700),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Jelajahi katalog portal',
                      style: AppText.inter(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'Data flora terverifikasi dari kalimantanbio.com',
                      style: AppText.inter(fontSize: 12, color: AppColors.mutedGrey),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_rounded, color: AppColors.emerald700),
            ],
          ),
        ),
      ),
    );
  }
}
