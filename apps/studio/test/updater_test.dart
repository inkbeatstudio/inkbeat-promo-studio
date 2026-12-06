import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbeat_studio/src/settings.dart';
import 'package:inkbeat_studio/src/update/updater.dart';
import 'package:inkbeat_studio/src/version.dart';
import 'package:project_core/project_core.dart';

Map<String, Object?> releaseJson(String tag, {bool draft = false, bool prerelease = false}) => <String, Object?>{
      'tag_name': tag,
      'html_url': 'https://github.com/$releaseOwner/$releaseRepo/releases/tag/$tag',
      'draft': draft,
      'prerelease': prerelease,
      'body': 'Fixes',
      'assets': <Object?>[
        <String, Object?>{
          'name': '$installerPrefix${tag.substring(1)}.exe',
          'browser_download_url': 'https://github.com/x/setup.exe',
          'size': 1000,
        },
        <String, Object?>{'name': checksumAssetName, 'browser_download_url': 'https://github.com/x/sums', 'size': 90},
        <String, Object?>{'name': 'evil.exe', 'browser_download_url': 'http://example.com/evil.exe', 'size': 5},
      ],
    };

void main() {
  group('SemVer', () {
    test('parses tags and compares numerically', () {
      expect(SemVer.tryParse('v0.10.0')! > SemVer.tryParse('0.9.12')!, isTrue);
      expect(SemVer.tryParse('1.2.3'), const SemVer(1, 2, 3));
      expect(SemVer.tryParse('1.2'), isNull);
      expect(SemVer.tryParse('v1.2.3-beta'), isNull);
      expect(SemVer.tryParse(appVersion), isNotNull);
    });
  });

  group('parseRelease', () {
    test('finds the installer and checksum assets', () {
      final r = parseRelease(releaseJson('v9.0.0'))!;
      expect(r.version, const SemVer(9, 0, 0));
      expect(r.installer!.name, '${installerPrefix}9.0.0.exe');
      expect(r.checksums!.name, checksumAssetName);
      expect(r.canInstall, isTrue);
      expect(isNewer(r), isTrue);
    });

    test('ignores drafts, prereleases and malformed answers', () {
      expect(parseRelease(releaseJson('v9.0.0', draft: true)), isNull);
      expect(parseRelease(releaseJson('v9.0.0', prerelease: true)), isNull);
      expect(parseRelease(<String, Object?>{'tag_name': 'latest'}), isNull);
      expect(parseRelease('nope'), isNull);
    });

    test('an older release is not offered', () {
      expect(isNewer(parseRelease(releaseJson('v0.0.1'))!), isFalse);
    });
  });

  test('checksumFor reads sha256sum output', () {
    final sums = '${'a' * 64}  other.zip\n${'B' * 64} *${installerPrefix}1.0.0.exe\n';
    expect(checksumFor(sums, '${installerPrefix}1.0.0.exe'), 'b' * 64);
    expect(checksumFor(sums, 'missing.exe'), isNull);
  });

  group('downloadInstaller', () {
    late HttpServer server;
    late Directory tmp;
    final payload = List<int>.generate(300000, (i) => (i * 13) & 0xff);
    var sums = '';

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('inkbeat_update_');
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        if (req.uri.path == '/setup.exe') {
          req.response.contentLength = payload.length;
          req.response.add(payload);
        } else if (req.uri.path == '/sums') {
          req.response.write(sums);
        } else {
          req.response.statusCode = HttpStatus.notFound;
        }
        req.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
      try {
        tmp.deleteSync(recursive: true);
      } on FileSystemException {
        return;
      }
    });

    ReleaseInfo local() {
      final base = 'http://127.0.0.1:${server.port}';
      return ReleaseInfo(
        version: const SemVer(9, 0, 0),
        pageUrl: Uri.parse('https://github.com/'),
        notes: '',
        installer: ReleaseAsset('${installerPrefix}9.0.0.exe', Uri.parse('$base/setup.exe'), payload.length),
        checksums: ReleaseAsset(checksumAssetName, Uri.parse('$base/sums'), 100),
      );
    }

    test('saves the file when the checksum matches', () async {
      sums = '${sha256Hex(payload)}  ${installerPrefix}9.0.0.exe\n';
      var last = 0;
      final f = await Updater().downloadInstaller(local(), tmp, onProgress: (d, t) => last = d);
      expect(f.readAsBytesSync(), payload);
      expect(last, payload.length);
      expect(tmp.listSync().whereType<File>().where((e) => e.path.endsWith('.part')), isEmpty);
    });

    test('rejects a file with a wrong checksum and leaves nothing', () async {
      sums = '${'0' * 64}  ${installerPrefix}9.0.0.exe\n';
      await expectLater(Updater().downloadInstaller(local(), tmp), throwsA(isA<UpdateException>()));
      expect(tmp.listSync(), isEmpty);
    });

    test('cancellation removes the partial file', () async {
      sums = '${sha256Hex(payload)}  ${installerPrefix}9.0.0.exe\n';
      final token = UpdateToken()..cancel();
      await expectLater(Updater().downloadInstaller(local(), tmp, cancel: token), throwsA(isA<UpdateCancelled>()));
      expect(tmp.listSync(), isEmpty);
    });
  });

  group('settings', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('inkbeat_settings_'));
    tearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } on FileSystemException {
        return;
      }
    });

    test('round trip and safe defaults', () async {
      final store = SettingsStore(File('${tmp.path}${Platform.pathSeparator}settings.json'));
      expect((await store.load()).checkUpdates, isTrue);
      await store.save(const AppSettings(themeMode: ThemeMode.light, checkUpdates: false, skippedVersion: '9.0.0'));
      final back = await store.load();
      expect(back.themeMode, ThemeMode.light);
      expect(back.checkUpdates, isFalse);
      expect(back.skippedVersion, '9.0.0');
      store.file.writeAsStringSync('{broken');
      expect((await store.load()).themeMode, ThemeMode.system);
      expect(jsonDecode(jsonEncode(const AppSettings().toJson())), isA<Map<String, Object?>>());
    });
  });
}
