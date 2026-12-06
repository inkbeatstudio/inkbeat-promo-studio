const int microsPerSecond = 1000000;

class FrameRate {
  const FrameRate(this.numerator, this.denominator);

  final int numerator;
  final int denominator;

  static const FrameRate fps30 = FrameRate(30, 1);

  bool get isValid =>
      numerator > 0 && denominator > 0 && numerator <= 240 * denominator;

  double get asDouble => numerator / denominator;

  int frameStartUs(int frame) {
    if (frame <= 0) return 0;
    final scaled = frame * denominator * microsPerSecond;
    return (scaled + numerator - 1) ~/ numerator;
  }

  int frameAtUs(int timeUs) {
    if (timeUs <= 0) return 0;
    return (timeUs * numerator) ~/ (denominator * microsPerSecond);
  }

  int frameCountFor(int durationUs) {
    if (durationUs <= 0) return 0;
    final twice = durationUs * numerator * 2 + denominator * microsPerSecond;
    return twice ~/ (denominator * microsPerSecond * 2);
  }

  int alignedDurationUs(int durationUs) => frameStartUs(frameCountFor(durationUs));

  @override
  bool operator ==(Object other) =>
      other is FrameRate &&
      other.numerator * denominator == numerator * other.denominator;

  @override
  int get hashCode {
    final g = _gcd(numerator.abs(), denominator.abs());
    return Object.hash(numerator ~/ (g == 0 ? 1 : g), denominator ~/ (g == 0 ? 1 : g));
  }

  @override
  String toString() => '$numerator/$denominator';
}

int _gcd(int a, int b) {
  while (b != 0) {
    final t = a % b;
    a = b;
    b = t;
  }
  return a;
}

int sampleIndexAtUs(int timeUs, int sampleRate) {
  if (timeUs <= 0) return 0;
  return (timeUs * sampleRate * 2 + microsPerSecond) ~/ (microsPerSecond * 2);
}

int usForSamples(int samples, int sampleRate) {
  if (samples <= 0) return 0;
  return (samples * microsPerSecond * 2 + sampleRate) ~/ (sampleRate * 2);
}

String formatTimecode(int timeUs, {bool millis = true}) {
  final negative = timeUs < 0;
  var us = timeUs.abs();
  final minutes = us ~/ (60 * microsPerSecond);
  us -= minutes * 60 * microsPerSecond;
  final seconds = us ~/ microsPerSecond;
  us -= seconds * microsPerSecond;
  final ms = us ~/ 1000;
  final sign = negative ? '-' : '';
  final base = '$sign${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  return millis ? '$base.${ms.toString().padLeft(3, '0')}' : base;
}
