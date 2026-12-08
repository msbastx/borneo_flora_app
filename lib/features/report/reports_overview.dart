import 'dart:async';

import 'package:flutter/foundation.dart';

import 'models/report_entry.dart';
import 'models/report_queue_item.dart';
import 'repositories/report_queue_repository.dart';
import 'services/queue_runner.dart';

/// Daftar laporan pengguna beserta statusnya, dipakai dashboard, Profil,
/// dan layar Status Laporan. Data berasal dari antrean di perangkat dan
/// dimuat ulang setiap putaran pengiriman selesai.
class ReportsOverview extends ChangeNotifier {
  ReportsOverview({ReportQueueRepository? queue})
      : _queue = queue ?? ReportQueueRepository.instance {
    _sub = _queue.results.listen((_) => load());
  }

  final ReportQueueRepository _queue;
  late final StreamSubscription<QueueRunResult> _sub;

  List<ReportEntry> _entries = const [];
  bool _loading = true;
  bool _disposed = false;

  List<ReportEntry> get entries => _entries;
  bool get isLoading => _loading;
  ReportQueueRepository get queue => _queue;

  ReportEntry? byId(String id) {
    for (final ReportEntry e in _entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  int count(ReportDisplayStatus status) =>
      _entries.where((e) => e.status == status).length;

  /// Laporan yang belum sampai ke server (menunggu atau gagal).
  int get unsentCount =>
      count(ReportDisplayStatus.queued) + count(ReportDisplayStatus.failed);

  int get failedCount => count(ReportDisplayStatus.failed);

  Future<void> load() async {
    try {
      final List<ReportQueueItem> items = await _queue.getAllQueueItems();
      _entries = [for (final ReportQueueItem i in items) ReportEntry(item: i)];
    } catch (error) {
      debugPrint('[ReportsOverview] Gagal memuat laporan: $error');
    } finally {
      _loading = false;
      _notify();
    }
  }

  /// Mengembalikan laporan gagal ke antrean lalu mengirimnya.
  Future<void> retry(String id) async {
    await _queue.retryFailedItem(id);
    await load();
    unawaited(_queue.processQueue().catchError((Object _) => null));
  }

  Future<void> sendNow() async {
    await _queue.retryAllFailed();
    await _queue.processQueue();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sub.cancel();
    super.dispose();
  }
}
