import 'dart:math' as math;

import 'dsp.dart';
import 'model.dart';

const int perfectWindowUs = 45000;
const int greatWindowUs = 90000;
const int goodWindowUs = 140000;
const int maxRhythmTaps = 6000;
const int chartLeadInUs = 900000;

enum Judgement { perfect, great, good, miss }

enum RhythmInput { lanes, single }

RhythmInput rhythmInputOf(RhythmGame game) => switch (game) {
      RhythmGame.tiles || RhythmGame.lanes || RhythmGame.ring || RhythmGame.catcher => RhythmInput.lanes,
      RhythmGame.jump || RhythmGame.runner || RhythmGame.hop || RhythmGame.snake => RhythmInput.single,
    };

int rhythmLaneCount(RhythmGame game, int laneSetting) => switch (game) {
      RhythmGame.tiles || RhythmGame.lanes => laneSetting.clamp(2, 6),
      RhythmGame.ring => 4,
      RhythmGame.catcher => 3,
      RhythmGame.jump || RhythmGame.runner || RhythmGame.hop || RhythmGame.snake => 1,
    };

class RhythmTap {
  const RhythmTap(this.timeUs, this.lane);

  final int timeUs;
  final int lane;

  @override
  bool operator ==(Object other) => other is RhythmTap && other.timeUs == timeUs && other.lane == lane;

  @override
  int get hashCode => Object.hash(timeUs, lane);
}

class ChartNote {
  const ChartNote(this.timeUs, this.lane, this.strength);

  final int timeUs;
  final int lane;
  final double strength;

  @override
  bool operator ==(Object other) =>
      other is ChartNote && other.timeUs == timeUs && other.lane == lane && other.strength == strength;

  @override
  int get hashCode => Object.hash(timeUs, lane, strength);
}

double _hash(int seed, int i) {
  var x = (seed * 374761393 + i * 668265263) & 0x7fffffff;
  x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
  return (x ^ (x >> 16)) / 0x7fffffff;
}

List<ChartNote> buildChart({
  required List<OnsetEvent> onsets,
  TempoEstimate? tempo,
  required int fromUs,
  required int toUs,
  required int lanes,
  required double density,
  int seed = 1,
}) {
  final start = fromUs + chartLeadInUs;
  final end = toUs - 150000;
  if (end <= start) return const <ChartNote>[];
  final d = density.clamp(0.0, 1.0);
  final minStrength = (0.62 - 0.52 * d).clamp(0.08, 1.0);
  final minGap = (380000 - 270000 * d).round();
  final grid = tempo != null && tempo.bpm > 0 && tempo.confidence >= 0.25 ? 60 * 1000000 / tempo.bpm / 2 : null;
  var candidates = <OnsetEvent>[];
  for (final o in onsets) {
    if (o.timeUs < start || o.timeUs > end || o.strength < minStrength) continue;
    var t = o.timeUs;
    if (grid != null) {
      final k = ((t - tempo!.offsetUs) / grid).round();
      final snapped = (tempo.offsetUs + k * grid).round();
      if ((snapped - t).abs() <= 70000 && snapped >= start && snapped <= end) t = snapped;
    }
    candidates.add(OnsetEvent(t, o.strength, o.centroid));
  }
  if (candidates.isEmpty) {
    final beats = tempo != null && tempo.bpm > 0 ? tempo.beatsBetween(start, end) : <int>[for (var t = start; t <= end; t += 500000) t];
    candidates = <OnsetEvent>[
      for (var i = 0; i < beats.length; i++) OnsetEvent(beats[i], 0.6, _hash(seed + 11, i)),
    ];
  }
  candidates.sort((a, b) => a.timeUs.compareTo(b.timeUs));
  final kept = <OnsetEvent>[];
  for (final o in candidates) {
    if (kept.isNotEmpty && o.timeUs - kept.last.timeUs < minGap) {
      if (o.strength > kept.last.strength) kept[kept.length - 1] = o;
      continue;
    }
    kept.add(o);
  }
  final n = lanes.clamp(1, 6);
  final out = <ChartNote>[];
  var prevLane = -1;
  var run = 0;
  for (var i = 0; i < kept.length; i++) {
    final o = kept[i];
    var lane = 0;
    if (n > 1) {
      lane = (o.centroid * n).floor().clamp(0, n - 1);
      final close = out.isNotEmpty && o.timeUs - out.last.timeUs < 200000;
      if (lane == prevLane) {
        run++;
        if (run >= 2 || close) {
          final shift = 1 + (_hash(seed, i) * (n - 1)).floor().clamp(0, n - 2);
          lane = (lane + shift) % n;
          run = 0;
        }
      } else {
        run = 0;
      }
    }
    out.add(ChartNote(o.timeUs, lane, o.strength.clamp(0.0, 1.0)));
    prevLane = lane;
  }
  return out;
}

class JudgedNote {
  const JudgedNote(this.note, this.judgement, this.tapUs);

  final ChartNote note;
  final Judgement? judgement;
  final int? tapUs;

  int get eventUs => tapUs ?? note.timeUs + goodWindowUs;
}

class RhythmEvent {
  const RhythmEvent(this.timeUs, this.judgement, this.lane, this.noteUs);

  final int timeUs;
  final Judgement judgement;
  final int lane;
  final int noteUs;
}

class RhythmResult {
  RhythmResult(this.notes, this.strayTaps) : events = _events(notes);

  final List<JudgedNote> notes;
  final int strayTaps;
  final List<RhythmEvent> events;

  static List<RhythmEvent> _events(List<JudgedNote> notes) {
    final out = <RhythmEvent>[
      for (final n in notes)
        if (n.judgement != null) RhythmEvent(n.eventUs, n.judgement!, n.note.lane, n.note.timeUs),
    ]..sort((a, b) => a.timeUs.compareTo(b.timeUs));
    return out;
  }

  RhythmStats statsAt(int songUs) {
    var score = 0;
    var combo = 0;
    var maxCombo = 0;
    final counts = List<int>.filled(Judgement.values.length, 0);
    RhythmEvent? last;
    for (final e in events) {
      if (e.timeUs > songUs) break;
      counts[e.judgement.index]++;
      if (e.judgement == Judgement.miss) {
        combo = 0;
      } else {
        combo++;
        maxCombo = math.max(maxCombo, combo);
        final base = switch (e.judgement) {
          Judgement.perfect => 300,
          Judgement.great => 200,
          Judgement.good => 100,
          Judgement.miss => 0,
        };
        score += (base * (1 + math.min(combo, 100) / 100)).round();
      }
      last = e;
    }
    return RhythmStats(
      score: score,
      combo: combo,
      maxCombo: maxCombo,
      perfect: counts[Judgement.perfect.index],
      great: counts[Judgement.great.index],
      good: counts[Judgement.good.index],
      miss: counts[Judgement.miss.index],
      last: last,
    );
  }

  RhythmStats get total => statsAt(1 << 62);
}

class RhythmStats {
  const RhythmStats({
    required this.score,
    required this.combo,
    required this.maxCombo,
    required this.perfect,
    required this.great,
    required this.good,
    required this.miss,
    this.last,
  });

  final int score;
  final int combo;
  final int maxCombo;
  final int perfect;
  final int great;
  final int good;
  final int miss;
  final RhythmEvent? last;

  int get judged => perfect + great + good + miss;

  double get accuracy => judged == 0 ? 1 : (300 * perfect + 200 * great + 100 * good) / (300 * judged);

  String get grade {
    if (judged == 0) return '-';
    final a = accuracy;
    if (miss == 0 && a >= 0.97) return 'S';
    if (a >= 0.9) return 'A';
    if (a >= 0.8) return 'B';
    if (a >= 0.65) return 'C';
    return 'D';
  }
}

Judgement judgementFor(int deltaUs) {
  final d = deltaUs.abs();
  if (d <= perfectWindowUs) return Judgement.perfect;
  if (d <= greatWindowUs) return Judgement.great;
  if (d <= goodWindowUs) return Judgement.good;
  return Judgement.miss;
}

RhythmResult autoPlay(List<ChartNote> chart) =>
    RhythmResult(<JudgedNote>[for (final n in chart) JudgedNote(n, Judgement.perfect, n.timeUs)], 0);

RhythmResult judgeTaps(List<ChartNote> chart, List<RhythmTap> taps, {bool anyLane = false, int? nowUs}) {
  final sorted = List<RhythmTap>.of(taps)..sort((a, b) => a.timeUs.compareTo(b.timeUs));
  final used = List<bool>.filled(sorted.length, false);
  final out = <JudgedNote>[];
  var lo = 0;
  for (final note in chart) {
    while (lo < sorted.length && sorted[lo].timeUs < note.timeUs - goodWindowUs) {
      lo++;
    }
    var best = -1;
    var bestDelta = 1 << 40;
    for (var i = lo; i < sorted.length; i++) {
      final tap = sorted[i];
      if (tap.timeUs > note.timeUs + goodWindowUs) break;
      if (used[i] || (!anyLane && tap.lane != note.lane)) continue;
      final delta = (tap.timeUs - note.timeUs).abs();
      if (delta < bestDelta) {
        bestDelta = delta;
        best = i;
      }
    }
    if (best >= 0) {
      used[best] = true;
      out.add(JudgedNote(note, judgementFor(sorted[best].timeUs - note.timeUs), sorted[best].timeUs));
    } else if (nowUs != null && note.timeUs + goodWindowUs > nowUs) {
      out.add(JudgedNote(note, null, null));
    } else {
      out.add(JudgedNote(note, Judgement.miss, null));
    }
  }
  return RhythmResult(out, used.where((u) => !u).length);
}

List<String> validateRhythmTaps(String path, List<RhythmTap> taps, int lanes) {
  final errors = <String>[];
  if (taps.length > maxRhythmTaps) errors.add('$path: at most $maxRhythmTaps taps');
  for (var i = 0; i < taps.length && errors.length < 5; i++) {
    final t = taps[i];
    if (t.timeUs < 0) errors.add('$path[$i]: time must be >= 0');
    if (t.lane < 0 || t.lane >= math.max(1, lanes)) errors.add('$path[$i]: lane out of range');
  }
  return errors;
}
