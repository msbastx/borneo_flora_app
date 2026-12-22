import 'dart:typed_data';
import 'jpeg_coefficients.dart' show JpegCoefficientReader;

/// One JPEG colour component, with its coefficients still in the DCT domain.
class JpegPlaneInput {
  const JpegPlaneInput({
    required this.id,
    required this.hSamples,
    required this.vSamples,
    required this.blocks,
    required this.quantTable,
  });

  /// Component identifier from the SOF marker.
  final int id;
  final int hSamples;
  final int vSamples;

  /// Quantised coefficients per 8x8 block, natural (not zigzag) order,
  /// indexed `[blockRow][blockCol]`.
  final List<List<Int32List>> blocks;

  /// Quantisation table in natural order.
  final List<int> quantTable;
}

/// Turns decoded JPEG coefficients into RGB pixels exactly as libjpeg-turbo
/// does with its default settings, which is what Pillow uses in
/// `Image.open(path).convert('RGB')` on the portal:
///
/// * `jidctint.c` accurate integer IDCT (`JDCT_ISLOW`),
/// * `jdsample.c` fancy (triangle) chroma upsampling, with the edge rows and
///   columns repeated as `jdmainct.c` does,
/// * `jdcolor.c` YCbCr to RGB tables.
///
/// Together with [JpegCoefficientReader] the result matches Pillow pixel for
/// pixel.
abstract final class LibjpegCompat {
  /// Returns packed RGB bytes, or null for layouts this port does not cover
  /// (the caller then falls back to the package decoder).
  static Uint8List? decodeRgb({
    required int width,
    required int height,
    required List<JpegPlaneInput> planes,
    required Uint8List fileBytes,
  }) {
    if (width <= 0 || height <= 0) return null;
    if (planes.length != 1 && planes.length != 3) return null;
    int maxH = 1;
    int maxV = 1;
    for (final JpegPlaneInput p in planes) {
      if (p.hSamples > maxH) maxH = p.hSamples;
      if (p.vSamples > maxV) maxV = p.vSamples;
    }
    for (final JpegPlaneInput p in planes) {
      if (p.hSamples < 1 || p.vSamples < 1) return null;
      if (maxH % p.hSamples != 0 || maxV % p.vSamples != 0) return null;
    }

    // IDCT every component at its own (downsampled) resolution.
    final List<_Plane> decoded = [];
    for (final JpegPlaneInput p in planes) {
      final int dw = _ceilDiv(width * p.hSamples, maxH);
      final int dh = _ceilDiv(height * p.vSamples, maxV);
      final int bw = _ceilDiv(dw, 8);
      final int bh = _ceilDiv(dh, 8);
      if (p.blocks.length < bh || p.blocks.isEmpty || p.blocks[0].length < bw) {
        return null;
      }
      final int stride = bw * 8;
      final Uint8List data = Uint8List(stride * bh * 8);
      final Int32List ws = Int32List(64);
      for (int by = 0; by < bh; by++) {
        for (int bx = 0; bx < bw; bx++) {
          _idctIslow(
            p.blocks[by][bx],
            p.quantTable,
            ws,
            data,
            by * 8 * stride + bx * 8,
            stride,
          );
        }
      }
      decoded.add(_Plane(data, stride, dw, dh, p.hSamples, p.vSamples));
    }

    final Uint8List out = Uint8List(width * height * 3);
    if (planes.length == 1) {
      final _Plane y = _upsample(decoded[0], maxH, maxV, width, height);
      for (int row = 0; row < height; row++) {
        final int src = row * y.stride;
        int o = row * width * 3;
        for (int x = 0; x < width; x++) {
          final int v = y.data[src + x];
          out[o++] = v;
          out[o++] = v;
          out[o++] = v;
        }
      }
      return out;
    }

    final List<_Plane> full = [
      for (final _Plane p in decoded) _upsample(p, maxH, maxV, width, height),
    ];
    final bool isYcc = _isYCbCr(fileBytes, planes);
    final _Plane c0 = full[0];
    final _Plane c1 = full[1];
    final _Plane c2 = full[2];
    for (int row = 0; row < height; row++) {
      final int s0 = row * c0.stride;
      final int s1 = row * c1.stride;
      final int s2 = row * c2.stride;
      int o = row * width * 3;
      for (int x = 0; x < width; x++) {
        final int a = c0.data[s0 + x];
        final int b = c1.data[s1 + x];
        final int c = c2.data[s2 + x];
        if (isYcc) {
          out[o++] = _limit(a + _crR[c]);
          out[o++] = _limit(a + ((_cbG[b] + _crG[c]) >> _scaleBits));
          out[o++] = _limit(a + _cbB[b]);
        } else {
          out[o++] = a;
          out[o++] = b;
          out[o++] = c;
        }
      }
    }
    return out;
  }

  static int _ceilDiv(int a, int b) => (a + b - 1) ~/ b;

  static int _limit(int v) => v < 0 ? 0 : (v > 255 ? 255 : v);

  // ---------------------------------------------------------------- colour

  static const int _scaleBits = 16;
  static const int _oneHalf = 1 << (_scaleBits - 1);
  static int _fix(double x) => (x * (1 << _scaleBits) + 0.5).toInt();

  static final Int32List _crR = _table(
    (x) => (_fix(1.40200) * x + _oneHalf) >> _scaleBits,
  );
  static final Int32List _cbB = _table(
    (x) => (_fix(1.77200) * x + _oneHalf) >> _scaleBits,
  );
  static final Int32List _crG = _table((x) => -_fix(0.71414) * x);
  static final Int32List _cbG = _table((x) => -_fix(0.34414) * x + _oneHalf);

  static Int32List _table(int Function(int x) f) {
    final Int32List t = Int32List(256);
    for (int i = 0; i < 256; i++) {
      t[i] = f(i - 128);
    }
    return t;
  }

  /// Colour space guess of libjpeg `default_decompress_parms` for three
  /// components: JFIF means YCbCr, then the Adobe transform flag, then the
  /// component identifiers.
  static bool _isYCbCr(Uint8List bytes, List<JpegPlaneInput> planes) {
    final _Markers m = _Markers.scan(bytes);
    if (m.sawJfif) return true;
    if (m.sawAdobe) return m.adobeTransform != 0;
    final int a = planes[0].id;
    final int b = planes[1].id;
    final int c = planes[2].id;
    if (a == 82 && b == 71 && c == 66) return false; // 'R', 'G', 'B'
    return true;
  }

  // -------------------------------------------------------------- upsample

  /// Brings one component to full size like libjpeg-turbo `jdsample.c`.
  static _Plane _upsample(_Plane p, int maxH, int maxV, int width, int height) {
    final int hf = maxH ~/ p.h;
    final int vf = maxV ~/ p.v;
    if (hf == 1 && vf == 1) return p;
    final int outStride = p.dw * hf;
    final int outRows = p.dh * vf;
    final Uint8List out = Uint8List(outStride * outRows);
    final bool fancy = p.dw > 2;

    if (hf == 2 && vf == 1 && fancy) {
      for (int y = 0; y < p.dh; y++) {
        _h2v1Fancy(p.data, y * p.stride, p.dw, out, y * outStride);
      }
    } else if (hf == 1 && vf == 2) {
      // libjpeg-turbo uses fancy h1v2 whenever fancy upsampling is on.
      for (int y = 0; y < p.dh; y++) {
        final int cur = y * p.stride;
        final int above = (y == 0 ? 0 : y - 1) * p.stride;
        final int below = (y == p.dh - 1 ? y : y + 1) * p.stride;
        final int o0 = (2 * y) * outStride;
        final int o1 = (2 * y + 1) * outStride;
        for (int x = 0; x < p.dw; x++) {
          final int c3 = p.data[cur + x] * 3;
          out[o0 + x] = (c3 + p.data[above + x] + 1) >> 2;
          out[o1 + x] = (c3 + p.data[below + x] + 2) >> 2;
        }
      }
    } else if (hf == 2 && vf == 2 && fancy) {
      for (int y = 0; y < p.dh; y++) {
        final int cur = y * p.stride;
        final int above = (y == 0 ? 0 : y - 1) * p.stride;
        final int below = (y == p.dh - 1 ? y : y + 1) * p.stride;
        _h2v2FancyRow(p.data, cur, above, p.dw, out, (2 * y) * outStride);
        _h2v2FancyRow(p.data, cur, below, p.dw, out, (2 * y + 1) * outStride);
      }
    } else {
      // Plain replication (libjpeg `int_upsample`, `h2v1_upsample`, ...).
      for (int y = 0; y < p.dh; y++) {
        for (int r = 0; r < vf; r++) {
          final int o = (y * vf + r) * outStride;
          for (int x = 0; x < p.dw; x++) {
            final int v = p.data[y * p.stride + x];
            for (int k = 0; k < hf; k++) {
              out[o + x * hf + k] = v;
            }
          }
        }
      }
    }
    return _Plane(out, outStride, outStride, outRows, maxH, maxV);
  }

  static void _h2v1Fancy(Uint8List src, int s, int dw, Uint8List out, int o) {
    int v = src[s];
    out[o++] = v;
    out[o++] = (v * 3 + src[s + 1] + 2) >> 2;
    for (int i = 1; i < dw - 1; i++) {
      v = src[s + i] * 3;
      out[o++] = (v + src[s + i - 1] + 1) >> 2;
      out[o++] = (v + src[s + i + 1] + 2) >> 2;
    }
    v = src[s + dw - 1];
    out[o++] = (v * 3 + src[s + dw - 2] + 1) >> 2;
    out[o++] = v;
  }

  static void _h2v2FancyRow(
    Uint8List src,
    int cur,
    int near,
    int dw,
    Uint8List out,
    int o,
  ) {
    int thisSum = src[cur] * 3 + src[near];
    int nextSum = src[cur + 1] * 3 + src[near + 1];
    out[o++] = (thisSum * 4 + 8) >> 4;
    out[o++] = (thisSum * 3 + nextSum + 7) >> 4;
    int lastSum = thisSum;
    thisSum = nextSum;
    for (int i = 2; i < dw; i++) {
      nextSum = src[cur + i] * 3 + src[near + i];
      out[o++] = (thisSum * 3 + lastSum + 8) >> 4;
      out[o++] = (thisSum * 3 + nextSum + 7) >> 4;
      lastSum = thisSum;
      thisSum = nextSum;
    }
    out[o++] = (thisSum * 3 + lastSum + 8) >> 4;
    out[o++] = (thisSum * 4 + 7) >> 4;
  }

  // ------------------------------------------------------------------ IDCT

  static const int _constBits = 13;
  static const int _pass1Bits = 2;
  static const int _fix0298631336 = 2446;
  static const int _fix0390180644 = 3196;
  static const int _fix0541196100 = 4433;
  static const int _fix0765366865 = 6270;
  static const int _fix0899976223 = 7373;
  static const int _fix1175875602 = 9633;
  static const int _fix1501321110 = 12299;
  static const int _fix1847759065 = 15137;
  static const int _fix1961570560 = 16069;
  static const int _fix2053119869 = 16819;
  static const int _fix2562915447 = 20995;
  static const int _fix3072711026 = 25172;

  static int _descale(int x, int n) => (x + (1 << (n - 1))) >> n;

  /// Output range limit of `jidctint.c`: `range_limit[x & RANGE_MASK]`
  /// where the table is centred on 128.
  static int _rangeLimit(int x) {
    final int k = x & 1023;
    if (k < 128) return k + 128;
    if (k < 512) return 255;
    if (k < 896) return 0;
    return k - 896;
  }

  /// `jpeg_idct_islow` from libjpeg-turbo `jidctint.c` (8x8, 8-bit).
  static void _idctIslow(
    Int32List coef,
    List<int> q,
    Int32List ws,
    Uint8List out,
    int outOff,
    int stride,
  ) {
    // Pass 1: columns.
    for (int c = 0; c < 8; c++) {
      if (coef[8 + c] == 0 &&
          coef[16 + c] == 0 &&
          coef[24 + c] == 0 &&
          coef[32 + c] == 0 &&
          coef[40 + c] == 0 &&
          coef[48 + c] == 0 &&
          coef[56 + c] == 0) {
        final int dc = (coef[c] * q[c]) << _pass1Bits;
        for (int r = 0; r < 8; r++) {
          ws[r * 8 + c] = dc;
        }
        continue;
      }
      int z2 = coef[16 + c] * q[16 + c];
      int z3 = coef[48 + c] * q[48 + c];
      int z1 = (z2 + z3) * _fix0541196100;
      int tmp2 = z1 + z3 * -_fix1847759065;
      int tmp3 = z1 + z2 * _fix0765366865;
      z2 = coef[c] * q[c];
      z3 = coef[32 + c] * q[32 + c];
      int tmp0 = (z2 + z3) << _constBits;
      int tmp1 = (z2 - z3) << _constBits;
      final int tmp10 = tmp0 + tmp3;
      final int tmp13 = tmp0 - tmp3;
      final int tmp11 = tmp1 + tmp2;
      final int tmp12 = tmp1 - tmp2;

      tmp0 = coef[56 + c] * q[56 + c];
      tmp1 = coef[40 + c] * q[40 + c];
      tmp2 = coef[24 + c] * q[24 + c];
      tmp3 = coef[8 + c] * q[8 + c];
      z1 = tmp0 + tmp3;
      z2 = tmp1 + tmp2;
      z3 = tmp0 + tmp2;
      int z4 = tmp1 + tmp3;
      final int z5 = (z3 + z4) * _fix1175875602;
      tmp0 = tmp0 * _fix0298631336;
      tmp1 = tmp1 * _fix2053119869;
      tmp2 = tmp2 * _fix3072711026;
      tmp3 = tmp3 * _fix1501321110;
      z1 = z1 * -_fix0899976223;
      z2 = z2 * -_fix2562915447;
      z3 = z3 * -_fix1961570560 + z5;
      z4 = z4 * -_fix0390180644 + z5;
      tmp0 += z1 + z3;
      tmp1 += z2 + z4;
      tmp2 += z2 + z3;
      tmp3 += z1 + z4;

      const int n = _constBits - _pass1Bits;
      ws[c] = _descale(tmp10 + tmp3, n);
      ws[56 + c] = _descale(tmp10 - tmp3, n);
      ws[8 + c] = _descale(tmp11 + tmp2, n);
      ws[48 + c] = _descale(tmp11 - tmp2, n);
      ws[16 + c] = _descale(tmp12 + tmp1, n);
      ws[40 + c] = _descale(tmp12 - tmp1, n);
      ws[24 + c] = _descale(tmp13 + tmp0, n);
      ws[32 + c] = _descale(tmp13 - tmp0, n);
    }

    // Pass 2: rows.
    const int n2 = _constBits + _pass1Bits + 3;
    for (int r = 0; r < 8; r++) {
      final int w = r * 8;
      final int o = outOff + r * stride;
      if (ws[w + 1] == 0 &&
          ws[w + 2] == 0 &&
          ws[w + 3] == 0 &&
          ws[w + 4] == 0 &&
          ws[w + 5] == 0 &&
          ws[w + 6] == 0 &&
          ws[w + 7] == 0) {
        final int v = _rangeLimit(_descale(ws[w], _pass1Bits + 3));
        for (int k = 0; k < 8; k++) {
          out[o + k] = v;
        }
        continue;
      }
      int z2 = ws[w + 2];
      int z3 = ws[w + 6];
      int z1 = (z2 + z3) * _fix0541196100;
      int tmp2 = z1 + z3 * -_fix1847759065;
      int tmp3 = z1 + z2 * _fix0765366865;
      int tmp0 = (ws[w] + ws[w + 4]) << _constBits;
      int tmp1 = (ws[w] - ws[w + 4]) << _constBits;
      final int tmp10 = tmp0 + tmp3;
      final int tmp13 = tmp0 - tmp3;
      final int tmp11 = tmp1 + tmp2;
      final int tmp12 = tmp1 - tmp2;

      tmp0 = ws[w + 7];
      tmp1 = ws[w + 5];
      tmp2 = ws[w + 3];
      tmp3 = ws[w + 1];
      z1 = tmp0 + tmp3;
      z2 = tmp1 + tmp2;
      z3 = tmp0 + tmp2;
      int z4 = tmp1 + tmp3;
      final int z5 = (z3 + z4) * _fix1175875602;
      tmp0 = tmp0 * _fix0298631336;
      tmp1 = tmp1 * _fix2053119869;
      tmp2 = tmp2 * _fix3072711026;
      tmp3 = tmp3 * _fix1501321110;
      z1 = z1 * -_fix0899976223;
      z2 = z2 * -_fix2562915447;
      z3 = z3 * -_fix1961570560 + z5;
      z4 = z4 * -_fix0390180644 + z5;
      tmp0 += z1 + z3;
      tmp1 += z2 + z4;
      tmp2 += z2 + z3;
      tmp3 += z1 + z4;

      out[o] = _rangeLimit(_descale(tmp10 + tmp3, n2));
      out[o + 7] = _rangeLimit(_descale(tmp10 - tmp3, n2));
      out[o + 1] = _rangeLimit(_descale(tmp11 + tmp2, n2));
      out[o + 6] = _rangeLimit(_descale(tmp11 - tmp2, n2));
      out[o + 2] = _rangeLimit(_descale(tmp12 + tmp1, n2));
      out[o + 5] = _rangeLimit(_descale(tmp12 - tmp1, n2));
      out[o + 3] = _rangeLimit(_descale(tmp13 + tmp0, n2));
      out[o + 4] = _rangeLimit(_descale(tmp13 - tmp0, n2));
    }
  }
}

class _Plane {
  _Plane(this.data, this.stride, this.dw, this.dh, this.h, this.v);
  final Uint8List data;
  final int stride;
  final int dw;
  final int dh;
  final int h;
  final int v;
}

/// APP0 (JFIF) and APP14 (Adobe) markers, read as libjpeg `jdmarker.c` does.
class _Markers {
  bool sawJfif = false;
  bool sawAdobe = false;
  int adobeTransform = 0;

  static _Markers scan(Uint8List b) {
    final _Markers m = _Markers();
    int i = 2;
    while (i + 4 <= b.length) {
      if (b[i] != 0xFF) break;
      while (i + 1 < b.length && b[i + 1] == 0xFF) {
        i++;
      }
      if (i + 3 >= b.length) break;
      final int marker = b[i + 1];
      if (marker == 0xDA || marker == 0xD9) break;
      final int len = (b[i + 2] << 8) | b[i + 3];
      final int data = i + 4;
      final int dataLen = len - 2;
      if (len < 2 || i + 2 + len > b.length) break;
      if (marker == 0xE0 &&
          dataLen >= 14 &&
          b[data] == 0x4A && // J
          b[data + 1] == 0x46 && // F
          b[data + 2] == 0x49 && // I
          b[data + 3] == 0x46 && // F
          b[data + 4] == 0x00) {
        m.sawJfif = true;
      } else if (marker == 0xEE &&
          dataLen >= 12 &&
          b[data] == 0x41 && // A
          b[data + 1] == 0x64 && // d
          b[data + 2] == 0x6F && // o
          b[data + 3] == 0x62 && // b
          b[data + 4] == 0x65) {
        // e
        m.sawAdobe = true;
        m.adobeTransform = b[data + 11];
      }
      i += 2 + len;
    }
    return m;
  }
}
