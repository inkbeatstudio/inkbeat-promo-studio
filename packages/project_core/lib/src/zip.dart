import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

final Uint32List _crcTable = _makeCrcTable();

Uint32List _makeCrcTable() {
  final t = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    t[n] = c;
  }
  return t;
}

class Crc32 {
  int _c = 0xFFFFFFFF;

  void add(List<int> data) {
    var c = _c;
    for (final b in data) {
      c = _crcTable[(c ^ b) & 0xff] ^ (c >> 8);
    }
    _c = c;
  }

  int get value => (_c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

int crc32(List<int> data) => (Crc32()..add(data)).value;

class ZipFormatException implements Exception {
  ZipFormatException(this.message);

  final String message;

  @override
  String toString() => 'ZipFormatException: $message';
}

class ZipEntryInfo {
  const ZipEntryInfo({
    required this.name,
    required this.method,
    required this.crc,
    required this.compressedSize,
    required this.size,
    required this.localHeaderOffset,
  });

  final String name;
  final int method;
  final int crc;
  final int compressedSize;
  final int size;
  final int localHeaderOffset;
}

const int _dosDate1980 = 0x0021;
const int _maxZip32 = 0xFFFFFFFE;

class _Central {
  _Central(this.name, this.crc, this.size, this.offset);

  final List<int> name;
  final int crc;
  final int size;
  final int offset;
}

class ZipWriter {
  ZipWriter._(this._raf);

  static Future<ZipWriter> create(File file) async => ZipWriter._(await file.open(mode: FileMode.write));

  final RandomAccessFile _raf;
  final List<_Central> _entries = <_Central>[];
  final Set<String> _names = <String>{};
  int _offset = 0;
  bool _closed = false;

  Future<void> addBytes(String name, List<int> bytes) =>
      _writeEntry(name, crc32(bytes), bytes.length, Stream<List<int>>.value(bytes));

  Future<void> addFile(String name, File source) async {
    final crc = Crc32();
    var size = 0;
    await for (final chunk in source.openRead()) {
      crc.add(chunk);
      size += chunk.length;
    }
    await _writeEntry(name, crc.value, size, source.openRead());
  }

  Future<void> _writeEntry(String name, int crc, int size, Stream<List<int>> data) async {
    if (_closed) throw StateError('zip writer is closed');
    if (!_names.add(name)) throw ZipFormatException('duplicate entry $name');
    if (size > _maxZip32 || _offset > _maxZip32) throw ZipFormatException('archive larger than 4 GB is not supported');
    final nameBytes = utf8.encode(name);
    final h = ByteData(30);
    h.setUint32(0, 0x04034b50, Endian.little);
    h.setUint16(4, 20, Endian.little);
    h.setUint16(6, 0x0800, Endian.little);
    h.setUint16(8, 0, Endian.little);
    h.setUint16(10, 0, Endian.little);
    h.setUint16(12, _dosDate1980, Endian.little);
    h.setUint32(14, crc, Endian.little);
    h.setUint32(18, size, Endian.little);
    h.setUint32(22, size, Endian.little);
    h.setUint16(26, nameBytes.length, Endian.little);
    h.setUint16(28, 0, Endian.little);
    final start = _offset;
    await _raf.writeFrom(h.buffer.asUint8List());
    await _raf.writeFrom(nameBytes);
    var written = 0;
    await for (final chunk in data) {
      await _raf.writeFrom(chunk);
      written += chunk.length;
    }
    if (written != size) throw ZipFormatException('$name changed while it was being added');
    _offset += 30 + nameBytes.length + size;
    _entries.add(_Central(nameBytes, crc, size, start));
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final cdStart = _offset;
    var cdSize = 0;
    for (final e in _entries) {
      final c = ByteData(46);
      c.setUint32(0, 0x02014b50, Endian.little);
      c.setUint16(4, 20, Endian.little);
      c.setUint16(6, 20, Endian.little);
      c.setUint16(8, 0x0800, Endian.little);
      c.setUint16(10, 0, Endian.little);
      c.setUint16(12, 0, Endian.little);
      c.setUint16(14, _dosDate1980, Endian.little);
      c.setUint32(16, e.crc, Endian.little);
      c.setUint32(20, e.size, Endian.little);
      c.setUint32(24, e.size, Endian.little);
      c.setUint16(28, e.name.length, Endian.little);
      c.setUint32(42, e.offset, Endian.little);
      await _raf.writeFrom(c.buffer.asUint8List());
      await _raf.writeFrom(e.name);
      cdSize += 46 + e.name.length;
    }
    final end = ByteData(22);
    end.setUint32(0, 0x06054b50, Endian.little);
    end.setUint16(8, _entries.length, Endian.little);
    end.setUint16(10, _entries.length, Endian.little);
    end.setUint32(12, cdSize, Endian.little);
    end.setUint32(16, cdStart, Endian.little);
    await _raf.writeFrom(end.buffer.asUint8List());
    await _raf.flush();
    await _raf.close();
  }

  Future<void> abort() async {
    if (_closed) return;
    _closed = true;
    await _raf.close();
  }
}

class ZipReader {
  ZipReader._(this._raf, this.entries);

  static const int maxEntries = 10000;
  static const int maxInMemoryCompressed = 64 * 1024 * 1024;

  final RandomAccessFile _raf;
  final List<ZipEntryInfo> entries;

  static Future<ZipReader> open(File file) async {
    final raf = await file.open();
    try {
      final length = await raf.length();
      if (length < 22) throw ZipFormatException('file is too small to be a zip archive');
      final tailLen = length < 65557 ? length : 65557;
      await raf.setPosition(length - tailLen);
      final tail = await raf.read(tailLen);
      var eocd = -1;
      for (var i = tail.length - 22; i >= 0; i--) {
        if (tail[i] == 0x50 && tail[i + 1] == 0x4b && tail[i + 2] == 0x05 && tail[i + 3] == 0x06) {
          eocd = i;
          break;
        }
      }
      if (eocd < 0) throw ZipFormatException('end of central directory not found');
      final e = ByteData.sublistView(tail, eocd, eocd + 22);
      final count = e.getUint16(10, Endian.little);
      final cdSize = e.getUint32(12, Endian.little);
      final cdOffset = e.getUint32(16, Endian.little);
      if (count > maxEntries) throw ZipFormatException('too many entries');
      if (cdOffset + cdSize > length) throw ZipFormatException('central directory is out of bounds');
      await raf.setPosition(cdOffset);
      final cd = await raf.read(cdSize);
      if (cd.length != cdSize) throw ZipFormatException('central directory is truncated');
      final list = <ZipEntryInfo>[];
      var p = 0;
      for (var i = 0; i < count; i++) {
        if (p + 46 > cd.length) throw ZipFormatException('central directory entry is truncated');
        final c = ByteData.sublistView(cd, p, p + 46);
        if (c.getUint32(0, Endian.little) != 0x02014b50) throw ZipFormatException('bad central directory signature');
        final flags = c.getUint16(8, Endian.little);
        final method = c.getUint16(10, Endian.little);
        final nameLen = c.getUint16(28, Endian.little);
        final extraLen = c.getUint16(30, Endian.little);
        final commentLen = c.getUint16(32, Endian.little);
        if (p + 46 + nameLen > cd.length) throw ZipFormatException('entry name is truncated');
        final String name;
        try {
          name = utf8.decode(cd.sublist(p + 46, p + 46 + nameLen));
        } on FormatException {
          throw ZipFormatException('entry name is not valid UTF-8');
        }
        if ((flags & 1) != 0) throw ZipFormatException('encrypted entries are not supported: $name');
        if (method != 0 && method != 8) throw ZipFormatException('unsupported compression method $method: $name');
        final info = ZipEntryInfo(
          name: name,
          method: method,
          crc: c.getUint32(16, Endian.little),
          compressedSize: c.getUint32(20, Endian.little),
          size: c.getUint32(24, Endian.little),
          localHeaderOffset: c.getUint32(42, Endian.little),
        );
        if (info.localHeaderOffset + 30 + info.compressedSize > length) {
          throw ZipFormatException('entry data is out of bounds: $name');
        }
        list.add(info);
        p += 46 + nameLen + extraLen + commentLen;
      }
      return ZipReader._(raf, List<ZipEntryInfo>.unmodifiable(list));
    } catch (_) {
      await raf.close();
      rethrow;
    }
  }

  ZipEntryInfo? entry(String name) {
    for (final e in entries) {
      if (e.name == name) return e;
    }
    return null;
  }

  Future<int> _dataStart(ZipEntryInfo e) async {
    await _raf.setPosition(e.localHeaderOffset);
    final h = await _raf.read(30);
    if (h.length != 30) throw ZipFormatException('local header is truncated: ${e.name}');
    final b = ByteData.sublistView(h);
    if (b.getUint32(0, Endian.little) != 0x04034b50) throw ZipFormatException('bad local header: ${e.name}');
    return e.localHeaderOffset + 30 + b.getUint16(26, Endian.little) + b.getUint16(28, Endian.little);
  }

  Future<Uint8List> readBytes(ZipEntryInfo e, {required int maxBytes}) async {
    if (e.size > maxBytes) throw ZipFormatException('${e.name} is larger than allowed');
    final start = await _dataStart(e);
    await _raf.setPosition(start);
    final raw = await _raf.read(e.compressedSize);
    if (raw.length != e.compressedSize) throw ZipFormatException('${e.name} is truncated');
    final Uint8List data;
    if (e.method == 0) {
      data = raw;
    } else {
      if (e.compressedSize > maxInMemoryCompressed) throw ZipFormatException('${e.name} is too large to inflate');
      try {
        data = Uint8List.fromList(ZLibDecoder(raw: true).convert(raw));
      } on FormatException {
        throw ZipFormatException('${e.name} has corrupt compressed data');
      }
    }
    if (data.length != e.size) throw ZipFormatException('${e.name} has a wrong size');
    if (crc32(data) != e.crc) throw ZipFormatException('${e.name} failed the CRC check');
    return data;
  }

  Future<void> extractTo(ZipEntryInfo e, File out, {required int maxBytes}) async {
    if (e.size > maxBytes) throw ZipFormatException('${e.name} is larger than allowed');
    if (e.method != 0) {
      await out.writeAsBytes(await readBytes(e, maxBytes: maxBytes), flush: true);
      return;
    }
    final start = await _dataStart(e);
    final sink = await out.open(mode: FileMode.write);
    final crc = Crc32();
    try {
      var remaining = e.compressedSize;
      var pos = start;
      while (remaining > 0) {
        final n = remaining < 1 << 20 ? remaining : 1 << 20;
        await _raf.setPosition(pos);
        final chunk = await _raf.read(n);
        if (chunk.length != n) throw ZipFormatException('${e.name} is truncated');
        crc.add(chunk);
        await sink.writeFrom(chunk);
        remaining -= n;
        pos += n;
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (crc.value != e.crc) throw ZipFormatException('${e.name} failed the CRC check');
  }

  Future<void> close() => _raf.close();
}
