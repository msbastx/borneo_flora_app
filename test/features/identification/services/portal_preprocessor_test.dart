// Checks that the app prepares images exactly like the portal
// (Pillow 12.1.1 + torchvision). Expected values were produced with
// `Image.open(f).convert('RGB').resize((224, 224), Image.BILINEAR)`.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kalimantanbio_mobile/features/identification/services/jpeg_coefficients.dart';
import 'package:kalimantanbio_mobile/features/identification/services/pil_bilinear.dart';
import 'package:kalimantanbio_mobile/features/identification/services/portal_preprocessor.dart';

/// Same synthetic pattern as the Python script that made the expectations.
Uint8List pattern(int w, int h) {
  final Uint8List out = Uint8List(w * h * 3);
  int i = 0;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      out[i++] = (x * 3 + y) % 256;
      out[i++] = (x * y ~/ 7) % 256;
      out[i++] = (255 - x ~/ 2 + y ~/ 3) % 256;
    }
  }
  return out;
}

/// 32-bit FNV-1a, used to compare whole pixel buffers with Pillow.
int fnv1a(List<int> bytes) {
  int h = 0x811c9dc5;
  for (final int b in bytes) {
    h = ((h ^ b) * 0x01000193) & 0xffffffff;
  }
  return h;
}

int byteSum(List<int> bytes) => bytes.fold(0, (int a, int b) => a + b);

/// Decodes the PNG returned by [PortalPreprocessor.preparePng] to RGB bytes,
/// the way pytorch_lite reads it.
Uint8List pngToRgb(Uint8List png) {
  final img.Image d = img.decodePng(png)!;
  return d.getBytes(order: img.ChannelOrder.rgb);
}

const String progressiveJpegWithExifRotation =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAAAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wgARCAAvACEDASIAAhEBAxEB/8QAGQABAAMBAQAAAAAAAAAAAAAABgAEBQcI/8QAGAEAAwEBAAAAAAAAAAAAAAAABAUHAAP/2gAMAwEAAhADEAAAAfPOqYZ3DlLlnTbsMqIIEbxpaZQwURptUVVmV0ogge8zqTrCFOEPSAvQzEV+IJSUv//EAB0QAAIDAQADAQAAAAAAAAAAAAADAgQTAQUSIyH/2gAIAQEAAQUCrM1jGBFZFJiVp5yVz2FrFpMRXDx8v1SxSTERwRAo/WKEmJX4V4FH5yrL9jAq8KsSqs8UYn//xAAdEQABAwUBAAAAAAAAAAAAAAAAAQITAxESITEE/9oACAEDAQE/AVpxrrhSqWJhzcksK/BbKTD9Hr5khMf/xAArEQAABAIIBQUAAAAAAAAAAAAAAQIDBAURExQxQVFhcQYSFSEiI7HR4fD/2gAIAQIBAT8BkE66nDcjh+oi/XI/nXcg67QK8QsxclcSmJbwvLMsv2PcFHNxTKX2TpSoV4jDoHD09sr1hePxXdor799zFeP/xAAfEAABAgYDAAAAAAAAAAAAAAABICEAEUFhgaECEBL/2gAIAQEABj8CvVM9Qzp8HCr1SDqBJ0jgcdf/xAAeEAADAAEEAwAAAAAAAAAAAAAAARExIUFRcRBhkf/aAAgBAQABPyHW3JwWxbx22OoxaVresiUTZJyj0lNjqXhpKO/HJc9R1KwpBptycEik0OpeGIpYm1vUotGhOUdDAYSkMtRfjnx//9oADAMBAAIAAwAAABC8MIdwDBnH/8QAGhEAAgMBAQAAAAAAAAAAAAAAAAEQMXEhQf/aAAgBAwEBPxDp2Qti2uMZYjcXXqV4bP/EAB8RAQACAgICAwAAAAAAAAAAAAERMQAhQXFRwRBhgf/aAAgBAgEBPxAOFR9XtqDRYAPgds200kga1d8SMAhIZBlEj6fCOksRHZnbNrGbcv2ceYrzEICTO2f/xAAfEAACAwABBQEAAAAAAAAAAAABEQAhMRAgQVFhcYH/2gAIAQEAAT8QAInZAgWK30JUqOVShwhXdmIKFP44eocIwf2MUUOUBaIxAC0WOypUcuE5HaIHyBAAGSt9DohQ7E8IhEUID+OHqJwjB4HyM5gsRA2gxAC0WOxPAn//2Q==';
const String baselineJpeg422WithRestarts =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAJABEDASEAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/90ABAAC/9oADAMBAAIRAxEAPwDxuylFxHk43j7wA6VfjjzX6/gsWsXhYV/5lr69d+zuYwjyysS+VRWvMdFz/9DxXSf+Wn4f1rbjr9N4f/5FdL/t7/0pkS+Nk9FeoWf/2Q==';

void main() {
  group('Resize bilinear seperti Pillow', () {
    test('37x29 ke 7x5 sama persis dengan Pillow', () {
      final Uint8List out = PilBilinear.resizeRgb(
        pattern(37, 29),
        37,
        29,
        7,
        5,
      );
      expect(
        out.toList(),
        equals(<int>[
          11,
          1,
          201,
          25,
          3,
          252,
          41,
          5,
          250,
          57,
          7,
          247,
          73,
          10,
          245,
          89,
          12,
          242,
          103,
          14,
          240,
          16,
          3,
          66,
          30,
          8,
          221,
          46,
          15,
          251,
          62,
          21,
          248,
          78,
          27,
          246,
          94,
          33,
          243,
          108,
          39,
          241,
          22,
          5,
          5,
          36,
          15,
          102,
          52,
          25,
          241,
          68,
          36,
          250,
          84,
          47,
          248,
          100,
          57,
          245,
          114,
          67,
          243,
          28,
          7,
          4,
          42,
          21,
          13,
          58,
          35,
          151,
          74,
          51,
          249,
          90,
          66,
          250,
          106,
          80,
          247,
          120,
          94,
          245,
          33,
          9,
          6,
          47,
          26,
          4,
          63,
          45,
          36,
          79,
          64,
          208,
          95,
          83,
          252,
          111,
          102,
          249,
          125,
          119,
          247,
        ]),
      );
    });

    test('417x301 ke 224x224 sama persis dengan Pillow', () {
      final Uint8List out = PilBilinear.resizeRgb(
        pattern(417, 301),
        417,
        301,
        224,
        224,
      );
      expect(fnv1a(out), 3897655798);
      expect(byteSum(out), 19674035);
    });

    test('ukuran yang sudah 224x224 tidak diubah', () {
      final Uint8List src = pattern(224, 224);
      expect(PilBilinear.resizeRgb(src, 224, 224, 224, 224), equals(src));
    });
  });

  group('Decode JPEG seperti Pillow (libjpeg-turbo)', () {
    test('JPEG progresif 4:2:0 dengan EXIF orientasi 6 tidak diputar', () {
      final RgbImage d = PortalPreprocessor.decodeLikePillow(
        base64Decode(progressiveJpegWithExifRotation),
      );
      expect(d.width, 33);
      expect(d.height, 47);
      expect(fnv1a(d.rgb), 3474472544);
      expect(d.rgb.sublist(0, 3), equals(<int>[4, 0, 253]));
      final int last = (46 * 33 + 32) * 3;
      expect(d.rgb.sublist(last, last + 3), equals(<int>[142, 208, 255]));
    });

    test('JPEG baseline 4:2:2 dengan restart marker', () {
      final Uint8List bytes = base64Decode(baselineJpeg422WithRestarts);
      expect(JpegCoefficientReader.read(bytes), isNotNull);
      final RgbImage d = PortalPreprocessor.decodeLikePillow(bytes);
      expect(d.width, 17);
      expect(d.height, 9);
      expect(fnv1a(d.rgb), 3214443729);
      final int p = (4 * 17 + 8) * 3;
      expect(d.rgb.sublist(p, p + 3), equals(<int>[25, 6, 245]));
    });

    test('segmen EXIF dibuang tanpa mengubah piksel', () {
      final Uint8List bytes = base64Decode(progressiveJpegWithExifRotation);
      final Uint8List stripped = PilBilinear.stripJpegExif(bytes);
      expect(stripped.length, lessThan(bytes.length));
      expect(
        img.decodeJpgExif(stripped)?.imageIfd.hasOrientation ?? false,
        isFalse,
      );
      expect(
        fnv1a(PortalPreprocessor.decodeLikePillow(stripped).rgb),
        3474472544,
      );
    });
  });

  group('Alur lengkap PortalPreprocessor.preparePng', () {
    test('PNG RGB menghasilkan piksel yang sama dengan portal', () {
      final img.Image src = img.Image.fromBytes(
        width: 417,
        height: 301,
        bytes: pattern(417, 301).buffer,
        numChannels: 3,
        order: img.ChannelOrder.rgb,
      );
      final Uint8List rgb = pngToRgb(
        PortalPreprocessor.preparePng(img.encodePng(src)),
      );
      expect(rgb.length, 224 * 224 * 3);
      expect(fnv1a(rgb), 3897655798);
    });

    test('PNG RGBA: alpha dibuang seperti convert("RGB")', () {
      final Uint8List rgb3 = pattern(417, 301);
      final Uint8List rgba = Uint8List(417 * 301 * 4);
      for (int i = 0, j = 0, x = 0; i < rgb3.length; i += 3, j += 4) {
        rgba[j] = rgb3[i];
        rgba[j + 1] = rgb3[i + 1];
        rgba[j + 2] = rgb3[i + 2];
        rgba[j + 3] = x % 256;
        x = (x + 1) % 417;
      }
      final img.Image src = img.Image.fromBytes(
        width: 417,
        height: 301,
        bytes: rgba.buffer,
        numChannels: 4,
      );
      final Uint8List rgb = pngToRgb(
        PortalPreprocessor.preparePng(img.encodePng(src)),
      );
      expect(fnv1a(rgb), 3897655798);
    });

    test('PNG abu-abu: nilai disalin ke tiga kanal', () {
      final Uint8List rgb3 = pattern(417, 301);
      final Uint8List grey = Uint8List(417 * 301);
      for (int i = 0; i < grey.length; i++) {
        grey[i] = rgb3[i * 3];
      }
      final img.Image src = img.Image.fromBytes(
        width: 417,
        height: 301,
        bytes: grey.buffer,
        numChannels: 1,
      );
      final Uint8List rgb = pngToRgb(
        PortalPreprocessor.preparePng(img.encodePng(src)),
      );
      expect(fnv1a(rgb), 855525557);
      expect(byteSum(rgb), 19208262);
    });

    test('foto JPEG 2048x2048 (ikon aplikasi) sama persis dengan portal', () {
      final Uint8List bytes = File(
        'test/fixtures/portal_preprocessor_2048.jpeg',
      ).readAsBytesSync();
      final Uint8List rgb = pngToRgb(PortalPreprocessor.preparePng(bytes));
      expect(fnv1a(rgb), 2973120711);
      expect(byteSum(rgb), 29417438);
    });

    test('berkas yang bukan gambar ditolak', () {
      expect(
        () => PortalPreprocessor.preparePng(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
    });
  });
}
