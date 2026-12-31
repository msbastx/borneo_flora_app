// Unit tests for the out-of-distribution guard. The limit comes from the
// 29 December 2026 experiment: real photos reached a maximum logit of 8.82,
// synthetic non-flora images 1.35e4 to 2.74e7.

import 'package:flutter_test/flutter_test.dart';
import 'package:kalimantanbio_mobile/data/history/identification_record.dart';
import 'package:kalimantanbio_mobile/features/identification/identification_config.dart';
import 'package:kalimantanbio_mobile/features/identification/models/flora_prediction.dart';
import 'package:kalimantanbio_mobile/features/identification/services/flora_classifier.dart';

void main() {
  group('Penjaga citra di luar sebaran', () {
    test('batas bawaan 50, jauh di antara foto nyata dan citra sintetis', () {
      expect(IdentificationConfig.maxInDistributionLogit, 50);
    });

    test('logit foto nyata tetap diterima', () {
      expect(FloraClassifier.isOutOfDistribution([8.822, 3.1, -2.0]), isFalse);
    });

    test('logit yang meledak ditandai di luar sebaran', () {
      expect(FloraClassifier.isOutOfDistribution([1.353e4, 0.2]), isTrue);
      expect(FloraClassifier.isOutOfDistribution([2.738e7, -1.0]), isTrue);
      expect(
        FloraClassifier.isOutOfDistribution([double.infinity, 0.0]),
        isTrue,
      );
    });

    test('skor 100% di luar sebaran tidak lolos ambang', () {
      const FloraPrediction ood = FloraPrediction(
        index: 30,
        label: 'Dracaena trifasciata (Prain) Mabb',
        probability: 1.0,
        logit: 6.164e5,
        outOfDistribution: true,
      );
      const FloraPrediction normal = FloraPrediction(
        index: 30,
        label: 'Dracaena trifasciata (Prain) Mabb',
        probability: 0.9,
        logit: 8.0,
      );
      expect(ood.passesThreshold, isFalse);
      expect(normal.passesThreshold, isTrue);
    });

    test('penanda tersimpan di riwayat tanpa mengubah baris lama', () {
      const RecordCandidate flagged = RecordCandidate(
        aiKey: 30,
        label: 'Dracaena trifasciata (Prain) Mabb',
        probability: 1.0,
        outOfDistribution: true,
      );
      expect(flagged.toJson()['out_of_distribution'], true);
      expect(
        RecordCandidate.fromJson(flagged.toJson()).outOfDistribution,
        isTrue,
      );
      // Baris riwayat lama tidak memiliki kunci ini.
      expect(
        RecordCandidate.fromJson(
          {'ai_key': 1, 'label': 'x', 'probability': 0.8},
        ).outOfDistribution,
        isFalse,
      );
    });
  });
}
