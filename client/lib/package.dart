import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'wire.dart';

const maxPackage = 32 * 1024 * 1024;

class Package {
  final String filename, name, id, version;
  final bool app;
  final Bytes raw;
  final Bytes? preview;
  const Package._(
    this.filename,
    this.name,
    this.id,
    this.version,
    this.app,
    this.raw,
    this.preview,
  );

  String get kind => app ? 'Quick App' : 'Watch face';
  String get size => raw.length < 1048576
      ? '${(raw.length / 1024).toStringAsFixed(1)} KiB'
      : '${(raw.length / 1048576).toStringAsFixed(2)} MiB';

  static Package inspect(String filename, Bytes raw) {
    if (raw.isEmpty || raw.length > maxPackage) {
      fail('Choose a package up to 32 MiB.');
    }
    try {
      if (filename.toLowerCase().endsWith('.rpk')) {
        final zip = ZipDecoder().decodeBytes(raw);
        if (zip.length > 4096 ||
            zip.fold<int>(0, (n, f) => n + f.size) > 2 * maxPackage) {
          fail('The expanded package is too large.');
        }
        final manifest = zip.findFile('manifest.json');
        if (manifest == null ||
            manifest.size > 262144 ||
            zip.findFile('app.js') == null ||
            (zip.findFile('META-INF/CERT')?.size ?? 0) == 0) {
          fail('Choose a built Vela watch RPK with a certificate.');
        }
        for (final file in zip.files.where((f) => f.isFile)) {
          if (file.content.length != file.size ||
              getCrc32(file.content) != file.crc32) {
            fail('The RPK failed the ZIP integrity check.');
          }
        }
        final meta = jsonDecode(utf8.decode(manifest.content)) as Map;
        final name = meta['name'] as String,
            id = meta['package'] as String,
            version = meta['versionName'] as String;
        if (!RegExp(r'^\w+(\.\w+)+$').hasMatch(id) ||
            [name, id, version].any(
              (s) =>
                  s.length > 128 ||
                  s.trim().isEmpty ||
                  s.contains(RegExp(r'[\x00-\x1f]')),
            ) ||
            !(meta['deviceTypeList'] as List).contains('watch') ||
            (meta['config']?['designWidth'] ?? 212) != 212) {
          fail('Choose a Quick App for a 212-pixel watch display.');
        }
        final icon = zip.findFile(
          (meta['icon'] as String? ?? '').replaceFirst(RegExp('^/'), ''),
        );
        Bytes? art;
        if (icon != null && icon.size >= 24 && icon.size <= 1048576) {
          final header = ByteData.sublistView(icon.content);
          if (header.getUint32(0) == 0x89504e47 &&
              header.getUint32(16) <= 1024 &&
              header.getUint32(20) <= 1024) {
            art = icon.content;
          }
        }
        return Package._(filename, name, id, version, true, raw, art);
      }
      if (!filename.toLowerCase().endsWith('.bin')) {
        fail('Open a .bin watch face or .rpk Quick App.');
      }
      final data = ByteData.sublistView(raw);
      int u32(int i) => data.getUint32(i, Endian.little);
      if (raw.length < 120 || u32(0) != 0x1234a55a) {
        fail('Choose a Xiaomi watch face. Firmware is unsupported.');
      }
      String string(int p, int length) => utf8.decode(
        raw.sublist(p, p + length).takeWhile((b) => b != 0).toList(),
        allowMalformed: true,
      );
      final name = string(104, 16),
          id = string(40, 10),
          v = u32(4),
          pos = u32(32);
      if (!RegExp(r'^\d+$').hasMatch(id) ||
          name.trim().isEmpty ||
          pos < 120 ||
          pos + 12 + 440960 > raw.length ||
          u32(pos) != 0 ||
          u16(raw, pos + 4) != 212 ||
          u16(raw, pos + 6) != 520 ||
          u32(pos + 8) != 440960) {
        fail('Expected a 212 × 520 Band 11 watch face with a raw preview.');
      }
      final image = raw.sublist(pos + 12, pos + 12 + 440960);
      for (int i = 0; i < image.length; i += 4) {
        final blue = image[i];
        image[i] = image[i + 2];
        image[i + 2] = blue;
      }
      return Package._(
        filename,
        name,
        id,
        [v >> 16, (v >> 8) & 255, v & 255].join('.'),
        false,
        raw,
        image,
      );
    } on BandError {
      rethrow;
    } catch (_) {
      fail('Invalid package. Rebuild it or choose another file.');
    }
  }
}
