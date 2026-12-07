import 'dart:convert';
import 'dart:typed_data';

class QrException implements Exception {
  QrException(this.message);

  final String message;

  @override
  String toString() => 'QrException: $message';
}

class _Ecc {
  const _Ecc(this.ecPerBlock, this.blocks1, this.data1, this.blocks2, this.data2);

  final int ecPerBlock;
  final int blocks1;
  final int data1;
  final int blocks2;
  final int data2;

  int get dataCodewords => blocks1 * data1 + blocks2 * data2;
}

const List<_Ecc> _eccM = <_Ecc>[
  _Ecc(10, 1, 16, 0, 0),
  _Ecc(16, 1, 28, 0, 0),
  _Ecc(26, 1, 44, 0, 0),
  _Ecc(18, 2, 32, 0, 0),
  _Ecc(24, 2, 43, 0, 0),
  _Ecc(16, 4, 27, 0, 0),
  _Ecc(18, 4, 31, 0, 0),
  _Ecc(22, 2, 38, 2, 39),
  _Ecc(22, 3, 36, 2, 37),
  _Ecc(26, 4, 43, 1, 44),
];

const List<List<int>> _alignment = <List<int>>[
  <int>[],
  <int>[6, 18],
  <int>[6, 22],
  <int>[6, 26],
  <int>[6, 30],
  <int>[6, 34],
  <int>[6, 22, 38],
  <int>[6, 24, 42],
  <int>[6, 26, 46],
  <int>[6, 28, 50],
];

const int qrMaxVersion = 10;

class QrCode {
  QrCode._(this.version, this.size, this.mask, this._modules);

  final int version;
  final int size;
  final int mask;
  final List<bool> _modules;

  bool isDark(int x, int y) => _modules[y * size + x];

  static int maxBytes(int version) {
    final e = _eccM[version - 1];
    final countBits = version < 10 ? 8 : 16;
    return (e.dataCodewords * 8 - 4 - countBits) ~/ 8;
  }

  static QrCode encode(String text, {int? forceMask}) {
    final data = utf8.encode(text);
    var version = 1;
    while (version <= qrMaxVersion && data.length > maxBytes(version)) {
      version++;
    }
    if (version > qrMaxVersion) throw QrException('text is too long for a QR code (max ${maxBytes(qrMaxVersion)} bytes)');
    final e = _eccM[version - 1];
    final bits = <int>[];
    void put(int value, int count) {
      for (var i = count - 1; i >= 0; i--) {
        bits.add((value >> i) & 1);
      }
    }

    put(4, 4);
    put(data.length, version < 10 ? 8 : 16);
    for (final b in data) {
      put(b, 8);
    }
    final capacity = e.dataCodewords * 8;
    put(0, (capacity - bits.length).clamp(0, 4));
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    final codewords = <int>[];
    for (var i = 0; i < bits.length; i += 8) {
      var v = 0;
      for (var k = 0; k < 8; k++) {
        v = (v << 1) | bits[i + k];
      }
      codewords.add(v);
    }
    for (var pad = 0xEC; codewords.length < e.dataCodewords; pad ^= 0xEC ^ 0x11) {
      codewords.add(pad);
    }
    final all = _addEcc(Uint8List.fromList(codewords), e);
    final size = version * 4 + 17;
    final modules = List<bool>.filled(size * size, false);
    final function = List<bool>.filled(size * size, false);
    void setF(int x, int y, bool dark) {
      modules[y * size + x] = dark;
      function[y * size + x] = true;
    }

    for (var i = 0; i < size; i++) {
      setF(6, i, i % 2 == 0);
      setF(i, 6, i % 2 == 0);
    }
    void finder(int cx, int cy) {
      for (var dy = -4; dy <= 4; dy++) {
        for (var dx = -4; dx <= 4; dx++) {
          final x = cx + dx;
          final y = cy + dy;
          if (x < 0 || y < 0 || x >= size || y >= size) continue;
          final dist = dx.abs() > dy.abs() ? dx.abs() : dy.abs();
          setF(x, y, dist != 2 && dist != 4);
        }
      }
    }

    finder(3, 3);
    finder(size - 4, 3);
    finder(3, size - 4);
    final pos = _alignment[version - 1];
    for (var i = 0; i < pos.length; i++) {
      for (var j = 0; j < pos.length; j++) {
        final corner = (i == 0 && j == 0) || (i == 0 && j == pos.length - 1) || (i == pos.length - 1 && j == 0);
        if (corner) continue;
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            final dist = dx.abs() > dy.abs() ? dx.abs() : dy.abs();
            setF(pos[i] + dx, pos[j] + dy, dist != 1);
          }
        }
      }
    }
    _drawFormat(0, size, setF);
    if (version >= 7) {
      var rem = version;
      for (var i = 0; i < 12; i++) {
        rem = (rem << 1) ^ ((rem >> 11) * 0x1F25);
      }
      final vbits = version << 12 | rem;
      for (var i = 0; i < 18; i++) {
        final bit = ((vbits >> i) & 1) == 1;
        final a = size - 11 + i % 3;
        final b = i ~/ 3;
        setF(a, b, bit);
        setF(b, a, bit);
      }
    }
    var i = 0;
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (var vert = 0; vert < size; vert++) {
        for (var j = 0; j < 2; j++) {
          final x = right - j;
          final upward = ((right + 1) & 2) == 0;
          final y = upward ? size - 1 - vert : vert;
          if (!function[y * size + x] && i < all.length * 8) {
            modules[y * size + x] = ((all[i >> 3] >> (7 - (i & 7))) & 1) == 1;
            i++;
          }
        }
      }
    }
    var bestMask = forceMask ?? 0;
    if (forceMask == null) {
      var bestPenalty = 1 << 30;
      for (var m = 0; m < 8; m++) {
        final trial = List<bool>.of(modules);
        _applyMask(trial, function, size, m);
        _drawFormat(m, size, (x, y, dark) => trial[y * size + x] = dark);
        final p = _penalty(trial, size);
        if (p < bestPenalty) {
          bestPenalty = p;
          bestMask = m;
        }
      }
    }
    _applyMask(modules, function, size, bestMask);
    _drawFormat(bestMask, size, (x, y, dark) => modules[y * size + x] = dark);
    return QrCode._(version, size, bestMask, List<bool>.unmodifiable(modules));
  }

  static void _drawFormat(int mask, int size, void Function(int x, int y, bool dark) set) {
    final data = (0 << 3) | mask;
    var rem = data;
    for (var i = 0; i < 10; i++) {
      rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    }
    final bits = ((data << 10) | rem) ^ 0x5412;
    bool bit(int i) => ((bits >> i) & 1) == 1;
    for (var i = 0; i <= 5; i++) {
      set(8, i, bit(i));
    }
    set(8, 7, bit(6));
    set(8, 8, bit(7));
    set(7, 8, bit(8));
    for (var i = 9; i < 15; i++) {
      set(14 - i, 8, bit(i));
    }
    for (var i = 0; i < 8; i++) {
      set(size - 1 - i, 8, bit(i));
    }
    for (var i = 8; i < 15; i++) {
      set(8, size - 15 + i, bit(i));
    }
    set(8, size - 8, true);
  }

  static bool _maskBit(int m, int x, int y) => switch (m) {
        0 => (x + y) % 2 == 0,
        1 => y % 2 == 0,
        2 => x % 3 == 0,
        3 => (x + y) % 3 == 0,
        4 => (x ~/ 3 + y ~/ 2) % 2 == 0,
        5 => x * y % 2 + x * y % 3 == 0,
        6 => (x * y % 2 + x * y % 3) % 2 == 0,
        _ => ((x + y) % 2 + x * y % 3) % 2 == 0,
      };

  static void _applyMask(List<bool> modules, List<bool> function, int size, int m) {
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        if (!function[y * size + x] && _maskBit(m, x, y)) modules[y * size + x] = !modules[y * size + x];
      }
    }
  }

  static int _penalty(List<bool> m, int size) {
    var p = 0;
    bool at(int x, int y) => m[y * size + x];
    for (var y = 0; y < size; y++) {
      var run = 1;
      for (var x = 1; x < size; x++) {
        if (at(x, y) == at(x - 1, y)) {
          run++;
          if (run == 5) p += 3;
          if (run > 5) p++;
        } else {
          run = 1;
        }
      }
    }
    for (var x = 0; x < size; x++) {
      var run = 1;
      for (var y = 1; y < size; y++) {
        if (at(x, y) == at(x, y - 1)) {
          run++;
          if (run == 5) p += 3;
          if (run > 5) p++;
        } else {
          run = 1;
        }
      }
    }
    for (var y = 0; y < size - 1; y++) {
      for (var x = 0; x < size - 1; x++) {
        final c = at(x, y);
        if (c == at(x + 1, y) && c == at(x, y + 1) && c == at(x + 1, y + 1)) p += 3;
      }
    }
    const pattern = <bool>[true, false, true, true, true, false, true, false, false, false, false];
    const reversed = <bool>[false, false, false, false, true, false, true, true, true, false, true];
    for (var y = 0; y < size; y++) {
      for (var x = 0; x + 11 <= size; x++) {
        var a = true;
        var b = true;
        for (var k = 0; k < 11; k++) {
          if (at(x + k, y) != pattern[k]) a = false;
          if (at(x + k, y) != reversed[k]) b = false;
        }
        if (a) p += 40;
        if (b) p += 40;
      }
    }
    for (var x = 0; x < size; x++) {
      for (var y = 0; y + 11 <= size; y++) {
        var a = true;
        var b = true;
        for (var k = 0; k < 11; k++) {
          if (at(x, y + k) != pattern[k]) a = false;
          if (at(x, y + k) != reversed[k]) b = false;
        }
        if (a) p += 40;
        if (b) p += 40;
      }
    }
    var dark = 0;
    for (final v in m) {
      if (v) dark++;
    }
    final percent = dark * 100 ~/ m.length;
    final k = ((percent - 50).abs()) ~/ 5;
    p += k * 10;
    return p;
  }

  static Uint8List _addEcc(Uint8List data, _Ecc e) {
    final gen = rsGenerator(e.ecPerBlock);
    final blocks = <Uint8List>[];
    final eccs = <Uint8List>[];
    var off = 0;
    for (var b = 0; b < e.blocks1 + e.blocks2; b++) {
      final len = b < e.blocks1 ? e.data1 : e.data2;
      final block = Uint8List.sublistView(data, off, off + len);
      off += len;
      blocks.add(block);
      eccs.add(rsRemainder(block, gen));
    }
    final out = <int>[];
    final maxLen = e.data2 > e.data1 ? e.data2 : e.data1;
    for (var i = 0; i < maxLen; i++) {
      for (final b in blocks) {
        if (i < b.length) out.add(b[i]);
      }
    }
    for (var i = 0; i < e.ecPerBlock; i++) {
      for (final c in eccs) {
        out.add(c[i]);
      }
    }
    return Uint8List.fromList(out);
  }
}

int gfMul(int x, int y) {
  var z = 0;
  for (var i = 7; i >= 0; i--) {
    z = (z << 1) ^ ((z >> 7) * 0x11D);
    z ^= ((y >> i) & 1) * x;
  }
  return z & 0xFF;
}

Uint8List rsGenerator(int degree) {
  final result = Uint8List(degree);
  result[degree - 1] = 1;
  var root = 1;
  for (var i = 0; i < degree; i++) {
    for (var j = 0; j < degree; j++) {
      result[j] = gfMul(result[j], root);
      if (j + 1 < degree) result[j] ^= result[j + 1];
    }
    root = gfMul(root, 0x02);
  }
  return result;
}

Uint8List rsRemainder(Uint8List data, Uint8List gen) {
  final result = Uint8List(gen.length);
  for (final b in data) {
    final factor = b ^ result[0];
    for (var i = 0; i < result.length - 1; i++) {
      result[i] = result[i + 1];
    }
    result[result.length - 1] = 0;
    for (var i = 0; i < result.length; i++) {
      result[i] ^= gfMul(gen[i], factor);
    }
  }
  return result;
}
