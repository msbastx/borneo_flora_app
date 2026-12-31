// Pengujian blackbox aplikasi KalimantanBio Mobile di perangkat Android (UC-01 s.d. UC-08).
//
// Tes ini mengetuk layar seperti pengguna sungguhan. Yang diganti hanya sumber
// data dari perangkat keras:
// - galeri → berkas gambar yang disiapkan tes (kamera realtime tetap asli,
//   jadi izin kamera harus diberikan sebelum tes, lihat docs/BLACKBOX_TESTING.md),
// - GPS → koordinat tetap di Kota Balikpapan,
// - status jaringan → bisa dimatikan/dinyalakan untuk menguji antrean offline.
//
// Model AI, database lokal, REST API, dan WebView tetap berjalan asli.
//
// PERINGATAN: tes menghapus data aplikasi di HP (riwayat, antrean, profil).
// Laporan uji dikirim ke server dengan nama pelapor "[BBT] Blackbox Test".
// Hapus di server dengan: python manage.py hapus_laporan_uji --apply
//
// Cara menjalankan dan menyimpan tabel hasil: lihat docs/BLACKBOX_TESTING.md.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as dui;

import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:kalimantanbio_mobile/core/ui/app_messenger.dart';
import 'package:kalimantanbio_mobile/features/home/home_screen.dart';
import 'package:kalimantanbio_mobile/features/history/widgets/history_tile.dart';
import 'package:kalimantanbio_mobile/features/report/widgets/report_status_parts.dart';
import 'package:kalimantanbio_mobile/shared/widgets/portal_webview_tab.dart';
import 'package:kalimantanbio_mobile/main.dart' show FloraApp;

import 'support/blackbox_log.dart';
import 'support/fakes.dart';

/// Teks yang hanya ada di dashboard beranda, penanda sudah kembali ke Home.
const String homeMarker = 'Identifikasi flora';

/// Teks di bagian atas layar kamera identifikasi.
const String captureMarker = 'IDENTIFIKASI FLORA';

const String reporterName = '[BBT] Blackbox Test';
const String reporterEmail = 'blackbox.test@example.com';
const String reporterPhone = '081234567890';
const String dontShowAgainLabel =
    'Jangan tampilkan panduan ini lagi saat aplikasi dibuka';

const Key unidentifiedKey = ValueKey('unidentified-result');
const Key candidateKey = ValueKey('candidate-result');
const Key verifiedKey = ValueKey('verified-result');

void main() {
  final IntegrationTestWidgetsFlutterBinding binding =
      IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Blackbox KalimantanBio Mobile UC-01 s.d. UC-08', (WidgetTester tester) async {
    final BlackboxLog log = BlackboxLog();
    final FakeImagePicker picker = FakeImagePicker();
    final FakeConnectivity network = FakeConnectivity();
    ImagePickerPlatform.instance = picker;
    GeolocatorPlatform.instance = FakeGeolocator(
      latitude: -1.2719931,
      longitude: 116.875778,
    );
    ConnectivityPlatform.instance = network;

    await _resetAppData();
    final File synthetic = await _syntheticImage();
    final Directory fixtures = await _fixtureDirectory();
    final File? floraPhoto = _firstExisting(fixtures, 'flora');
    final File? endemicPhoto = _firstExisting(fixtures, 'endemik');
    final _Ui ui = _Ui(tester);

    try {
      await tester.pumpWidget(const FloraApp(seenGuide: false));
      await _runScenarios(
        log: log,
        ui: ui,
        picker: picker,
        network: network,
        synthetic: synthetic,
        floraPhoto: floraPhoto,
        endemicPhoto: endemicPhoto,
        fixtureDir: fixtures.path,
      );
    } finally {
      binding.reportData = log.toReportData();
      log.printTable();
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}

Future<void> _runScenarios({
  required BlackboxLog log,
  required _Ui ui,
  required FakeImagePicker picker,
  required FakeConnectivity network,
  required File synthetic,
  required File? floraPhoto,
  required File? endemicPhoto,
  required String fixtureDir,
}) async {
  // ------------------------------------------------------------------ UC-02
  await log.step(
    code: 'APP-01',
    useCase: 'UC-02 A1',
    scenario: 'Panduan tampil otomatis saat aplikasi pertama kali dibuka',
    testData: 'Data aplikasi dikosongkan',
    expected: 'Layar panduan "Kenali flora Kalimantan dari satu foto" tampil',
    body: () async {
      await ui.waitFor(find.text('Kenali flora Kalimantan dari satu foto'));
      return 'Layar panduan langkah pertama tampil.';
    },
  );

  await log.step(
    code: 'APP-02',
    useCase: 'UC-02',
    scenario: 'Membaca panduan sampai langkah terakhir',
    testData: 'Tekan "Lanjut" tiga kali',
    expected:
        'Panduan menampilkan cara mengambil citra (fokus, cahaya, latar), '
        'cara membaca hasil, dan cara berkontribusi',
    body: () async {
      const List<String> titles = [
        'Isi bingkai dengan satu bagian tumbuhan',
        'Persentase itu keyakinan model, bukan kepastian',
        'Kirim temuan, lengkapi peta sebaran',
      ];
      for (final String title in titles) {
        await ui.tap(find.text('Lanjut'));
        await ui.waitFor(find.text(title));
      }
      return 'Tiga langkah panduan tampil berurutan.';
    },
  );

  await log.step(
    code: 'APP-03',
    useCase: 'UC-02 A2',
    scenario: 'Menandai panduan agar tidak tampil otomatis lagi',
    testData: 'Centang "Jangan tampilkan panduan ini lagi", lalu "Mulai identifikasi"',
    expected: 'Panduan tertutup dan penanda tersimpan di pengaturan aplikasi',
    body: () async {
      await ui.tap(find.text(dontShowAgainLabel));
      await ui.tap(find.text('Mulai identifikasi'));
      await ui.waitFor(find.text('Kenalan dulu, yuk'));
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (prefs.getBool('capture_guide_seen') != true) {
        throw StepFailed('Penanda "jangan tampilkan lagi" tidak tersimpan.');
      }
      return 'Panduan tertutup, penanda tersimpan sehingga panduan tidak tampil '
          'otomatis pada pembukaan berikutnya.';
    },
  );

  // ------------------------------------------------------------ Profil
  await log.step(
    code: 'APP-04',
    useCase: 'Profil',
    scenario: 'Mengisi profil pelapor dengan email salah lalu benar',
    testData: 'Nama "$reporterName", email "bukan-email", lalu email valid',
    expected: 'Muncul pesan "Format email tidak valid.", lalu profil tersimpan setelah diperbaiki',
    body: () async {
      await ui.waitFor(find.text('Kenalan dulu, yuk'));
      await ui.enter(find.widgetWithText(TextFormField, 'Nama'), reporterName);
      await ui.enter(
        find.widgetWithText(TextFormField, 'Email (opsional)'),
        'bukan-email',
      );
      await ui.tap(find.text('Simpan'));
      await ui.waitFor(find.text('Format email tidak valid.'));
      await ui.enter(
        find.widgetWithText(TextFormField, 'Email (opsional)'),
        reporterEmail,
      );
      await ui.enter(
        find.widgetWithText(
          TextFormField,
          'Nomor telepon / WhatsApp (opsional)',
        ),
        reporterPhone,
      );
      await ui.tap(find.text('Simpan'));
      await ui.waitGone(find.text('Kenalan dulu, yuk'));
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (prefs.getString('reporter_name') != reporterName) {
        throw StepFailed('Nama pelapor tidak tersimpan.');
      }
      return 'Validasi email tampil. Profil tersimpan dan dialog tertutup.';
    },
  );

  await log.step(
    code: 'APP-05',
    useCase: 'UC-02',
    scenario: 'Membuka panduan lagi dari beranda',
    testData: 'Tombol Panduan (?) → LEWATI',
    expected:
        'Panduan terbuka dari beranda, pilihan "jangan tampilkan lagi" tetap tercentang, '
        'dan bisa ditutup kembali ke beranda',
    body: () async {
      await ui.goTab('HOME');
      await ui.tap(find.byTooltip('Panduan'));
      await ui.waitFor(find.textContaining('PANDUAN ·'));
      final Checkbox option = ui.tester.widget<Checkbox>(find.byType(Checkbox));
      if (option.value != true) {
        throw StepFailed('Pilihan "jangan tampilkan lagi" tidak tercentang.');
      }
      await ui.tap(find.text('LEWATI'));
      await ui.waitHome();
      return 'Panduan terbuka dengan pilihan tetap tercentang, lalu kembali ke beranda.';
    },
  );

  // ------------------------------------------------------------ UC-08 A1
  await log.step(
    code: 'APP-06',
    useCase: 'UC-08 A1',
    scenario: 'Membuka riwayat saat belum ada identifikasi',
    testData: 'Riwayat kosong',
    expected: 'Muncul pesan "Belum ada riwayat"',
    body: () async {
      await ui.openHomeShortcut('Riwayat');
      await ui.waitFor(find.text('Belum ada riwayat'));
      await ui.popRoute();
      await ui.waitHome();
      return 'Pesan "Belum ada riwayat" tampil.';
    },
  );

  // ------------------------------------------------------------ Dashboard
  await log.step(
    code: 'APP-07',
    useCase: 'UC-06',
    scenario: 'Membuka katalog portal dari dashboard beranda',
    testData: 'Kartu "Jelajahi katalog portal"',
    expected: 'Tab INDEKS terbuka dan memuat katalog spesies portal',
    body: () async {
      await ui.goTab('HOME');
      await ui.tap(find.text('Jelajahi katalog portal'));
      await ui.waitFor(find.byType(PortalWebViewTab));
      await ui.goTab('HOME');
      await ui.waitHome();
      return 'Katalog portal terbuka dari dashboard.';
    },
  );

  await log.step(
    code: 'APP-08',
    useCase: 'Profil',
    scenario: 'Membuka profil dari sapaan di dashboard',
    testData: 'Ketuk "Halo, ..." di beranda',
    expected: 'Layar Profil menampilkan nama pelapor yang tersimpan',
    body: () async {
      await ui.goTab('HOME');
      await ui.tap(find.textContaining('Halo'));
      await ui.waitFor(find.text('Profil'));
      await ui.waitFor(find.text(reporterName));
      await ui.popRoute();
      await ui.waitHome();
      return 'Profil tampil dengan nama "$reporterName".';
    },
  );

  // ------------------------------------------------------------ UC-01
  final bool modelReady = await log.step(
    code: 'APP-09',
    useCase: 'UC-01',
    scenario: 'Model dimuat saat aplikasi dibuka, layar kamera siap dipakai',
    testData: 'Tab IDENTIFIKASI (izin kamera sudah diberikan)',
    expected: 'Model .ptl sudah dimuat tanpa internet dan kamera realtime tampil',
    body: () async {
      final Stopwatch watch = Stopwatch()..start();
      await ui.goTab('IDENTIFIKASI');
      await ui.waitFor(find.text(captureMarker));
      await ui.waitGone(
        find.text('Memuat model AI...'),
        timeout: const Duration(seconds: 90),
      );
      if (find
          .text('Model gagal dimuat. Mulai ulang aplikasi, lalu coba lagi.')
          .evaluate()
          .isNotEmpty) {
        throw StepFailed('Aplikasi menampilkan pesan model gagal dimuat.');
      }
      return 'Model siap dalam ${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)} detik.';
    },
  );

  await log.step(
    code: 'APP-10',
    useCase: 'UC-01',
    scenario: 'Membatalkan pemilihan gambar di galeri',
    testData: 'Galeri ditutup tanpa memilih',
    expected: 'Aplikasi tetap di layar pengambilan citra tanpa hasil',
    body: () async {
      if (!modelReady) throw StepSkipped('Model belum siap.');
      picker.enqueue(null);
      await ui.pressShutter(picker);
      await ui.settle(const Duration(seconds: 1));
      if (ui.resultKey() != null) {
        throw StepFailed('Layar hasil muncul padahal tidak ada gambar.');
      }
      await ui.waitFor(find.text(captureMarker));
      return 'Tetap di layar pengambilan citra.';
    },
  );

  String? syntheticTier;
  await log.step(
    code: 'APP-11',
    useCase: 'UC-01 A3',
    scenario: 'Identifikasi gambar yang bukan flora',
    testData: 'Gambar sintetis (lingkaran biru di latar oranye)',
    expected:
        'Layar "Tidak dapat diidentifikasi" tampil. Gambar tidak tampil sebagai '
        'kandidat maupun spesies terverifikasi',
    body: () async {
      if (!modelReady) throw StepSkipped('Model belum siap.');
      final _Identified result = await ui.identify(picker, synthetic.path);
      syntheticTier = result.tier;
      // Citra sintetis ini menghasilkan logit di atas batas
      // IdentificationConfig.maxInDistributionLogit, jadi skor softmax 100%
      // tidak boleh membuatnya lolos sebagai kandidat.
      if (result.key != unidentifiedKey) {
        throw StepFailed(
          'Gambar non-flora tampil sebagai "${result.tier}", bukan '
          '"tidak dapat diidentifikasi" (${result.seconds} detik).',
        );
      }
      return 'Tampil sebagai "${result.tier}" dalam ${result.seconds} detik.';
    },
  );

  // ------------------------------------------------------------ UC-03
  bool unknownSheetAvailable = false;
  await log.step(
    code: 'APP-12',
    useCase: 'UC-03 A1',
    scenario: 'Menolak mengirim citra tidak dikenali',
    testData: 'Pop-up laporan → "Jangan kirim"',
    expected:
        'Pop-up tertutup, muncul "Laporan dibatalkan. Foto tidak dikirim."',
    body: () async {
      if (syntheticTier == null) {
        throw StepSkipped('Belum ada hasil identifikasi.');
      }
      await ui.openUnknownReportSheet();
      unknownSheetAvailable = true;
      await ui.tap(find.text('Jangan kirim'));
      await ui.waitFor(find.text('Laporan dibatalkan. Foto tidak dikirim.'));
      return 'Pop-up berisi penjelasan tampil, lalu laporan dibatalkan.';
    },
  );

  bool queuedOffline = false;
  await log.step(
    code: 'APP-13',
    useCase: 'UC-03 A2',
    scenario: 'Mengirim citra tidak dikenali saat tidak ada jaringan',
    testData: 'Jaringan dimatikan → "Kirim citra"',
    expected:
        'Laporan disimpan di antrean lokal dengan pesan tidak ada jaringan',
    body: () async {
      if (!unknownSheetAvailable) {
        throw StepSkipped('Pop-up laporan tidak tersedia.');
      }
      network.setOnline(false);
      await ui.openUnknownReportSheet();
      await ui.tap(find.text('Kirim citra'));
      await ui.waitFor(find.textContaining('Tidak ada jaringan'));
      queuedOffline = true;
      return 'Pesan "Tidak ada jaringan ... disimpan di antrean" tampil.';
    },
  );

  await log.step(
    code: 'APP-14',
    useCase: 'UC-03 A2',
    scenario: 'Memeriksa antrean laporan saat offline',
    testData: 'Pintasan Laporan di beranda',
    expected: 'Laporan flora tidak dikenali berstatus "Menunggu dikirim"',
    body: () async {
      if (!queuedOffline) throw StepSkipped('Tidak ada laporan di antrean.');
      await ui.openHomeShortcut('Laporan');
      await ui.waitFor(find.text('Status Laporan'));
      await ui.waitFor(find.text('Laporan flora tidak dikenali'));
      await ui.waitFor(find.text('Menunggu dikirim'));
      return 'Laporan tampil dengan status "Menunggu dikirim".';
    },
  );

  await log.step(
    code: 'APP-15',
    useCase: 'UC-03 A3',
    scenario: 'Antrean terkirim otomatis saat jaringan kembali',
    testData: 'Jaringan dinyalakan lagi',
    expected:
        'Status laporan berubah menjadi "Terkirim" tanpa tindakan pengguna',
    body: () async {
      if (!queuedOffline) throw StepSkipped('Tidak ada laporan di antrean.');
      final Stopwatch watch = Stopwatch()..start();
      network.setOnline(true);
      await ui.waitGone(
        find.text('Menunggu dikirim'),
        timeout: const Duration(seconds: 90),
      );
      await ui.waitFor(
        find.descendant(
          of: find.byType(ReportStatusPill),
          matching: find.text('Terkirim'),
        ),
      );
      await ui.popRoute();
      return 'Laporan terkirim ke server dalam '
          '${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)} detik.';
    },
  );
  if (!network.isOnline) network.setOnline(true);

  // ------------------------------------------------------------ UC-01 utama
  await log.step(
    code: 'APP-16',
    useCase: 'UC-01',
    scenario: 'Identifikasi foto flora yang dikenal model',
    testData: floraPhoto == null
        ? 'Foto flora.jpg tidak tersedia'
        : p.basename(floraPhoto.path),
    expected:
        'Aplikasi menampilkan kandidat teratas, persentase keyakinan, '
        'dan kandidat lain',
    body: () async {
      if (!modelReady) throw StepSkipped('Model belum siap.');
      if (floraPhoto == null) {
        throw StepSkipped('Taruh foto flora sebagai flora.jpg di $fixtureDir.');
      }
      await ui.backToCapture();
      final _Identified result = await ui.identify(picker, floraPhoto.path);
      if (result.key == unidentifiedKey) {
        throw StepFailed(
          'Foto flora tampil sebagai "tidak dapat diidentifikasi".',
        );
      }
      await ui.waitFor(find.text('TINGKAT KEYAKINAN'));
      return 'Tampil sebagai "${result.tier}" dalam ${result.seconds} detik.';
    },
  );

  // ------------------------------------------------------------ UC-04
  await log.step(
    code: 'APP-17',
    useCase: 'UC-04',
    scenario: 'Mengirim temuan spesies endemik',
    testData: endemicPhoto == null
        ? 'Foto endemik.jpg tidak tersedia'
        : '${p.basename(endemicPhoto.path)}, GPS Balikpapan',
    expected:
        'Pop-up endemik tampil, lalu laporan masuk antrean dan terkirim '
        'tanpa langsung tampil di peta',
    body: () async {
      if (!modelReady) throw StepSkipped('Model belum siap.');
      if (endemicPhoto == null) {
        throw StepSkipped(
          'Taruh foto spesies endemik sebagai endemik.jpg di $fixtureDir.',
        );
      }
      await ui.backToCapture();
      final _Identified result = await ui.identify(picker, endemicPhoto.path);
      if (result.key != verifiedKey) {
        throw StepFailed(
          'Foto endemik tampil sebagai "${result.tier}", '
          'bukan hasil terverifikasi. Periksa ai_key dan is_verified di server.',
        );
      }
      await ui.tap(find.text('Minta verifikasi'));
      await ui.waitFor(
        find.textContaining('Spesies ini endemik'),
        timeout: const Duration(seconds: 15),
      );
      await ui.tap(find.text('Kirim citra'));
      await ui.waitFor(
        find.textContaining('Laporan temuan flora endemik'),
        timeout: const Duration(seconds: 30),
      );
      return 'Pop-up endemik tampil dan laporan masuk antrean pengiriman.';
    },
  );

  // ------------------------------------------------------------ UC-08
  bool historyOpened = false;
  await log.step(
    code: 'APP-18',
    useCase: 'UC-08',
    scenario: 'Melihat riwayat identifikasi',
    testData: 'Pintasan Riwayat → pilih baris pertama',
    expected: 'Daftar riwayat berisi hasil sebelumnya dan detailnya menampilkan tingkat keyakinan',
    body: () async {
      if (syntheticTier == null) {
        throw StepSkipped('Belum ada identifikasi yang tersimpan.');
      }
      await ui.openHomeShortcut('Riwayat');
      await ui.waitFor(find.byType(HistoryTile));
      final int count = find.byType(HistoryTile).evaluate().length;
      await ui.tap(find.byType(HistoryTile).first);
      await ui.waitFor(find.text('TINGKAT KEYAKINAN'));
      historyOpened = true;
      return '$count riwayat tampil. Detail riwayat menampilkan tingkat keyakinan.';
    },
  );

  // ------------------------------------------------------------ UC-05
  await log.step(
    code: 'APP-19',
    useCase: 'UC-05',
    scenario: 'Melihat detail spesies dari hasil identifikasi',
    testData: 'Detail riwayat → tab RINGKASAN, lalu tab ILMIAH',
    expected:
        'Tab RINGKASAN menampilkan sumber rujukan dan peringatan konsumsi, '
        'lalu tab ILMIAH menampilkan klasifikasi ilmiah dan nama ilmiah spesies',
    body: () async {
      if (!historyOpened) throw StepSkipped('Detail riwayat tidak terbuka.');
      // MB-11 and MB-12: source and consumption warning on the detail page.
      await ui.waitFor(find.text('SUMBER RUJUKAN'));
      await ui.waitFor(find.byKey(const ValueKey('species-safety-notice')));
      await ui.tap(find.text('ILMIAH'));
      await ui.waitFor(find.text('Klasifikasi ilmiah'));
      await ui.waitFor(find.text('NAMA ILMIAH'));
      await ui.popRoute();
      await ui.popRoute();
      await ui.waitHome();
      return 'Sumber rujukan dan peringatan konsumsi tampil, lalu tab ILMIAH '
          'menampilkan nama ilmiah.';
    },
  );

  // ------------------------------------------------------------ UC-06, UC-07
  await log.step(
    code: 'APP-20',
    useCase: 'UC-06',
    scenario: 'Membuka katalog spesies portal (WebView)',
    testData: 'Tab INDEKS',
    expected: 'Halaman katalog portal dimuat tanpa pesan galat',
    body: () => ui.checkWebViewTab('INDEKS', 'Katalog Spesies Portal'),
  );

  await log.step(
    code: 'APP-21',
    useCase: 'UC-07',
    scenario: 'Membuka peta sebaran spesies (WebView)',
    testData: 'Tab PETA',
    expected: 'Halaman peta portal dimuat tanpa pesan galat',
    body: () => ui.checkWebViewTab('PETA', 'Peta Sebaran Spesies Kalimantan'),
  );
}

// ----------------------------------------------------------------------
// Persiapan data
// ----------------------------------------------------------------------
Future<void> _resetAppData() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  await prefs.clear();
  await deleteDatabase(p.join(await getDatabasesPath(), 'borneo_flora.db'));
}

/// Gambar non-flora yang dibuat saat tes berjalan.
Future<File> _syntheticImage() async {
  const double size = 320;
  final dui.PictureRecorder recorder = dui.PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, size, size),
    Paint()..color = const Color(0xFFFF8A00),
  );
  canvas.drawCircle(
    const Offset(size / 2, size / 2),
    110,
    Paint()..color = const Color(0xFF1E40AF),
  );
  final dui.Image image = await recorder.endRecording().toImage(
    size.toInt(),
    size.toInt(),
  );
  final ByteData? bytes = await image.toByteData(
    format: dui.ImageByteFormat.png,
  );
  final Directory dir = await getTemporaryDirectory();
  final File file = File(p.join(dir.path, 'bbt_bukan_flora.png'));
  await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
  return file;
}

/// Foto asli opsional, disalin ke HP lewat `adb push` (lihat dokumentasi).
Future<Directory> _fixtureDirectory() async {
  // Foto uji bisa disalin ke folder internal aplikasi lewat `adb shell run-as`
  // (app_flutter/blackbox). Folder ini dipakai lebih dulu bila berisi foto.
  final Directory internal = Directory(
    p.join((await getApplicationDocumentsDirectory()).path, 'blackbox'),
  );
  if (_firstExisting(internal, 'flora') != null ||
      _firstExisting(internal, 'endemik') != null) {
    return internal;
  }
  final Directory base =
      await getExternalStorageDirectory() ??
      await getApplicationDocumentsDirectory();
  final Directory dir = Directory(p.join(base.path, 'blackbox'));
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir;
}

File? _firstExisting(Directory dir, String name) {
  for (final String ext in const ['jpg', 'jpeg', 'png']) {
    final File file = File(p.join(dir.path, '$name.$ext'));
    if (file.existsSync()) return file;
  }
  return null;
}

// ----------------------------------------------------------------------
// Pembantu interaksi layar
// ----------------------------------------------------------------------
class _Identified {
  _Identified(this.key, this.seconds);
  final Key key;
  final String seconds;

  String get tier => key == unidentifiedKey
      ? 'Tidak dapat diidentifikasi'
      : key == candidateKey
      ? 'Kandidat (belum terverifikasi)'
      : 'Hasil terverifikasi';
}

class _Ui {
  _Ui(this.tester);
  final WidgetTester tester;

  Future<void> settle([
    Duration duration = const Duration(milliseconds: 400),
  ]) async {
    final DateTime end = DateTime.now().add(duration);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> waitFor(
    Finder finder, {
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final DateTime end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 200));
      if (finder.evaluate().isNotEmpty) return;
    }
    throw StepFailed('Tidak muncul dalam ${timeout.inSeconds} detik: $finder');
  }

  Future<void> waitGone(
    Finder finder, {
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final DateTime end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 200));
      if (finder.evaluate().isEmpty) return;
    }
    throw StepFailed(
      'Masih tampil setelah ${timeout.inSeconds} detik: $finder',
    );
  }

  Future<void> tap(Finder finder) async {
    await waitFor(finder);
    await tester.ensureVisible(finder.first);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(finder.first, warnIfMissed: false);
    await settle(const Duration(milliseconds: 500));
  }

  Future<void> enter(Finder finder, String text) async {
    await waitFor(finder);
    await tester.ensureVisible(finder.first);
    await tester.enterText(finder.first, text);
    await settle(const Duration(milliseconds: 300));
  }

  void clearSnackBars() => AppMessenger.key.currentState?.clearSnackBars();

  Future<void> goTab(String label) async {
    clearSnackBars();
    await tap(find.text(label));
    if (label == 'HOME') await scrollHomeToTop();
  }

  /// Scrolls the home dashboard back to the top. On short screens the
  /// greeting and the identify card fall outside the ListView's built
  /// range after an earlier step scrolled down, so finders miss them.
  Future<void> scrollHomeToTop() async {
    final Finder list = find.descendant(
      of: find.byType(FloraHomeScreen),
      matching: find.byType(Scrollable),
    );
    if (list.evaluate().isEmpty) return;
    tester.state<ScrollableState>(list.first).position.jumpTo(0);
    await settle(const Duration(milliseconds: 300));
  }

  /// Waits until the home dashboard is shown, scrolled to the top.
  Future<void> waitHome() async {
    await waitFor(find.byType(FloraHomeScreen));
    await scrollHomeToTop();
    await waitFor(find.text(homeMarker));
  }

  /// Membuka pintasan dashboard beranda, contoh "Riwayat" atau "Laporan".
  Future<void> openHomeShortcut(String label) async {
    await goTab('HOME');
    await tap(find.text(label));
  }

  /// Menutup layar teratas seperti tombol Kembali Android.
  Future<void> popRoute() async {
    clearSnackBars();
    final NavigatorState navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    await navigator.maybePop();
    await settle(const Duration(milliseconds: 700));
  }

  Key? resultKey() {
    for (final Key key in const [unidentifiedKey, candidateKey, verifiedKey]) {
      if (find.byKey(key).evaluate().isNotEmpty) return key;
    }
    return null;
  }

  Future<void> pressShutter(FakeImagePicker picker) async {
    final int before = picker.calls;
    final DateTime end = DateTime.now().add(const Duration(seconds: 30));
    while (picker.calls == before && DateTime.now().isBefore(end)) {
      // Tombol "Buka galeri" di kiri bawah layar kamera.
      await tap(find.byTooltip('Buka galeri'));
      if (picker.calls == before) await settle(const Duration(seconds: 1));
    }
    if (picker.calls == before) {
      throw StepFailed('Tombol ambil gambar tidak aktif.');
    }
  }

  Future<_Identified> identify(FakeImagePicker picker, String path) async {
    final Stopwatch watch = Stopwatch()..start();
    picker.enqueue(path);
    await pressShutter(picker);
    final DateTime end = DateTime.now().add(const Duration(seconds: 60));
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 200));
      final Key? key = resultKey();
      if (key != null) {
        // Tunggu metadata server (maks. 3 detik di aplikasi) sebelum menilai hasil.
        await settle(const Duration(seconds: 4));
        final Key finalKey = resultKey() ?? key;
        return _Identified(
          finalKey,
          (watch.elapsedMilliseconds / 1000).toStringAsFixed(1),
        );
      }
      if (find.text('Gagal memproses gambar').evaluate().isNotEmpty) {
        throw StepFailed('Aplikasi menampilkan "Gagal memproses gambar".');
      }
    }
    throw StepFailed('Layar hasil tidak muncul dalam 60 detik.');
  }

  Future<void> backToCapture() async {
    await goTab('IDENTIFIKASI');
    if (resultKey() != null) await popRoute();
    await waitFor(find.text(captureMarker));
  }

  /// Membuka pop-up "Model belum bisa memastikan spesies ini" dari layar hasil.
  Future<void> openUnknownReportSheet() async {
    await goTab('IDENTIFIKASI');
    final Key? key = resultKey();
    if (key == null) {
      throw StepSkipped('Layar hasil identifikasi tidak tampil.');
    }
    if (key == unidentifiedKey) {
      await tap(find.text('Ini flora? Kirim untuk ditinjau'));
    } else {
      await tap(find.text('Minta verifikasi'));
    }
    final Finder sheet = find.text('Model belum bisa memastikan spesies ini');
    final DateTime end = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 200));
      if (sheet.evaluate().isNotEmpty) return;
      if (find.text('Kirim foto untuk dataset?').evaluate().isNotEmpty ||
          find.textContaining('Spesies ini endemik').evaluate().isNotEmpty ||
          find.text('Status endemik belum tersedia').evaluate().isNotEmpty) {
        await popRoute();
        throw StepSkipped(
          'Gambar dikenali sebagai spesies terverifikasi, '
          'jadi alur citra tidak dikenali tidak berlaku.',
        );
      }
    }
    throw StepFailed('Pop-up citra tidak dikenali tidak muncul.');
  }

  Future<String> checkWebViewTab(String tab, String title) async {
    await goTab(tab);
    await waitFor(find.byType(PortalWebViewTab));
    await settle(const Duration(seconds: 12));
    if (find.text('Halaman portal belum dapat dimuat').evaluate().isNotEmpty) {
      throw StepFailed('Muncul "Halaman portal belum dapat dimuat".');
    }
    return 'Halaman "$title" dimuat tanpa pesan galat dalam 12 detik pengamatan.';
  }
}
