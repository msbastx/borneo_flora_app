// Unit tests for IdentificationRecord, one row of the local history table.

import 'package:flutter_test/flutter_test.dart';
import 'package:kalimantanbio_mobile/data/history/identification_record.dart';

IdentificationRecord _record() => IdentificationRecord(
  id: 7,
  predictedLabel: 'Durio dulcis Bombacaceae',
  confidence: 0.9852,
  candidates: const [
    RecordCandidate(aiKey: 29, label: 'Durio dulcis Bombacaceae', probability: 0.9852),
    RecordCandidate(aiKey: 58, label: 'Shorea beccariana Dipterocarpaceae', probability: 0.0101),
  ],
  modelVersion: 'v3.0',
  imagePath: '/data/foto.jpg',
  latitude: -1.2719,
  longitude: 116.8757,
  capturedAt: DateTime.utc(2026, 12, 22, 1, 30),
  createdAt: DateTime.utc(2026, 12, 22, 1, 30, 5),
);

void main() {
  group('IdentificationRecord', () {
    test('toMap dan fromMap bolak-balik tanpa kehilangan data', () {
      final IdentificationRecord original = _record();
      final IdentificationRecord copy = IdentificationRecord.fromMap(original.toMap());
      expect(copy.toMap(), equals(original.toMap()));
      expect(copy.candidates.length, 2);
      expect(copy.candidates.first.aiKey, 29);
    });

    test('waktu disimpan dalam UTC dan status simpan sebagai 0 atau 1', () {
      final Map<String, Object?> row = _record().toMap();
      expect(row['captured_at'], '2026-12-22T01:30:00.000Z');
      expect(row['is_saved'], 0);
      expect(_record().copyWith(isSaved: true).toMap()['is_saved'], 1);
    });

    test('baris baru tanpa id tidak menulis kolom id', () {
      final IdentificationRecord fresh = IdentificationRecord(
        predictedLabel: 'x',
        confidence: 0.5,
        candidates: const [],
        imagePath: 'a.jpg',
        capturedAt: DateTime.utc(2026),
        createdAt: DateTime.utc(2026),
      );
      expect(fresh.toMap().containsKey('id'), isFalse);
    });
  });
}
