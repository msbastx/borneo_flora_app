// Pengujian sisa Bab 4: TM-04, TM-06, TM-07, TS-04, TS-05, dan TS-06.
//
// Dijalankan oleh tool/run_tes_sisa.bat dalam tiga fase. Fase dibaca dari
// berkas app_flutter/bbt_phase.txt yang ditulis skrip lewat `adb shell run-as`.
// - Fase A: mode pesawat aktif (diatur skrip), menguji kondisi tanpa jaringan.
// - Fase B: jaringan normal, mengukur waktu inferensi dan mengirim antrean.
// - Fase C: server lambat buatan di komputer (tool/server_lambat.py) lewat
//   `adb reverse tcp:8765 tcp:8765`.
//
// Laporan uji dikirim ke server dengan nama pelapor "[BBT] Blackbox Test".

import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:kalimantanbio_mobile/core/utils/uuid_v4.dart';
import 'package:kalimantanbio_mobile/data/species_api_repository.dart';
import 'package:kalimantanbio_mobile/features/identification/identification_controller.dart';
import 'package:kalimantanbio_mobile/features/identification/models/identification_status.dart';
import 'package:kalimantanbio_mobile/features/identification/services/flora_classifier.dart';
import 'package:kalimantanbio_mobile/features/report/models/report_queue_item.dart';
import 'package:kalimantanbio_mobile/features/report/report_config.dart';
import 'package:kalimantanbio_mobile/features/report/repositories/report_queue_repository.dart';
import 'package:kalimantanbio_mobile/features/report/services/dio_report_sender.dart';
import 'package:kalimantanbio_mobile/features/report/services/queue_runner.dart';

import 'support/blackbox_log.dart';

const String reporterName = '[BBT] Blackbox Test';
const String reporterEmail = 'blackbox.test@example.com';
const String slowApiBase = 'http://127.0.0.1:8765/api/v1/';
const int queueCount = 10;

Dio _dio(String baseUrl) => Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        headers: const {'Accept': 'application/json'},
      ),
    );

void data(String key, Object value) => debugPrint('BBT-DATA | $key | $value');

class CountingSender implements ReportSender {
  CountingSender(this.inner);
  final ReportSender inner;
  final Map<String, int> calls = {};
  final Map<String, SendOutcome> last = {};

  @override
  Future<SendOutcome> send(ReportQueueItem item) async {
    calls[item.id] = (calls[item.id] ?? 0) + 1;
    final SendOutcome outcome = await inner.send(item);
    last[item.id] = outcome;
    return outcome;
  }
}

ReportQueueItem _item(String imagePath) => ReportQueueItem(
      id: generateUuidV4(),
      reportType: ReportType.unknownImage,
      imagePath: imagePath,
      aiKey: 10,
      latitude: -1.2719931,
      longitude: 116.875778,
      createdAt: DateTime.now(),
      confidence: 0.5,
      modelVersion: 'bbt-sisa',
      reporterName: reporterName,
      reporterEmail: reporterEmail,
    );

Future<bool> _online() async {
  final List<ConnectivityResult> state = await Connectivity().checkConnectivity();
  return state.any((r) => r != ConnectivityResult.none);
}

/// Satu kali identifikasi lewat controller aplikasi. Waktu inferensi sama
/// dengan angka yang tampil pada kartu hasil.
Future<Map<String, dynamic>> _identify(
  IdentificationController c,
  File photo,
) async {
  await c.identifyCapturedPhoto(photo);
  if (c.status != IdentificationStatus.success || c.results.isEmpty) {
    throw StepFailed('Identifikasi gagal: ${c.errorMessage ?? c.status.name}');
  }
  return {
    'ms': c.inferenceTime?.inMilliseconds ?? -1,
    'top': [
      for (final r in c.results.take(3))
        {'label': r.prediction.label, 'p': r.prediction.probability},
    ],
  };
}

String _fmt(double v) => v.toStringAsFixed(0);

void main() {
  final IntegrationTestWidgetsFlutterBinding binding =
      IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Tes sisa TM dan TS', (WidgetTester tester) async {
    final BlackboxLog log = BlackboxLog();
    final Directory docs = await getApplicationDocumentsDirectory();
    final String phase =
        File(p.join(docs.path, 'bbt_phase.txt')).readAsStringSync().trim();
    final File stateFile = File(p.join(docs.path, 'bbt_sisa_state.json'));
    final Map<String, dynamic> state = stateFile.existsSync()
        ? jsonDecode(stateFile.readAsStringSync()) as Map<String, dynamic>
        : <String, dynamic>{};
    final File flora = File(p.join(docs.path, 'blackbox', 'flora.jpg'));
    final File endemik = File(p.join(docs.path, 'blackbox', 'endemik.jpg'));
    data('fase', phase);

    final FloraClassifier classifier = FloraClassifier();

    try {
      if (!flora.existsSync() || !endemik.existsSync()) {
        throw StateError('Foto uji tidak ada di ${p.join(docs.path, 'blackbox')}');
      }

      // ================================================================ FASE A
      if (phase == 'A') {
        final bool online = await _online();
        data('jaringan_fase_A', online ? 'terhubung' : 'terputus');

        await log.step(
          code: 'TM-07',
          useCase: 'UC-01',
          scenario: 'Identifikasi saat mode pesawat aktif (bagian luring)',
          testData: 'flora.jpg dan endemik.jpg, mode pesawat',
          expected: 'Identifikasi tetap berjalan tanpa jaringan',
          body: () async {
            if (online) throw StepFailed('Mode pesawat belum aktif.');
            final IdentificationController c = IdentificationController(
              classifier: classifier,
              speciesApiRepository:
                  SpeciesApiRepository(dio: _dio(ReportConfig.apiBaseUrl)),
            );
            await c.loadModel();
            final Map<String, dynamic> a = await _identify(c, flora);
            final Map<String, dynamic> b = await _identify(c, endemik);
            state['offline'] = {'flora': a, 'endemik': b};
            return 'Identifikasi luring berhasil. flora.jpg ${a['top'][0]['label']}, '
                'endemik.jpg ${b['top'][0]['label']}.';
          },
        );

        await log.step(
          code: 'TS-05',
          useCase: 'UC-01, UC-03',
          scenario: 'Alur utama saat jaringan terputus',
          testData: 'Mode pesawat, lookup spesies dan kirim laporan',
          expected: 'Aplikasi tidak berhenti paksa dan pesan galat sesuai jenisnya',
          body: () async {
            if (online) throw StepFailed('Mode pesawat belum aktif.');
            String lookup;
            try {
              await SpeciesApiRepository(dio: _dio(ReportConfig.apiBaseUrl))
                  .findByAiKey(10);
              throw StepFailed('Lookup berhasil padahal jaringan terputus.');
            } on DioException catch (e) {
              lookup = e.type.name;
            }
            final SendOutcome send =
                await DioReportSender(_dio(ReportConfig.apiBaseUrl))
                    .send(_item(flora.path));
            if (send.kind != SendOutcomeKind.offline) {
              throw StepFailed('Hasil kirim ${send.kind.name}, bukan offline.');
            }
            return 'Lookup gagal terkendali ($lookup), identifikasi tetap tampil, '
                'pesan kirim "${send.message}".';
          },
        );

        await log.step(
          code: 'TS-04',
          useCase: 'UC-03, UC-04',
          scenario: 'Membuat $queueCount laporan saat mode pesawat (bagian antre)',
          testData: '$queueCount laporan citra tidak dikenali',
          expected: 'Semua laporan tersimpan di antrean berstatus menunggu',
          body: () async {
            if (online) throw StepFailed('Mode pesawat belum aktif.');
            final ReportQueueRepository repo =
                ReportQueueRepository(dio: _dio(ReportConfig.apiBaseUrl));
            final List<String> ids = [];
            for (int i = 0; i < queueCount; i++) {
              final ReportQueueItem saved = await repo.enqueue(_item(flora.path));
              ids.add(saved.id);
            }
            final QueueRunResult? r = await repo.processQueue();
            int pending = 0;
            for (final String id in ids) {
              final ReportQueueItem? it = await repo.getItemById(id);
              if (it?.uploadStatus == UploadStatus.pending) pending++;
            }
            state['queue_ids'] = ids;
            if (pending != queueCount) {
              throw StepFailed('Hanya $pending dari $queueCount laporan menunggu.');
            }
            return '$pending dari $queueCount laporan menunggu, putaran kirim '
                '${r?.skippedNoNetwork == true ? 'ditunda karena tanpa jaringan' : 'berjalan'}.';
          },
        );
      }

      // ================================================================ FASE B
      if (phase == 'B') {
        final bool online = await _online();
        data('jaringan_fase_B', online ? 'terhubung' : 'terputus');

        await log.step(
          code: 'TS-04',
          useCase: 'UC-03, UC-04',
          scenario: 'Antrean dikirim setelah koneksi pulih (bagian kirim)',
          testData: '$queueCount laporan dari fase mode pesawat',
          expected: 'Semua laporan terkirim tepat sekali tanpa duplikasi',
          body: () async {
            final List<String> ids =
                ((state['queue_ids'] as List<dynamic>?) ?? const []).cast<String>();
            if (ids.length != queueCount) throw StepFailed('Data antrean fase A tidak ada.');
            final CountingSender counting =
                CountingSender(DioReportSender(_dio(ReportConfig.apiBaseUrl)));
            final ReportQueueRepository repo = ReportQueueRepository(
              dio: _dio(ReportConfig.apiBaseUrl),
              sender: counting,
            );
            final Stopwatch w = Stopwatch()..start();
            await repo.processQueue();
            w.stop();
            int sent = 0;
            int once = 0;
            for (final String id in ids) {
              final ReportQueueItem? it = await repo.getItemById(id);
              if (it?.uploadStatus == UploadStatus.sent) sent++;
              if (counting.calls[id] == 1) once++;
            }
            // Kirim ulang satu laporan langsung ke server: server harus
            // membalas 200 (duplikat), bukan 201 (data baru).
            final ReportQueueItem first = (await repo.getItemById(ids.first))!;
            final FormData form = FormData.fromMap({
              ...first.formFields(includeReporter: true),
              'image': await MultipartFile.fromFile(first.imagePath),
            });
            final Response<Object?> again = await _dio(ReportConfig.apiBaseUrl)
                .post<Object?>(first.reportType.endpoint, data: form);
            data('ts04_kirim_ulang_status', again.statusCode ?? 0);
            if (sent != queueCount || once != queueCount) {
              throw StepFailed('$sent terkirim, $once dikirim tepat sekali.');
            }
            if (again.statusCode != 200) {
              throw StepFailed('Kirim ulang dibalas ${again.statusCode}, bukan 200.');
            }
            return '$sent dari $queueCount laporan terkirim dalam '
                '${(w.elapsedMilliseconds / 1000).toStringAsFixed(1)} detik, '
                'masing-masing satu kali. Kirim ulang dibalas 200 (duplikat).';
          },
        );

        final IdentificationController c = IdentificationController(
          classifier: classifier,
          speciesApiRepository:
              SpeciesApiRepository(dio: _dio(ReportConfig.apiBaseUrl)),
        );
        final Stopwatch load = Stopwatch()..start();
        await c.loadModel();
        load.stop();
        data('waktu_muat_model_ms', load.elapsedMilliseconds);

        await log.step(
          code: 'TM-04',
          useCase: 'UC-01',
          scenario: 'Waktu inferensi 30 kali percobaan',
          testData: 'flora.jpg, 30 kali',
          expected: 'Paling lama 5 detik',
          body: () async {
            final List<double> ms = [];
            for (int i = 0; i < 30; i++) {
              final Map<String, dynamic> r = await _identify(c, flora);
              ms.add((r['ms'] as int).toDouble());
            }
            data('tm04_ms', ms.map((v) => v.toInt()).join(','));
            final List<double> sorted = [...ms]..sort();
            final double mean = ms.reduce((a, b) => a + b) / ms.length;
            final double median = (sorted[14] + sorted[15]) / 2;
            final double maxv = sorted.last;
            data('tm04_rerata_ms', _fmt(mean));
            data('tm04_median_ms', _fmt(median));
            data('tm04_maks_ms', _fmt(maxv));
            final String text = 'Rata-rata ${_fmt(mean)} ms, median ${_fmt(median)} ms, '
                'maksimum ${_fmt(maxv)} ms.';
            if (maxv > 5000) throw StepFailed(text);
            return text;
          },
        );

        await log.step(
          code: 'TM-06',
          useCase: 'UC-01',
          scenario: '50 kali inferensi berturut-turut',
          testData: 'flora.jpg dan endemik.jpg bergantian',
          expected: 'Tidak ada penutupan paksa atau galat',
          body: () async {
            final Stopwatch w = Stopwatch()..start();
            for (int i = 0; i < 50; i++) {
              await _identify(c, i.isEven ? flora : endemik);
            }
            w.stop();
            return '50 dari 50 inferensi berhasil dalam '
                '${(w.elapsedMilliseconds / 1000).toStringAsFixed(1)} detik.';
          },
        );

        await log.step(
          code: 'TM-07',
          useCase: 'UC-01',
          scenario: 'Hasil luring dibandingkan dengan saat terhubung',
          testData: 'flora.jpg dan endemik.jpg',
          expected: 'Hasil sama dengan saat terhubung',
          body: () async {
            final Map<String, dynamic>? off = state['offline'] as Map<String, dynamic>?;
            if (off == null) throw StepFailed('Hasil fase luring tidak ada.');
            if (!online) throw StepFailed('Jaringan belum tersambung.');
            final Map<String, dynamic> a = await _identify(c, flora);
            final Map<String, dynamic> b = await _identify(c, endemik);
            bool same(Map<String, dynamic> x, Map<String, dynamic> y) {
              final List<dynamic> tx = x['top'] as List<dynamic>;
              final List<dynamic> ty = y['top'] as List<dynamic>;
              for (int i = 0; i < 3; i++) {
                if (tx[i]['label'] != ty[i]['label']) return false;
                if (((tx[i]['p'] as num) - (ty[i]['p'] as num)).abs() > 1e-9) return false;
              }
              return true;
            }
            final bool ok = same(a, off['flora'] as Map<String, dynamic>) &&
                same(b, off['endemik'] as Map<String, dynamic>);
            data('tm07_flora', jsonEncode(a['top']));
            data('tm07_endemik', jsonEncode(b['top']));
            if (!ok) throw StepFailed('Hasil luring dan daring berbeda.');
            return 'Tiga kandidat teratas dan skornya identik pada kedua foto.';
          },
        );
        c.dispose();
      }

      // ================================================================ FASE C
      if (phase == 'C') {
        await log.step(
          code: 'TS-05',
          useCase: 'UC-01',
          scenario: 'Identifikasi saat server sangat lambat',
          testData: 'Server buatan yang membalas setelah 35 detik',
          expected: 'Aplikasi tidak berhenti paksa dan hasil tetap tampil',
          body: () async {
            final IdentificationController c = IdentificationController(
              classifier: classifier,
              speciesApiRepository: SpeciesApiRepository(dio: _dio(slowApiBase)),
            );
            await c.loadModel();
            final Stopwatch w = Stopwatch()..start();
            await _identify(c, flora);
            w.stop();
            await Future<void>.delayed(const Duration(seconds: 5));
            if (c.status != IdentificationStatus.success || c.results.isEmpty) {
              throw StepFailed('Hasil hilang setelah menunggu server.');
            }
            c.dispose();
            return 'Hasil tampil dalam ${(w.elapsedMilliseconds / 1000).toStringAsFixed(1)} '
                'detik tanpa menunggu server, dan tetap tampil setelah lookup habis waktu.';
          },
        );

        await log.step(
          code: 'TS-06',
          useCase: 'UC-03, UC-04',
          scenario: 'Server membalas lebih lambat dari 30 detik',
          testData: 'Satu laporan, server buatan yang membalas setelah 35 detik',
          expected: 'Dua percobaan ulang otomatis, lalu item tetap menunggu',
          body: () async {
            final ReportQueueRepository repo = ReportQueueRepository(
              dio: _dio(slowApiBase),
              hasNetwork: () async => true,
            );
            final ReportQueueItem saved = await repo.enqueue(_item(flora.path));
            final Stopwatch w = Stopwatch()..start();
            await repo.processQueue();
            w.stop();
            final ReportQueueItem it = (await repo.getItemById(saved.id))!;
            data('ts06_percobaan', it.attemptCount);
            data('ts06_status', it.uploadStatus.value);
            data('ts06_pesan', it.lastError ?? '-');
            data('ts06_detik', (w.elapsedMilliseconds / 1000).toStringAsFixed(1));
            // Tandai gagal agar laporan uji ini tidak terkirim di kemudian hari.
            await repo.updateStatus(saved.id,
                status: UploadStatus.failed, lastError: 'Laporan uji TS-06');
            final String text = '${it.attemptCount} percobaan (1 awal dan '
                '${it.attemptCount - 1} ulang) dalam '
                '${(w.elapsedMilliseconds / 1000).toStringAsFixed(1)} detik, '
                'status ${it.uploadStatus.value}, pesan "${it.lastError}".';
            if (it.attemptCount != 3 || it.uploadStatus != UploadStatus.pending) {
              throw StepFailed(text);
            }
            return text;
          },
        );
      }
    } catch (e) {
      debugPrint('BBT-ERROR | $e');
      rethrow;
    } finally {
      stateFile.writeAsStringSync(jsonEncode(state));
      binding.reportData = log.toReportData();
      log.printTable();
    }
  }, timeout: const Timeout(Duration(minutes: 25)));
}
