import 'dart:math' as math;

import 'animation.dart';
import 'dsp.dart';
import 'model.dart';
import 'templates.dart';
import 'text_style.dart';
import 'time.dart';
import 'timeline.dart';

const int minCampaignSize = 3;
const int maxCampaignSize = 30;

enum CampaignStatus { pending, done, failed }

class CampaignItem {
  const CampaignItem({
    required this.index,
    required this.startUs,
    required this.durationUs,
    required this.templateId,
    this.status = CampaignStatus.pending,
    this.outputPath,
    this.error,
  });

  final int index;
  final int startUs;
  final int durationUs;
  final String templateId;
  final CampaignStatus status;
  final String? outputPath;
  final String? error;

  CampaignItem copyWith({CampaignStatus? status, String? outputPath, String? error, bool clearError = false}) => CampaignItem(
        index: index,
        startUs: startUs,
        durationUs: durationUs,
        templateId: templateId,
        status: status ?? this.status,
        outputPath: outputPath ?? this.outputPath,
        error: clearError ? null : (error ?? this.error),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'index': index,
        'startUs': startUs,
        'durationUs': durationUs,
        'templateId': templateId,
        'status': status.name,
        if (outputPath != null) 'outputPath': outputPath,
        if (error != null) 'error': error,
      };

  static CampaignItem? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final index = json['index'];
    final start = json['startUs'];
    final dur = json['durationUs'];
    final tpl = json['templateId'];
    if (index is! int || start is! int || dur is! int || tpl is! String || dur <= 0 || start < 0) return null;
    final status = CampaignStatus.values.where((s) => s.name == json['status']).firstOrNull ?? CampaignStatus.pending;
    final out = json['outputPath'];
    final err = json['error'];
    return CampaignItem(
      index: index,
      startUs: start,
      durationUs: dur,
      templateId: tpl,
      status: status,
      outputPath: out is String ? out : null,
      error: err is String ? err : null,
    );
  }
}

class CampaignPlan {
  const CampaignPlan({required this.seed, required this.outputDir, required this.items, required this.presetName});

  final int seed;
  final String outputDir;
  final String presetName;
  final List<CampaignItem> items;

  int get done => items.where((i) => i.status == CampaignStatus.done).length;
  int get failed => items.where((i) => i.status == CampaignStatus.failed).length;
  bool get finished => items.every((i) => i.status == CampaignStatus.done);

  CampaignPlan withItem(CampaignItem item) => CampaignPlan(
        seed: seed,
        outputDir: outputDir,
        presetName: presetName,
        items: List<CampaignItem>.unmodifiable(<CampaignItem>[for (final i in items) i.index == item.index ? item : i]),
      );

  CampaignPlan retryFailed() => CampaignPlan(
        seed: seed,
        outputDir: outputDir,
        presetName: presetName,
        items: List<CampaignItem>.unmodifiable(<CampaignItem>[
          for (final i in items) i.status == CampaignStatus.failed ? i.copyWith(status: CampaignStatus.pending, clearError: true) : i,
        ]),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'version': 1,
        'seed': seed,
        'outputDir': outputDir,
        'preset': presetName,
        'items': <Object?>[for (final i in items) i.toJson()],
      };

  static CampaignPlan? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final seed = json['seed'];
    final dir = json['outputDir'];
    final preset = json['preset'];
    final raw = json['items'];
    if (seed is! int || dir is! String || raw is! List<Object?>) return null;
    final items = <CampaignItem>[];
    for (final r in raw) {
      final i = CampaignItem.fromJson(r);
      if (i == null) return null;
      items.add(i);
    }
    if (items.isEmpty || items.length > maxCampaignSize) return null;
    return CampaignPlan(seed: seed, outputDir: dir, presetName: preset is String ? preset : 'vertical1080', items: List<CampaignItem>.unmodifiable(items));
  }
}

List<int> _spreadStarts(int songUs, int lengthUs, int count, math.Random rnd) {
  final maxStart = math.max(0, songUs - lengthUs);
  if (maxStart == 0) return List<int>.filled(count, 0);
  final out = <int>[];
  for (var i = 0; i < count; i++) {
    final base = maxStart * (i + 0.5) / count;
    final jitter = (rnd.nextDouble() - 0.5) * maxStart / count * 0.5;
    out.add((base + jitter).round().clamp(0, maxStart));
  }
  return out;
}

List<CampaignItem> planCampaign({
  required int songDurationUs,
  required int count,
  required List<int> lengthsUs,
  required List<String> templateIds,
  required int seed,
  AudioFeatures? features,
  TempoEstimate? tempo,
}) {
  final n = count.clamp(minCampaignSize, maxCampaignSize);
  final rnd = math.Random(seed);
  final lengths = lengthsUs.where((l) => l > 0).toList();
  if (lengths.isEmpty) lengths.add(15 * microsPerSecond);
  final templates = templateIds.where((t) => templateById(t) != null).toList();
  if (templates.isEmpty) templates.addAll(projectTemplates.map((t) => t.id));
  templates.shuffle(rnd);
  final items = <CampaignItem>[];
  final used = <int, List<int>>{};
  for (var i = 0; i < n; i++) {
    final len = math.min(lengths[i % lengths.length], songDurationUs);
    final taken = used.putIfAbsent(len, () => <int>[]);
    int? start;
    if (features != null) {
      final hooks = findHooks(features, len, tempo: tempo, count: n);
      for (final h in hooks) {
        if (taken.every((t) => (t - h.startUs).abs() >= len ~/ 3)) {
          start = h.startUs;
          break;
        }
      }
    }
    if (start == null) {
      final spread = _spreadStarts(songDurationUs, len, n, rnd);
      start = spread.firstWhere((s) => taken.every((t) => (t - s).abs() >= len ~/ 3), orElse: () => spread[i % spread.length]);
    }
    taken.add(start);
    final aligned = start - start % 10000;
    items.add(CampaignItem(index: i, startUs: aligned, durationUs: len, templateId: templates[i % templates.length]));
  }
  return items;
}

Project campaignVariant(Project base, CampaignItem item, {String label = ''}) {
  final audio = base.audio;
  if (audio == null) throw StateError('project has no audio');
  var p = stretchToDuration(base, item.durationUs);
  p = p.copyWith(audio: audio.copyWith(sourceStartUs: item.startUs));
  final t = templateById(item.templateId);
  if (t != null) p = applyTemplate(p, t, label: label);
  return p;
}

class BrandKit {
  const BrandKit({
    this.name = '',
    this.textColor = 0xFFF2F4F7,
    this.accentColor = 0xFFFFD166,
    this.backgroundColor = 0xFF101216,
    this.font = TextAppearance.defaultFont,
    this.handle = '',
  });

  final String name;
  final int textColor;
  final int accentColor;
  final int backgroundColor;
  final String font;
  final String handle;

  BrandKit copyWith({String? name, int? textColor, int? accentColor, int? backgroundColor, String? font, String? handle}) => BrandKit(
        name: name ?? this.name,
        textColor: textColor ?? this.textColor,
        accentColor: accentColor ?? this.accentColor,
        backgroundColor: backgroundColor ?? this.backgroundColor,
        font: font ?? this.font,
        handle: handle ?? this.handle,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        'text': colorToHex(textColor),
        'accent': colorToHex(accentColor),
        'background': colorToHex(backgroundColor),
        'font': font,
        'handle': handle,
      };

  static BrandKit fromJson(Object? json) {
    if (json is! Map<String, Object?>) return const BrandKit();
    int c(String k, int d) {
      final v = json[k];
      return v is String ? (parseColor(v) ?? d) : d;
    }

    final name = json['name'];
    final font = json['font'];
    final handle = json['handle'];
    return BrandKit(
      name: name is String ? name : '',
      textColor: c('text', 0xFFF2F4F7),
      accentColor: c('accent', 0xFFFFD166),
      backgroundColor: c('background', 0xFF101216),
      font: font is String && font.isNotEmpty ? font : TextAppearance.defaultFont,
      handle: handle is String ? handle : '',
    );
  }
}

Project applyBrandKit(Project p, BrandKit kit) {
  final layers = <Layer>[];
  for (final l in p.layers) {
    layers.add(switch (l) {
      final TextLayer t => t.copyWith(style: t.style.copyWith(font: kit.font, color: t.id == 'title' ? kit.textColor : t.style.color)),
      final LyricsLayer ly => ly.copyWith(style: ly.style.copyWith(font: kit.font, color: kit.textColor), highlightColor: kit.accentColor),
      final VisualizerLayer v => v.copyWith(color: kit.accentColor),
      final ShapeLayer sh when sh.id == 'bg' => sh.copyWith(color: kit.backgroundColor),
      _ => l,
    });
  }
  var out = p.copyWith(layers: List<Layer>.unmodifiable(layers));
  if (kit.handle.trim().isNotEmpty && findLayer(out, 'handle') == null) {
    out = addLayer(
      out,
      TextLayer(
        id: 'handle',
        startUs: 0,
        endUs: out.durationUs,
        z: nextZ(out),
        text: kit.handle.trim(),
        style: TextAppearance(font: kit.font, weight: 700, size: 0.022, color: kit.textColor, box: null, letterSpacing: 0.05),
        transform: const Transform2D(y: AnimatedValue(0.955)),
      ),
    );
  }
  return out;
}
