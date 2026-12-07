import 'animation.dart';
import 'lyrics.dart';
import 'model.dart';
import 'text_style.dart';
import 'time.dart';
import 'timeline.dart';

const String templateExtraKey = 'template';
const String artistLayerId = 'artist';
const String labelLayerId = 'label';

class TemplateInput {
  const TemplateInput({
    required this.title,
    required this.artist,
    required this.durationUs,
    this.coverAssetId,
    this.label = '',
    this.lyrics = const <LyricLine>[],
  });

  final String title;
  final String artist;
  final int durationUs;
  final String? coverAssetId;
  final String label;
  final List<LyricLine> lyrics;
}

class ProjectTemplate {
  const ProjectTemplate(this.id, this.build, {this.needsCover = false, this.handlesLyrics = false});

  final String id;
  final List<Layer> Function(TemplateInput input) build;
  final bool needsCover;
  final bool handlesLyrics;
}

const int _ms = 1000;

AnimatedValue _ramp(double from, double to, int startUs, int endUs, {Easing easing = Easing.easeInOut}) =>
    AnimatedValue(to, <Keyframe>[Keyframe(startUs, from, easing: easing), Keyframe(endUs, to)]);

AnimatedValue _fadeIn(int d, {int delay = 0, int length = 600 * _ms}) {
  final end = (delay + length).clamp(1, d < 1 ? 1 : d);
  final start = delay.clamp(0, end - 1);
  return _ramp(0, 1, start, end, easing: Easing.easeOut);
}

int _clampTime(int t, int d) => t.clamp(0, d);

ShapeLayer _background(int d, int color, [int? color2]) =>
    ShapeLayer(id: 'bg', startUs: 0, endUs: d, z: 0, color: color, color2: color2);

ImageLayer? _cover(TemplateInput i, {ImageFit fit = ImageFit.cover, Transform2D transform = Transform2D.centered}) {
  final id = i.coverAssetId;
  if (id == null) return null;
  return ImageLayer(id: 'cover', startUs: 0, endUs: i.durationUs, z: 10, assetId: id, fit: fit, transform: transform);
}

TextLayer _title(TemplateInput i, TextAppearance style, Transform2D transform) =>
    TextLayer(id: 'title', startUs: 0, endUs: i.durationUs, z: 40, text: i.title, style: style, transform: transform);

TextLayer? _artist(TemplateInput i, TextAppearance style, Transform2D transform) {
  if (i.artist.trim().isEmpty) return null;
  return TextLayer(id: artistLayerId, startUs: 0, endUs: i.durationUs, z: 41, text: i.artist, style: style, transform: transform);
}

List<Layer> _compact(List<Layer?> layers) => <Layer>[for (final l in layers) if (l != null) l];

final List<ProjectTemplate> projectTemplates = <ProjectTemplate>[
  ProjectTemplate('minimal', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFF14161B, 0xFF0A0B0E),
      _cover(i,
          fit: ImageFit.contain,
          transform: Transform2D(y: const AnimatedValue(0.4), scale: _ramp(0.78, 0.82, 0, d, easing: Easing.linear))),
      _title(
        i,
        const TextAppearance(size: 0.042, box: null, weight: 700),
        Transform2D(y: const AnimatedValue(0.78), opacity: _fadeIn(d, delay: 200 * _ms)),
      ),
      _artist(
        i,
        const TextAppearance(size: 0.026, weight: 400, color: 0xFFA7AFBD, box: null, letterSpacing: 0.04),
        Transform2D(y: const AnimatedValue(0.835), opacity: _fadeIn(d, delay: 500 * _ms)),
      ),
    ]);
  }),
  ProjectTemplate('coverZoom', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFF0A0B0E),
      _cover(i, transform: Transform2D(scale: _ramp(1, 1.14, 0, d, easing: Easing.linear))),
      ShapeLayer(
        id: 'shade',
        startUs: 0,
        endUs: d,
        z: 20,
        width: 1,
        height: 0.5,
        color: 0x000A0B0E,
        color2: 0xE60A0B0E,
        transform: const Transform2D(y: AnimatedValue(0.75)),
      ),
      _title(
        i,
        const TextAppearance(font: 'Montserrat', weight: 900, size: 0.05, uppercase: true, box: null, letterSpacing: 0.02),
        Transform2D(y: _ramp(0.82, 0.8, 0, 900 * _ms, easing: Easing.easeOut), opacity: _fadeIn(d, length: 900 * _ms)),
      ),
      _artist(
        i,
        const TextAppearance(font: 'Montserrat', weight: 400, size: 0.026, color: 0xFFD8DCE3, box: null, letterSpacing: 0.12, uppercase: true),
        Transform2D(y: const AnimatedValue(0.86), opacity: _fadeIn(d, delay: 400 * _ms, length: 900 * _ms)),
      ),
    ]);
  }, needsCover: true),
  ProjectTemplate('cinematic', (i) {
    final d = i.durationUs;
    final barIn = _clampTime(700 * _ms, d);
    return _compact(<Layer?>[
      _background(d, 0xFF000000),
      _cover(i, transform: Transform2D(scale: _ramp(1.1, 1, 0, d, easing: Easing.easeOut))),
      ShapeLayer(
        id: 'barTop',
        startUs: 0,
        endUs: d,
        z: 20,
        height: 0.13,
        color: 0xFF000000,
        transform: Transform2D(y: _ramp(-0.07, 0.065, 0, barIn, easing: Easing.easeOut)),
      ),
      ShapeLayer(
        id: 'barBottom',
        startUs: 0,
        endUs: d,
        z: 20,
        height: 0.13,
        color: 0xFF000000,
        transform: Transform2D(y: _ramp(1.07, 0.935, 0, barIn, easing: Easing.easeOut)),
      ),
      _title(
        i,
        const TextAppearance(font: 'Playfair Display', weight: 700, size: 0.046, box: null, shadow: TextShadow()),
        Transform2D(y: const AnimatedValue(0.72), opacity: _fadeIn(d, delay: 900 * _ms, length: 1200 * _ms)),
      ),
      _artist(
        i,
        const TextAppearance(size: 0.022, weight: 400, box: null, uppercase: true, letterSpacing: 0.35, color: 0xFFD8DCE3),
        Transform2D(y: const AnimatedValue(0.935), opacity: _fadeIn(d, delay: 1400 * _ms, length: 1000 * _ms)),
      ),
    ]);
  }, needsCover: true),
  ProjectTemplate('poster', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFFE9E3D6),
      _cover(i,
          fit: ImageFit.contain,
          transform: Transform2D(y: const AnimatedValue(0.37), scale: _ramp(0.72, 0.76, 0, d, easing: Easing.linear))),
      _title(
        i,
        const TextAppearance(font: 'Unbounded', weight: 900, size: 0.052, color: 0xFF14161B, uppercase: true, box: null, lineHeight: 1.05),
        Transform2D(y: const AnimatedValue(0.76), opacity: _fadeIn(d)),
      ),
      _artist(
        i,
        const TextAppearance(weight: 700, size: 0.026, color: 0xFF3B3F47, box: null, letterSpacing: 0.08),
        Transform2D(y: const AnimatedValue(0.84), opacity: _fadeIn(d, delay: 300 * _ms)),
      ),
      ShapeLayer(
        id: 'rule',
        startUs: 0,
        endUs: d,
        z: 30,
        width: 0.2,
        height: 0.004,
        color: 0xFF14161B,
        transform: Transform2D(y: const AnimatedValue(0.88), scale: _ramp(0.05, 1, 300 * _ms, _clampTime(1100 * _ms, d), easing: Easing.easeOut)),
      ),
    ]);
  }),
  ProjectTemplate('split', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFF0F1115),
      _cover(i, transform: Transform2D(y: const AnimatedValue(0.32), scale: _ramp(1, 1.06, 0, d, easing: Easing.linear))),
      ShapeLayer(
        id: 'panel',
        startUs: 0,
        endUs: d,
        z: 20,
        height: 0.42,
        color: 0xFF0F1115,
        transform: Transform2D(y: _ramp(1.2, 0.79, 0, _clampTime(800 * _ms, d), easing: Easing.easeOut)),
      ),
      _title(
        i,
        const TextAppearance(font: 'Oswald', weight: 700, size: 0.058, uppercase: true, box: null, letterSpacing: 0.03),
        Transform2D(y: const AnimatedValue(0.72), opacity: _fadeIn(d, delay: 700 * _ms)),
      ),
      _artist(
        i,
        const TextAppearance(font: 'Oswald', weight: 400, size: 0.03, color: 0xFF9AB8FF, box: null, uppercase: true, letterSpacing: 0.1),
        Transform2D(y: const AnimatedValue(0.8), opacity: _fadeIn(d, delay: 1000 * _ms)),
      ),
    ]);
  }, needsCover: true),
  ProjectTemplate('retro', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFF2A1B3D, 0xFFB5543A),
      _cover(i,
          fit: ImageFit.contain,
          transform: Transform2D(
            y: const AnimatedValue(0.4),
            scale: const AnimatedValue(0.66),
            rotation: _ramp(-3, 3, 0, d, easing: Easing.easeInOut),
          )),
      _title(
        i,
        const TextAppearance(
          font: 'Rubik',
          weight: 900,
          size: 0.054,
          uppercase: true,
          color: 0xFFFFE3A3,
          box: null,
          stroke: TextStroke(color: 0xFF2A1B3D, width: 0.06),
          shadow: TextShadow(color: 0xFFB5543A, blur: 0, dx: 0.06, dy: 0.06),
        ),
        Transform2D(y: const AnimatedValue(0.75), scale: _ramp(0.85, 1, 0, 700 * _ms, easing: Easing.easeOut), opacity: _fadeIn(d, length: 400 * _ms)),
      ),
      _artist(
        i,
        const TextAppearance(font: 'Caveat', weight: 700, size: 0.04, color: 0xFFFFF4E0, box: null),
        Transform2D(y: const AnimatedValue(0.825), opacity: _fadeIn(d, delay: 500 * _ms)),
      ),
    ]);
  }),
  ProjectTemplate('teaser', (i) {
    final d = i.durationUs;
    final reveal = _clampTime(d ~/ 3, d);
    return _compact(<Layer?>[
      _background(d, 0xFF08090B),
      _cover(i, transform: Transform2D(scale: _ramp(1.2, 1.05, 0, d, easing: Easing.easeOut), opacity: _ramp(0.15, 0.45, 0, reveal))),
      TextLayer(
        id: labelLayerId,
        startUs: 0,
        endUs: d,
        z: 42,
        text: i.label,
        style: const TextAppearance(size: 0.022, weight: 700, uppercase: true, letterSpacing: 0.45, color: 0xFF9AB8FF, box: null),
        transform: Transform2D(y: const AnimatedValue(0.4), opacity: _fadeIn(d, length: 800 * _ms)),
      ),
      _title(
        i,
        const TextAppearance(font: 'Unbounded', weight: 700, size: 0.05, box: null),
        Transform2D(
          y: const AnimatedValue(0.48),
          scale: _ramp(0.9, 1, reveal ~/ 2, reveal, easing: Easing.easeOut),
          opacity: _ramp(0, 1, reveal ~/ 2, reveal, easing: Easing.easeOut),
        ),
      ),
      _artist(
        i,
        const TextAppearance(size: 0.026, weight: 400, color: 0xFFA7AFBD, box: null, letterSpacing: 0.08),
        Transform2D(y: const AnimatedValue(0.54), opacity: _ramp(0, 1, reveal, _clampTime(reveal + 600 * _ms, d))),
      ),
    ]);
  }),
  ProjectTemplate('polaroid', (i) {
    final d = i.durationUs;
    final tilt = _ramp(-2.5, -1, 0, d, easing: Easing.linear);
    return _compact(<Layer?>[
      _background(d, 0xFF2B2F36, 0xFF15171B),
      ShapeLayer(
        id: 'frame',
        startUs: 0,
        endUs: d,
        z: 5,
        width: 0.8,
        height: 0.56,
        radius: 0.02,
        color: 0xFFF7F4EE,
        transform: Transform2D(y: const AnimatedValue(0.46), rotation: tilt),
      ),
      _cover(i,
          fit: ImageFit.contain,
          transform: Transform2D(y: const AnimatedValue(0.41), scale: const AnimatedValue(0.66), rotation: tilt)),
      _title(
        i,
        const TextAppearance(font: 'Caveat', weight: 700, size: 0.05, color: 0xFF1D2026, box: null),
        Transform2D(y: const AnimatedValue(0.69), rotation: tilt, opacity: _fadeIn(d, delay: 300 * _ms)),
      ),
      _artist(
        i,
        const TextAppearance(size: 0.024, weight: 400, color: 0xFFD8DCE3, box: null, letterSpacing: 0.1, uppercase: true),
        Transform2D(y: const AnimatedValue(0.84), opacity: _fadeIn(d, delay: 600 * _ms)),
      ),
    ]);
  }),
  ProjectTemplate('boldType', (i) {
    final d = i.durationUs;
    final keys = <Keyframe>[];
    const beat = 500 * _ms;
    for (var t = 0; t <= d && keys.length < 400; t += beat) {
      keys.add(Keyframe(t, keys.length.isEven ? 1.0 : 1.04, easing: Easing.easeInOut));
    }
    if (keys.length < 2) keys.add(Keyframe(d, 1.0));
    return _compact(<Layer?>[
      _background(d, 0xFF3159A8, 0xFF0B1A3A),
      _cover(i,
          fit: ImageFit.contain,
          transform: Transform2D(y: const AnimatedValue(0.24), scale: const AnimatedValue(0.34), opacity: _fadeIn(d))),
      _title(
        i,
        const TextAppearance(font: 'Unbounded', weight: 900, size: 0.075, uppercase: true, box: null, lineHeight: 1.0, maxWidth: 0.9),
        Transform2D(y: const AnimatedValue(0.58), scale: AnimatedValue(1, List<Keyframe>.unmodifiable(keys))),
      ),
      _artist(
        i,
        const TextAppearance(weight: 700, size: 0.03, color: 0xFFFFD166, box: null, uppercase: true, letterSpacing: 0.15),
        Transform2D(y: const AnimatedValue(0.8), opacity: _fadeIn(d, delay: 300 * _ms)),
      ),
    ]);
  }),
  ProjectTemplate('bottomBar', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFF0A0B0E),
      _cover(i, transform: Transform2D(scale: _ramp(1.04, 1, 0, d, easing: Easing.linear))),
      ShapeLayer(
        id: 'bar',
        startUs: 0,
        endUs: d,
        z: 20,
        width: 0.9,
        height: 0.13,
        radius: 0.15,
        color: 0xE614161B,
        transform: Transform2D(y: _ramp(1.1, 0.88, 0, _clampTime(600 * _ms, d), easing: Easing.easeOut)),
      ),
      _title(
        i,
        const TextAppearance(size: 0.034, weight: 700, box: null, maxWidth: 0.8),
        Transform2D(y: _ramp(1.08, 0.865, 0, _clampTime(650 * _ms, d), easing: Easing.easeOut)),
      ),
      _artist(
        i,
        const TextAppearance(size: 0.022, weight: 400, color: 0xFFA7AFBD, box: null, maxWidth: 0.8),
        Transform2D(y: _ramp(1.12, 0.9, 0, _clampTime(700 * _ms, d), easing: Easing.easeOut)),
      ),
    ]);
  }, needsCover: true),
  ProjectTemplate('vinyl', (i) {
    final d = i.durationUs;
    final turns = 200.0 * d / microsPerSecond;
    final spin = AnimatedValue(0, <Keyframe>[const Keyframe(0, 0, easing: Easing.linear), Keyframe(d, turns.clamp(0.0, 36000.0))]);
    const cy = 0.4;
    return _compact(<Layer?>[
      _background(d, 0xFF1B1D22, 0xFF08090B),
      VisualizerLayer(
        id: 'ring',
        startUs: 0,
        endUs: d,
        z: 4,
        style: VisualizerStyle.circle,
        bands: 64,
        width: 0.98,
        height: 0.98 * 1080 / 1920,
        color: 0xFF9AB8FF,
        thickness: 0.5,
        transform: const Transform2D(y: AnimatedValue(cy)),
      ),
      ShapeLayer(
        id: 'disc',
        startUs: 0,
        endUs: d,
        z: 5,
        kind: ShapeKind.ellipse,
        width: 0.74,
        height: 0.74 * 1080 / 1920,
        color: 0xFF0B0B0D,
        color2: 0xFF1D1F24,
        transform: const Transform2D(y: AnimatedValue(cy)),
      ),
      if (i.coverAssetId != null)
        ImageLayer(
          id: 'cover',
          startUs: 0,
          endUs: d,
          z: 10,
          assetId: i.coverAssetId!,
          mask: ImageMask.circle,
          transform: Transform2D(y: const AnimatedValue(cy), scale: const AnimatedValue(0.34), rotation: spin),
        ),
      ShapeLayer(
        id: 'spindle',
        startUs: 0,
        endUs: d,
        z: 12,
        kind: ShapeKind.ellipse,
        width: 0.025,
        height: 0.025 * 1080 / 1920,
        color: 0xFFE9E3D6,
        transform: const Transform2D(y: AnimatedValue(cy)),
      ),
      _title(
        i,
        const TextAppearance(font: 'Montserrat', weight: 700, size: 0.042, box: null),
        Transform2D(y: const AnimatedValue(0.76), opacity: _fadeIn(d, delay: 300 * _ms)),
      ),
      _artist(
        i,
        const TextAppearance(size: 0.025, weight: 400, color: 0xFFA7AFBD, box: null, letterSpacing: 0.1, uppercase: true),
        Transform2D(y: const AnimatedValue(0.81), opacity: _fadeIn(d, delay: 600 * _ms)),
      ),
    ]);
  }),
  ProjectTemplate('player', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFF2B2F36, 0xFF0E1014),
      _cover(i,
          fit: ImageFit.contain,
          transform: Transform2D(y: const AnimatedValue(0.35), scale: _ramp(0.6, 0.64, 0, d, easing: Easing.linear))),
      _title(
        i,
        const TextAppearance(weight: 700, size: 0.036, box: null, align: TextAlignment.left, maxWidth: 0.8),
        const Transform2D(x: AnimatedValue(0.5), y: AnimatedValue(0.665)),
      ),
      _artist(
        i,
        const TextAppearance(weight: 400, size: 0.024, color: 0xFFA7AFBD, box: null, align: TextAlignment.left, maxWidth: 0.8),
        const Transform2D(y: AnimatedValue(0.7)),
      ),
      VisualizerLayer(
        id: 'progress',
        startUs: 0,
        endUs: d,
        z: 30,
        style: VisualizerStyle.progress,
        width: 0.8,
        height: 0.006,
        color: 0xFFF2F4F7,
        transform: const Transform2D(y: AnimatedValue(0.745)),
      ),
      VisualizerLayer(
        id: 'bars',
        startUs: 0,
        endUs: d,
        z: 30,
        style: VisualizerStyle.bars,
        bands: 28,
        width: 0.8,
        height: 0.08,
        color: 0xFF9AB8FF,
        transform: const Transform2D(y: AnimatedValue(0.83)),
      ),
    ]);
  }),
  ProjectTemplate('waveform', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFF0A0B0E),
      _cover(i, transform: Transform2D(scale: _ramp(1.06, 1, 0, d, easing: Easing.linear), opacity: const AnimatedValue(0.4))),
      VisualizerLayer(
        id: 'wave',
        startUs: 0,
        endUs: d,
        z: 20,
        style: VisualizerStyle.wave,
        width: 1,
        height: 0.22,
        color: 0xFFF2F4F7,
        color2: 0xFF9AB8FF,
        thickness: 0.5,
        transform: const Transform2D(y: AnimatedValue(0.5)),
      ),
      _title(
        i,
        const TextAppearance(font: 'Oswald', weight: 700, size: 0.05, uppercase: true, box: null, letterSpacing: 0.04),
        Transform2D(y: const AnimatedValue(0.76), opacity: _fadeIn(d, delay: 300 * _ms)),
      ),
      _artist(
        i,
        const TextAppearance(font: 'Oswald', weight: 400, size: 0.026, color: 0xFFD8DCE3, box: null, uppercase: true, letterSpacing: 0.12),
        Transform2D(y: const AnimatedValue(0.815), opacity: _fadeIn(d, delay: 600 * _ms)),
      ),
    ]);
  }),
  ProjectTemplate('spectrum', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFF14161B, 0xFF2A1B3D),
      _cover(i,
          fit: ImageFit.contain,
          transform: Transform2D(y: const AnimatedValue(0.34), scale: const AnimatedValue(0.58), opacity: _fadeIn(d))),
      VisualizerLayer(
        id: 'spectrum',
        startUs: 0,
        endUs: d,
        z: 20,
        style: VisualizerStyle.mirror,
        bands: 48,
        width: 0.9,
        height: 0.16,
        color: 0xFFFFD166,
        color2: 0xFFB5543A,
        thickness: 0.65,
        transform: const Transform2D(y: AnimatedValue(0.68)),
      ),
      _title(
        i,
        const TextAppearance(font: 'Rubik', weight: 900, size: 0.044, uppercase: true, box: null),
        Transform2D(y: const AnimatedValue(0.82), opacity: _fadeIn(d, delay: 200 * _ms)),
      ),
      _artist(
        i,
        const TextAppearance(size: 0.025, weight: 400, color: 0xFFD8DCE3, box: null, letterSpacing: 0.1),
        Transform2D(y: const AnimatedValue(0.865), opacity: _fadeIn(d, delay: 500 * _ms)),
      ),
    ]);
  }),
  ProjectTemplate('karaoke', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFF0A0B0E),
      if (i.coverAssetId != null)
        ImageLayer(
          id: 'backdrop',
          startUs: 0,
          endUs: d,
          z: 2,
          assetId: i.coverAssetId!,
          blur: 0.7,
          transform: Transform2D(scale: _ramp(1.15, 1.25, 0, d, easing: Easing.linear), opacity: const AnimatedValue(0.6)),
        ),
      ShapeLayer(id: 'shade', startUs: 0, endUs: d, z: 3, color: 0x660A0B0E),
      if (i.coverAssetId != null)
        ImageLayer(
          id: 'cover',
          startUs: 0,
          endUs: d,
          z: 10,
          assetId: i.coverAssetId!,
          fit: ImageFit.contain,
          mask: ImageMask.rounded,
          transform: Transform2D(y: const AnimatedValue(0.27), scale: _ramp(0.4, 0.42, 0, d, easing: Easing.linear)),
        ),
      _title(
        i,
        const TextAppearance(weight: 700, size: 0.032, box: null),
        const Transform2D(y: AnimatedValue(0.47)),
      ),
      _artist(
        i,
        const TextAppearance(weight: 400, size: 0.022, color: 0xFFA7AFBD, box: null, letterSpacing: 0.1, uppercase: true),
        const Transform2D(y: AnimatedValue(0.505)),
      ),
      LyricsLayer(
        id: 'lyrics',
        startUs: 0,
        endUs: d,
        z: 45,
        lines: i.lyrics,
        style: const TextAppearance(font: 'Montserrat', weight: 900, size: 0.045, box: null, shadow: TextShadow(), maxWidth: 0.88),
        highlightColor: 0xFFFFD166,
        transform: const Transform2D(y: AnimatedValue(0.68)),
      ),
    ]);
  }, handlesLyrics: true),
  ProjectTemplate('dreamy', (i) {
    final d = i.durationUs;
    return _compact(<Layer?>[
      _background(d, 0xFF1D1B2E, 0xFF0B0A12),
      if (i.coverAssetId != null)
        ImageLayer(
          id: 'backdrop',
          startUs: 0,
          endUs: d,
          z: 2,
          assetId: i.coverAssetId!,
          blur: 0.85,
          transform: Transform2D(scale: _ramp(1.2, 1.32, 0, d, easing: Easing.linear), opacity: const AnimatedValue(0.75)),
        ),
      if (i.coverAssetId != null)
        ImageLayer(
          id: 'cover',
          startUs: 0,
          endUs: d,
          z: 10,
          assetId: i.coverAssetId!,
          fit: ImageFit.contain,
          mask: ImageMask.rounded,
          transform: Transform2D(y: const AnimatedValue(0.4), scale: _ramp(0.64, 0.7, 0, d, easing: Easing.easeOut)),
        ),
      EffectLayer(id: 'leak', startUs: 0, endUs: d, z: 20, kind: EffectKind.lightLeak, intensity: 0.5, speed: 1, color: 0xFFFF9A5A, seed: 3),
      EffectLayer(id: 'dust', startUs: 0, endUs: d, z: 21, kind: EffectKind.dust, intensity: 0.5, speed: 1, seed: 5),
      EffectLayer(id: 'grain', startUs: 0, endUs: d, z: 22, kind: EffectKind.grain, intensity: 0.35, seed: 7),
      EffectLayer(id: 'vignette', startUs: 0, endUs: d, z: 23, kind: EffectKind.vignette, intensity: 0.55),
      _title(
        i,
        const TextAppearance(font: 'Playfair Display', weight: 700, size: 0.046, box: null, shadow: TextShadow()),
        Transform2D(y: const AnimatedValue(0.73), opacity: _fadeIn(d, delay: 500 * _ms, length: 1200 * _ms)),
      ),
      _artist(
        i,
        const TextAppearance(size: 0.024, weight: 400, color: 0xFFE9E3D6, box: null, letterSpacing: 0.25, uppercase: true),
        Transform2D(y: const AnimatedValue(0.78), opacity: _fadeIn(d, delay: 900 * _ms, length: 1200 * _ms)),
      ),
    ]);
  }),
];

ProjectTemplate? templateById(String id) {
  for (final t in projectTemplates) {
    if (t.id == id) return t;
  }
  return null;
}

Project applyTemplate(Project p, ProjectTemplate template, {String label = ''}) {
  String? coverId;
  for (final l in p.layers) {
    if (l is ImageLayer && l.id == 'cover') coverId = l.assetId;
  }
  for (final l in p.layers) {
    if (coverId == null && l is ImageLayer && l.id == 'backdrop') coverId = l.assetId;
  }
  coverId ??= p.assets.where((a) => a.type == AssetType.image).firstOrNull?.id;
  final titleText = p.layers.whereType<TextLayer>().where((l) => l.id == 'title').firstOrNull?.text ?? p.title;
  final existingLyrics = p.layers.whereType<LyricsLayer>().where((l) => l.lines.isNotEmpty).firstOrNull?.lines ?? const <LyricLine>[];
  final input = TemplateInput(
    title: titleText,
    artist: p.artist,
    durationUs: p.durationUs,
    coverAssetId: coverId,
    label: label,
    lyrics: existingLyrics,
  );
  final keep = <Layer>[
    for (final l in p.layers)
      if (l is UnknownLayer || (l is LyricsLayer && !template.handlesLyrics)) l,
  ];
  final built = <Layer>[
    for (final l in template.build(input)) copyLayer(l, transform: transformOf(l)?.shifted(0, durationUs: l.durationUs)),
  ];
  return p.copyWith(layers: List<Layer>.unmodifiable(<Layer>[...built, ...keep])).withExtra(templateExtraKey, template.id);
}

const int templatePreviewDurationUs = 4 * microsPerSecond;
