// Checks that the bundled model and its label files stay aligned. A wrong
// order here would show the wrong species name for a correct prediction.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kalimantanbio_mobile/features/identification/identification_config.dart';

void main() {
  group('Aset model dan label', () {
    final List<String> classNames = File('assets/class_names.txt')
        .readAsLinesSync()
        .map((String line) => line.trim())
        .where((String line) => line.isNotEmpty)
        .toList();

    test('jumlah label di class_names.txt sama dengan jumlah kelas model', () {
      expect(classNames.length, IdentificationConfig.classCount);
    });

    test('species_labels.json berurutan ai_key 0 sampai 74 dan cocok dengan class_names.txt', () {
      final List<dynamic> labels =
          jsonDecode(File('assets/species_labels.json').readAsStringSync())
              as List<dynamic>;
      expect(labels.length, IdentificationConfig.classCount);
      for (int i = 0; i < labels.length; i++) {
        final Map<String, dynamic> entry = labels[i] as Map<String, dynamic>;
        expect(entry['ai_key'], i, reason: 'ai_key baris ke-$i');
        expect(entry['scientific_name'], classNames[i], reason: 'label ke-$i');
      }
    });

    test('berkas model .ptl tersedia di aset', () {
      final File model = File('assets/model_flora.ptl');
      expect(model.existsSync(), isTrue);
      // A Git LFS pointer is only a few hundred bytes, the real model is >100 MB.
      expect(model.lengthSync(), greaterThan(1024 * 1024));
    });
  });
}
