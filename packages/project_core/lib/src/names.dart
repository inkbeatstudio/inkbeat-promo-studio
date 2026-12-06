import 'dart:math';

const Set<String> _reservedWindowsNames = <String>{
  'CON', 'PRN', 'AUX', 'NUL',
  'COM1', 'COM2', 'COM3', 'COM4', 'COM5', 'COM6', 'COM7', 'COM8', 'COM9',
  'LPT1', 'LPT2', 'LPT3', 'LPT4', 'LPT5', 'LPT6', 'LPT7', 'LPT8', 'LPT9',
};

const String _forbidden = '<>:"/\\|?*';

String sanitizeFileName(String input, {String fallback = 'InkBeat', int maxLength = 120}) {
  final sb = StringBuffer();
  for (final rune in input.runes) {
    if (rune < 32 || rune == 0x7f || _forbidden.runes.contains(rune)) {
      sb.write('_');
    } else {
      sb.writeCharCode(rune);
    }
  }
  var s = _trimTrailing(sb.toString().trim());
  final runes = s.runes.toList();
  if (runes.length > maxLength) {
    s = _trimTrailing(String.fromCharCodes(runes.take(maxLength)).trimRight());
  }
  if (s.isEmpty || s.replaceAll('_', '').trim().isEmpty) return fallback;
  final base = s.split('.').first.toUpperCase();
  if (_reservedWindowsNames.contains(base)) s = '_$s';
  return s;
}

String _trimTrailing(String s) {
  var out = s;
  while (out.isNotEmpty && (out.endsWith('.') || out.endsWith(' '))) {
    out = out.substring(0, out.length - 1);
  }
  return out;
}

String newProjectId(DateTime now, Random random) {
  final t = now.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp = '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
  final suffix = random.nextInt(1 << 24).toRadixString(16).padLeft(6, '0');
  return '$stamp-$suffix';
}
