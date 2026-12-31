// Unit tests for the softmax step of FloraClassifier.

import 'package:flutter_test/flutter_test.dart';
import 'package:kalimantanbio_mobile/features/identification/services/flora_classifier.dart';

void main() {
  group('Softmax FloraClassifier', () {
    test('jumlah probabilitas selalu 1 dan urutan skor tetap', () {
      final List<double> p = FloraClassifier.softmax([2.0, 1.0, 0.1]);
      expect(p.reduce((a, b) => a + b), closeTo(1.0, 1e-9));
      expect(p[0], greaterThan(p[1]));
      expect(p[1], greaterThan(p[2]));
    });

    test('logit yang sama menghasilkan probabilitas yang sama', () {
      final List<double> p = FloraClassifier.softmax([3.0, 3.0, 3.0, 3.0]);
      for (final double value in p) {
        expect(value, closeTo(0.25, 1e-9));
      }
    });

    test('logit sangat besar tidak menghasilkan NaN atau tak hingga', () {
      final List<double> p = FloraClassifier.softmax([1000.0, 999.0, -1000.0]);
      expect(p.every((double v) => v.isFinite), isTrue);
      expect(p.reduce((a, b) => a + b), closeTo(1.0, 1e-9));
      expect(p[0], closeTo(0.7310585786, 1e-9));
    });
  });
}
