import 'animation.dart';
import 'model.dart';

class TimelineException implements Exception {
  TimelineException(this.message);

  final String message;

  @override
  String toString() => 'TimelineException: $message';
}

int minLayerDurationUs(Project p) => p.canvas.fps.frameStartUs(1);

Layer? findLayer(Project p, String id) {
  for (final l in p.layers) {
    if (l.id == id) return l;
  }
  return null;
}

Layer _require(Project p, String id) {
  final l = findLayer(p, id);
  if (l == null) throw TimelineException('no layer $id');
  return l;
}

Transform2D? transformOf(Layer l) => switch (l) {
      final ImageLayer i => i.transform,
      final TextLayer t => t.transform,
      final ShapeLayer sh => sh.transform,
      final VisualizerLayer v => v.transform,
      final LyricsLayer ly => ly.transform,
      final EffectLayer fx => fx.transform,
      final RhythmLayer r => r.transform,
      UnknownLayer() => null,
    };

Layer copyLayer(Layer l, {String? id, int? startUs, int? endUs, int? z, Transform2D? transform}) => switch (l) {
      final ImageLayer i => i.copyWith(id: id, startUs: startUs, endUs: endUs, z: z, transform: transform),
      final TextLayer t => t.copyWith(id: id, startUs: startUs, endUs: endUs, z: z, transform: transform),
      final ShapeLayer sh => sh.copyWith(id: id, startUs: startUs, endUs: endUs, z: z, transform: transform),
      final VisualizerLayer v => v.copyWith(id: id, startUs: startUs, endUs: endUs, z: z, transform: transform),
      final LyricsLayer ly => ly.copyWith(id: id, startUs: startUs, endUs: endUs, z: z, transform: transform),
      final EffectLayer fx => fx.copyWith(id: id, startUs: startUs, endUs: endUs, z: z, transform: transform),
      final RhythmLayer r => r.copyWith(id: id, startUs: startUs, endUs: endUs, z: z, transform: transform),
      final UnknownLayer u => u.copyWith(id: id, startUs: startUs, endUs: endUs, z: z),
    };

Project replaceLayer(Project p, Layer layer) =>
    p.copyWith(layers: List<Layer>.unmodifiable(<Layer>[for (final l in p.layers) l.id == layer.id ? layer : l]));

Project removeLayer(Project p, String id) {
  _require(p, id);
  return p.copyWith(layers: List<Layer>.unmodifiable(p.layers.where((l) => l.id != id)));
}

String uniqueLayerId(Project p, String base) {
  final clean = base.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
  final stem = clean.isEmpty ? 'layer' : (clean.length > 48 ? clean.substring(0, 48) : clean);
  final used = <String>{for (final l in p.layers) l.id};
  if (!used.contains(stem)) return stem;
  for (var i = 2;; i++) {
    final candidate = '$stem-$i';
    if (!used.contains(candidate)) return candidate;
  }
}

int nextZ(Project p) => p.layers.isEmpty ? 0 : p.layers.map((l) => l.z).reduce((a, b) => a > b ? a : b) + 10;

Project addLayer(Project p, Layer layer) {
  if (findLayer(p, layer.id) != null) throw TimelineException('duplicate layer ${layer.id}');
  return p.copyWith(layers: List<Layer>.unmodifiable(<Layer>[...p.layers, layer]));
}

Project moveLayer(Project p, String id, int newStartUs) {
  final l = _require(p, id);
  final dur = l.durationUs;
  final maxStart = p.durationUs - dur < 0 ? 0 : p.durationUs - dur;
  final start = newStartUs.clamp(0, maxStart);
  return replaceLayer(p, copyLayer(l, startUs: start, endUs: start + dur));
}

Project trimLayerStart(Project p, String id, int newStartUs) {
  final l = _require(p, id);
  final start = newStartUs.clamp(0, l.endUs - minLayerDurationUs(p));
  final delta = start - l.startUs;
  if (delta == 0) return p;
  final newDur = l.endUs - start;
  final t = transformOf(l)?.shifted(-delta, durationUs: newDur);
  return replaceLayer(p, copyLayer(l, startUs: start, transform: t));
}

Project trimLayerEnd(Project p, String id, int newEndUs) {
  final l = _require(p, id);
  final end = newEndUs.clamp(l.startUs + minLayerDurationUs(p), p.durationUs);
  if (end == l.endUs) return p;
  final t = transformOf(l)?.shifted(0, durationUs: end - l.startUs);
  return replaceLayer(p, copyLayer(l, endUs: end, transform: t));
}

Project splitLayer(Project p, String id, int atUs, {String? newId}) {
  final l = _require(p, id);
  final min = minLayerDurationUs(p);
  if (atUs < l.startUs + min || atUs > l.endUs - min) throw TimelineException('split point is outside the layer');
  final local = atUs - l.startUs;
  final tr = transformOf(l);
  final first = copyLayer(l, endUs: atUs, transform: tr?.shifted(0, durationUs: local));
  final second = copyLayer(
    l,
    id: newId ?? uniqueLayerId(p, l.id),
    startUs: atUs,
    transform: tr?.shifted(-local, durationUs: l.endUs - atUs),
  );
  final out = <Layer>[];
  for (final x in p.layers) {
    if (x.id == id) {
      out
        ..add(first)
        ..add(second);
    } else {
      out.add(x);
    }
  }
  return p.copyWith(layers: List<Layer>.unmodifiable(out));
}

Project duplicateLayer(Project p, String id, {String? newId}) {
  final l = _require(p, id);
  final copy = copyLayer(l, id: newId ?? uniqueLayerId(p, l.id), z: nextZ(p));
  return addLayer(p, copy);
}

Project moveLayerInStack(Project p, String id, int direction) {
  _require(p, id);
  final sorted = p.layersByZ;
  final i = sorted.indexWhere((l) => l.id == id);
  final j = (i + direction.sign).clamp(0, sorted.length - 1);
  if (i == j) return p;
  final tmp = sorted[i];
  sorted[i] = sorted[j];
  sorted[j] = tmp;
  final zOf = <String, int>{for (var k = 0; k < sorted.length; k++) sorted[k].id: k * 10};
  return p.copyWith(
    layers: List<Layer>.unmodifiable(<Layer>[for (final l in p.layers) copyLayer(l, z: zOf[l.id])]),
  );
}

List<int> snapTargets(Project p, {String? exclude, int? playheadUs, Iterable<int> extra = const <int>[]}) {
  final out = <int>{0, p.durationUs};
  if (playheadUs != null) out.add(playheadUs);
  for (final l in p.layers) {
    if (l.id == exclude) continue;
    out
      ..add(l.startUs)
      ..add(l.endUs);
  }
  out.addAll(extra);
  return out.toList()..sort();
}

int snapTime(int timeUs, Iterable<int> targets, int toleranceUs) {
  var best = timeUs;
  var bestDist = toleranceUs + 1;
  for (final t in targets) {
    final d = (t - timeUs).abs();
    if (d < bestDist) {
      best = t;
      bestDist = d;
    }
  }
  return bestDist <= toleranceUs ? best : timeUs;
}

Project setLayerProperty(
  Project p,
  String id,
  AnimProperty prop,
  int timeUs,
  double value, {
  Easing easing = Easing.easeInOut,
}) {
  final l = _require(p, id);
  final tr = transformOf(l);
  if (tr == null) throw TimelineException('layer $id has no transform');
  final local = (timeUs - l.startUs).clamp(0, l.durationUs);
  final next = tr.withProperty(prop, tr.property(prop).setAt(local, value, easing: easing));
  return replaceLayer(p, copyLayer(l, transform: next));
}

bool hasKeyAt(Project p, String id, AnimProperty prop, int timeUs) {
  final l = findLayer(p, id);
  final tr = l == null ? null : transformOf(l);
  if (l == null || tr == null) return false;
  final local = timeUs - l.startUs;
  return tr.property(prop).keys.any((k) => k.timeUs == local);
}

Project toggleKeyframe(Project p, String id, AnimProperty prop, int timeUs) {
  final l = _require(p, id);
  final tr = transformOf(l);
  if (tr == null) throw TimelineException('layer $id has no transform');
  final local = (timeUs - l.startUs).clamp(0, l.durationUs);
  final v = tr.property(prop);
  final next = v.keys.any((k) => k.timeUs == local)
      ? v.withoutKeyAt(local)
      : v.withKey(Keyframe(local, v.at(local)));
  return replaceLayer(p, copyLayer(l, transform: tr.withProperty(prop, next)));
}

Project clearAnimation(Project p, String id, AnimProperty prop, int timeUs) {
  final l = _require(p, id);
  final tr = transformOf(l);
  if (tr == null) throw TimelineException('layer $id has no transform');
  final local = (timeUs - l.startUs).clamp(0, l.durationUs);
  return replaceLayer(p, copyLayer(l, transform: tr.withProperty(prop, tr.property(prop).cleared(local))));
}

Project setProjectDuration(Project p, int durationUs) {
  final min = minLayerDurationUs(p);
  final d = durationUs < min ? min : durationUs;
  final layers = <Layer>[];
  for (final l in p.layers) {
    if (l.startUs >= d - min) {
      final start = d - min < 0 ? 0 : d - min;
      final tr = transformOf(l)?.shifted(0, durationUs: d - start);
      layers.add(copyLayer(l, startUs: start, endUs: d, transform: tr));
    } else if (l.endUs > d) {
      layers.add(copyLayer(l, endUs: d, transform: transformOf(l)?.shifted(0, durationUs: d - l.startUs)));
    } else {
      layers.add(l);
    }
  }
  return p.copyWith(durationUs: d, layers: List<Layer>.unmodifiable(layers));
}

Easing? keyEasingAt(Project p, String id, int timeUs) {
  final l = findLayer(p, id);
  final tr = l == null ? null : transformOf(l);
  if (l == null || tr == null) return null;
  final local = timeUs - l.startUs;
  for (final prop in AnimProperty.values) {
    for (final k in tr.property(prop).keys) {
      if (k.timeUs == local) return k.easing;
    }
  }
  return null;
}

Project setKeyEasing(Project p, String id, int timeUs, Easing easing) {
  final l = _require(p, id);
  final tr = transformOf(l);
  if (tr == null) throw TimelineException('layer $id has no transform');
  final local = timeUs - l.startUs;
  final next = tr.map((_, v) {
    if (!v.keys.any((k) => k.timeUs == local)) return v;
    return AnimatedValue(v.value, List<Keyframe>.unmodifiable(<Keyframe>[
      for (final k in v.keys) k.timeUs == local ? k.copyWith(easing: easing) : k,
    ]));
  });
  return replaceLayer(p, copyLayer(l, transform: next));
}

Project stretchToDuration(Project p, int durationUs) {
  final old = p.durationUs;
  final min = minLayerDurationUs(p);
  final d = durationUs < min ? min : durationUs;
  final layers = <Layer>[];
  for (final l in p.layers) {
    final tr = transformOf(l);
    if (l.startUs == 0 && l.endUs == old) {
      final moved = tr?.map((_, v) => v.keys.isEmpty
          ? v
          : AnimatedValue(v.value, List<Keyframe>.unmodifiable(<Keyframe>[
              for (final k in v.keys) k.timeUs == old ? k.copyWith(timeUs: d) : k,
            ])));
      layers.add(copyLayer(l, endUs: d, transform: moved?.shifted(0, durationUs: d)));
    } else if (l.startUs >= d - min) {
      final start = d - min < 0 ? 0 : d - min;
      layers.add(copyLayer(l, startUs: start, endUs: d, transform: tr?.shifted(0, durationUs: d - start)));
    } else if (l.endUs > d) {
      layers.add(copyLayer(l, endUs: d, transform: tr?.shifted(0, durationUs: d - l.startUs)));
    } else {
      layers.add(l);
    }
  }
  return p.copyWith(durationUs: d, layers: List<Layer>.unmodifiable(layers));
}
