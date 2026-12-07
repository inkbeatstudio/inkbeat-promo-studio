import 'time.dart';

const int maxLyricLines = 2000;
const int maxLyricLineLength = 300;
const int defaultLastLineUs = 4 * microsPerSecond;

class LyricWord {
  const LyricWord(this.startUs, this.endUs, this.text);

  final int startUs;
  final int endUs;
  final String text;

  Map<String, Object?> toJson() => <String, Object?>{'s': startUs, 'e': endUs, 't': text};

  @override
  bool operator ==(Object other) => other is LyricWord && other.startUs == startUs && other.endUs == endUs && other.text == text;

  @override
  int get hashCode => Object.hash(startUs, endUs, text);
}

class LyricLine {
  const LyricLine(this.startUs, this.endUs, this.text, [this.words = const <LyricWord>[]]);

  final int startUs;
  final int endUs;
  final String text;
  final List<LyricWord> words;

  bool get timed => startUs >= 0 && endUs > startUs;

  LyricLine copyWith({int? startUs, int? endUs, String? text, List<LyricWord>? words}) =>
      LyricLine(startUs ?? this.startUs, endUs ?? this.endUs, text ?? this.text, words ?? this.words);

  List<LyricWord> effectiveWords() {
    if (words.isNotEmpty) return words;
    return estimateWords(this);
  }

  Map<String, Object?> toJson() => <String, Object?>{
        's': startUs,
        'e': endUs,
        't': text,
        if (words.isNotEmpty) 'w': <Object?>[for (final w in words) w.toJson()],
      };

  @override
  bool operator ==(Object other) {
    if (other is! LyricLine || other.startUs != startUs || other.endUs != endUs || other.text != text) return false;
    if (other.words.length != words.length) return false;
    for (var i = 0; i < words.length; i++) {
      if (other.words[i] != words[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(startUs, endUs, text, Object.hashAll(words));
}

List<LyricWord> estimateWords(LyricLine line) {
  final parts = line.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (parts.isEmpty || !line.timed) return const <LyricWord>[];
  final total = parts.fold<int>(0, (a, w) => a + w.length + 1);
  final span = line.endUs - line.startUs;
  final out = <LyricWord>[];
  var acc = 0;
  for (final w in parts) {
    final s = line.startUs + span * acc ~/ total;
    acc += w.length + 1;
    final e = line.startUs + span * acc ~/ total;
    out.add(LyricWord(s, e, w));
  }
  return out;
}

String _cleanText(String s) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > maxLyricLineLength ? t.substring(0, maxLyricLineLength) : t;
}

int? parseClock(String s) {
  final m = RegExp(r'^(?:(\d+):)?(\d{1,3}):(\d{1,2})(?:[.,](\d{1,3}))?$').firstMatch(s.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1) ?? '0');
  final min = int.parse(m.group(2)!);
  final sec = int.parse(m.group(3)!);
  if (sec >= 60) return null;
  final fracRaw = m.group(4) ?? '0';
  final frac = int.parse(fracRaw.padRight(3, '0'));
  return ((h * 3600 + min * 60 + sec) * 1000 + frac) * 1000;
}

String _two(int v) => v.toString().padLeft(2, '0');
String _three(int v) => v.toString().padLeft(3, '0');

String formatLrcTime(int us) {
  final cs = (us.clamp(0, 1 << 62) / 10000).round();
  final m = cs ~/ 6000;
  final s = (cs ~/ 100) % 60;
  return '${_two(m)}:${_two(s)}.${_two(cs % 100)}';
}

String formatSubtitleTime(int us, {required bool vtt}) {
  final ms = (us.clamp(0, 1 << 62) / 1000).round();
  final h = ms ~/ 3600000;
  final m = (ms ~/ 60000) % 60;
  final s = (ms ~/ 1000) % 60;
  return '${_two(h)}:${_two(m)}:${_two(s)}${vtt ? '.' : ','}${_three(ms % 1000)}';
}

enum LyricsFormat { txt, lrc, srt, vtt }

LyricsFormat detectLyricsFormat(String content, {String? extension}) {
  final ext = extension?.toLowerCase().replaceAll('.', '');
  for (final f in LyricsFormat.values) {
    if (f.name == ext) return f;
  }
  final head = content.trimLeft();
  if (head.startsWith('WEBVTT')) return LyricsFormat.vtt;
  if (RegExp(r'\d{1,2}:\d{2}:\d{2}[,.]\d{1,3}\s*-->').hasMatch(content)) return LyricsFormat.srt;
  if (RegExp(r'^\s*\[\d{1,3}:\d{1,2}(?:[.,]\d{1,3})?\]', multiLine: true).hasMatch(content)) return LyricsFormat.lrc;
  return LyricsFormat.txt;
}

List<LyricLine> parseLyrics(String content, {String? extension}) {
  final text = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceFirst('﻿', '');
  final lines = switch (detectLyricsFormat(text, extension: extension)) {
    LyricsFormat.txt => parseTxt(text),
    LyricsFormat.lrc => parseLrc(text),
    LyricsFormat.srt => parseSubtitles(text),
    LyricsFormat.vtt => parseSubtitles(text),
  };
  return lines.length > maxLyricLines ? lines.sublist(0, maxLyricLines) : lines;
}

List<LyricLine> parseTxt(String text) => <LyricLine>[
      for (final raw in text.split('\n'))
        if (_cleanText(raw).isNotEmpty) LyricLine(-1, -1, _cleanText(raw)),
    ];

List<LyricLine> parseLrc(String text) {
  final tag = RegExp(r'\[(\d{1,3}:\d{1,2}(?:[.,]\d{1,3})?)\]');
  final wordTag = RegExp(r'<(\d{1,3}:\d{1,2}(?:[.,]\d{1,3})?)>');
  var offsetUs = 0;
  final offsetMatch = RegExp(r'^\s*\[offset:\s*([+-]?\d+)\s*\]', multiLine: true, caseSensitive: false).firstMatch(text);
  if (offsetMatch != null) offsetUs = -int.parse(offsetMatch.group(1)!) * 1000;
  final entries = <(int, String)>[];
  for (final raw in text.split('\n')) {
    final times = <int>[];
    var rest = raw;
    while (true) {
      final m = tag.matchAsPrefix(rest.trimLeft());
      if (m == null) break;
      final t = parseClock(m.group(1)!);
      if (t != null) times.add(t);
      rest = rest.trimLeft().substring(m.end);
    }
    if (times.isEmpty) continue;
    for (final t in times) {
      entries.add((t + offsetUs, rest));
    }
  }
  entries.sort((a, b) => a.$1.compareTo(b.$1));
  final out = <LyricLine>[];
  for (var i = 0; i < entries.length; i++) {
    final start = entries[i].$1 < 0 ? 0 : entries[i].$1;
    final next = i + 1 < entries.length ? entries[i + 1].$1 : start + defaultLastLineUs;
    final end = next > start ? next : start + 1000;
    final body = entries[i].$2;
    final words = <LyricWord>[];
    final marks = wordTag.allMatches(body).toList();
    if (marks.isNotEmpty) {
      for (var k = 0; k < marks.length; k++) {
        final ws = parseClock(marks[k].group(1)!);
        final segment = body.substring(marks[k].end, k + 1 < marks.length ? marks[k + 1].start : body.length);
        final word = _cleanText(segment);
        if (ws == null || word.isEmpty) continue;
        final nextMark = k + 1 < marks.length ? parseClock(marks[k + 1].group(1)!) : null;
        final s = (ws + offsetUs).clamp(start, end);
        final e = ((nextMark ?? end) + (nextMark == null ? 0 : offsetUs)).clamp(s, end);
        if (e <= s) continue;
        words.add(LyricWord(s, e, word));
      }
    }
    final clean = _cleanText(body.replaceAll(wordTag, ''));
    if (clean.isEmpty) continue;
    out.add(LyricLine(start, end, clean, List<LyricWord>.unmodifiable(words)));
  }
  return out;
}

List<LyricLine> parseSubtitles(String text) {
  final cue = RegExp(r'((?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3})\s*-->\s*((?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3})');
  final inner = RegExp(r'<((?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3})>');
  final out = <LyricLine>[];
  final blocks = text.split(RegExp(r'\n\s*\n'));
  for (final block in blocks) {
    final rows = block.split('\n');
    var i = 0;
    while (i < rows.length && !cue.hasMatch(rows[i])) {
      i++;
    }
    if (i >= rows.length) continue;
    final m = cue.firstMatch(rows[i])!;
    final start = parseClock(m.group(1)!);
    final end = parseClock(m.group(2)!);
    if (start == null || end == null || end <= start) continue;
    final body = rows.sublist(i + 1).join(' ');
    final words = <LyricWord>[];
    final marks = inner.allMatches(body).toList();
    if (marks.isNotEmpty) {
      final firstText = _cleanText(body.substring(0, marks.first.start).replaceAll(RegExp(r'<[^>]*>'), ''));
      var prev = start;
      if (firstText.isNotEmpty) {
        final t0 = (parseClock(marks.first.group(1)!) ?? start).clamp(start, end);
        if (t0 > start) words.add(LyricWord(start, t0, firstText));
        prev = t0;
      }
      for (var k = 0; k < marks.length; k++) {
        final ws = (parseClock(marks[k].group(1)!) ?? prev).clamp(start, end);
        final seg = body.substring(marks[k].end, k + 1 < marks.length ? marks[k + 1].start : body.length);
        final word = _cleanText(seg.replaceAll(RegExp(r'<[^>]*>'), ''));
        final we = (k + 1 < marks.length ? (parseClock(marks[k + 1].group(1)!) ?? end) : end).clamp(start, end);
        if (word.isNotEmpty && we > ws) words.add(LyricWord(ws, we, word));
        prev = we;
      }
    }
    final clean = _cleanText(body.replaceAll(RegExp(r'<[^>]*>'), ''));
    if (clean.isEmpty) continue;
    out.add(LyricLine(start, end, clean, List<LyricWord>.unmodifiable(words)));
  }
  out.sort((a, b) => a.startUs.compareTo(b.startUs));
  return out;
}

List<LyricLine> distributeLines(List<LyricLine> lines, int fromUs, int toUs) {
  if (lines.isEmpty || toUs <= fromUs) return lines;
  final weights = <int>[for (final l in lines) l.text.length + 8];
  final total = weights.fold<int>(0, (a, b) => a + b);
  final span = toUs - fromUs;
  final out = <LyricLine>[];
  var acc = 0;
  for (var i = 0; i < lines.length; i++) {
    final s = fromUs + span * acc ~/ total;
    acc += weights[i];
    final e = fromUs + span * acc ~/ total;
    out.add(LyricLine(s, e > s ? e : s + 1000, lines[i].text));
  }
  return out;
}

String toLrc(List<LyricLine> lines, {String title = '', String artist = ''}) {
  final b = StringBuffer();
  if (title.isNotEmpty) b.writeln('[ti:$title]');
  if (artist.isNotEmpty) b.writeln('[ar:$artist]');
  for (final l in lines.where((l) => l.timed)) {
    b.write('[${formatLrcTime(l.startUs)}]');
    if (l.words.isEmpty) {
      b.writeln(l.text);
    } else {
      b.writeln(l.words.map((w) => '<${formatLrcTime(w.startUs)}>${w.text}').join(' '));
    }
  }
  return b.toString();
}

String toSrt(List<LyricLine> lines) {
  final b = StringBuffer();
  var n = 1;
  for (final l in lines.where((l) => l.timed)) {
    b
      ..writeln(n++)
      ..writeln('${formatSubtitleTime(l.startUs, vtt: false)} --> ${formatSubtitleTime(l.endUs, vtt: false)}')
      ..writeln(l.text)
      ..writeln();
  }
  return b.toString();
}

String toVtt(List<LyricLine> lines) {
  final b = StringBuffer()..writeln('WEBVTT')..writeln();
  for (final l in lines.where((l) => l.timed)) {
    b.writeln('${formatSubtitleTime(l.startUs, vtt: true)} --> ${formatSubtitleTime(l.endUs, vtt: true)}');
    if (l.words.isEmpty) {
      b.writeln(l.text);
    } else {
      b.writeln(<String>[
        for (var i = 0; i < l.words.length; i++)
          i == 0 ? l.words[i].text : '<${formatSubtitleTime(l.words[i].startUs, vtt: true)}>${l.words[i].text}',
      ].join(' '));
    }
    b.writeln();
  }
  return b.toString();
}

List<LyricLine> stampLine(List<LyricLine> lines, int index, int timeUs) {
  if (index < 0 || index >= lines.length) return lines;
  final out = List<LyricLine>.of(lines);
  final t = timeUs < 0 ? 0 : timeUs;
  final cur = out[index];
  int? nextStart;
  for (var k = index + 1; k < out.length; k++) {
    if (out[k].timed && out[k].startUs > t) {
      nextStart = out[k].startUs;
      break;
    }
  }
  final end = nextStart ?? (cur.timed && cur.endUs > t ? cur.endUs : t + defaultLastLineUs);
  out[index] = LyricLine(t, end, cur.text);
  if (index > 0) {
    final prev = out[index - 1];
    if (prev.startUs >= 0 && prev.startUs < t) out[index - 1] = LyricLine(prev.startUs, t, prev.text);
  }
  for (var k = index + 1; k < out.length; k++) {
    final l = out[k];
    if (l.startUs >= 0 && l.startUs < t) out[k] = LyricLine(-1, -1, l.text);
  }
  return out;
}

int? activeLyricIndex(List<LyricLine> lines, int songUs) {
  var lo = 0;
  var hi = lines.length - 1;
  int? found;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    final l = lines[mid];
    if (!l.timed || l.startUs <= songUs) {
      if (l.timed && songUs < l.endUs) found = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  if (found != null) return found;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.timed && l.startUs <= songUs && songUs < l.endUs) return i;
  }
  return null;
}

List<String> validateLyrics(String path, List<LyricLine> lines) {
  final errors = <String>[];
  if (lines.length > maxLyricLines) errors.add('$path: too many lines');
  var last = -1;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.text.length > maxLyricLineLength) errors.add('$path[$i]: text too long');
    if (l.startUs == -1 && l.endUs == -1) continue;
    if (!l.timed) errors.add('$path[$i]: start must be before end');
    if (l.startUs < last) errors.add('$path[$i]: lines must be in time order');
    last = l.startUs;
    for (final w in l.words) {
      if (w.endUs <= w.startUs || w.startUs < l.startUs || w.endUs > l.endUs) {
        errors.add('$path[$i]: word timing outside the line');
        break;
      }
    }
  }
  return errors;
}

List<LyricLine> lyricsFromJson(Object? json, void Function(String m) fail) {
  if (json == null) return const <LyricLine>[];
  if (json is! List<Object?>) {
    fail('expected array');
    return const <LyricLine>[];
  }
  final out = <LyricLine>[];
  for (final e in json) {
    if (e is! Map<String, Object?> || e['s'] is! num || e['e'] is! num || e['t'] is! String) {
      fail('line: expected {s, e, t}');
      continue;
    }
    final words = <LyricWord>[];
    final w = e['w'];
    if (w is List<Object?>) {
      for (final x in w) {
        if (x is Map<String, Object?> && x['s'] is num && x['e'] is num && x['t'] is String) {
          words.add(LyricWord((x['s']! as num).round(), (x['e']! as num).round(), x['t']! as String));
        } else {
          fail('word: expected {s, e, t}');
        }
      }
    }
    out.add(LyricLine((e['s']! as num).round(), (e['e']! as num).round(), e['t']! as String, List<LyricWord>.unmodifiable(words)));
  }
  return List<LyricLine>.unmodifiable(out);
}
