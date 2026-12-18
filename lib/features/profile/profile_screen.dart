import 'package:flutter/material.dart';

import '../../core/constants/app_assets.dart';
import '../../core/storage/app_prefs.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui/app_messenger.dart';
import '../../data/history/identification_history_repository.dart';
import '../guide/guide_launcher.dart';
import '../report/models/report_entry.dart';
import '../report/report_config.dart';
import '../report/report_status_screen.dart';
import '../report/reports_overview.dart';
import '../../shared/widgets/profile_avatar.dart';
import 'reporter_profile.dart';
import 'reporter_profile_dialog.dart';

/// Versi aplikasi yang tampil di layar Tentang. Samakan dengan pubspec.yaml.
const String kAppVersion = '1.0.0';

/// Profil pelapor, ringkasan kontribusi, dan pengaturan aplikasi.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.history, required this.reports});

  final IdentificationHistoryRepository history;
  final ReportsOverview reports;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  ReporterProfile _profile = const ReporterProfile();
  int _identCount = 0;
  bool _saveToGallery = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ReporterProfile profile = await AppPrefs.reporterProfile();
    final int count = (await widget.history.loadAll()).length;
    final bool saveToGallery = await AppPrefs.saveCaptureToGallery();
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _identCount = count;
      _saveToGallery = saveToGallery;
    });
  }

  Future<void> _edit() async {
    await showReporterProfileDialog(context);
    await _load();
  }

  Future<void> _sendQueue() async {
    AppMessenger.show('Mengirim antrean laporan ke server...');
    await widget.reports.sendNow();
  }

  void _about() {
    showAboutDialog(
      context: context,
      applicationName: 'KalimantanBio Mobile',
      applicationVersion: kAppVersion,
      applicationIcon: Image.asset(AppAssets.brandLogo, width: 40, height: 40),
      children: [
        Text(
          'Identifikasi flora Kalimantan langsung di perangkat, '
          'terhubung dengan portal KalimantanBio.',
          style: AppText.inter(fontSize: 13, height: 1.45),
        ),
        const SizedBox(height: 8),
        Text(
          'Server: ${ReportConfig.portalBaseUrl}',
          style: AppText.inter(fontSize: 12, color: AppColors.mutedGrey),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool empty = _profile.isEmpty;
    return Scaffold(
      backgroundColor: AppColors.base200,
      appBar: AppBar(title: const Text('Profil')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.base100,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              children: [
                ProfileAvatar(name: _profile.name, size: 76),
                const SizedBox(height: 12),
                Text(
                  empty ? 'Profil belum diisi' : _profile.name,
                  textAlign: TextAlign.center,
                  style: AppText.inter(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                if (_profile.email.isNotEmpty)
                  Text(
                    _profile.email,
                    style: AppText.inter(fontSize: 13, color: AppColors.mutedGrey),
                  ),
                if (_profile.phone.isNotEmpty)
                  Text(
                    _profile.phone,
                    style: AppText.inter(fontSize: 13, color: AppColors.mutedGrey),
                  ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _edit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text(empty ? 'Isi profil' : 'Ubah profil'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.emerald700,
                    side: const BorderSide(color: AppColors.emerald200),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ListenableBuilder(
            listenable: widget.reports,
            builder: (context, _) {
              return Row(
                children: [
                  _Stat(value: _identCount, label: 'Identifikasi'),
                  const SizedBox(width: 8),
                  _Stat(
                    value: widget.reports.count(ReportDisplayStatus.sent),
                    label: 'Laporan terkirim',
                  ),
                  const SizedBox(width: 8),
                  _Stat(value: widget.reports.unsentCount, label: 'Belum terkirim'),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: AppColors.base100,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                _MenuTile(
                  icon: Icons.outbox_outlined,
                  title: 'Status laporan',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ReportStatusScreen(overview: widget.reports),
                    ),
                  ),
                ),
                _MenuTile(
                  icon: Icons.cloud_upload_outlined,
                  title: 'Kirim antrean sekarang',
                  onTap: _sendQueue,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.photo_library_outlined, color: AppColors.emerald700),
                  title: Text(
                    'Simpan foto kamera ke galeri',
                    style: AppText.inter(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  value: _saveToGallery,
                  onChanged: (value) async {
                    setState(() => _saveToGallery = value);
                    await AppPrefs.setSaveCaptureToGallery(value);
                  },
                ),
                const Divider(height: 1, indent: 56),
                _MenuTile(
                  icon: Icons.help_outline_rounded,
                  title: 'Panduan penggunaan',
                  onTap: () => openCaptureGuide(context),
                ),
                _MenuTile(
                  icon: Icons.info_outline_rounded,
                  title: 'Tentang aplikasi',
                  trailing: 'v$kAppVersion',
                  onTap: _about,
                  isLast: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: AppColors.base100,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Text(
              '$value',
              style: AppText.inter(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.emerald700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: AppText.inter(fontSize: 11.5, color: AppColors.mutedGrey),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailing,
    this.isLast = false,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final String? trailing;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: Icon(icon, color: AppColors.emerald700),
          title: Text(title, style: AppText.inter(fontSize: 14, fontWeight: FontWeight.w600)),
          trailing: trailing == null
              ? const Icon(Icons.chevron_right_rounded, color: AppColors.mutedGrey)
              : Text(trailing!, style: AppText.inter(fontSize: 12, color: AppColors.mutedGrey)),
          onTap: onTap,
        ),
        if (!isLast) const Divider(height: 1, indent: 56),
      ],
    );
  }
}
