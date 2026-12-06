import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:project_core/project_core.dart';

import '../version.dart';

class SemVer implements Comparable<SemVer> {
  const SemVer(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;

  static final RegExp _pattern = RegExp(r'^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})$');

  static SemVer? tryParse(String text) {
    final m = _pattern.firstMatch(text.trim());
    if (m == null) return null;
    return SemVer(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
  }

  @override
  int compareTo(SemVer other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  bool operator >(SemVer other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) => other is SemVer && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}

class ReleaseAsset {
  const ReleaseAsset(this.name, this.url, this.size);

  final String name;
  final Uri url;
  final int size;
}

class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.pageUrl,
    required this.notes,
    this.installer,
    this.checksums,
  });

  final SemVer version;
  final Uri pageUrl;
  final String notes;
  final ReleaseAsset? installer;
  final ReleaseAsset? checksums;

  bool get canInstall => installer != null && checksums != null;
}

class UpdateException implements Exception {
  UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

class UpdateCancelled implements Exception {}

class UpdateToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;
}

typedef ReleaseFetcher = Future<ReleaseInfo?> Function();

ReleaseInfo? parseRelease(Object? json) {
  if (json is! Map<String, Object?>) return null;
  if (json['draft'] == true || json['prerelease'] == true) return null;
  final tag = json['tag_name'];
  final page = json['html_url'];
  if (tag is! String || page is! String) return null;
  final version = SemVer.tryParse(tag);
  final pageUrl = Uri.tryParse(page);
  if (version == null || pageUrl == null || pageUrl.scheme != 'https') return null;
  ReleaseAsset? installer;
  ReleaseAsset? checksums;
  final assets = json['assets'];
  if (assets is List<Object?>) {
    for (final a in assets) {
      if (a is! Map<String, Object?>) continue;
      final name = a['name'];
      final url = a['browser_download_url'];
      final size = a['size'];
      if (name is! String || url is! String || size is! int) continue;
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https') continue;
      if (name == '$installerPrefix$version.exe') installer = ReleaseAsset(name, uri, size);
      if (name == checksumAssetName) checksums = ReleaseAsset(name, uri, size);
    }
  }
  final body = json['body'];
  return ReleaseInfo(
    version: version,
    pageUrl: pageUrl,
    notes: body is String ? body.trim() : '',
    installer: installer,
    checksums: checksums,
  );
}

String? checksumFor(String sums, String fileName) {
  for (final raw in const LineSplitter().convert(sums)) {
    final line = raw.trim();
    final m = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line);
    if (m != null && m.group(2)!.trim() == fileName) return m.group(1)!.toLowerCase();
  }
  return null;
}

class Updater {
  Updater({HttpClient Function()? clientFactory, this.timeout = const Duration(seconds: 15)})
      : _clientFactory = clientFactory ?? HttpClient.new;

  final HttpClient Function() _clientFactory;
  final Duration timeout;

  static final Uri latestReleaseUri = Uri.https('api.github.com', '/repos/$releaseOwner/$releaseRepo/releases/latest');

  HttpClient _client() {
    final c = _clientFactory();
    c.connectionTimeout = timeout;
    c.userAgent = 'InkBeat-Promo-Studio/$appVersion';
    return c;
  }

  Future<ReleaseInfo?> fetchLatest() async {
    final client = _client();
    try {
      final req = await client.getUrl(latestReleaseUri).timeout(timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close().timeout(timeout);
      if (res.statusCode == HttpStatus.notFound) {
        await res.drain<void>();
        return null;
      }
      if (res.statusCode != HttpStatus.ok) {
        await res.drain<void>();
        throw UpdateException('GitHub answered ${res.statusCode}');
      }
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      return parseRelease(jsonDecode(text));
    } on SocketException catch (e) {
      throw UpdateException('No connection: ${e.message}');
    } on TimeoutException {
      throw UpdateException('GitHub did not answer in time');
    } on HandshakeException catch (e) {
      throw UpdateException('Secure connection failed: ${e.message}');
    } on FormatException {
      throw UpdateException('Unexpected answer from GitHub');
    } finally {
      client.close(force: true);
    }
  }

  Future<File> downloadInstaller(
    ReleaseInfo release,
    Directory into, {
    void Function(int done, int total)? onProgress,
    UpdateToken? cancel,
  }) async {
    final installer = release.installer;
    final sumsAsset = release.checksums;
    if (installer == null || sumsAsset == null) throw UpdateException('This release has no installer');
    final client = _client();
    final target = File('${into.path}${Platform.pathSeparator}${installer.name}');
    final part = File('${target.path}.part');
    try {
      final sums = await _getText(client, sumsAsset.url);
      final expected = checksumFor(sums, installer.name);
      if (expected == null) throw UpdateException('Checksum for ${installer.name} is missing');
      await into.create(recursive: true);
      final req = await client.getUrl(installer.url).timeout(timeout);
      final res = await req.close().timeout(timeout);
      if (res.statusCode != HttpStatus.ok) {
        await res.drain<void>();
        throw UpdateException('Download failed: ${res.statusCode}');
      }
      final total = res.contentLength > 0 ? res.contentLength : installer.size;
      final hasher = Sha256();
      final sink = part.openWrite();
      var done = 0;
      try {
        await for (final chunk in res.timeout(timeout)) {
          if (cancel?.isCancelled ?? false) throw UpdateCancelled();
          hasher.add(chunk);
          sink.add(chunk);
          done += chunk.length;
          onProgress?.call(done, total);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (done != installer.size) throw UpdateException('Downloaded size does not match');
      if (hasher.closeHex() != expected) throw UpdateException('Checksum does not match, the file was not saved');
      if (await target.exists()) await target.delete();
      return await part.rename(target.path);
    } catch (e) {
      if (await part.exists()) await part.delete();
      if (e is SocketException) throw UpdateException('No connection: ${e.message}');
      if (e is TimeoutException) throw UpdateException('The download stalled');
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _getText(HttpClient client, Uri url) async {
    final req = await client.getUrl(url).timeout(timeout);
    final res = await req.close().timeout(timeout);
    if (res.statusCode != HttpStatus.ok) {
      await res.drain<void>();
      throw UpdateException('Download failed: ${res.statusCode}');
    }
    final bytes = <int>[];
    await for (final chunk in res.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > 64 * 1024) throw UpdateException('Checksum file is too large');
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}

bool isNewer(ReleaseInfo release) {
  final current = SemVer.tryParse(appVersion);
  return current != null && release.version > current;
}

Future<void> launchInstallerAndExit(File installer) async {
  await Process.start(
    installer.path,
    const <String>['/SILENT', '/SP-', '/NOCANCEL'],
    mode: ProcessStartMode.detached,
  );
  exit(0);
}

Future<void> openInBrowser(Uri url) async {
  if (Platform.isWindows) {
    await Process.start('explorer.exe', <String>[url.toString()], mode: ProcessStartMode.detached);
  }
}
