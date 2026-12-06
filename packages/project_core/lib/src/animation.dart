import 'dart:math' as math;

enum Easing { linear, easeIn, easeOut, easeInOut, hold }

double applyEasing(Easing easing, double t) {
  final u = t.isNaN ? 0.0 : t.clamp(0.0, 1.0);
  return switch (easing) {
    Easing.linear => u,
    Easing.easeIn => u * u * u,
    Easing.easeOut => 1 - math.pow(1 - u, 3).toDouble(),
    Easing.easeInOut => u < 0.5 ? 4 * u * u * u : 1 - math.pow(-2 * u + 2, 3).toDouble() / 2,
    Easing.hold => u >= 1 ? 1.0 : 0.0,
  };
}

class Keyframe {
  const Keyframe(this.timeUs, this.value, {this.easing = Easing.easeInOut});

  final int timeUs;
  final double value;
  final Easing easing;

  Keyframe copyWith({int? timeUs, double? value, Easing? easing}) =>
      Keyframe(timeUs ?? this.timeUs, value ?? this.value, easing: easing ?? this.easing);

  @override
  bool operator ==(Object other) =>
      other is Keyframe && other.timeUs == timeUs && other.value == value && other.easing == easing;

  @override
  int get hashCode => Object.hash(timeUs, value, easing);
}

class AnimatedValue {
  const AnimatedValue(this.value, [this.keys = const <Keyframe>[]]);

  final double value;
  final List<Keyframe> keys;

  bool get isAnimated => keys.isNotEmpty;

  double at(int localUs) {
    if (keys.isEmpty) return value;
    if (localUs <= keys.first.timeUs) return keys.first.value;
    if (localUs >= keys.last.timeUs) return keys.last.value;
    var lo = 0;
    var hi = keys.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (keys[mid].timeUs <= localUs) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final a = keys[lo];
    final b = keys[hi];
    final span = b.timeUs - a.timeUs;
    if (span <= 0) return b.value;
    final t = (localUs - a.timeUs) / span;
    return a.value + (b.value - a.value) * applyEasing(a.easing, t);
  }

  AnimatedValue withValue(double v) => keys.isEmpty ? AnimatedValue(v) : AnimatedValue(v, keys);

  AnimatedValue setAt(int localUs, double v, {Easing easing = Easing.easeInOut}) {
    if (keys.isEmpty) return AnimatedValue(v);
    return withKey(Keyframe(localUs, v, easing: easing));
  }

  AnimatedValue withKey(Keyframe key) {
    final next = <Keyframe>[
      for (final k in keys)
        if (k.timeUs != key.timeUs) k,
      key,
    ]..sort((a, b) => a.timeUs.compareTo(b.timeUs));
    return AnimatedValue(value, List<Keyframe>.unmodifiable(next));
  }

  AnimatedValue withoutKeyAt(int localUs) {
    final next = keys.where((k) => k.timeUs != localUs).toList();
    if (next.isEmpty) return AnimatedValue(at(localUs));
    return AnimatedValue(value, List<Keyframe>.unmodifiable(next));
  }

  AnimatedValue cleared(int localUs) => AnimatedValue(at(localUs));

  AnimatedValue shifted(int deltaUs, {required int durationUs}) {
    if (keys.isEmpty) return this;
    final inside = <Keyframe>[];
    for (final k in keys) {
      final t = k.timeUs + deltaUs;
      if (t >= 0 && t <= durationUs) inside.add(k.copyWith(timeUs: t));
    }
    final startValue = at(-deltaUs);
    final endValue = at(durationUs - deltaUs);
    if (inside.isEmpty || inside.first.timeUs > 0) {
      final before = keys.where((k) => k.timeUs + deltaUs < 0).toList();
      if (before.isNotEmpty) inside.insert(0, Keyframe(0, startValue, easing: before.last.easing));
    }
    if (inside.isEmpty || inside.last.timeUs < durationUs) {
      final after = keys.any((k) => k.timeUs + deltaUs > durationUs);
      if (after) inside.add(Keyframe(durationUs, endValue));
    }
    if (inside.isEmpty) return AnimatedValue(startValue);
    return AnimatedValue(value, List<Keyframe>.unmodifiable(inside));
  }

  List<String> validate(String path, {required double min, required double max, required int durationUs}) {
    final errors = <String>[];
    bool bad(double v) => v.isNaN || v.isInfinite || v < min || v > max;
    if (bad(value)) errors.add('$path: must be $min..$max');
    var last = -1;
    for (final k in keys) {
      if (bad(k.value)) errors.add('$path.keys: value must be $min..$max');
      if (k.timeUs < 0 || k.timeUs > durationUs) errors.add('$path.keys: time outside the layer');
      if (k.timeUs <= last) errors.add('$path.keys: times must increase');
      last = k.timeUs;
    }
    return errors;
  }

  Object toJson() => keys.isEmpty
      ? value
      : <String, Object?>{
          'value': value,
          'keys': <Object?>[
            for (final k in keys) <Object?>[k.timeUs, k.value, k.easing.name],
          ],
        };

  static AnimatedValue? fromJson(Object? json, void Function(String message) fail) {
    if (json is num) return AnimatedValue(json.toDouble());
    if (json is! Map<String, Object?>) {
      fail('expected number or animated value');
      return null;
    }
    final v = json['value'];
    if (v is! num) {
      fail('value: expected number');
      return null;
    }
    final keys = <Keyframe>[];
    final raw = json['keys'];
    if (raw is List<Object?>) {
      for (final k in raw) {
        if (k is List<Object?> && k.length >= 2 && k[0] is num && k[1] is num) {
          final easingName = k.length > 2 ? k[2] : 'easeInOut';
          final easing = Easing.values.where((e) => e.name == easingName).firstOrNull;
          if (easing == null) fail('keys: unknown easing $easingName');
          keys.add(Keyframe((k[0]! as num).round(), (k[1]! as num).toDouble(), easing: easing ?? Easing.easeInOut));
        } else {
          fail('keys: expected [timeUs, value, easing]');
        }
      }
    } else if (raw != null) {
      fail('keys: expected array');
    }
    return AnimatedValue(v.toDouble(), List<Keyframe>.unmodifiable(keys));
  }

  @override
  bool operator ==(Object other) {
    if (other is! AnimatedValue || other.value != value || other.keys.length != keys.length) return false;
    for (var i = 0; i < keys.length; i++) {
      if (other.keys[i] != keys[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(value, Object.hashAll(keys));
}

class ResolvedTransform {
  const ResolvedTransform(this.x, this.y, this.scale, this.rotation, this.opacity);

  final double x;
  final double y;
  final double scale;
  final double rotation;
  final double opacity;
}

enum TransformProperty { x, y, scale, rotation, opacity }

class Transform2D {
  const Transform2D({
    this.x = const AnimatedValue(0.5),
    this.y = const AnimatedValue(0.5),
    this.scale = const AnimatedValue(1),
    this.rotation = const AnimatedValue(0),
    this.opacity = const AnimatedValue(1),
  });

  static const Transform2D centered = Transform2D();
  static const Transform2D title = Transform2D(y: AnimatedValue(0.75));

  static const double minScale = 0.05;
  static const double maxScale = 20;

  final AnimatedValue x;
  final AnimatedValue y;
  final AnimatedValue scale;
  final AnimatedValue rotation;
  final AnimatedValue opacity;

  bool get isAnimated => x.isAnimated || y.isAnimated || scale.isAnimated || rotation.isAnimated || opacity.isAnimated;

  bool get isIdentity =>
      !isAnimated && x.value == 0.5 && y.value == 0.5 && scale.value == 1 && rotation.value == 0 && opacity.value == 1;

  ResolvedTransform at(int localUs) =>
      ResolvedTransform(x.at(localUs), y.at(localUs), scale.at(localUs), rotation.at(localUs), opacity.at(localUs));

  AnimatedValue property(TransformProperty p) => switch (p) {
        TransformProperty.x => x,
        TransformProperty.y => y,
        TransformProperty.scale => scale,
        TransformProperty.rotation => rotation,
        TransformProperty.opacity => opacity,
      };

  Transform2D withProperty(TransformProperty p, AnimatedValue v) => Transform2D(
        x: p == TransformProperty.x ? v : x,
        y: p == TransformProperty.y ? v : y,
        scale: p == TransformProperty.scale ? v : scale,
        rotation: p == TransformProperty.rotation ? v : rotation,
        opacity: p == TransformProperty.opacity ? v : opacity,
      );

  Transform2D map(AnimatedValue Function(TransformProperty p, AnimatedValue v) f) => Transform2D(
        x: f(TransformProperty.x, x),
        y: f(TransformProperty.y, y),
        scale: f(TransformProperty.scale, scale),
        rotation: f(TransformProperty.rotation, rotation),
        opacity: f(TransformProperty.opacity, opacity),
      );

  Transform2D shifted(int deltaUs, {required int durationUs}) =>
      map((_, v) => v.shifted(deltaUs, durationUs: durationUs));

  Set<int> get keyTimes => <int>{
        for (final p in TransformProperty.values)
          for (final k in property(p).keys) k.timeUs,
      };

  List<String> validate(String path, int durationUs) => <String>[
        ...x.validate('$path.x', min: -1, max: 2, durationUs: durationUs),
        ...y.validate('$path.y', min: -1, max: 2, durationUs: durationUs),
        ...scale.validate('$path.scale', min: minScale, max: maxScale, durationUs: durationUs),
        ...rotation.validate('$path.rotation', min: -3600, max: 3600, durationUs: durationUs),
        ...opacity.validate('$path.opacity', min: 0, max: 1, durationUs: durationUs),
      ];

  Map<String, Object?> toJson() => <String, Object?>{
        'x': x.toJson(),
        'y': y.toJson(),
        'scale': scale.toJson(),
        'rotation': rotation.toJson(),
        'opacity': opacity.toJson(),
      };

  static Transform2D fromJson(Object? json, Transform2D fallback, void Function(String message) fail) {
    if (json == null) return fallback;
    if (json is! Map<String, Object?>) {
      fail('expected object');
      return fallback;
    }
    AnimatedValue read(String key, AnimatedValue d) {
      if (!json.containsKey(key)) return d;
      return AnimatedValue.fromJson(json[key], (m) => fail('$key: $m')) ?? d;
    }

    return Transform2D(
      x: read('x', fallback.x),
      y: read('y', fallback.y),
      scale: read('scale', fallback.scale),
      rotation: read('rotation', fallback.rotation),
      opacity: read('opacity', fallback.opacity),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Transform2D &&
      other.x == x &&
      other.y == y &&
      other.scale == scale &&
      other.rotation == rotation &&
      other.opacity == opacity;

  @override
  int get hashCode => Object.hash(x, y, scale, rotation, opacity);
}
