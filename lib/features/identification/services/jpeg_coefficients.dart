import 'dart:typed_data';

/// Quantised DCT coefficients of one JPEG component.
class JpegCoefficientPlane {
  JpegCoefficientPlane(
    this.id,
    this.hSamples,
    this.vSamples,
    this.quantIndex,
    this.blocks,
  );

  final int id;
  final int hSamples;
  final int vSamples;
  final int quantIndex;

  /// `[blockRow][blockCol]`, 64 coefficients each in natural order.
  final List<List<Int32List>> blocks;

  /// Quantisation table latched at the first scan of this component, in
  /// natural order, as libjpeg does.
  Int32List? quantTable;
}

/// Result of [JpegCoefficientReader.read].
class JpegCoefficients {
  JpegCoefficients(this.width, this.height, this.planes);
  final int width;
  final int height;
  final List<JpegCoefficientPlane> planes;
}

/// Entropy decoder for 8-bit Huffman JPEG files (baseline, extended and
/// progressive), ported from libjpeg-turbo `jdhuff.c` and `jdphuff.c`.
///
/// package:image adds progressive refinement bits to negative coefficients
/// with the wrong sign, so its coefficients differ from libjpeg for many
/// progressive files. Decoding the coefficients here keeps the whole JPEG
/// path identical to Pillow.
class JpegCoefficientReader {
  JpegCoefficientReader._(this._b);

  /// Returns null for anything this reader does not cover (12-bit samples,
  /// lossless or arithmetic coding, several frames, broken data).
  static JpegCoefficients? read(Uint8List bytes) {
    try {
      return JpegCoefficientReader._(bytes)._run();
    } on Object {
      return null; // Unsupported layout or damaged data.
    }
  }

  static final Uint8List _natural = Uint8List.fromList([
    0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, //
    12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28, //
    35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, //
    58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63, //
    // Extra entries so a corrupt run past 63 lands on 63, as in libjpeg.
    63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63,
  ]);

  final Uint8List _b;
  int _pos = 2;
  final List<Int32List?> _quant = List<Int32List?>.filled(4, null);
  final List<_Huffman?> _dc = List<_Huffman?>.filled(4, null);
  final List<_Huffman?> _ac = List<_Huffman?>.filled(4, null);
  int _restartInterval = 0;
  bool _progressive = false;
  int _width = 0;
  int _height = 0;
  int _maxH = 1;
  int _maxV = 1;
  int _mcusX = 0;
  int _mcusY = 0;
  List<JpegCoefficientPlane>? _planes;

  // Bit reader state.
  int _bitBuf = 0;
  int _bitCount = 0;
  bool _hitMarker = false;

  JpegCoefficients _run() {
    if (_b.length < 4 || _b[0] != 0xFF || _b[1] != 0xD8) {
      throw const _Unsupported();
    }
    while (true) {
      final int marker = _nextMarker();
      if (marker == 0xD9) break; // EOI
      if (marker >= 0xD0 && marker <= 0xD7) continue; // Stray RST.
      final int len = _u16(_pos);
      final int start = _pos + 2;
      final int end = _pos + len;
      if (len < 2 || end > _b.length) throw const _Unsupported();
      switch (marker) {
        case 0xC0:
        case 0xC1:
        case 0xC2:
          if (_planes != null) throw const _Unsupported();
          _progressive = marker == 0xC2;
          _readFrame(start);
          _pos = end;
        case 0xC4:
          _readHuffman(start, end);
          _pos = end;
        case 0xDB:
          _readQuant(start, end);
          _pos = end;
        case 0xDD:
          _restartInterval = _u16(start);
          _pos = end;
        case 0xDA:
          _pos = end;
          _readScan(start);
        default:
          if ((marker >= 0xC3 &&
              marker <= 0xCF &&
              marker != 0xC4 &&
              marker != 0xC8 &&
              marker != 0xCC)) {
            throw const _Unsupported(); // Lossless or arithmetic coding.
          }
          _pos = end; // APPn, COM, DNL and others.
      }
      if (_pos >= _b.length) break;
    }
    final List<JpegCoefficientPlane>? planes = _planes;
    if (planes == null) throw const _Unsupported();
    for (final JpegCoefficientPlane p in planes) {
      p.quantTable ??= _quant[p.quantIndex];
      if (p.quantTable == null) throw const _Unsupported();
    }
    return JpegCoefficients(_width, _height, planes);
  }

  int _u16(int i) => (_b[i] << 8) | _b[i + 1];

  /// Finds the next marker at or after [_pos] and moves past it.
  int _nextMarker() {
    while (_pos < _b.length - 1) {
      if (_b[_pos] == 0xFF) {
        int m = _b[_pos + 1];
        int p = _pos + 1;
        while (m == 0xFF && p + 1 < _b.length) {
          p++;
          m = _b[p];
        }
        if (m != 0x00) {
          _pos = p + 1;
          return m;
        }
      }
      _pos++;
    }
    return 0xD9;
  }

  void _readFrame(int i) {
    if (_b[i] != 8) throw const _Unsupported(); // 8-bit samples only.
    _height = _u16(i + 1);
    _width = _u16(i + 3);
    final int n = _b[i + 5];
    if (_width == 0 || _height == 0 || n == 0 || n > 4) {
      throw const _Unsupported();
    }
    final List<(int, int, int, int)> comps = [];
    for (int c = 0; c < n; c++) {
      final int o = i + 6 + c * 3;
      final int h = _b[o + 1] >> 4;
      final int v = _b[o + 1] & 15;
      if (h < 1 || h > 4 || v < 1 || v > 4) throw const _Unsupported();
      comps.add((_b[o], h, v, _b[o + 2] & 3));
      if (h > _maxH) _maxH = h;
      if (v > _maxV) _maxV = v;
    }
    _mcusX = _ceilDiv(_width, 8 * _maxH);
    _mcusY = _ceilDiv(_height, 8 * _maxV);
    _planes = [
      for (final (int id, int h, int v, int q) in comps)
        JpegCoefficientPlane(
          id,
          h,
          v,
          q,
          List<List<Int32List>>.generate(
            _mcusY * v,
            (_) => List<Int32List>.generate(_mcusX * h, (_) => Int32List(64)),
          ),
        ),
    ];
  }

  void _readQuant(int i, int end) {
    while (i < end) {
      final int pq = _b[i] >> 4;
      final int tq = _b[i] & 15;
      if (tq > 3) throw const _Unsupported();
      i++;
      final Int32List t = Int32List(64);
      for (int k = 0; k < 64; k++) {
        t[_natural[k]] = pq == 0 ? _b[i + k] : _u16(i + 2 * k);
      }
      i += pq == 0 ? 64 : 128;
      _quant[tq] = t;
    }
  }

  void _readHuffman(int i, int end) {
    while (i < end) {
      final int tc = _b[i] >> 4;
      final int th = _b[i] & 15;
      if (th > 3 || tc > 1) throw const _Unsupported();
      final Uint8List counts = Uint8List.sublistView(_b, i + 1, i + 17);
      int total = 0;
      for (final int c in counts) {
        total += c;
      }
      final Uint8List values = Uint8List.sublistView(
        _b,
        i + 17,
        i + 17 + total,
      );
      final _Huffman table = _Huffman(counts, values);
      if (tc == 0) {
        _dc[th] = table;
      } else {
        _ac[th] = table;
      }
      i += 17 + total;
    }
  }

  static int _ceilDiv(int a, int b) => (a + b - 1) ~/ b;

  // ------------------------------------------------------------------ scan

  void _readScan(int i) {
    final List<JpegCoefficientPlane> planes =
        _planes ?? (throw const _Unsupported());
    final int ns = _b[i];
    final List<JpegCoefficientPlane> comps = [];
    final List<int> dcSel = [];
    final List<int> acSel = [];
    for (int c = 0; c < ns; c++) {
      final int id = _b[i + 1 + c * 2];
      final int sel = _b[i + 2 + c * 2];
      final JpegCoefficientPlane p = planes.firstWhere(
        (p) => p.id == id,
        orElse: () => throw const _Unsupported(),
      );
      p.quantTable ??= _quant[p.quantIndex] == null
          ? null
          : Int32List.fromList(_quant[p.quantIndex]!);
      comps.add(p);
      dcSel.add(sel >> 4);
      acSel.add(sel & 15);
    }
    final int o = i + 1 + ns * 2;
    final int ss = _b[o];
    final int se = _b[o + 1];
    final int ah = _b[o + 2] >> 4;
    final int al = _b[o + 2] & 15;

    _bitBuf = 0;
    _bitCount = 0;
    _hitMarker = false;
    final List<int> pred = List<int>.filled(ns, 0);
    int eobrun = 0;

    void decodeBlock(int ci, Int32List block) {
      if (!_progressive) {
        _decodeSequential(block, _dc[dcSel[ci]]!, _ac[acSel[ci]]!, pred, ci);
      } else if (ss == 0) {
        if (ah == 0) {
          final int s = _decodeHuff(_dc[dcSel[ci]]!);
          if (s != 0) pred[ci] += _extend(_bits(s), s);
          block[0] = pred[ci] << al;
        } else if (_bit() != 0) {
          block[0] |= 1 << al;
        }
      } else if (ah == 0) {
        eobrun = _acFirst(block, _ac[acSel[ci]]!, ss, se, al, eobrun);
      } else {
        eobrun = _acRefine(block, _ac[acSel[ci]]!, ss, se, al, eobrun);
      }
    }

    int restartsLeft = _restartInterval;
    void restartIfNeeded() {
      if (_restartInterval == 0) return;
      if (restartsLeft == 0) {
        _processRestart();
        for (int c = 0; c < ns; c++) {
          pred[c] = 0;
        }
        eobrun = 0;
        restartsLeft = _restartInterval;
      }
      restartsLeft--;
    }

    if (ns == 1) {
      final JpegCoefficientPlane p = comps[0];
      final int bw = _ceilDiv(_ceilDiv(_width * p.hSamples, _maxH), 8);
      final int bh = _ceilDiv(_ceilDiv(_height * p.vSamples, _maxV), 8);
      for (int by = 0; by < bh; by++) {
        for (int bx = 0; bx < bw; bx++) {
          restartIfNeeded();
          decodeBlock(0, p.blocks[by][bx]);
        }
      }
    } else {
      for (int my = 0; my < _mcusY; my++) {
        for (int mx = 0; mx < _mcusX; mx++) {
          restartIfNeeded();
          for (int ci = 0; ci < ns; ci++) {
            final JpegCoefficientPlane p = comps[ci];
            for (int v = 0; v < p.vSamples; v++) {
              for (int h = 0; h < p.hSamples; h++) {
                decodeBlock(
                  ci,
                  p.blocks[my * p.vSamples + v][mx * p.hSamples + h],
                );
              }
            }
          }
        }
      }
    }
    // Leave _pos at the next marker for the outer loop.
  }

  void _processRestart() {
    // Discard leftover bits, then expect an RSTn marker.
    _bitBuf = 0;
    _bitCount = 0;
    _hitMarker = false;
    while (_pos + 1 < _b.length) {
      if (_b[_pos] == 0xFF && _b[_pos + 1] >= 0xD0 && _b[_pos + 1] <= 0xD7) {
        _pos += 2;
        return;
      }
      if (_b[_pos] == 0xFF && _b[_pos + 1] != 0x00 && _b[_pos + 1] != 0xFF) {
        return; // Some other marker: leave it for the outer loop.
      }
      _pos++;
    }
  }

  void _decodeSequential(
    Int32List block,
    _Huffman dc,
    _Huffman ac,
    List<int> pred,
    int ci,
  ) {
    int s = _decodeHuff(dc);
    if (s != 0) pred[ci] += _extend(_bits(s), s);
    block[0] = pred[ci];
    for (int k = 1; k < 64; k++) {
      final int rs = _decodeHuff(ac);
      final int r = rs >> 4;
      s = rs & 15;
      if (s != 0) {
        k += r;
        block[_natural[k]] = _extend(_bits(s), s);
      } else {
        if (r != 15) break;
        k += 15;
      }
    }
  }

  int _acFirst(
    Int32List block,
    _Huffman ac,
    int ss,
    int se,
    int al,
    int eobrun,
  ) {
    if (eobrun > 0) return eobrun - 1;
    for (int k = ss; k <= se; k++) {
      final int rs = _decodeHuff(ac);
      int r = rs >> 4;
      final int s = rs & 15;
      if (s != 0) {
        k += r;
        block[_natural[k]] = _extend(_bits(s), s) << al;
      } else if (r == 15) {
        k += 15;
      } else {
        int run = 1 << r;
        if (r != 0) run += _bits(r);
        return run - 1;
      }
    }
    return 0;
  }

  int _acRefine(
    Int32List block,
    _Huffman ac,
    int ss,
    int se,
    int al,
    int eobrun,
  ) {
    final int p1 = 1 << al;
    final int m1 = -1 << al;
    int k = ss;
    if (eobrun == 0) {
      for (; k <= se; k++) {
        final int rs = _decodeHuff(ac);
        int r = rs >> 4;
        int s = rs & 15;
        if (s != 0) {
          s = _bit() != 0 ? p1 : m1;
        } else if (r != 15) {
          eobrun = 1 << r;
          if (r != 0) eobrun += _bits(r);
          break;
        }
        do {
          final int z = _natural[k];
          if (block[z] != 0) {
            if (_bit() != 0 && (block[z] & p1) == 0) {
              block[z] += block[z] >= 0 ? p1 : m1;
            }
          } else {
            if (--r < 0) break;
          }
          k++;
        } while (k <= se);
        if (s != 0) block[_natural[k]] = s;
      }
    }
    if (eobrun > 0) {
      for (; k <= se; k++) {
        final int z = _natural[k];
        if (block[z] != 0 && _bit() != 0 && (block[z] & p1) == 0) {
          block[z] += block[z] >= 0 ? p1 : m1;
        }
      }
      eobrun--;
    }
    return eobrun;
  }

  static int _extend(int x, int s) =>
      x < (1 << (s - 1)) ? x + ((-1) << s) + 1 : x;

  // ------------------------------------------------------------ bit reader

  void _fill() {
    while (_bitCount <= 24) {
      int byte = 0;
      if (!_hitMarker && _pos < _b.length) {
        byte = _b[_pos];
        if (byte == 0xFF) {
          final int next = _pos + 1 < _b.length ? _b[_pos + 1] : 0xD9;
          if (next == 0x00) {
            _pos += 2;
          } else {
            _hitMarker = true; // Marker: feed zeros, keep it for later.
            byte = 0;
          }
        } else {
          _pos++;
        }
      }
      _bitBuf = ((_bitBuf << 8) | byte) & 0xFFFFFFFFFF;
      _bitCount += 8;
    }
  }

  int _bits(int n) {
    if (n == 0) return 0;
    if (_bitCount < n) _fill();
    _bitCount -= n;
    return (_bitBuf >> _bitCount) & ((1 << n) - 1);
  }

  int _bit() => _bits(1);

  int _decodeHuff(_Huffman t) {
    int code = _bit();
    int l = 1;
    while (code > t.maxCode[l]) {
      code = (code << 1) | _bit();
      l++;
      if (l > 16) return 0; // Corrupt data: libjpeg also returns 0.
    }
    return t.values[t.valOffset[l] + code];
  }
}

class _Huffman {
  _Huffman(Uint8List counts, this.values) {
    int code = 0;
    int p = 0;
    for (int l = 1; l <= 16; l++) {
      final int n = counts[l - 1];
      if (n > 0) {
        valOffset[l] = p - code;
        p += n;
        code += n;
        maxCode[l] = code - 1;
      } else {
        maxCode[l] = -1;
      }
      code <<= 1;
    }
    maxCode[17] = 0x7FFFFFFF;
  }

  final Uint8List values;
  final Int32List maxCode = Int32List(18);
  final Int32List valOffset = Int32List(18);
}

class _Unsupported implements Exception {
  const _Unsupported();
}
