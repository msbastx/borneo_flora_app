import 'dart:typed_data';

/// Pure Dart port of the two Pillow steps the portal runs before inference.
///
/// Kept free of Flutter and package:image so it can be verified byte for byte
/// against Pillow with plain `dart test`.
abstract final class PilBilinear {
  /// Fixed-point precision Pillow uses for 8-bit images (`PRECISION_BITS`).
  static const int _precisionBits = 32 - 8 - 2;

  /// Pillow `Image.resize(size, Image.BILINEAR)` on packed 8-bit RGB pixels,
  /// which is what `torchvision.transforms.Resize((h, w))` calls for a PIL
  /// image. Ported from Pillow `src/libImaging/Resample.c`
  /// (`precompute_coeffs`, `normalize_coeffs_8bpc`, `ImagingResampleHorizontal_8bpc`,
  /// `ImagingResampleVertical_8bpc`), including the horizontal-then-vertical
  /// pass order and the skipped pass when one side keeps its size.
  static Uint8List resizeRgb(
    Uint8List rgb,
    int inW,
    int inH,
    int outW,
    int outH,
  ) {
    if (rgb.length != inW * inH * 3) {
      throw ArgumentError(
        'Expected ${inW * inH * 3} RGB bytes, got ${rgb.length}',
      );
    }
    final _Coefficients horiz = _Coefficients.compute(inW, outW);
    final _Coefficients vert = _Coefficients.compute(inH, outH);
    final bool needHorizontal = outW != inW;
    final bool needVertical = outH != inH;

    Uint8List src = rgb;
    int srcW = inW;
    List<int> vertMin = vert.min;

    if (needHorizontal) {
      // Only the source rows the vertical pass will read are resampled.
      final int yFirst = vert.min.first;
      final int yLast = vert.min.last + vert.count.last;
      final int rows = yLast - yFirst;
      final Uint8List tmp = Uint8List(rows * outW * 3);
      for (int yy = 0; yy < rows; yy++) {
        final int rowStart = (yy + yFirst) * inW * 3;
        for (int xx = 0; xx < outW; xx++) {
          final int xmin = horiz.min[xx];
          final int n = horiz.count[xx];
          final int kOff = xx * horiz.kSize;
          int s0 = 1 << (_precisionBits - 1);
          int s1 = s0;
          int s2 = s0;
          for (int x = 0; x < n; x++) {
            final int k = horiz.weights[kOff + x];
            final int p = rowStart + (x + xmin) * 3;
            s0 += src[p] * k;
            s1 += src[p + 1] * k;
            s2 += src[p + 2] * k;
          }
          final int o = (yy * outW + xx) * 3;
          tmp[o] = _clip8(s0);
          tmp[o + 1] = _clip8(s1);
          tmp[o + 2] = _clip8(s2);
        }
      }
      vertMin = [for (final int m in vert.min) m - yFirst];
      src = tmp;
      srcW = outW;
    }

    if (!needVertical) {
      return needHorizontal ? src : Uint8List.fromList(src);
    }

    final Uint8List out = Uint8List(outH * outW * 3);
    for (int yy = 0; yy < outH; yy++) {
      final int ymin = vertMin[yy];
      final int n = vert.count[yy];
      final int kOff = yy * vert.kSize;
      for (int xx = 0; xx < outW; xx++) {
        int s0 = 1 << (_precisionBits - 1);
        int s1 = s0;
        int s2 = s0;
        for (int y = 0; y < n; y++) {
          final int k = vert.weights[kOff + y];
          final int p = ((y + ymin) * srcW + xx) * 3;
          s0 += src[p] * k;
          s1 += src[p + 1] * k;
          s2 += src[p + 2] * k;
        }
        final int o = (yy * outW + xx) * 3;
        out[o] = _clip8(s0);
        out[o + 1] = _clip8(s1);
        out[o + 2] = _clip8(s2);
      }
    }
    return out;
  }

  /// Returns [jpeg] without its EXIF (APP1 "Exif") segments.
  ///
  /// Pillow's `Image.open` ignores the EXIF orientation tag, but the Dart JPEG
  /// decoder in package:image rotates the pixels by it. Removing the segment
  /// before decoding gives the same pixel grid as the portal. Pixel data is
  /// untouched. Non-JPEG input is returned as is.
  static Uint8List stripJpegExif(Uint8List jpeg) {
    if (jpeg.length < 4 || jpeg[0] != 0xFF || jpeg[1] != 0xD8) return jpeg;
    final BytesBuilder out = BytesBuilder(copy: false)..add(jpeg.sublist(0, 2));
    int i = 2;
    bool removed = false;
    while (i + 4 <= jpeg.length) {
      if (jpeg[i] != 0xFF) return jpeg; // Unexpected layout: leave untouched.
      int markerAt = i;
      while (markerAt + 1 < jpeg.length && jpeg[markerAt + 1] == 0xFF) {
        markerAt++; // Fill bytes before a marker.
      }
      if (markerAt + 3 >= jpeg.length) return jpeg;
      final int marker = jpeg[markerAt + 1];
      // Start of scan or end of image: the rest is entropy-coded data.
      if (marker == 0xDA || marker == 0xD9) break;
      final int length = (jpeg[markerAt + 2] << 8) | jpeg[markerAt + 3];
      final int end = markerAt + 2 + length;
      if (length < 2 || end > jpeg.length) return jpeg;
      final bool isExif =
          marker == 0xE1 &&
          length >= 8 &&
          jpeg[markerAt + 4] == 0x45 && // E
          jpeg[markerAt + 5] == 0x78 && // x
          jpeg[markerAt + 6] == 0x69 && // i
          jpeg[markerAt + 7] == 0x66 && // f
          jpeg[markerAt + 8] == 0x00 &&
          jpeg[markerAt + 9] == 0x00;
      if (isExif) {
        removed = true;
      } else {
        out.add(Uint8List.sublistView(jpeg, i, end));
      }
      i = end;
    }
    if (!removed) return jpeg;
    out.add(Uint8List.sublistView(jpeg, i));
    return out.takeBytes();
  }

  static int _clip8(int value) {
    if (value >= (1 << _precisionBits << 8)) return 255;
    if (value <= 0) return 0;
    return value >> _precisionBits;
  }
}

/// Resampling weights for one axis with the bilinear (triangle) filter.
class _Coefficients {
  _Coefficients(this.kSize, this.min, this.count, this.weights);

  final int kSize;
  final List<int> min;
  final List<int> count;
  final Int64List weights;

  static _Coefficients compute(int inSize, int outSize) {
    const int precisionBits = 32 - 8 - 2;
    const double filterSupport = 1.0;
    final double scale = inSize / outSize;
    final double filterScale = scale < 1.0 ? 1.0 : scale;
    final double support = filterSupport * filterScale;
    final int kSize = support.ceil() * 2 + 1;
    final List<int> mins = List<int>.filled(outSize, 0);
    final List<int> counts = List<int>.filled(outSize, 0);
    final Int64List weights = Int64List(outSize * kSize);
    final List<double> k = List<double>.filled(kSize, 0);
    final double ss = 1.0 / filterScale;

    for (int xx = 0; xx < outSize; xx++) {
      final double center = (xx + 0.5) * scale;
      // C casts truncate toward zero, as does toInt().
      int xmin = (center - support + 0.5).toInt();
      if (xmin < 0) xmin = 0;
      int xmax = (center + support + 0.5).toInt();
      if (xmax > inSize) xmax = inSize;
      xmax -= xmin;

      double ww = 0.0;
      for (int x = 0; x < xmax; x++) {
        double t = (x + xmin - center + 0.5) * ss;
        if (t < 0) t = -t;
        final double w = t < 1.0 ? 1.0 - t : 0.0;
        k[x] = w;
        ww += w;
      }
      for (int x = 0; x < xmax; x++) {
        final double v = ww != 0.0 ? k[x] / ww : k[x];
        weights[xx * kSize + x] = v < 0
            ? (-0.5 + v * (1 << precisionBits)).toInt()
            : (0.5 + v * (1 << precisionBits)).toInt();
      }
      mins[xx] = xmin;
      counts[xx] = xmax;
    }
    return _Coefficients(kSize, mins, counts, weights);
  }
}
