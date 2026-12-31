// Unit tests for the single acceptance threshold shared with the portal and
// the confidence labels shown on the result card.

import 'package:flutter_test/flutter_test.dart';
import 'package:kalimantanbio_mobile/features/identification/identification_config.dart';
import 'package:kalimantanbio_mobile/features/identification/models/confidence_level.dart';
import 'package:kalimantanbio_mobile/features/identification/models/flora_prediction.dart';

void main() {
  group('Batas skor keyakinan', () {
    test('batas penerimaan bawaan 0,7 sama dengan best_threshold portal', () {
      expect(IdentificationConfig.acceptanceThreshold, 0.7);
      expect(
        IdentificationConfig.acceptanceThreshold,
        IdentificationConfig.portalBestMatchThreshold,
      );
    });

    test('aplikasi hanya memakai satu batas skor', () {
      expect(
        IdentificationConfig.confidenceThreshold,
        IdentificationConfig.acceptanceThreshold,
      );
    });

    test('label keyakinan mengikuti batas 0,7 dan 0,75', () {
      expect(ConfidenceLevel.fromProbability(0.95), ConfidenceLevel.high);
      expect(ConfidenceLevel.fromProbability(0.75), ConfidenceLevel.high);
      expect(ConfidenceLevel.fromProbability(0.72), ConfidenceLevel.medium);
      expect(ConfidenceLevel.fromProbability(0.70), ConfidenceLevel.medium);
      expect(ConfidenceLevel.fromProbability(0.6999), ConfidenceLevel.low);
      expect(ConfidenceLevel.fromProbability(0.0), ConfidenceLevel.low);
    });

    test('persentase kandidat memakai koma desimal', () {
      const FloraPrediction prediction = FloraPrediction(
        index: 3,
        label: 'Aquilaria malaccensis',
        probability: 0.99021,
        logit: 12.4,
      );
      expect(prediction.percentLabel, '99,0%');
    });
  });
}
