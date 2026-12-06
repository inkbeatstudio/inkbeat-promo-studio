import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:inkbeat_studio/src/app_services.dart';
import 'package:inkbeat_studio/src/media/waveform.dart';
import 'package:inkbeat_studio/src/settings.dart';
import 'package:inkbeat_studio/src/update/updater.dart';
import 'package:project_core/project_core.dart';

WaveformData fakeWaveform(int durationUs) => WaveformData(
      durationUs: durationUs,
      sampleRate: 48000,
      channels: 2,
      peaks: Float32List.fromList(List<double>.generate(200, (i) => (i % 10) / 10)),
      bucketUs: durationUs ~/ 200,
    );

class Fakes {
  Fakes(this.root);

  final Directory root;
  int songDurationUs = 120 * microsPerSecond;
  bool audioUnreadable = false;
  bool imageUnreadable = false;
  ReleaseInfo? release;
  AudioFeatures? features;

  late final ProjectStore store = ProjectStore(Directory('${root.path}${Platform.pathSeparator}projects'), random: Random(3));

  AppServices services() => AppServices(
        store: store,
        analyzer: (path) async {
          if (audioUnreadable) throw const FormatException('unreadable');
          if (songDurationUs < minimumAudioDurationUs) throw AudioTooShort(songDurationUs);
          final f = features;
          return f == null ? fakeWaveform(songDurationUs) : fakeWaveform(songDurationUs).withAnalysis(f, estimateTempo(f));
        },
        imageValidator: (path) async {
          if (imageUnreadable) throw const FormatException('bad image');
        },
        settings: SettingsStore(File('${root.path}${Platform.pathSeparator}settings.json')),
        fetchRelease: release == null ? null : () async => release,
      );

  File writeFile(String name, int bytes) {
    final f = File('${root.path}${Platform.pathSeparator}$name');
    f.writeAsBytesSync(List<int>.generate(bytes, (i) => (i * 17 + name.length) & 0xff));
    return f;
  }
}
