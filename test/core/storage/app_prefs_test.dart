// Unit tests for AppPrefs, the light local settings stored with
// shared_preferences. A mock store replaces the real device storage.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kalimantanbio_mobile/core/storage/app_prefs.dart';
import 'package:kalimantanbio_mobile/features/profile/reporter_profile.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('AppPrefs panduan', () {
    test('panduan belum pernah dilihat pada pemasangan baru', () async {
      expect(await AppPrefs.hasSeenGuide(), isFalse);
    });

    test('pilihan jangan tampilkan lagi tersimpan dan bisa dibatalkan', () async {
      await AppPrefs.setGuideSeen(true);
      expect(await AppPrefs.hasSeenGuide(), isTrue);
      await AppPrefs.setGuideSeen(false);
      expect(await AppPrefs.hasSeenGuide(), isFalse);
    });
  });

  group('AppPrefs profil pelapor', () {
    test('izin kirim otomatis bawaannya mati', () async {
      expect((await AppPrefs.reporterProfile()).datasetConsent, isFalse);
      expect(await AppPrefs.hasAskedProfile(), isFalse);
    });

    test('profil disimpan dalam bentuk ternormalisasi', () async {
      await AppPrefs.saveReporterProfile(const ReporterProfile(
        name: '  Muhammad   Shadam ',
        email: ' Shadam@Contoh.ID ',
        phone: '0812-3456-7890',
        datasetConsent: true,
      ));
      final ReporterProfile p = await AppPrefs.reporterProfile();
      expect(p.name, 'Muhammad Shadam');
      expect(p.email, 'shadam@contoh.id');
      expect(p.phone, '081234567890');
      expect(p.datasetConsent, isTrue);
      expect(await AppPrefs.hasAskedProfile(), isTrue);
    });
  });

  group('AppPrefs kamera', () {
    test('foto kamera disimpan ke galeri secara bawaan', () async {
      expect(await AppPrefs.saveCaptureToGallery(), isTrue);
      await AppPrefs.setSaveCaptureToGallery(false);
      expect(await AppPrefs.saveCaptureToGallery(), isFalse);
    });

    test('resetAll menghapus semua pengaturan', () async {
      await AppPrefs.setGuideSeen(true);
      await AppPrefs.resetAll();
      expect(await AppPrefs.hasSeenGuide(), isFalse);
    });
  });
}
