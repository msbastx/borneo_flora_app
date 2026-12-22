import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'jpeg_coefficients.dart';
import 'libjpeg_compat.dart';
import 'pil_bilinear.dart';

/// Prepares a photo the same way as the portal identifier
/// (`apps/identifier/services.py`), which is also the pipeline used in
/// training:
///
/// 1. `Image.open(path).convert('RGB')`: Pillow decodes JPEG with
///    libjpeg-turbo ([JpegCoefficientReader] and [LibjpegCompat]), ignores
///    the EXIF orientation tag and drops any alpha channel.
/// 2. `transforms.Resize((224, 224))`: Pillow BILINEAR with antialiasing
///    ([PilBilinear.resizeRgb]).
///
/// Steps 3 and 4 (`ToTensor` and ImageNet `Normalize`) stay in pytorch_lite,
/// which divides by 255 and uses the same mean and std. The output is a
/// lossless PNG that already has the model size, so pytorch_lite decodes it
/// unchanged and its own resize step returns an identical copy.
abstract final class PortalPreprocessor {
  /// Full pipeline: original file bytes in, [size] x [size] PNG bytes out.
  ///
  /// Throws [FormatException] when the bytes are not a decodable image.
  static Uint8List preparePng(Uint8List bytes, {int size = 224}) {
    final RgbImage src = decodeLikePillow(bytes);
    final Uint8List resized = PilBilinear.resizeRgb(
      src.rgb,
      src.width,
      src.height,
      size,
      size,
    );
    final img.Image out = img.Image.fromBytes(
      width: size,
      height: size,
      bytes: resized.buffer,
      numChannels: 3,
      order: img.ChannelOrder.rgb,
    );
    return img.encodePng(out, level: 1);
  }

  /// Decodes [bytes] to packed RGB like Pillow `Image.open(...).convert('RGB')`.
  static RgbImage decodeLikePillow(Uint8List bytes) {
    final bool isJpeg =
        bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8;
    if (isJpeg) {
      final RgbImage? jpeg = _decodeJpeg(bytes);
      if (jpeg != null) return jpeg;
    }
    // PNG and other lossless formats give the same pixels as Pillow here.
    // Rare JPEG layouts (CMYK, 12-bit, arithmetic coding) also land here,
    // without EXIF so that no rotation is applied, but are not bit-exact.
    img.Image? decoded;
    try {
      decoded = img.decodeImage(PilBilinear.stripJpegExif(bytes));
    } on Object {
      decoded = null; // package:image can throw on truncated input.
    }
    if (decoded == null) {
      throw const FormatException('Unable to decode image bytes');
    }
    return RgbImage(decoded.width, decoded.height, rgbBytes(decoded));
  }

  static RgbImage? _decodeJpeg(Uint8List bytes) {
    final JpegCoefficients? jpeg = JpegCoefficientReader.read(bytes);
    if (jpeg == null) return null;
    final Uint8List? rgb = LibjpegCompat.decodeRgb(
      width: jpeg.width,
      height: jpeg.height,
      planes: [
        for (final JpegCoefficientPlane p in jpeg.planes)
          JpegPlaneInput(
            id: p.id,
            hSamples: p.hSamples,
            vSamples: p.vSamples,
            blocks: p.blocks,
            quantTable: p.quantTable!,
          ),
      ],
      fileBytes: bytes,
    );
    return rgb == null ? null : RgbImage(jpeg.width, jpeg.height, rgb);
  }

  /// Pixels as tightly packed 8-bit RGB, like Pillow's `convert('RGB')`:
  /// grey values are copied to all three channels and alpha is dropped
  /// without blending.
  static Uint8List rgbBytes(img.Image image) {
    final int w = image.width;
    final int h = image.height;
    final Uint8List out = Uint8List(w * h * 3);
    final bool grey = !image.hasPalette && image.numChannels <= 2;
    final bool eightBit = image.format == img.Format.uint8 || image.hasPalette;
    int i = 0;
    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final img.Pixel p = image.getPixel(x, y);
        final int r = _to8(p.r, p.rNormalized, eightBit);
        out[i++] = r;
        out[i++] = grey ? r : _to8(p.g, p.gNormalized, eightBit);
        out[i++] = grey ? r : _to8(p.b, p.bNormalized, eightBit);
      }
    }
    return out;
  }

  static int _to8(num value, num normalized, bool eightBit) => eightBit
      ? value.toInt()
      : (normalized * 255).round().clamp(0, 255).toInt();
}

/// Packed 8-bit RGB pixels.
class RgbImage {
  const RgbImage(this.width, this.height, this.rgb);
  final int width;
  final int height;
  final Uint8List rgb;
}
