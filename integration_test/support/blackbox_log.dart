import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

const String statusPass = 'Berhasil';
const String statusFail = 'Gagal';
const String statusSkip = 'Dilewati';

/// Dilempar sebuah langkah bila prasyaratnya tidak terpenuhi.
class StepSkipped implements Exception {
  StepSkipped(this.reason);
  final String reason;

  @override
  String toString() => reason;
}

/// Dilempar sebuah langkah bila hasil di layar tidak sesuai harapan.
class StepFailed implements Exception {
  StepFailed(this.reason);
  final String reason;

  @override
  String toString() => reason;
}

/// Mencatat setiap skenario blackbox menjadi satu baris tabel.
class BlackboxLog {
  final List<Map<String, String>> rows = [];

  int get failedCount => rows.where((r) => r['status'] == statusFail).length;
  int get passedCount => rows.where((r) => r['status'] == statusPass).length;
  int get skippedCount => rows.where((r) => r['status'] == statusSkip).length;

  /// Menjalankan satu skenario. Kegagalan tidak menghentikan skenario berikutnya.
  /// Mengembalikan true bila skenario berhasil.
  Future<bool> step({
    required String code,
    required String useCase,
    required String scenario,
    required String testData,
    required String expected,
    required Future<String> Function() body,
  }) async {
    final Stopwatch watch = Stopwatch()..start();
    String status;
    String actual;
    try {
      actual = await body();
      status = statusPass;
    } on StepSkipped catch (e) {
      status = statusSkip;
      actual = e.reason;
    } on StepFailed catch (e) {
      status = statusFail;
      actual = e.reason;
    } on TestFailure catch (e) {
      status = statusFail;
      actual = e.message ?? e.toString();
    } catch (e) {
      status = statusFail;
      actual = 'Galat: $e';
    }
    watch.stop();
    final String seconds = (watch.elapsedMilliseconds / 1000).toStringAsFixed(
      1,
    );
    rows.add({
      'code': code,
      'use_case': useCase,
      'scenario': scenario,
      'test_data': testData,
      'expected': expected,
      'actual': actual.replaceAll('\n', ' '),
      'status': status,
      'seconds': seconds,
    });
    debugPrint(
      'BBT | $status | $code | $useCase | $scenario | $actual ($seconds s)',
    );
    return status == statusPass;
  }

  Map<String, dynamic> toReportData() => {
    'blackbox': rows,
    'summary': {
      'passed': passedCount,
      'failed': failedCount,
      'skipped': skippedCount,
      'finished_at': DateTime.now().toIso8601String(),
    },
  };

  void printTable() {
    debugPrint('');
    debugPrint(
      '| Kode | Use case | Skenario | Hasil yang diharapkan | Hasil pengujian | Status |',
    );
    debugPrint('|---|---|---|---|---|---|');
    for (final Map<String, String> r in rows) {
      debugPrint(
        '| ${r['code']} | ${r['use_case']} | ${r['scenario']} | ${r['expected']} '
        '| ${r['actual']} | ${r['status']} |',
      );
    }
    debugPrint(
      'Ringkasan: $passedCount berhasil, $failedCount gagal, $skippedCount dilewati.',
    );
  }
}
