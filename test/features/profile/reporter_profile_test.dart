// Unit tests for ReporterProfile validation and normalization.

import 'package:flutter_test/flutter_test.dart';

import 'package:kalimantanbio_mobile/features/profile/reporter_profile.dart';

void main() {
  group('ReporterProfile', () {
    test('validasi nama dan email', () {
      expect(ReporterProfile.validateName(''), isNotNull);
      expect(ReporterProfile.validateName('Siti'), isNull);
      expect(ReporterProfile.validateName('x' * 121), isNotNull);
      expect(ReporterProfile.validateEmail(''), isNull);
      expect(ReporterProfile.validateEmail('siti@example.com'), isNull);
      expect(ReporterProfile.validateEmail('siti@'), isNotNull);
      expect(ReporterProfile.validateEmail('siti example.com'), isNotNull);
    });

    test('validasi dan normalisasi nomor telepon', () {
      expect(ReporterProfile.validatePhone(''), isNull);
      expect(ReporterProfile.validatePhone('0812-3456-7890'), isNull);
      expect(ReporterProfile.validatePhone('+62 812 3456 7890'), isNull);
      expect(ReporterProfile.validatePhone('12345'), isNotNull);
      expect(ReporterProfile.validatePhone('0812abc'), isNotNull);
      expect(ReporterProfile.normalizePhone('+62 (812) 3456-7890'), '+6281234567890');
    });

    test('normalisasi spasi dan huruf email', () {
      final p = const ReporterProfile(name: '  Siti   Aminah ', email: ' Siti@Example.COM ')
          .normalized();
      expect(p.name, 'Siti Aminah');
      expect(p.email, 'siti@example.com');
    });
  });

  group('ReporterProfile bawaan', () {
    test('profil kosong dikenali sebagai kosong', () {
      expect(const ReporterProfile().isEmpty, isTrue);
      expect(const ReporterProfile(name: 'Siti').isEmpty, isFalse);
    });

    test('normalisasi tidak mengubah izin kirim otomatis', () {
      final p = const ReporterProfile(name: 'Siti', datasetConsent: false).normalized();
      expect(p.datasetConsent, isFalse);
    });
  });
}
