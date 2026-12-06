import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

void main() {
  group('Sha256', () {
    test('standard vectors', () {
      expect(sha256Hex(<int>[]), 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
      expect(sha256Hex(utf8.encode('abc')), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      expect(sha256Hex(utf8.encode('Ніч у місті')), 'b2e0f63585b27bc69b3c2ff2d340ab4c6dc80d2d4ba47ec7b55eec3eb02a90bb');
    });

    test('one million a', () {
      final h = Sha256();
      final chunk = List<int>.filled(1000, 0x61);
      for (var i = 0; i < 1000; i++) {
        h.add(chunk);
      }
      expect(h.closeHex(), 'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0');
    });

    test('chunked input equals one-shot input for boundary lengths', () {
      final rnd = Random(7);
      for (final len in <int>[0, 1, 55, 56, 57, 63, 64, 65, 119, 120, 127, 128, 1000]) {
        final data = List<int>.generate(len, (_) => rnd.nextInt(256));
        final chunked = Sha256();
        for (var i = 0; i < len; i += 13) {
          chunked.add(data.sublist(i, min(i + 13, len)));
        }
        expect(chunked.closeHex(), sha256Hex(data), reason: 'length $len');
      }
    });

    test('cannot add after close', () {
      final h = Sha256()..add(<int>[1]);
      h.close();
      expect(() => h.add(<int>[2]), throwsStateError);
    });
  });

  group('sanitizeFileName', () {
    test('replaces forbidden characters and keeps Unicode', () {
      expect(sanitizeFileName('Ніч у місті: remix?'), 'Ніч у місті_ remix_');
      expect(sanitizeFileName('a/b\\c*d'), 'a_b_c_d');
      expect(sanitizeFileName('a\u0000b'), 'a_b');
    });

    test('handles reserved names, dots and empties', () {
      expect(sanitizeFileName('CON'), '_CON');
      expect(sanitizeFileName('con.txt'), '_con.txt');
      expect(sanitizeFileName('name. . '), 'name');
      expect(sanitizeFileName('..'), 'InkBeat');
      expect(sanitizeFileName('   '), 'InkBeat');
      expect(sanitizeFileName('???'), 'InkBeat');
    });

    test('limits length by characters', () {
      final long = 'ї' * 300;
      expect(sanitizeFileName(long).runes.length, 120);
    });
  });

  test('project ids are valid and time ordered', () {
    final id = newProjectId(DateTime.utc(2026, 12, 6, 19, 5, 9), Random(1));
    expect(RegExp(r'^20261206-190509-[0-9a-f]{6}$').hasMatch(id), isTrue, reason: id);
  });
}
