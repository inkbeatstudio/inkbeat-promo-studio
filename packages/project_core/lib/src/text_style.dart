enum TextAlignment { left, center, right }

class TextStroke {
  const TextStroke({this.color = 0xFF000000, this.width = 0.08});

  final int color;
  final double width;

  Map<String, Object?> toJson() => <String, Object?>{'color': _hex(color), 'width': width};

  @override
  bool operator ==(Object other) => other is TextStroke && other.color == color && other.width == width;

  @override
  int get hashCode => Object.hash(color, width);
}

class TextShadow {
  const TextShadow({this.color = 0x99000000, this.blur = 0.12, this.dx = 0, this.dy = 0.04});

  final int color;
  final double blur;
  final double dx;
  final double dy;

  Map<String, Object?> toJson() => <String, Object?>{'color': _hex(color), 'blur': blur, 'dx': dx, 'dy': dy};

  @override
  bool operator ==(Object other) =>
      other is TextShadow && other.color == color && other.blur == blur && other.dx == dx && other.dy == dy;

  @override
  int get hashCode => Object.hash(color, blur, dx, dy);
}

class TextBox {
  const TextBox({this.color = 0xCC101216, this.padding = 0.4, this.radius = 0.35});

  final int color;
  final double padding;
  final double radius;

  Map<String, Object?> toJson() => <String, Object?>{'color': _hex(color), 'padding': padding, 'radius': radius};

  @override
  bool operator ==(Object other) =>
      other is TextBox && other.color == color && other.padding == padding && other.radius == radius;

  @override
  int get hashCode => Object.hash(color, padding, radius);
}

class TextAppearance {
  const TextAppearance({
    this.font = defaultFont,
    this.weight = 700,
    this.italic = false,
    this.size = 0.04,
    this.color = 0xFFF2F4F7,
    this.align = TextAlignment.center,
    this.letterSpacing = 0.01,
    this.lineHeight = 1.15,
    this.maxWidth = 0.84,
    this.uppercase = false,
    this.stroke,
    this.shadow,
    this.box = const TextBox(),
  });

  static const String defaultFont = 'Inter';
  static const TextAppearance title = TextAppearance();

  final String font;
  final int weight;
  final bool italic;
  final double size;
  final int color;
  final TextAlignment align;
  final double letterSpacing;
  final double lineHeight;
  final double maxWidth;
  final bool uppercase;
  final TextStroke? stroke;
  final TextShadow? shadow;
  final TextBox? box;

  TextAppearance copyWith({
    String? font,
    int? weight,
    bool? italic,
    double? size,
    int? color,
    TextAlignment? align,
    double? letterSpacing,
    double? lineHeight,
    double? maxWidth,
    bool? uppercase,
    TextStroke? stroke,
    bool clearStroke = false,
    TextShadow? shadow,
    bool clearShadow = false,
    TextBox? box,
    bool clearBox = false,
  }) =>
      TextAppearance(
        font: font ?? this.font,
        weight: weight ?? this.weight,
        italic: italic ?? this.italic,
        size: size ?? this.size,
        color: color ?? this.color,
        align: align ?? this.align,
        letterSpacing: letterSpacing ?? this.letterSpacing,
        lineHeight: lineHeight ?? this.lineHeight,
        maxWidth: maxWidth ?? this.maxWidth,
        uppercase: uppercase ?? this.uppercase,
        stroke: clearStroke ? null : (stroke ?? this.stroke),
        shadow: clearShadow ? null : (shadow ?? this.shadow),
        box: clearBox ? null : (box ?? this.box),
      );

  List<String> validate(String path) {
    final errors = <String>[];
    if (font.isEmpty || font.length > 64) errors.add('$path.font: 1..64 characters');
    if (weight < 100 || weight > 900 || weight % 100 != 0) errors.add('$path.weight: 100..900 in steps of 100');
    if (size.isNaN || size < 0.01 || size > 0.5) errors.add('$path.size: 0.01..0.5 of the frame height');
    if (letterSpacing.isNaN || letterSpacing < -0.2 || letterSpacing > 1) errors.add('$path.letterSpacing: -0.2..1');
    if (lineHeight.isNaN || lineHeight < 0.7 || lineHeight > 3) errors.add('$path.lineHeight: 0.7..3');
    if (maxWidth.isNaN || maxWidth < 0.1 || maxWidth > 1) errors.add('$path.maxWidth: 0.1..1');
    final s = stroke;
    if (s != null && (s.width.isNaN || s.width < 0 || s.width > 0.5)) errors.add('$path.stroke.width: 0..0.5');
    final sh = shadow;
    if (sh != null && (sh.blur.isNaN || sh.blur < 0 || sh.blur > 2 || sh.dx.abs() > 1 || sh.dy.abs() > 1)) {
      errors.add('$path.shadow: blur 0..2, offsets -1..1');
    }
    final b = box;
    if (b != null && (b.padding.isNaN || b.padding < 0 || b.padding > 2 || b.radius < 0 || b.radius > 2)) {
      errors.add('$path.box: padding and radius 0..2');
    }
    return errors;
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'font': font,
        'weight': weight,
        'italic': italic,
        'size': size,
        'color': _hex(color),
        'align': align.name,
        'letterSpacing': letterSpacing,
        'lineHeight': lineHeight,
        'maxWidth': maxWidth,
        'uppercase': uppercase,
        'stroke': stroke?.toJson(),
        'shadow': shadow?.toJson(),
        'box': box?.toJson(),
      };

  static TextAppearance fromJson(Object? json, void Function(String message) fail) {
    if (json == null) return const TextAppearance();
    if (json is! Map<String, Object?>) {
      fail('expected object');
      return const TextAppearance();
    }
    const d = TextAppearance();
    double num_(Map<String, Object?> m, String k, double def) {
      final v = m[k];
      if (v == null) return def;
      if (v is num) return v.toDouble();
      fail('$k: expected number');
      return def;
    }

    int color(Map<String, Object?> m, String k, int def) {
      final v = m[k];
      if (v == null) return def;
      final c = v is String ? parseColor(v) : null;
      if (c == null) fail('$k: expected #RRGGBB or #AARRGGBB');
      return c ?? def;
    }

    Map<String, Object?>? sub(String k) {
      final v = json[k];
      if (v == null) return null;
      if (v is Map<String, Object?>) return v;
      fail('$k: expected object');
      return null;
    }

    final alignName = json['align'] ?? 'center';
    final align = TextAlignment.values.where((a) => a.name == alignName).firstOrNull;
    if (align == null) fail('align: unknown $alignName');
    final font = json['font'];
    final weight = json['weight'];
    final strokeJ = sub('stroke');
    final shadowJ = sub('shadow');
    final boxJ = sub('box');
    return TextAppearance(
      font: font is String ? font : d.font,
      weight: weight is int ? weight : d.weight,
      italic: json['italic'] == true,
      size: num_(json, 'size', d.size),
      color: color(json, 'color', d.color),
      align: align ?? TextAlignment.center,
      letterSpacing: num_(json, 'letterSpacing', d.letterSpacing),
      lineHeight: num_(json, 'lineHeight', d.lineHeight),
      maxWidth: num_(json, 'maxWidth', d.maxWidth),
      uppercase: json['uppercase'] == true,
      stroke: strokeJ == null
          ? null
          : TextStroke(color: color(strokeJ, 'color', 0xFF000000), width: num_(strokeJ, 'width', 0.08)),
      shadow: shadowJ == null
          ? null
          : TextShadow(
              color: color(shadowJ, 'color', 0x99000000),
              blur: num_(shadowJ, 'blur', 0.12),
              dx: num_(shadowJ, 'dx', 0),
              dy: num_(shadowJ, 'dy', 0.04),
            ),
      box: boxJ == null
          ? null
          : TextBox(
              color: color(boxJ, 'color', 0xCC101216),
              padding: num_(boxJ, 'padding', 0.4),
              radius: num_(boxJ, 'radius', 0.35),
            ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TextAppearance &&
      other.font == font &&
      other.weight == weight &&
      other.italic == italic &&
      other.size == size &&
      other.color == color &&
      other.align == align &&
      other.letterSpacing == letterSpacing &&
      other.lineHeight == lineHeight &&
      other.maxWidth == maxWidth &&
      other.uppercase == uppercase &&
      other.stroke == stroke &&
      other.shadow == shadow &&
      other.box == box;

  @override
  int get hashCode => Object.hash(
      font, weight, italic, size, color, align, letterSpacing, lineHeight, maxWidth, uppercase, stroke, shadow, box);
}

String _hex(int argb) {
  final a = (argb >> 24) & 0xff;
  final rgb = (argb & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase();
  return a == 0xff ? '#$rgb' : '#${a.toRadixString(16).padLeft(2, '0').toUpperCase()}$rgb';
}

String colorToHex(int argb) => _hex(argb);

int? parseColor(String s) {
  final m = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').firstMatch(s.trim());
  if (m == null) return null;
  final h = m.group(1)!;
  final v = int.parse(h, radix: 16);
  return h.length == 6 ? (0xFF000000 | v) : v;
}
