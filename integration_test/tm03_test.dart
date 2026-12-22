// Records the top score of every demo photo for TM-03 (acceptance threshold).
// Photos are copied by tool/uji_foto_demo.ps1 into app_flutter/tm03/<group>/.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:untitled/features/identification/identification_config.dart';
import 'package:untitled/features/identification/services/flora_classifier.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('TM-03 top score of demo photos', (WidgetTester tester) async {
    final Directory docs = await getApplicationDocumentsDirectory();
    final Directory dir = Directory(p.join(docs.path, 'tm03'));
    final List<File> photos = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((File f) => RegExp(r'\.(jpe?g|png)$', caseSensitive: false).hasMatch(f.path))
        .toList()
      ..sort((File a, File b) => a.path.compareTo(b.path));
    expect(photos, isNotEmpty, reason: 'No demo photos found in ${dir.path}');

    final FloraClassifier classifier = FloraClassifier();
    await classifier.load();
    final double accept = IdentificationConfig.acceptanceThreshold;
    final double candidate = IdentificationConfig.confidenceThreshold;
    debugPrint('TM03META|accept=$accept|candidate=$candidate|count=${photos.length}');

    for (final File photo in photos) {
      final top = (await classifier.classify(photo, topK: 1)).first;
      final String status = top.probability >= accept
          ? 'diterima'
          : (top.probability >= candidate ? 'kandidat' : 'ditolak');
      final String name = p.relative(photo.path, from: dir.path).replaceAll('\\', '/');
      debugPrint(
        'TM03|$name|${top.index}|${top.label}|'
        '${top.probability.toStringAsFixed(4)}|$status',
      );
    }
  });
}
