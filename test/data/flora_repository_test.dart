// Unit tests for FloraRepository, the offline catalog built from the bundled
// species_labels.json.

import 'package:flutter_test/flutter_test.dart';
import 'package:kalimantanbio_mobile/data/flora_repository.dart';
import 'package:kalimantanbio_mobile/features/identification/identification_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FloraRepository.ensureLoadedFromAssets', () {
    test('memuat seluruh kelas model sebagai katalog offline', () async {
      final FloraRepository repo = FloraRepository();
      await repo.ensureLoadedFromAssets();
      expect(repo.all.length, IdentificationConfig.classCount);
      expect(repo.all.first.index, '01');
      expect(repo.all.last.index, '75');
    });

    test('label model dengan famili atau pemerian tetap ditemukan', () async {
      final FloraRepository repo = FloraRepository();
      await repo.ensureLoadedFromAssets();
      expect(repo.findByScientificName('Durio dulcis Bombacaceae'), isNotNull);
      expect(repo.findByScientificName('Eusideroxylon zwageri Teijsm. & Binn'), isNotNull);
      expect(repo.findByScientificName('Rosa hybrida'), isNull);
    });

    test('data lokal tanpa is_verified tidak dianggap terverifikasi', () async {
      final FloraRepository repo = FloraRepository();
      await repo.ensureLoadedFromAssets();
      expect(repo.all.every((item) => !item.isVerified), isTrue);
      expect(repo.all.every((item) => !item.isEndemic), isTrue);
    });
  });
}
