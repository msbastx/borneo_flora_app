// Unit tests for ReportQueueItem form fields, endpoints and SQLite mapping.

import 'package:flutter_test/flutter_test.dart';

import 'package:kalimantanbio_mobile/features/report/models/report_queue_item.dart';

void main() {
  group('ReportQueueItem.formFields', () {
    test('menyertakan pelapor dan koordinat temuan endemik', () {
      final f = ReportQueueItem(
        id: 'id-1',
        reportType: ReportType.endemicFinding,
        imagePath: 'a.jpg',
        createdAt: DateTime.utc(2026, 11, 26, 2),
        aiKey: 10,
        latitude: -1.2654,
        longitude: 116.8312,
        reporterName: 'Siti',
        reporterEmail: 'siti@example.com',
        reporterPhone: '+6281234567890',
      ).formFields();
      expect(f['latitude'], '-1.2654');
      expect(f['longitude'], '116.8312');
      expect(f['ai_key'], '10');
      expect(f['reporter_name'], 'Siti');
      expect(f['reporter_email'], 'siti@example.com');
      expect(f['reporter_phone'], '+6281234567890');
      expect(f['created_at'], '2026-11-26T02:00:00.000Z');
      expect(f.containsKey('scientific_name'), isFalse);
    });

    test('endpoint lama tidak menerima kolom pelapor', () {
      final f = ReportQueueItem(
        id: 'id-2',
        reportType: ReportType.genericSighting,
        imagePath: 'a.jpg',
        createdAt: DateTime.utc(2026),
        scientificName: 'Shorea leprosula',
        reporterName: 'Budi',
        allowTraining: true,
      ).formFields(includeReporter: false);
      expect(f.containsKey('reporter_name'), isFalse);
      expect(f['scientific_name'], 'Shorea leprosula');
      expect(f['allow_training'], 'true');
      expect(f.containsKey('latitude'), isFalse);
    });

    test('endpoint baru dan lama per jenis laporan', () {
      expect(ReportType.unknownImage.endpoint, 'reports/unknown-images/');
      expect(ReportType.endemicFinding.legacyEndpoint, 'findings/');
      expect(ReportType.genericSighting.endpoint, 'reports/sightings/');
      for (final t in ReportType.values) {
        expect(t.endpoint.startsWith('/'), isFalse);
      }
    });

    test('toMap dan fromMap bolak-balik tanpa kehilangan data', () {
      final original = ReportQueueItem(
        id: 'id-3',
        historyId: 4,
        aiKey: 2,
        reportType: ReportType.genericSighting,
        imagePath: 'a.jpg',
        createdAt: DateTime.utc(2026, 1, 2),
        latitude: 1.5,
        longitude: 2.5,
        coordinateApproximate: true,
        allowTraining: true,
        confidence: 0.99,
        modelVersion: 'v2.1',
        scientificName: 'Shorea',
        reporterName: 'A',
        reporterEmail: 'a@b.co',
        reporterPhone: '081234567890',
      );
      final copy = ReportQueueItem.fromMap(original.toMap());
      expect(copy.toMap(), equals(original.toMap()));
    });
  });
}
