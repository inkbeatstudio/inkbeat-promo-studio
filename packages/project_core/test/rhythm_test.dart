import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

List<OnsetEvent> onsetsEvery(int stepUs, int count, {int startUs = 0}) => <OnsetEvent>[
      for (var i = 0; i < count; i++) OnsetEvent(startUs + i * stepUs, 0.5 + 0.4 * ((i % 3) / 2), (i % 7) / 6),
    ];

void main() {
  const s = 1000000;

  test('charts are deterministic, inside the range and respect lanes and gaps', () {
    final onsets = onsetsEvery(125000, 200);
    List<ChartNote> make(double density) =>
        buildChart(onsets: onsets, fromUs: 0, toUs: 20 * s, lanes: 4, density: density, seed: 42);
    final a = make(0.5);
    expect(a, make(0.5));
    expect(a, isNotEmpty);
    expect(a.first.timeUs, greaterThanOrEqualTo(chartLeadInUs));
    expect(a.last.timeUs, lessThan(20 * s));
    for (var i = 1; i < a.length; i++) {
      expect(a[i].timeUs - a[i - 1].timeUs, greaterThanOrEqualTo(380000 - 270000 * 0.5 - 1));
    }
    expect(a.every((n) => n.lane >= 0 && n.lane < 4), isTrue);
    expect(make(1).length, greaterThan(make(0).length));
    final single = buildChart(onsets: onsets, fromUs: 0, toUs: 20 * s, lanes: 1, density: 0.5);
    expect(single.every((n) => n.lane == 0), isTrue);
  });

  test('charts snap to the beat grid and fall back to beats without onsets', () {
    const tempo = TempoEstimate(bpm: 120, confidence: 0.9, offsetUs: 0);
    final jittered = <OnsetEvent>[for (var i = 4; i < 40; i++) OnsetEvent(i * 500000 + 30000, 0.9, 0.5)];
    final snapped = buildChart(onsets: jittered, tempo: tempo, fromUs: 0, toUs: 20 * s, lanes: 4, density: 0.5);
    expect(snapped.every((n) => n.timeUs % 250000 == 0), isTrue);
    final fallback = buildChart(onsets: const <OnsetEvent>[], tempo: tempo, fromUs: 0, toUs: 10 * s, lanes: 3, density: 0.5);
    expect(fallback.length, greaterThan(10));
    expect(buildChart(onsets: const <OnsetEvent>[], fromUs: 0, toUs: 500000, lanes: 3, density: 0.5), isEmpty);
  });

  test('judgement windows', () {
    expect(judgementFor(0), Judgement.perfect);
    expect(judgementFor(-perfectWindowUs), Judgement.perfect);
    expect(judgementFor(perfectWindowUs + 1), Judgement.great);
    expect(judgementFor(greatWindowUs + 1), Judgement.good);
    expect(judgementFor(goodWindowUs + 1), Judgement.miss);
  });

  test('taps are matched per lane, each tap once, and misses are counted', () {
    const chart = <ChartNote>[
      ChartNote(1000000, 0, 1),
      ChartNote(1500000, 1, 1),
      ChartNote(2000000, 2, 1),
      ChartNote(2500000, 0, 1),
    ];
    const taps = <RhythmTap>[
      RhythmTap(1010000, 0),
      RhythmTap(1570000, 1),
      RhythmTap(2000000, 3),
      RhythmTap(2620000, 0),
      RhythmTap(5000000, 0),
    ];
    final r = judgeTaps(chart, taps);
    expect(r.notes.map((n) => n.judgement).toList(), <Judgement>[Judgement.perfect, Judgement.great, Judgement.miss, Judgement.good]);
    expect(r.strayTaps, 2);
    final total = r.total;
    expect(total.perfect, 1);
    expect(total.miss, 1);
    expect(total.maxCombo, 2);
    expect(total.accuracy, closeTo((300 + 200 + 100) / 1200, 1e-9));
    expect(r.statsAt(1200000).combo, 1);
    expect(r.statsAt(999999).judged, 0);
    final any = judgeTaps(chart, taps, anyLane: true);
    expect(any.notes[2].judgement, Judgement.perfect);
  });

  test('live judging keeps upcoming notes pending', () {
    const chart = <ChartNote>[ChartNote(1000000, 0, 1), ChartNote(3000000, 0, 1)];
    final r = judgeTaps(chart, const <RhythmTap>[RhythmTap(990000, 0)], nowUs: 2000000);
    expect(r.notes[0].judgement, Judgement.perfect);
    expect(r.notes[1].judgement, isNull);
    expect(autoPlay(chart).total.grade, 'S');
  });

  test('recorded taps round trip through the project file and are validated', () {
    const base = Project(id: 'p1', title: 'Game', durationUs: 10 * s);
    final p = base.copyWith(layers: <Layer>[
      const RhythmLayer(
        id: 'g',
        startUs: 0,
        endUs: 10 * s,
        z: 0,
        game: RhythmGame.ring,
        showHud: false,
        taps: <RhythmTap>[RhythmTap(1200000, 3), RhythmTap(1600000, 1)],
      ),
    ]);
    expect(p.validate(), isEmpty);
    final back = decodeProject(encodeProject(p));
    expect(back.layers, p.layers);
    final layer = back.layers.single as RhythmLayer;
    expect(layer.taps.length, 2);
    expect(layer.showHud, isFalse);
    final bad = p.copyWith(layers: <Layer>[
      const RhythmLayer(id: 'g', startUs: 0, endUs: 10 * s, z: 0, game: RhythmGame.catcher, taps: <RhythmTap>[RhythmTap(1000, 5)]),
    ]);
    expect(bad.validate(), isNotEmpty);
    expect(RhythmGame.values.length, 8);
    expect(rhythmLaneCount(RhythmGame.hop, 4), 1);
    expect(rhythmInputOf(RhythmGame.lanes), RhythmInput.lanes);
  });
}
