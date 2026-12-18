import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';

import '../../../core/storage/app_prefs.dart';

/// Menyimpan foto hasil kamera identifikasi ke galeri HP, di album sendiri.
class GallerySaver {
  GallerySaver._();

  static const String album = 'KalimantanBio';

  /// Tidak pernah melempar galat: kegagalan menyimpan tidak boleh
  /// menghentikan identifikasi. Mengembalikan true bila tersimpan.
  static Future<bool> saveIfEnabled(String path) async {
    try {
      if (!await AppPrefs.saveCaptureToGallery()) return false;
      if (!await Gal.hasAccess(toAlbum: true)) {
        if (!await Gal.requestAccess(toAlbum: true)) return false;
      }
      await Gal.putImage(path, album: album);
      return true;
    } catch (e) {
      debugPrint('[GallerySaver] Foto tidak tersimpan ke galeri: $e');
      return false;
    }
  }
}
