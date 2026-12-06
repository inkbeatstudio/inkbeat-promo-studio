import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

void main() {
  group('FrameRate', () {
    const fps30 = FrameRate(30, 1);
    const ntsc = FrameRate(30000, 1001);

    test('frame start times use ceiling microseconds', () {
      expect(fps30.frameStartUs(0), 0);
      expect(fps30.frameStartUs(1), 33334);
      expect(fps30.frameStartUs(30), 1000000);
      expect(ntsc.frameStartUs(1), 33367);
    });

    test('frameAtUs is consistent with frameStartUs', () {
      expect(fps30.frameAtUs(33333), 0);
      expect(fps30.frameAtUs(33334), 1);
      for (final rate in <FrameRate>[fps30, ntsc, const FrameRate(25, 1), const FrameRate(60, 1), const FrameRate(24000, 1001)]) {
        for (var n = 0; n < 5000; n++) {
          final s = rate.frameStartUs(n);
          expect(rate.frameAtUs(s), n, reason: '$rate frame $n');
          if (n > 0) expect(rate.frameAtUs(s - 1), n - 1, reason: '$rate before frame $n');
          expect(rate.frameCountFor(s), n, reason: '$rate count $n');
        }
      }
    });

    test('frame count rounds to nearest frame', () {
      expect(fps30.frameCountFor(15000000), 450);
      expect(fps30.frameCountFor(15016666), 450);
      expect(fps30.frameCountFor(15016667), 451);
      expect(fps30.frameCountFor(0), 0);
      expect(fps30.frameCountFor(-5), 0);
      expect(ntsc.frameCountFor(10000000), 300);
      expect(ntsc.alignedDurationUs(10000000), 10010000);
    });

    test('equality is by ratio', () {
      expect(const FrameRate(60, 2), fps30);
      expect(const FrameRate(60, 2).hashCode, fps30.hashCode);
      expect(fps30 == ntsc, isFalse);
    });

    test('validity bounds', () {
      expect(fps30.isValid, isTrue);
      expect(const FrameRate(0, 1).isValid, isFalse);
      expect(const FrameRate(30, 0).isValid, isFalse);
      expect(const FrameRate(1000, 1).isValid, isFalse);
    });
  });

  group('samples', () {
    test('sample index rounds to nearest sample', () {
      expect(sampleIndexAtUs(1000000, 48000), 48000);
      expect(sampleIndexAtUs(33334, 48000), 1600);
      expect(sampleIndexAtUs(15000000, 48000), 720000);
      expect(sampleIndexAtUs(-1, 48000), 0);
    });

    test('microseconds for samples', () {
      expect(usForSamples(48000, 48000), 1000000);
      expect(usForSamples(1, 48000), 21);
      expect(usForSamples(0, 44100), 0);
    });
  });

  test('timecode formatting', () {
    expect(formatTimecode(61234567), '01:01.234');
    expect(formatTimecode(0), '00:00.000');
    expect(formatTimecode(-1500000), '-00:01.500');
    expect(formatTimecode(185000000, millis: false), '03:05');
  });
}
