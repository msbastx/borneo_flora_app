import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Menyiapkan salinan citra yang aman dan cukup kecil untuk dikirim ke server.
///
/// Foto galeri sering membawa metadata EXIF, termasuk koordinat GPS asli.
/// Bila metadata itu ikut terkirim, pembulatan koordinat pada laporan temuan
/// endemik menjadi sia-sia. Karena itu setiap citra laporan:
///
/// 1. diputar sesuai tag orientasi EXIF, agar kurator melihat foto tegak;
/// 2. diperkecil sampai sisi terpanjang paling besar [maxSide] piksel;
/// 3. dikodekan ulang sebagai JPEG tanpa EXIF sama sekali.
///
/// Server menolak berkas di atas [maxBytes] (`_MAX_MOBILE_IMAGE_BYTES`,
/// 5 MB). Bila hasil pertama masih terlalu besar, kualitas diturunkan
/// bertahap. Bila tetap terlalu besar, [UploadImageTooLarge] dilempar agar
/// laporan tidak masuk antrean lalu gagal berulang kali dengan HTTP 413.
abstract final class UploadImagePreparer {
  static const int maxSide = 2048;
  static const int maxBytes = 5 * 1024 * 1024;
  static const List<int> qualities = [85, 75, 65];

  /// Throws [FormatException] bila [bytes] bukan citra yang dapat dibaca.
  static Uint8List prepareJpeg(Uint8List bytes) {
    img.Image? decoded;
    try {
      decoded = img.decodeImage(bytes);
    } on Object {
      // Bytes acak bisa membuat dekoder melempar RangeError, bukan null.
      decoded = null;
    }
    if (decoded == null) {
      throw const FormatException('Citra tidak dapat dibaca.');
    }
    img.Image image = img.bakeOrientation(decoded);
    final int longest =
        image.width > image.height ? image.width : image.height;
    if (longest > maxSide) {
      image = image.width >= image.height
          ? img.copyResize(image,
              width: maxSide, interpolation: img.Interpolation.average)
          : img.copyResize(image,
              height: maxSide, interpolation: img.Interpolation.average);
    }
    // Buang seluruh EXIF (GPS, model kamera, waktu) dan kanal alfa.
    image.exif = img.ExifData();
    if (image.numChannels == 4) {
      image = image.convert(numChannels: 3);
    }

    for (final int quality in qualities) {
      final Uint8List out = img.encodeJpg(image, quality: quality);
      if (out.lengthInBytes <= maxBytes) return out;
    }
    throw const UploadImageTooLarge();
  }
}

class UploadImageTooLarge implements Exception {
  const UploadImageTooLarge();

  @override
  String toString() =>
      'Ukuran citra tetap di atas 5 MB setelah diperkecil. Pilih foto lain.';
}
