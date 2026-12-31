// Unit tests for the formatting helpers, UUID generator, day labels and scientific names.

import 'package:flutter_test/flutter_test.dart';

import 'package:kalimantanbio_mobile/core/utils/date_label.dart';
import 'package:kalimantanbio_mobile/core/utils/format.dart';
import 'package:kalimantanbio_mobile/core/utils/scientific_name.dart';
import 'package:kalimantanbio_mobile/core/utils/uuid_v4.dart';

void main() {
  group('format', () {
    test('ukuran berkas memakai koma desimal', () {
      expect(formatFileSize(2202009), '2,1 MB');
    });
    test('persen memakai koma desimal', () {
      expect(formatPercent(0.182), '18,2%');
    });
    test('koordinat 4 desimal', () {
      expect(formatCoordinates(-1.1023, 116.8412), '-1.1023, 116.8412');
    });
    test('ekstensi berkas', () {
      expect(fileExtensionLabel('/data/foto.jpg'), 'JPG');
    });
  });

  group('generateUuidV4', () {
    test('berformat UUID versi 4', () {
      final re = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      for (var i = 0; i < 50; i++) {
        expect(generateUuidV4(), matches(re));
      }
    });
  });

  group('format tambahan', () {
    test('ukuran berkas kecil memakai KB dan B', () {
      expect(formatFileSize(2048), '2 KB');
      expect(formatFileSize(512), '512 B');
    });
    test('jumlah digit desimal bisa diatur', () {
      expect(formatDecimal(98.456, digits: 2), '98,46');
      expect(formatPercent(0.7, digits: 0), '70%');
    });
    test('berkas tanpa ekstensi diberi label FILE', () {
      expect(fileExtensionLabel('/data/foto'), 'FILE');
      expect(fileExtensionLabel('/data/foto.'), 'FILE');
    });
  });

  group('formatDayLabel', () {
    final DateTime now = DateTime(2026, 12, 22, 10);
    test('hari ini dan kemarin', () {
      expect(formatDayLabel(DateTime(2026, 12, 22, 8), now: now), 'HARI INI');
      expect(formatDayLabel(DateTime(2026, 12, 21, 23), now: now), 'KEMARIN');
    });
    test('tanggal lain memakai nama bulan Indonesia', () {
      expect(formatDayLabel(DateTime(2026, 10, 18), now: now), '18 OKT 2026');
      expect(formatDayLabel(DateTime(2026, 5, 1), now: now), '1 MEI 2026');
    });
  });

  group('ScientificName.parse', () {
    test('memisahkan genus, epitet, famili, dan pemerian', () {
      final n = ScientificName.parse('Durio dulcis Bombacaceae');
      expect(n.genus, 'Durio');
      expect(n.epithet, 'dulcis');
      expect(n.family, 'Bombacaceae');
      expect(n.binomial, 'Durio dulcis');
      final m = ScientificName.parse('Eusideroxylon zwageri Teijsm. & Binn');
      expect(m.author, 'Teijsm. & Binn');
    });
    test('label sp. dan huruf besar dinormalkan', () {
      expect(ScientificName.parse('Dillenia sp').binomial, 'Dillenia sp.');
      expect(ScientificName.parse('shorea HOPEIFOLIA').key, 'shorea hopeifolia');
    });
    test('label model dan nama katalog menghasilkan kunci yang sama', () {
      expect(
        ScientificName.parse('Aquilaria beccariana Thymelaeaceae').key,
        ScientificName.parse('Aquilaria beccariana').key,
      );
    });
  });
}
