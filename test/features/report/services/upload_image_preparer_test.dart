// Unit tests for the upload copy: EXIF (including GPS) is removed, the
// orientation tag is applied to the pixels, and the size limit is kept.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kalimantanbio_mobile/features/report/services/upload_image_preparer.dart';

Uint8List _jpegWithExif({required int width, required int height}) {
  final img.Image src = img.Image(width: width, height: height);
  img.fill(src, color: img.ColorRgb8(40, 120, 60));
  src.exif.imageIfd.orientation = 6; // diputar 90 derajat searah jarum jam
  src.exif.gpsIfd.gpsLatitudeRef = 'S';
  return img.encodeJpg(src, quality: 90);
}

void main() {
  group('UploadImagePreparer', () {
    test('citra uji memang membawa EXIF GPS sebelum disiapkan', () {
      // Dekoder JPEG paket image langsung menerapkan tag orientasi, jadi yang
      // diperiksa di sini hanya GPS.
      final img.Image? decoded =
          img.decodeJpg(_jpegWithExif(width: 64, height: 32));
      expect(decoded!.exif.gpsIfd.gpsLatitudeRef, isNotNull);
    });

    test('membuang EXIF dan memutar piksel sesuai orientasi', () {
      final Uint8List out =
          UploadImagePreparer.prepareJpeg(_jpegWithExif(width: 64, height: 32));
      final img.Image decoded = img.decodeJpg(out)!;
      expect(decoded.exif.isEmpty, isTrue);
      expect(decoded.exif.gpsIfd.gpsLatitudeRef, isNull);
      // Orientasi 6 sudah diterapkan: 64x32 menjadi 32x64.
      expect(decoded.width, 32);
      expect(decoded.height, 64);
    });

    test('sisi terpanjang dibatasi 2048 piksel', () {
      final Uint8List out = UploadImagePreparer.prepareJpeg(
        _jpegWithExif(width: 3000, height: 1000),
      );
      final img.Image decoded = img.decodeJpg(out)!;
      expect(decoded.height, UploadImagePreparer.maxSide);
      expect(decoded.width, lessThan(UploadImagePreparer.maxSide));
      expect(out.lengthInBytes, lessThanOrEqualTo(UploadImagePreparer.maxBytes));
    });

    test('bukan citra ditolak dengan FormatException', () {
      expect(
        () => UploadImagePreparer.prepareJpeg(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
    });
  });
}
