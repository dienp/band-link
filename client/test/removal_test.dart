import 'package:band_link/installer.dart';
import 'package:band_link/wire.dart';
import 'package:flutter_test/flutter_test.dart';

class Band implements Session {
  int? allowed = 1;
  int? active = 0;
  int writes = 0;
  int version = 5;
  List<int> signature = [8, 3];
  bool deny = false, missing = false, retain = false, duplicate = false;
  bool get gone => writes > 0 && !retain;
  bool conflictingFlag = false;
  bool removedApp = false;

  @override
  Future<void> sendCommand(
    int service,
    int op, [
    List<int> body = const [],
  ]) async {
    writes++;
    removedApp = true;
    expect((service, op), (20, 3));
    expect(
      body,
      field(5, [
        ...field(1, 'demo.tempo'),
        ...field(2, [8, 3]),
      ]),
    );
  }

  @override
  Future<Message> request(
    int service,
    int op, [
    List<int> body = const [],
  ]) async {
    if (service == 2 && op == 62) {
      return {
        44: bytes([...field(1, gone ? 200 : 900), ...field(2, 1000)]),
      };
    }
    if (service == 4 && op == 2) {
      writes++;
      expect(body, field(2, '349'));
      return {4: deny ? 0 : 1};
    }
    expect(op, 0);
    if (writes > 0 && missing) return {};
    final app = service == 20;
    final record = field(1, [
      ...field(1, app ? 'demo.tempo' : '349'),
      ...field(2, app ? signature : 'Night'),
      if (app)
        ...field(3, version)
      else if (active != null)
        ...field(3, active!),
      if (conflictingFlag) ...field(4, 0),
      if (allowed != null) ...field(4, allowed!),
      ...field(5, app ? 'Tempo' : version),
    ]);
    return {
      1: bytes([
        if (!app)
          ...field(1, [...field(1, '001'), ...field(3, 1), ...field(4, 0)]),
        if (!gone || removedApp != app) ...record,
        if (duplicate) ...record,
      ]),
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final app in [true, false]) {
    final type = app ? 'app' : 'face';
    Future<Removal> select(Band band) async {
      final list = await inventory(band, app ? 20 : 4);
      return Removal(list.last, app: app);
    }

    test('Removes one $type and verifies space and both lists', () async {
      final band = Band();
      final after = await removeItem(band, await select(band), (_, _) {});
      expect(after.free, 800);
      expect(after.apps.length, app ? 0 : 1);
      expect(after.faces.length, app ? 2 : 1);
      expect(after.faces.first.current, true);
      expect(band.writes, 1);
    });
    test(
      'Protects $type before writing on ambiguous or changed inventory',
      () async {
        final target = await select(Band());
        for (final band in [
          Band()..conflictingFlag = true,
          Band()..allowed = 0,
          Band()..allowed = null,
          Band()..allowed = 2,
          Band()..duplicate = true,
          Band()..version = 6,
          if (app) Band()..signature = [],
          if (app) Band()..signature = [0],
          if (!app) Band()..active = 1,
          if (!app) Band()..active = null,
        ]) {
          await expectLater(
            removeItem(band, target, (_, _) {}),
            throwsA(isA<BandError>()),
          );
          expect(band.writes, 0);
        }
      },
    );
    test(
      'No success or duplicate write on unconfirmed $type removal',
      () async {
        for (final band in [
          Band()..missing = true,
          Band()..retain = true,
          if (!app) Band()..deny = true,
        ]) {
          await expectLater(
            removeItem(band, await select(band), (_, _) {}),
            throwsA(isA<BandError>()),
          );
          expect(band.writes, 1);
        }
      },
    );
  }
}
