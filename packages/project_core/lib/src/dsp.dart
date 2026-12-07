import 'dart:math' as math;
import 'dart:typed_data';

import 'time.dart';

const int featureRate = 100;
const int featureBands = 32;
const double minBandHz = 30;
const double maxBandHz = 16000;

class Fft {
  Fft(this.size)
      : assert(size > 0 && (size & (size - 1)) == 0),
        _cos = Float64List(size ~/ 2),
        _sin = Float64List(size ~/ 2),
        _rev = Int32List(size) {
    for (var i = 0; i < size ~/ 2; i++) {
      _cos[i] = math.cos(-2 * math.pi * i / size);
      _sin[i] = math.sin(-2 * math.pi * i / size);
    }
    var bits = 0;
    while ((1 << bits) < size) {
      bits++;
    }
    for (var i = 0; i < size; i++) {
      var r = 0;
      for (var b = 0; b < bits; b++) {
        if ((i >> b) & 1 == 1) r |= 1 << (bits - 1 - b);
      }
      _rev[i] = r;
    }
  }

  final int size;
  final Float64List _cos;
  final Float64List _sin;
  final Int32List _rev;

  void transform(Float64List re, Float64List im) {
    final n = size;
    for (var i = 0; i < n; i++) {
      final j = _rev[i];
      if (j > i) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }
    for (var len = 2; len <= n; len <<= 1) {
      final half = len >> 1;
      final step = n ~/ len;
      for (var start = 0; start < n; start += len) {
        for (var k = 0; k < half; k++) {
          final wr = _cos[k * step];
          final wi = _sin[k * step];
          final a = start + k;
          final b = a + half;
          final xr = re[b] * wr - im[b] * wi;
          final xi = re[b] * wi + im[b] * wr;
          re[b] = re[a] - xr;
          im[b] = im[a] - xi;
          re[a] += xr;
          im[a] += xi;
        }
      }
    }
  }
}

class AudioFeatures {
  AudioFeatures({
    required this.sampleRate,
    required this.durationUs,
    required this.frames,
    required this.bands,
    required this.rms,
    required this.onset,
  });

  final int sampleRate;
  final int durationUs;
  final int frames;
  final Float32List bands;
  final Float32List rms;
  final Float32List onset;

  int frameAtUs(int timeUs) => timeUs <= 0 ? 0 : (timeUs * featureRate) ~/ microsPerSecond;

  double _lerp(Float32List data, int stride, int offset, int timeUs) {
    if (frames == 0) return 0;
    final pos = timeUs * featureRate / microsPerSecond;
    if (pos <= 0) return data[offset];
    final i = pos.floor();
    if (i >= frames - 1) return data[(frames - 1) * stride + offset];
    final f = pos - i;
    return data[i * stride + offset] * (1 - f) + data[(i + 1) * stride + offset] * f;
  }

  double bandAt(int band, int timeUs) => _lerp(bands, featureBands, band.clamp(0, featureBands - 1), timeUs);

  double rmsAt(int timeUs) => _lerp(rms, 1, 0, timeUs);

  double onsetAt(int timeUs) => _lerp(onset, 1, 0, timeUs);

  static const int _magic = 0x31464249;

  Uint8List toBytes() {
    final header = 4 * 4 + 8;
    final total = header + (bands.length + rms.length + onset.length) * 4;
    final out = ByteData(total);
    out.setUint32(0, _magic, Endian.little);
    out.setInt32(4, sampleRate, Endian.little);
    out.setInt32(8, frames, Endian.little);
    out.setInt32(12, featureBands, Endian.little);
    out.setInt64(16, durationUs, Endian.little);
    var p = header;
    for (final list in <Float32List>[bands, rms, onset]) {
      for (final v in list) {
        out.setFloat32(p, v, Endian.little);
        p += 4;
      }
    }
    return out.buffer.asUint8List();
  }

  static AudioFeatures? fromBytes(Uint8List bytes) {
    if (bytes.length < 24) return null;
    final b = ByteData.sublistView(bytes);
    if (b.getUint32(0, Endian.little) != _magic) return null;
    final sampleRate = b.getInt32(4, Endian.little);
    final frames = b.getInt32(8, Endian.little);
    final nb = b.getInt32(12, Endian.little);
    final durationUs = b.getInt64(16, Endian.little);
    if (nb != featureBands || frames < 0 || frames > 100000000) return null;
    final expected = 24 + frames * (featureBands + 2) * 4;
    if (bytes.length != expected) return null;
    Float32List read(int offset, int count) {
      final l = Float32List(count);
      for (var i = 0; i < count; i++) {
        l[i] = b.getFloat32(offset + i * 4, Endian.little);
      }
      return l;
    }

    final bands = read(24, frames * featureBands);
    final rms = read(24 + frames * featureBands * 4, frames);
    final onset = read(24 + frames * (featureBands + 1) * 4, frames);
    return AudioFeatures(sampleRate: sampleRate, durationUs: durationUs, frames: frames, bands: bands, rms: rms, onset: onset);
  }
}

List<int> _bandEdges(int fftSize, int sampleRate) {
  final edges = <int>[];
  final nyquistBin = fftSize ~/ 2;
  for (var i = 0; i <= featureBands; i++) {
    final hz = minBandHz * math.pow(maxBandHz / minBandHz, i / featureBands);
    var bin = (hz * fftSize / sampleRate).round().clamp(1, nyquistBin);
    if (edges.isNotEmpty && bin <= edges.last) bin = math.min(edges.last + 1, nyquistBin);
    edges.add(bin);
  }
  return edges;
}

double _percentile(List<double> values, double p) {
  if (values.isEmpty) return 0;
  final sorted = List<double>.of(values)..sort();
  final idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
  return sorted[idx];
}

AudioFeatures computeFeatures(Float32List mono, int sampleRate) {
  final fftSize = sampleRate > 32000 ? 2048 : 1024;
  final hop = math.max(1, (sampleRate / featureRate).round());
  final durationUs = sampleCountToUs(mono.length, sampleRate);
  final frames = mono.isEmpty ? 0 : (mono.length + hop - 1) ~/ hop;
  final fft = Fft(fftSize);
  final window = Float64List(fftSize);
  for (var i = 0; i < fftSize; i++) {
    window[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / (fftSize - 1));
  }
  final edges = _bandEdges(fftSize, sampleRate);
  final re = Float64List(fftSize);
  final im = Float64List(fftSize);
  final logBands = Float64List(frames * featureBands);
  final rmsRaw = Float64List(frames);
  final flux = Float64List(frames);
  final prev = Float64List(featureBands);
  for (var f = 0; f < frames; f++) {
    final center = f * hop;
    final start = center - fftSize ~/ 2;
    for (var i = 0; i < fftSize; i++) {
      final s = start + i;
      re[i] = (s >= 0 && s < mono.length ? mono[s] : 0.0) * window[i];
      im[i] = 0;
    }
    var sq = 0.0;
    final rEnd = math.min(mono.length, center + hop);
    for (var s = center; s < rEnd; s++) {
      sq += mono[s] * mono[s];
    }
    rmsRaw[f] = rEnd > center ? math.sqrt(sq / (rEnd - center)) : 0;
    fft.transform(re, im);
    var fl = 0.0;
    for (var b = 0; b < featureBands; b++) {
      final lo = edges[b];
      final hi = math.max(lo + 1, edges[b + 1]);
      var sum = 0.0;
      for (var k = lo; k < hi; k++) {
        sum += math.sqrt(re[k] * re[k] + im[k] * im[k]);
      }
      final v = math.log(1 + 10 * sum / (hi - lo)) / math.ln10;
      logBands[f * featureBands + b] = v;
      if (f > 0) fl += math.max(0, v - prev[b]);
      prev[b] = v;
    }
    flux[f] = fl;
  }
  final bands = Float32List(frames * featureBands);
  final globalTop = math.max(1e-6, _percentile(logBands.toList(), 0.98));
  for (var b = 0; b < featureBands; b++) {
    final col = <double>[for (var f = 0; f < frames; f++) logBands[f * featureBands + b]];
    final top = math.max(globalTop * 0.35, _percentile(col, 0.98));
    for (var f = 0; f < frames; f++) {
      bands[f * featureBands + b] = (logBands[f * featureBands + b] / top).clamp(0.0, 1.0);
    }
  }
  final rmsTop = math.max(1e-9, _percentile(rmsRaw.toList(), 0.99));
  final rms = Float32List(frames);
  for (var f = 0; f < frames; f++) {
    rms[f] = (rmsRaw[f] / rmsTop).clamp(0.0, 1.0);
  }
  final onset = Float32List(frames);
  const avg = featureRate ~/ 4;
  const latency = 2;
  var running = 0.0;
  for (var f = 0; f < frames; f++) {
    running += flux[f];
    if (f >= avg) running -= flux[f - avg];
    final mean = running / math.min(f + 1, avg);
    final target = f + latency;
    if (target < frames) onset[target] = math.max(0, flux[f] - mean).toDouble();
  }
  final onsetTop = math.max(1e-9, _percentile(onset.map((e) => e.toDouble()).toList(), 0.995));
  for (var f = 0; f < frames; f++) {
    onset[f] = (onset[f] / onsetTop).clamp(0.0, 1.0);
  }
  return AudioFeatures(sampleRate: sampleRate, durationUs: durationUs, frames: frames, bands: bands, rms: rms, onset: onset);
}

int sampleCountToUs(int samples, int sampleRate) => sampleRate <= 0 ? 0 : (samples * microsPerSecond) ~/ sampleRate;

class TempoEstimate {
  const TempoEstimate({required this.bpm, required this.confidence, required this.offsetUs, this.manual = false});

  final double bpm;
  final double confidence;
  final int offsetUs;
  final bool manual;

  int get periodUs => (60 * microsPerSecond / bpm).round();

  int beatIndexAt(int timeUs) => ((timeUs - offsetUs) / periodUs).floor();

  List<int> beatsBetween(int fromUs, int toUs) {
    if (bpm <= 0 || toUs <= fromUs) return const <int>[];
    final p = 60 * microsPerSecond / bpm;
    final first = ((fromUs - offsetUs) / p).ceil();
    final out = <int>[];
    for (var k = first; out.length < 20000; k++) {
      final t = (offsetUs + k * p).round();
      if (t >= toUs) break;
      if (t >= fromUs) out.add(t);
    }
    return out;
  }

  TempoEstimate copyWith({double? bpm, int? offsetUs, bool? manual}) => TempoEstimate(
        bpm: bpm ?? this.bpm,
        confidence: confidence,
        offsetUs: offsetUs ?? this.offsetUs,
        manual: manual ?? this.manual,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'bpm': bpm,
        'confidence': confidence,
        'offsetUs': offsetUs,
        'manual': manual,
      };

  static TempoEstimate? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final bpm = json['bpm'];
    final conf = json['confidence'];
    final off = json['offsetUs'];
    if (bpm is! num || off is! num || bpm < 30 || bpm > 300) return null;
    return TempoEstimate(
      bpm: bpm.toDouble(),
      confidence: conf is num ? conf.toDouble().clamp(0.0, 1.0) : 0,
      offsetUs: off.round(),
      manual: json['manual'] == true,
    );
  }
}

double _ac(Float64List x, double lag) {
  final l0 = lag.floor();
  final f = lag - l0;
  double at(int l) {
    if (l <= 0 || l >= x.length) return 0;
    var s = 0.0;
    for (var i = l; i < x.length; i++) {
      s += x[i] * x[i - l];
    }
    return s / (x.length - l);
  }

  return at(l0) * (1 - f) + at(l0 + 1) * f;
}

TempoEstimate? estimateTempo(AudioFeatures features, {double minBpm = 60, double maxBpm = 200}) {
  final n = features.frames;
  if (n < featureRate * 4) return null;
  final x = Float64List(n);
  var mean = 0.0;
  for (var i = 0; i < n; i++) {
    mean += features.onset[i];
  }
  mean /= n;
  for (var i = 0; i < n; i++) {
    final a = i > 0 ? features.onset[i - 1] : features.onset[i];
    final c = i < n - 1 ? features.onset[i + 1] : features.onset[i];
    x[i] = 0.25 * a + 0.5 * features.onset[i] + 0.25 * c - mean;
  }
  final minLag = (60 * featureRate / maxBpm).floor();
  final maxLag = (60 * featureRate / minBpm).ceil();
  final acCache = <int, double>{};
  double acInt(int l) => acCache.putIfAbsent(l, () => _ac(x, l.toDouble()));
  double acAt(double lag) {
    final l0 = lag.floor();
    final f = lag - l0;
    return acInt(l0) * (1 - f) + acInt(l0 + 1) * f;
  }

  double score(double lag) {
    final bpm = 60 * featureRate / lag;
    final prior = math.exp(-0.5 * math.pow(math.log(bpm / 120) / math.ln2 / 0.9, 2));
    return (acAt(lag) + 0.5 * acAt(lag * 2) + 0.33 * acAt(lag * 3)) * (0.6 + 0.4 * prior);
  }

  var bestLag = 0.0;
  var best = -double.infinity;
  final scores = <double>[];
  for (var l = minLag; l <= maxLag; l++) {
    final sc = score(l.toDouble());
    scores.add(sc);
    if (sc > best) {
      best = sc;
      bestLag = l.toDouble();
    }
  }
  if (best <= 0) return null;
  var refined = bestLag;
  var refinedScore = best;
  for (var d = -1.0; d <= 1.0; d += 0.05) {
    final lag = bestLag + d;
    if (lag < minLag || lag > maxLag) continue;
    final sc = score(lag);
    if (sc > refinedScore) {
      refinedScore = sc;
      refined = lag;
    }
  }
  var second = 0.0;
  for (var l = minLag; l <= maxLag; l++) {
    final ratio = l / refined;
    final nearHarmonic = <double>[0.5, 1, 2, 1.5, 2 / 3].any((h) => (ratio - h).abs() < 0.08 * h);
    if (nearHarmonic) continue;
    second = math.max(second, scores[l - minLag]);
  }
  final confidence = (1 - math.max(0, second) / refinedScore).clamp(0.0, 1.0);
  var bestPhase = 0;
  var bestPhaseScore = -1.0;
  for (var phase = 0; phase < refined.ceil(); phase++) {
    var s = 0.0;
    for (var t = phase.toDouble(); t < n; t += refined) {
      final i = t.round();
      if (i < n) s += features.onset[i];
    }
    if (s > bestPhaseScore) {
      bestPhaseScore = s;
      bestPhase = phase;
    }
  }
  var period = refined;
  var offsetFrames = bestPhase.toDouble();
  for (var pass = 0; pass < 2; pass++) {
    final fit = _fitBeatGrid(features.onset, offsetFrames, period);
    if (fit == null) break;
    final (a, b) = fit;
    if ((b - period).abs() > period * 0.03 || b < minLag * 0.97 || b > maxLag * 1.03) break;
    period = b;
    offsetFrames = a;
  }
  offsetFrames %= period;
  final bpm = 60 * featureRate / period;
  return TempoEstimate(
    bpm: double.parse(bpm.toStringAsFixed(2)),
    confidence: double.parse(confidence.toStringAsFixed(3)),
    offsetUs: (offsetFrames * microsPerSecond / featureRate).round(),
  );
}

(double, double)? _fitBeatGrid(Float32List onset, double offset, double period) {
  final n = onset.length;
  final win = math.max(2, (period * 0.15).round());
  var sw = 0.0, sk = 0.0, sp = 0.0, skk = 0.0, skp = 0.0;
  var count = 0;
  for (var k = 0;; k++) {
    final c = offset + k * period;
    if (c >= n) break;
    final ci = c.round();
    var bi = -1;
    var bv = 0.0;
    final lo = math.max(1, ci - win);
    final hi = math.min(n - 2, ci + win);
    for (var i = lo; i <= hi; i++) {
      final v = onset[i];
      if (v > bv && v >= onset[i - 1] && v >= onset[i + 1]) {
        bv = v;
        bi = i;
      }
    }
    if (bi < 0 || bv < 0.1) continue;
    final y0 = onset[bi - 1], y1 = onset[bi], y2 = onset[bi + 1];
    final den = y0 - 2 * y1 + y2;
    final delta = den.abs() > 1e-9 ? (0.5 * (y0 - y2) / den).clamp(-0.5, 0.5) : 0.0;
    final pos = bi + delta;
    final kd = k.toDouble();
    sw += bv;
    sk += bv * kd;
    sp += bv * pos;
    skk += bv * kd * kd;
    skp += bv * kd * pos;
    count++;
  }
  if (count < 6) return null;
  final denom = sw * skk - sk * sk;
  if (denom.abs() < 1e-9) return null;
  final b = (sw * skp - sk * sp) / denom;
  final a = (sp - b * sk) / sw;
  return (a, b);
}

class HookCandidate {
  const HookCandidate({required this.startUs, required this.score, required this.energy, required this.repetition});

  final int startUs;
  final double score;
  final double energy;
  final double repetition;
}

List<HookCandidate> findHooks(AudioFeatures f, int lengthUs, {TempoEstimate? tempo, int count = 3}) {
  final total = f.durationUs;
  if (total <= lengthUs || f.frames == 0) {
    return <HookCandidate>[const HookCandidate(startUs: 0, score: 1, energy: 1, repetition: 0)];
  }
  final seconds = (f.frames / featureRate).floor();
  final secFeat = <Float64List>[];
  final secRms = Float64List(seconds);
  final secOnset = Float64List(seconds);
  for (var s = 0; s < seconds; s++) {
    final v = Float64List(featureBands);
    for (var fr = s * featureRate; fr < (s + 1) * featureRate && fr < f.frames; fr++) {
      for (var b = 0; b < featureBands; b++) {
        v[b] += f.bands[fr * featureBands + b];
      }
      secRms[s] += f.rms[fr];
      secOnset[s] += f.onset[fr];
    }
    var norm = 0.0;
    for (final x in v) {
      norm += x * x;
    }
    norm = math.sqrt(norm);
    if (norm > 0) {
      for (var b = 0; b < featureBands; b++) {
        v[b] /= norm;
      }
    }
    secFeat.add(v);
    secRms[s] /= featureRate;
    secOnset[s] /= featureRate;
  }
  final win = math.max(1, (lengthUs / microsPerSecond).round());
  final sim = Float32List(seconds * seconds);
  for (var a = 0; a < seconds; a++) {
    for (var b = a; b < seconds; b++) {
      var v = 0.0;
      for (var k = 0; k < featureBands; k++) {
        v += secFeat[a][k] * secFeat[b][k];
      }
      sim[a * seconds + b] = v;
      sim[b * seconds + a] = v;
    }
  }
  double cos(int a, int b) => sim[a * seconds + b];

  final stepUs = microsPerSecond ~/ 2;
  final candidates = <HookCandidate>[];
  var maxEnergy = 1e-9;
  var maxOnset = 1e-9;
  final raw = <(int, double, double, double)>[];
  for (var start = 0; start + lengthUs <= total; start += stepUs) {
    var snapped = start;
    if (tempo != null && tempo.confidence >= 0.3) {
      final bar = tempo.periodUs * 4;
      final k = ((start - tempo.offsetUs) / bar).round();
      snapped = (tempo.offsetUs + k * bar).clamp(0, total - lengthUs);
    }
    final s0 = snapped ~/ microsPerSecond;
    if (s0 + win > seconds) continue;
    var e = 0.0;
    var o = 0.0;
    for (var s = s0; s < s0 + win; s++) {
      e += secRms[s];
      o += secOnset[s];
    }
    e /= win;
    o /= win;
    var bestRep = 0.0;
    for (var other = 0; other + win <= seconds; other++) {
      if ((other - s0).abs() < win) continue;
      var acc = 0.0;
      for (var k = 0; k < win; k++) {
        acc += cos(s0 + k, other + k);
      }
      bestRep = math.max(bestRep, acc / win);
    }
    maxEnergy = math.max(maxEnergy, e);
    maxOnset = math.max(maxOnset, o);
    raw.add((snapped, e, o, bestRep));
  }
  for (final r in raw) {
    final energy = r.$2 / maxEnergy;
    final onset = r.$3 / maxOnset;
    final rep = r.$4.clamp(0.0, 1.0);
    final intro = r.$1 < 5 * microsPerSecond ? 0.9 : 1.0;
    final score = (0.55 * energy + 0.25 * rep + 0.2 * onset) * intro;
    candidates.add(HookCandidate(startUs: r.$1, score: score, energy: energy, repetition: rep));
  }
  candidates.sort((a, b) => b.score.compareTo(a.score));
  final picked = <HookCandidate>[];
  for (final c in candidates) {
    if (picked.any((p) => (p.startUs - c.startUs).abs() < lengthUs ~/ 2)) continue;
    picked.add(c);
    if (picked.length >= count) break;
  }
  return picked;
}

Float32List smoothBands(AudioFeatures f, {required double attackMs, required double releaseMs}) {
  final out = Float32List(f.bands.length);
  final dt = 1000 / featureRate;
  final a = attackMs <= 0 ? 1.0 : 1 - math.exp(-dt / attackMs);
  final r = releaseMs <= 0 ? 1.0 : 1 - math.exp(-dt / releaseMs);
  for (var b = 0; b < featureBands; b++) {
    var y = 0.0;
    for (var i = 0; i < f.frames; i++) {
      final x = f.bands[i * featureBands + b];
      y += (x > y ? a : r) * (x - y);
      out[i * featureBands + b] = y;
    }
  }
  return out;
}

class OnsetEvent {
  const OnsetEvent(this.timeUs, this.strength, this.centroid);

  final int timeUs;
  final double strength;
  final double centroid;
}

List<OnsetEvent> detectOnsets(AudioFeatures f, {double threshold = 0.25, int minGapMs = 110}) {
  final out = <OnsetEvent>[];
  final gap = (minGapMs * featureRate / 1000).ceil();
  var last = -gap;
  for (var i = 1; i < f.frames - 1; i++) {
    final v = f.onset[i];
    if (v < threshold) continue;
    var isPeak = true;
    for (var k = -3; k <= 3; k++) {
      final j = i + k;
      if (k == 0 || j < 0 || j >= f.frames) continue;
      if (f.onset[j] > v || (k < 0 && f.onset[j] == v)) {
        isPeak = false;
        break;
      }
    }
    if (!isPeak || i - last < gap) continue;
    var mean = 0.0;
    var n = 0;
    for (var j = math.max(0, i - featureRate ~/ 2); j < math.min(f.frames, i + featureRate ~/ 2); j++) {
      mean += f.onset[j];
      n++;
    }
    mean /= math.max(1, n);
    if (v < mean * 1.4) continue;
    var wsum = 0.0;
    var esum = 0.0;
    for (var b = 0; b < featureBands; b++) {
      final e = f.bands[i * featureBands + b];
      wsum += e * b;
      esum += e;
    }
    final centroid = esum <= 0 ? 0.5 : (wsum / esum) / (featureBands - 1);
    out.add(OnsetEvent(i * microsPerSecond ~/ featureRate, v, centroid.clamp(0.0, 1.0)));
    last = i;
  }
  return out;
}
