import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:archive/archive.dart';
import 'package:band_link/installer.dart';
import 'package:band_link/package.dart';
import 'package:band_link/wire.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

Package example(bool app) {
  final source = File(
    app
        ? '../../band11-my-tempo/dist/dev.labs.mytempo.debug.0.2.3.rpk'
        : '../../band11-big-clock/dist/night-climb.bin',
  );
  if (source.existsSync()) {
    return Package.inspect(
      source.uri.pathSegments.last,
      source.readAsBytesSync(),
    );
  }
  if (app) {
    final zip = Archive();
    void add(String path, String value) =>
        zip.addFile(ArchiveFile.bytes(path, utf8.encode(value)));
    add(
      'manifest.json',
      jsonEncode({
        'name': 'My Tempo',
        'package': 'dev.labs.mytempo',
        'deviceTypeList': ['watch'],
        'versionName': '0.2.3',
      }),
    );
    add('app.js', 'test');
    add('META-INF/CERT', 'test');
    return Package.inspect('test.rpk', bytes(ZipEncoder().encode(zip)));
  }
  final raw = Bytes(140 + 440960)
    ..setAll(0, unhex('5aa5341204040000'))
    ..setAll(32, le(128, 4))
    ..setAll(40, ascii.encode('391672084'))
    ..setAll(104, ascii.encode('Night Climb'))
    ..setAll(132, [...le(212, 2), ...le(520, 2), ...le(440960, 4)]);
  return Package.inspect('test.bin', raw);
}

class FakeSession implements Session {
  final Package package;
  final buffer = BytesBuilder();
  final List<Event> events = [];
  int seq = 250, status = 0;
  bool missing = false, wrong = false;
  FakeSession(this.package);
  @override
  Future<Message> request(
    int service,
    int cmd, [
    List<int> body = const [],
  ]) async {
    final msg = fields(bytes(body));
    if (service == 20) {
      expect(cmd, 1);
      expect(fields(msg[2])[2], 114514);
      return {3: bytes(field(1, status))};
    }
    if (service == 4) {
      expect(cmd, 4);
      expect(fields(msg[6])[3], 65536);
      return {5: status};
    }
    expect((service, cmd), (22, 0));
    final data = fields(msg[1]);
    expect(data[1], package.app ? 64 : 16);
    expect(data[2], md5.convert(package.raw).bytes);
    expect(data[3], package.raw.length);
    return {
      2: bytes([...field(1, data[2]!), ...field(2, 0), ...field(5, 512)]),
    };
  }

  @override
  Future<int> send(List<int> packet) async {
    expect(packet.sublist(0, 2), [2, 1]);
    buffer.add(packet.sublist(6));
    seq = (seq + 1) & 255;
    final last = u16(packet, 2) == u16(packet, 4);
    if (u16(packet, 4) % 4 == 0 || last) {
      events.add((0, seq, <int, Object>{}));
    }
    if (last && !missing) {
      final id = wrong ? 'other' : package.id;
      events.add(
        package.app
            ? (
                20,
                2,
                <int, Object>{
                  4: bytes([...field(1, 0), ...field(2, id)]),
                },
              )
            : (
                4,
                5,
                <int, Object>{
                  7: bytes([...field(1, id), ...field(2, 3)]),
                },
              ),
      );
    }
    return seq;
  }

  @override
  Future<Event> event({bool auth = false}) async {
    if (events.isEmpty) throw TimeoutException('No confirmation');
    return events.removeAt(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('V2 greeting and mutual proof match the Python reference', () {
    expect(
      frame(2, 0, unhex('0101030001000002020000fc03020020000402001027')),
      unhex('a5a5020016001d4d0101030001000002020000fc03020020000402001027'),
    );
    final key = bytes(List.generate(16, (i) => i)),
        phone = bytes(List.generate(16, (i) => i + 1));
    final challenge = <int, Object>{
      1: bytes(List.generate(16, (i) => i + 16)),
      2: unhex(
        '41a2dee5bd7a5bc09549b29042a16cf22e178957d18530493788d1e33e09f800',
      ),
    };
    final result = confirm(key, phone, challenge, ble: false);
    final iphone = confirm(key, phone, challenge, ble: true);
    expect(iphone.rx, result.rx);
    expect(iphone.tx, result.tx);
    expect(
      iphone.proof,
      unhex(
        '0a2082a08ee7c7936281d03b61c67d78ec31271a5fce74f3cb7cc5b473f7ce7eeb6a1214907b4067023a27042c6dd3729f60ae74a34a7113',
      ),
    );
    expect(
      result.proof,
      unhex(
        '0a2082a08ee7c7936281d03b61c67d78ec31271a5fce74f3cb7cc5b473f7ce7eeb6a1219907a4f6e40530b7a0563db729060021ccc48fd380652d7bb49',
      ),
    );
    expect(
      () => confirm(Bytes(16), phone, challenge, ble: true),
      throwsA(isA<BandError>()),
    );
  });
  for (final app in [true, false]) {
    test(
      '${app ? "App" : "Face"} fragments reassemble with a valid checksum',
      () async {
        final p = example(app), s = FakeSession(p);
        expect(p.version, app ? '0.2.3' : '0.4.4');
        await transfer(s, p, (_, _) {});
        final blob = s.buffer.takeBytes();
        expect(blob.sublist(22, blob.length - 4), p.raw);
        expect(
          blob.sublist(blob.length - 4),
          le(getCrc32(blob.sublist(0, blob.length - 4)), 4),
        );
      },
    );
  }
  test('Malformed input never becomes an install package', () {
    for (final f in ['a.rpk', 'b.bin', 'c.zip']) {
      expect(() => Package.inspect(f, Bytes(256)), throwsA(isA<BandError>()));
    }
  });
  test(
    'Rejection, missing result and unrelated result never succeed',
    () async {
      final p = example(true), s = FakeSession(p)..status = 3;
      await expectLater(transfer(s, p, (_, _) {}), throwsA(isA<BandError>()));
      expect(s.buffer.length, 0);
      await expectLater(
        transfer(FakeSession(p)..missing = true, p, (_, _) {}),
        throwsA(isA<TimeoutException>()),
      );
      await expectLater(
        transfer(FakeSession(p)..wrong = true, p, (_, _) {}),
        throwsA(isA<BandError>()),
      );
    },
  );
}
