// Captures documentation screenshots of KalimantanBio Mobile on a real device.
//
// The test drives the app like a user and prints "SHOT|<name>" whenever a
// screen is ready. tool/ambil_screenshot.ps1 watches logcat and saves an
// `adb screencap` for every marker, so platform views (camera, WebView) are
// captured exactly as they appear on the phone. "ADB|<command>" markers ask
// the host script to toggle airplane mode for the offline error screen.
//
// Only hardware inputs are replaced: the gallery returns prepared photos and
// GPS returns a fixed point in Balikpapan. The model, database, REST API and
// WebView run for real. Reports are queued while the app reports no network,
// so nothing is sent to the production server.
//
// WARNING: the test wipes the app data on the phone (history, queue, profile).

import 'dart:io';
import 'dart:math' as math;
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
import 'package:kalimantanbio_mobile/features/history/widgets/history_tile.dart';
import 'package:kalimantanbio_mobile/features/home/home_screen.dart';
import 'package:kalimantanbio_mobile/main.dart' show FloraApp;
import 'package:kalimantanbio_mobile/shared/widgets/portal_webview_tab.dart';

import 'support/fakes.dart';

const String profileName = String.fromEnvironment(
  'SHOT_NAME',
  defaultValue: 'Muhammad Shadam Bastian',
);
const String profileEmail = String.fromEnvironment(
  'SHOT_EMAIL',
  defaultValue: '11221042@student.itk.ac.id',
);

const String homeMarker = 'Identifikasi flora';
const String captureMarker = 'IDENTIFIKASI FLORA';

const Key unidentifiedKey = ValueKey('unidentified-result');
const Key candidateKey = ValueKey('candidate-result');
const Key verifiedKey = ValueKey('verified-result');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Documentation screenshots', (WidgetTester tester) async {
    final FakeImagePicker picker = FakeImagePicker();
    final FakeConnectivity network = FakeConnectivity();
    ImagePickerPlatform.instance = picker;
    GeolocatorPlatform.instance = FakeGeolocator(
      latitude: -1.2719931,
      longitude: 116.875778,
    );
    ConnectivityPlatform.instance = network;

    await _resetAppData();
    final Directory fixtures = Directory(
      p.join((await getApplicationDocumentsDirectory()).path, 'blackbox'),
    );
    final File? flora = _firstExisting(fixtures, 'flora');
    final File? endemic = _firstExisting(fixtures, 'endemik');
    final List<File> nonFlora = [
      await _drawImage('shot_noise', _paintNoise),
      await _drawImage('shot_circle', _paintCircle),
    ];
    final _Shooter s = _Shooter(tester);

    // Start in real airplane mode: the WebView tabs are built at launch, so
    // their first load fails and the offline error page can be captured.
    network.setOnline(false);
    await s.host('airplane_on', const Duration(seconds: 8));
    await tester.pumpWidget(const FloraApp(seenGuide: false));
    try {
      await _run(s, picker, network, flora, endemic, nonFlora);
    } finally {
      // ignore: avoid_print
      print('SHOTS_DONE');
      await s.settle(const Duration(seconds: 2));
    }
  }, timeout: const Timeout(Duration(minutes: 20)));
}

Future<void> _run(
  _Shooter s,
  FakeImagePicker picker,
  FakeConnectivity network,
  File? flora,
  File? endemic,
  List<File> nonFlora,
) async {
  // Capture guide, four steps.
  await s.waitFor(find.text('Kenali flora Kalimantan dari satu foto'));
  await s.shot('01_panduan_1');
  const List<String> titles = [
    'Isi bingkai dengan satu bagian tumbuhan',
    'Persentase itu keyakinan model, bukan kepastian',
    'Kirim temuan, lengkapi peta sebaran',
  ];
  for (int i = 0; i < titles.length; i++) {
    await s.tap(find.text('Lanjut'));
    await s.waitFor(find.text(titles[i]));
    await s.shot('0${i + 2}_panduan_${i + 2}');
  }
  await s.tap(find.text('Mulai identifikasi'));

  // Reporter profile dialog.
  await s.waitFor(find.text('Kenalan dulu, yuk'));
  await s.shot('05_profil_kosong');
  await s.enter(find.widgetWithText(TextFormField, 'Nama'), profileName);
  await s.enter(
    find.widgetWithText(TextFormField, 'Email (opsional)'),
    profileEmail,
  );
  FocusManager.instance.primaryFocus?.unfocus();
  await s.shot('06_profil_terisi');
  await s.tap(find.text('Simpan'));
  await s.waitGone(find.text('Kenalan dulu, yuk'));

  // Offline error page of the catalog WebView (real airplane mode).
  await s.goTab('INDEKS');
  await s.waitFor(
    find.text('Halaman portal belum dapat dimuat'),
    timeout: const Duration(seconds: 40),
  );
  await s.shot('07_galat_tanpa_koneksi', keepSnackBars: true);
  await s.host('airplane_off', const Duration(seconds: 15));
  network.setOnline(true);

  // Home dashboard, empty state.
  await s.goTab('HOME');
  await s.waitHome();
  await s.settle(const Duration(seconds: 2));
  await s.shot('08_beranda_awal');

  // Catalog and map WebViews, reloaded now that the network is back.
  int webShot = 9;
  for (final String tab in const ['INDEKS', 'PETA']) {
    await s.goTab(tab);
    await s.waitFor(find.byType(PortalWebViewTab));
    if (find.text('Coba lagi').evaluate().isNotEmpty) {
      await s.tap(find.text('Coba lagi'));
    }
    await s.settle(const Duration(seconds: 14));
    final String name = tab == 'INDEKS' ? 'katalog_webview' : 'peta_webview';
    await s.shot('${webShot.toString().padLeft(2, '0')}_$name');
    webShot++;
  }

  // Realtime camera screen.
  await s.goTab('IDENTIFIKASI');
  await s.waitFor(find.text(captureMarker));
  await s.waitGone(
    find.text('Memuat model AI...'),
    timeout: const Duration(seconds: 90),
  );
  await s.settle(const Duration(seconds: 2));
  await s.shot('11_kamera_identifikasi');

  // Results for the portal photos, with the species tabs.
  int n = 12;
  for (final (File? photo, String label) in [
    (flora, 'gaharu'),
    (endemic, 'durio'),
  ]) {
    if (photo == null) continue;
    await s.backToCapture();
    final Key key = await s.identify(picker, photo.path);
    final String tier = _tierName(key);
    await s.shot('${n++}_hasil_${label}_$tier');
    for (final String tab in const ['ILMIAH', 'KONSERVASI']) {
      if (find.text(tab).evaluate().isEmpty) continue;
      await s.tap(find.text(tab));
      await s.shot('${n++}_hasil_${label}_${tab.toLowerCase()}');
    }
    await s.scrollResultToEnd(key);
    await s.shot('${n++}_hasil_${label}_bawah');
  }

  // Images that are not flora, to show how the app handles them.
  Key? lastKey;
  for (final File image in nonFlora) {
    await s.backToCapture();
    lastKey = await s.identify(picker, image.path);
    await s.shot('${n++}_hasil_bukan_flora_${_tierName(lastKey)}');
  }

  // Report pop-up for an image the model cannot confirm.
  if (lastKey != null && lastKey != verifiedKey) {
    final bool opened = await s.openReportSheet(lastKey);
    if (opened) {
      await s.shot('${n++}_popup_kirim_citra');
      // Queue the report while offline so it never reaches the server.
      network.setOnline(false);
      await s.tap(find.text('Kirim citra'));
      await s.waitFor(find.textContaining('Tidak ada jaringan'));
      await s.shot('${n++}_laporan_masuk_antrean', keepSnackBars: true);
    }
  }

  // Report status and detail.
  await s.openHomeShortcut('Laporan');
  await s.waitFor(find.text('Status Laporan'));
  await s.shot('${n++}_status_laporan');
  if (find.text('Laporan flora tidak dikenali').evaluate().isNotEmpty) {
    await s.tap(find.text('Laporan flora tidak dikenali'));
    await s.shot('${n++}_detail_laporan');
    await s.popRoute();
  }
  await s.popRoute();

  // History list and detail.
  await s.openHomeShortcut('Riwayat');
  await s.waitFor(find.byType(HistoryTile));
  await s.shot('${n++}_riwayat');
  await s.tap(find.byType(HistoryTile).last);
  await s.waitFor(find.text('TINGKAT KEYAKINAN'));
  await s.shot('${n++}_detail_riwayat');
  await s.popRoute();
  await s.popRoute();

  // Profile screen and the filled home dashboard.
  await s.goTab('HOME');
  await s.tap(find.textContaining('Halo'));
  await s.waitFor(find.text('Profil'));
  await s.shot('${n++}_halaman_profil');
  await s.popRoute();
  await s.waitHome();
  await s.shot('${n++}_beranda_terisi');
  await s.scrollHomeBy(700);
  await s.shot('${n++}_beranda_terisi_bawah');
}

String _tierName(Key key) => key == verifiedKey
    ? 'terverifikasi'
    : key == candidateKey
    ? 'kandidat'
    : 'tidak_dikenali';

// ----------------------------------------------------------------------
// Test data
// ----------------------------------------------------------------------
Future<void> _resetAppData() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  await prefs.clear();
  await deleteDatabase(p.join(await getDatabasesPath(), 'borneo_flora.db'));
}

File? _firstExisting(Directory dir, String name) {
  for (final String ext in const ['jpg', 'jpeg', 'png']) {
    final File file = File(p.join(dir.path, '$name.$ext'));
    if (file.existsSync()) return file;
  }
  return null;
}

const double _size = 320;

void _paintNoise(Canvas canvas) {
  final math.Random random = math.Random(7);
  const double cell = 8;
  for (double y = 0; y < _size; y += cell) {
    for (double x = 0; x < _size; x += cell) {
      canvas.drawRect(
        Rect.fromLTWH(x, y, cell, cell),
        Paint()
          ..color = Color.fromARGB(
            255,
            random.nextInt(256),
            random.nextInt(256),
            random.nextInt(256),
          ),
      );
    }
  }
}

void _paintCircle(Canvas canvas) {
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, _size, _size),
    Paint()..color = const Color(0xFFFF8A00),
  );
  canvas.drawCircle(
    const Offset(_size / 2, _size / 2),
    110,
    Paint()..color = const Color(0xFF1E40AF),
  );
}

Future<File> _drawImage(String name, void Function(Canvas) paint) async {
  final dui.PictureRecorder recorder = dui.PictureRecorder();
  paint(Canvas(recorder));
  final dui.Image image = await recorder.endRecording().toImage(
    _size.toInt(),
    _size.toInt(),
  );
  final ByteData? bytes = await image.toByteData(
    format: dui.ImageByteFormat.png,
  );
  final Directory dir = await getTemporaryDirectory();
  final File file = File(p.join(dir.path, '$name.png'));
  await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
  return file;
}

// ----------------------------------------------------------------------
// Screen helpers
// ----------------------------------------------------------------------
class _Shooter {
  _Shooter(this.tester);
  final WidgetTester tester;

  Future<void> settle([
    Duration duration = const Duration(milliseconds: 400),
  ]) async {
    final DateTime end = DateTime.now().add(duration);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Asks the host script to capture the screen, then waits for it.
  Future<void> shot(String name, {bool keepSnackBars = false}) async {
    if (!keepSnackBars) clearSnackBars();
    await settle(const Duration(milliseconds: 1500));
    // ignore: avoid_print
    print('SHOT|$name');
    await settle(const Duration(milliseconds: 4500));
  }

  /// Asks the host script to run a device command, such as airplane mode.
  Future<void> host(String command, Duration wait) async {
    // ignore: avoid_print
    print('ADB|$command');
    await settle(wait);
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
    throw TestFailure('Not shown within ${timeout.inSeconds} s: $finder');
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
    throw TestFailure('Still shown after ${timeout.inSeconds} s: $finder');
  }

  Future<void> tap(Finder finder) async {
    await waitFor(finder);
    await tester.ensureVisible(finder.first);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(finder.first, warnIfMissed: false);
    await settle(const Duration(milliseconds: 600));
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
    if (label == 'HOME') await scrollHomeBy(null);
  }

  Finder get _homeList => find.descendant(
    of: find.byType(FloraHomeScreen),
    matching: find.byType(Scrollable),
  );

  /// Jumps the home list to the top (offset null) or down by [offset].
  Future<void> scrollHomeBy(double? offset) async {
    if (_homeList.evaluate().isEmpty) return;
    final ScrollPosition pos = tester
        .state<ScrollableState>(_homeList.first)
        .position;
    pos.jumpTo(
      offset == null ? 0 : math.min(pos.maxScrollExtent, pos.pixels + offset),
    );
    await settle(const Duration(milliseconds: 400));
  }

  Future<void> waitHome() async {
    await waitFor(find.byType(FloraHomeScreen));
    await scrollHomeBy(null);
    await waitFor(find.text(homeMarker));
  }

  Future<void> openHomeShortcut(String label) async {
    await goTab('HOME');
    await tap(find.text(label));
  }

  Future<void> popRoute() async {
    clearSnackBars();
    final NavigatorState navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    await navigator.maybePop();
    await settle(const Duration(milliseconds: 800));
  }

  Key? resultKey() {
    for (final Key key in const [unidentifiedKey, candidateKey, verifiedKey]) {
      if (find.byKey(key).evaluate().isNotEmpty) return key;
    }
    return null;
  }

  Future<void> scrollResultToEnd(Key key) async {
    final Finder list = find.descendant(
      of: find.byKey(key),
      matching: find.byType(Scrollable),
    );
    if (list.evaluate().isEmpty) return;
    final ScrollPosition pos = tester
        .state<ScrollableState>(list.first)
        .position;
    pos.jumpTo(pos.maxScrollExtent);
    await settle(const Duration(milliseconds: 500));
  }

  Future<void> pressGallery(FakeImagePicker picker) async {
    final int before = picker.calls;
    final DateTime end = DateTime.now().add(const Duration(seconds: 30));
    while (picker.calls == before && DateTime.now().isBefore(end)) {
      await tap(find.byTooltip('Buka galeri'));
      if (picker.calls == before) await settle(const Duration(seconds: 1));
    }
    if (picker.calls == before) {
      throw TestFailure('Gallery button did not respond.');
    }
  }

  Future<Key> identify(FakeImagePicker picker, String path) async {
    picker.enqueue(path);
    await pressGallery(picker);
    final DateTime end = DateTime.now().add(const Duration(seconds: 60));
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 200));
      final Key? key = resultKey();
      if (key != null) {
        // Give the server lookup time to fill in the species metadata.
        await settle(const Duration(seconds: 4));
        return resultKey() ?? key;
      }
    }
    throw TestFailure('Result screen did not appear within 60 s.');
  }

  Future<void> backToCapture() async {
    await goTab('IDENTIFIKASI');
    if (resultKey() != null) await popRoute();
    await waitFor(find.text(captureMarker));
  }

  /// Opens the "send image for review" pop-up from the result screen.
  Future<bool> openReportSheet(Key key) async {
    if (key == unidentifiedKey) {
      await tap(find.text('Ini flora? Kirim untuk ditinjau'));
    } else {
      await tap(find.text('Minta verifikasi'));
    }
    final Finder sheet = find.text('Model belum bisa memastikan spesies ini');
    final DateTime end = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 200));
      if (sheet.evaluate().isNotEmpty) return true;
    }
    return false;
  }
}
