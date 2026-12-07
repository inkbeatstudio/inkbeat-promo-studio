import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

const int s = microsPerSecond;

void main() {
  test('clock parsing handles lrc and subtitle forms', () {
    expect(parseClock('01:02.50'), 62500000);
    expect(parseClock('1:02:03,004'), 3723004000);
    expect(parseClock('00:00:01.5'), 1500000);
    expect(parseClock('00:61.00'), isNull);
    expect(parseClock('abc'), isNull);
  });

  test('format detection', () {
    expect(detectLyricsFormat('WEBVTT\n\n00:01.000 --> 00:02.000\nhi'), LyricsFormat.vtt);
    expect(detectLyricsFormat('1\n00:00:01,000 --> 00:00:02,000\nhi'), LyricsFormat.srt);
    expect(detectLyricsFormat('[00:01.00]hi'), LyricsFormat.lrc);
    expect(detectLyricsFormat('just words'), LyricsFormat.txt);
    expect(detectLyricsFormat('[00:01.00]x', extension: '.txt'), LyricsFormat.txt);
  });

  test('lrc with repeated tags, offset, metadata and word timing', () {
    const lrc = '[ar:Artist]\n[offset:+500]\n[00:10.00][00:30.00]Приспів тут\n[00:15.00]<00:15.00>Слово <00:15.50>за <00:16.00>словом\n';
    final lines = parseLyrics(lrc);
    expect(lines.map((l) => l.text), <String>['Приспів тут', 'Слово за словом', 'Приспів тут']);
    expect(lines.first.startUs, 9500000);
    expect(lines.first.endUs, 14500000);
    expect(lines[1].words.map((w) => w.text), <String>['Слово', 'за', 'словом']);
    expect(lines[1].words[1].startUs, 15000000);
    expect(lines.last.endUs, lines.last.startUs + defaultLastLineUs);
    expect(validateLyrics('l', lines), isEmpty);
  });

  test('srt and vtt cues with multi-line text and inline word times', () {
    const srt = '1\n00:00:01,000 --> 00:00:03,000\nПерший\nрядок\n\n2\n00:00:04,000 --> 00:00:06,500\n<i>Другий</i>\n';
    final a = parseLyrics(srt);
    expect(a.map((l) => l.text), <String>['Перший рядок', 'Другий']);
    expect(a[1].endUs, 6500000);
    const vtt = 'WEBVTT\n\n00:01.000 --> 00:04.000\nОдин <00:02.000>два <00:03.000>три\n';
    final b = parseLyrics(vtt);
    expect(b.single.words.map((w) => w.text), <String>['Один', 'два', 'три']);
    expect(b.single.words.last.startUs, 3000000);
    expect(validateLyrics('v', b), isEmpty);
  });

  test('round trips through lrc, srt and vtt', () {
    final lines = <LyricLine>[
      const LyricLine(1000000, 3000000, 'Ніч у місті'),
      const LyricLine(3000000, 5500000, 'Світло вікон', <LyricWord>[LyricWord(3000000, 4000000, 'Світло'), LyricWord(4000000, 5500000, 'вікон')]),
    ];
    final fromLrc = parseLyrics(toLrc(lines, title: 'T', artist: 'A'));
    expect(fromLrc.map((l) => l.text), lines.map((l) => l.text));
    expect(fromLrc[1].words.map((w) => w.startUs), <int>[3000000, 4000000]);
    final fromSrt = parseLyrics(toSrt(lines));
    expect(fromSrt.map((l) => (l.startUs, l.endUs)), lines.map((l) => (l.startUs, l.endUs)));
    final fromVtt = parseLyrics(toVtt(lines));
    expect(fromVtt[1].words.map((w) => w.text), <String>['Світло', 'вікон']);
    expect(fromVtt.map((l) => (l.startUs, l.endUs)), lines.map((l) => (l.startUs, l.endUs)));
  });

  test('plain text is distributed and stamped while listening', () {
    var lines = parseLyrics('Перший\n\nДругий рядок довший\nТретій');
    expect(lines.length, 3);
    expect(lines.every((l) => !l.timed), isTrue);
    expect(validateLyrics('t', lines), isEmpty);
    final spread = distributeLines(lines, 10 * s, 40 * s);
    expect(spread.first.startUs, 10 * s);
    expect(spread.last.endUs, 40 * s);
    expect(spread[1].endUs - spread[1].startUs, greaterThan(spread[0].endUs - spread[0].startUs));
    lines = stampLine(lines, 0, 12 * s);
    lines = stampLine(lines, 1, 15 * s);
    expect(lines[0].endUs, 15 * s);
    expect(lines[1].startUs, 15 * s);
    lines = stampLine(lines, 2, 19 * s);
    expect(lines[1].endUs, 19 * s);
    expect(lines[2].endUs, 19 * s + defaultLastLineUs);
    expect(validateLyrics('t', lines), isEmpty);
    expect(activeLyricIndex(lines, 13 * s), 0);
    expect(activeLyricIndex(lines, 16 * s), 1);
    expect(activeLyricIndex(lines, 11 * s), isNull);
    lines = stampLine(lines, 0, 20 * s);
    expect(lines[1].timed, isFalse);
  });

  test('estimated words cover the line by length', () {
    final w = estimateWords(const LyricLine(0, 1000000, 'а бб ввв'));
    expect(w.length, 3);
    expect(w.first.startUs, 0);
    expect(w.last.endUs, 1000000);
    expect(w[2].endUs - w[2].startUs, greaterThan(w[0].endUs - w[0].startUs));
  });

  test('lyrics and effect layers round trip and validate', () {
    const p = Project(
      id: 'l',
      title: 't',
      durationUs: 10 * s,
      layers: <Layer>[
        LyricsLayer(
          id: 'lyrics',
          startUs: 0,
          endUs: 10 * s,
          z: 1,
          mode: LyricsMode.words,
          lines: <LyricLine>[
            LyricLine(0, 2 * s, 'один два', <LyricWord>[LyricWord(0, s, 'один'), LyricWord(s, 2 * s, 'два')]),
            LyricLine(-1, -1, 'без часу'),
          ],
        ),
        EffectLayer(id: 'fx', startUs: 0, endUs: 10 * s, z: 2, kind: EffectKind.snow, intensity: 0.7, seed: 42),
      ],
    );
    expect(p.validate(), isEmpty);
    final back = decodeProject(encodeProject(p));
    expect(back.layers, p.layers);
    final bad = p.copyWith(layers: <Layer>[
      const LyricsLayer(id: 'x', startUs: 0, endUs: 10, z: 0, lines: <LyricLine>[LyricLine(5, 2, 'bad')]),
      const EffectLayer(id: 'y', startUs: 0, endUs: 10, z: 1, intensity: 3),
    ]);
    expect(bad.validate().join(' '), allOf(contains('start must be before end'), contains('intensity')));
  });
}
