import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:inkbeat_studio/src/theme.dart';

void main() {
  final file = File('../../spec/design_tokens.json');

  Color parse(String hex) => Color(int.parse('FF${hex.substring(1)}', radix: 16));

  test('spec file is reachable', () {
    expect(file.existsSync(), isTrue, reason: 'run flutter test from apps/studio');
  });

  for (final entry in <String, InkBeatColors>{
    'dark': InkBeatColors.dark,
    'light': InkBeatColors.light,
  }.entries) {
    test('${entry.key} tokens match spec/design_tokens.json', () {
      final spec = (jsonDecode(file.readAsStringSync()) as Map<String, dynamic>)[entry.key]
          as Map<String, dynamic>;
      final dart = entry.value.toMap();
      expect(dart.keys.toSet(), spec.keys.toSet());
      for (final k in spec.keys) {
        expect(dart[k], parse(spec[k] as String), reason: '${entry.key}.$k');
      }
    });
  }
}
