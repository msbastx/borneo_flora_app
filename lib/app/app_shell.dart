import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

import '../core/storage/app_prefs.dart';
import '../core/theme/app_theme.dart';
import '../core/ui/app_messenger.dart';
import '../features/home/home_screen.dart';
import '../features/guide/guide_launcher.dart';
import '../features/identification/identification_controller.dart';
import '../features/identification/identification_screen.dart';
import '../features/identification/identification_theme.dart';
import '../features/identification/models/identification_source.dart';
import '../features/profile/profile_screen.dart';
import '../features/profile/reporter_profile_dialog.dart';
import '../features/report/report_config.dart';
import '../features/report/models/report_queue_item.dart';
import '../features/report/report_status_screen.dart';
import '../features/report/reports_overview.dart';
import '../features/report/repositories/report_queue_repository.dart';
import '../features/report/services/queue_runner.dart';
import '../shared/widgets/navbar.dart';
import '../shared/widgets/portal_webview_tab.dart';

/// Kerangka utama: empat tab dan navbar bersama. Urutan tab mengikuti
/// kNavDestinations (HOME, IDENT, INDEKS, PETA).
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const int _homeTab = 0;
  static const int _identTab = 1;
  static const int _catalogTab = 2;
  static const int _mapTab = 3;

  final GlobalKey<PortalWebViewTabState> _catalogKey = GlobalKey<PortalWebViewTabState>();
  final GlobalKey<PortalWebViewTabState> _mapKey = GlobalKey<PortalWebViewTabState>();

  final IdentificationController _ident = IdentificationController();
  final ReportQueueRepository _reportQueue = ReportQueueRepository.instance;

  /// Daftar laporan beserta status peninjauan, dipakai Home dan Profil.
  final ReportsOverview _reports = ReportsOverview();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<QueueRunResult>? _queueResultSub;

  int _index = _homeTab;

  @override
  void initState() {
    super.initState();

    // Notifikasi setiap kali satu putaran pengiriman antrean selesai.
    _queueResultSub = _reportQueue.results.listen(_announceQueueResult);
    _reports.load();

    // Model dimuat sekali saat aplikasi dibuka, bukan saat tab Identifikasi
    // dibuka, supaya kamera langsung siap dipakai.
    _ident.loadModel();

    // Coba kirim antrean laporan yang masih PENDING saat aplikasi baru dibuka
    _processQueueSafely();

    // Pengguna baru: tanya nama dan email setelah panduan selesai.
    WidgetsBinding.instance.addPostFrameCallback((_) => _askProfileOnce());

    // Pantau perubahan jaringan: otomatis kirim antrean saat internet kembali aktif
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final hasNetwork = results.any((r) => r != ConnectivityResult.none);
      if (hasNetwork) {
        _processQueueSafely();
      }
    });
  }

  void _processQueueSafely() {
    unawaited(_reportQueue.processQueue().catchError((Object error) {
      debugPrint('[ReportQueue] Gagal memproses antrean: $error');
      return null;
    }));
  }

  /// Formulir nama dan email muncul sekali, setelah panduan pertama selesai.
  Future<void> _askProfileOnce() async {
    if (await AppPrefs.hasAskedProfile()) return;
    if (!mounted) return;
    await showReporterProfileDialog(context, firstTime: true);
  }

  void _announceQueueResult(QueueRunResult result) {
    if (result.failed.isNotEmpty) {
      final ReportQueueItem first = result.failed.first;
      AppMessenger.show(
        result.failed.length == 1
            ? '${first.reportType.label} ditolak server. ${first.lastError ?? ''}'.trim()
            : '${result.failed.length} laporan ditolak server.',
        action: SnackBarAction(label: 'Lihat', onPressed: _openReportStatus),
        duration: const Duration(seconds: 6),
      );
      return;
    }
    if (result.sent.isNotEmpty) {
      final String text = result.sent.length == 1
          ? '${result.sent.first.reportType.label} berhasil terkirim ke server.'
          : '${result.sent.length} laporan berhasil terkirim ke server.';
      AppMessenger.show(result.pendingCount > 0
          ? '$text ${result.pendingCount} laporan masih menunggu.'
          : text);
      return;
    }
    if (result.stoppedOffline && result.pendingCount > 0) {
      AppMessenger.show(
        'Server belum dapat dijangkau. ${result.pendingCount} laporan menunggu '
        'dan dikirim otomatis saat jaringan tersedia.',
      );
    }
  }

  void _openReportStatus() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ReportStatusScreen(overview: _reports)),
    );
  }

  @override
  void dispose() {
    _queueResultSub?.cancel();
    _connectivitySub?.cancel();
    _ident.dispose();
    _reports.dispose();
    super.dispose();
  }

  void _goTo(int index) {
    // Pengaman bila pemuatan awal gagal: coba lagi saat tab dibuka.
    if (index == _identTab) _ident.loadModel();
    setState(() => _index = index);
  }

  /// Tombol Kamera dan Galeri di Home selalu memulai identifikasi baru,
  /// bukan menampilkan hasil sebelumnya.
  void _openIdentification(IdentificationSource source) {
    _ident.reset();
    _goTo(_identTab);
    if (source == IdentificationSource.gallery) {
      _ident.identifyFromGallery();
    }
  }

  Future<void> _openProfile() => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProfileScreen(history: _ident.history, reports: _reports),
        ),
      );

  /// Tombol Kembali: tutup hasil atau mundur di halaman portal dulu, lalu
  /// pulang ke tab Home.
  Future<void> _handleBack() async {
    if (_index == _identTab && _ident.showsResult) {
      _ident.reset();
      return;
    }
    final GlobalKey<PortalWebViewTabState>? web = switch (_index) {
      _catalogTab => _catalogKey,
      _mapTab => _mapKey,
      _ => null,
    };
    if (web != null && (await web.currentState?.handleBack() ?? false)) return;
    if (mounted) _goTo(_homeTab);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _index == _homeTab,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: AppColors.base200,
        // Navbar menempel di bawah, isi tab berakhir tepat di atasnya.
        extendBody: false,
        body: IndexedStack(
          index: _index,
          children: [
            FloraHomeScreen(
              ident: _ident,
              reports: _reports,
              onOpenCamera: () =>
                  _openIdentification(IdentificationSource.camera),
              onOpenGallery: () =>
                  _openIdentification(IdentificationSource.gallery),
              onOpenCatalog: () => _goTo(_catalogTab),
              onOpenMap: () => _goTo(_mapTab),
              onOpenProfile: _openProfile,
              onOpenGuide: () => openCaptureGuide(context),
            ),
            IdentificationScreen(
              controller: _ident,
              isActive: _index == _identTab,
            ),
            // Tab 2: INDEKS, katalog spesies dari portal.
            PortalWebViewTab(
              key: _catalogKey,
              title: 'Katalog Spesies Portal',
              url: ReportConfig.catalogWebViewUrl,
            ),
            // Tab 3: PETA DISTRIBUSI (WebView langsung ke /gis/map/species/)
            PortalWebViewTab(
              key: _mapKey,
              title: 'Peta Sebaran Spesies Kalimantan',
              url: ReportConfig.mapDistributionWebViewUrl,
            ),
          ],
        ),
        bottomNavigationBar: Navbar(
          activeIndex: _index,
          onTap: _goTo,
          backgroundColor: _index == _identTab
              ? IdentColors.surface
              : AppColors.navBackground,
        ),
      ),
    );
  }
}