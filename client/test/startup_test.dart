import 'dart:async';
import 'dart:io';

import 'package:band_link/bluetooth.dart';
import 'package:band_link/companion.dart';
import 'package:band_link/main.dart';
import 'package:band_link/vault.dart';
import 'package:band_link/wire.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'management_test.dart' show stored;
import 'vault_test.dart' show Fixture;

class History implements AppleBandHistory {
  String? last;
  History([this.last]);
  @override
  Future<String?> read() async => last;
  @override
  Future<void> remember(String id) async => last = id;
  @override
  Future<void> forget(String id) async {
    if (id == last) last = null;
  }
}

class InvalidGreeting implements Transport {
  @override
  bool get ble => false;
  @override
  Future<void> close() async {}
  @override
  Future<void> write(Bytes data) async {}
  @override
  Future<Bytes> read() async => Bytes(8);
}

void main() {
  test(
    'Only an invalid initial serial header qualifies for idle recovery',
    () async {
      final session = Session(InvalidGreeting());
      await expectLater(session.negotiate(), throwsA(isA<BandInterrupted>()));
      await expectLater(
        session.receive(),
        throwsA(allOf(isA<BandError>(), isNot(isA<BandInterrupted>()))),
      );
    },
  );
  const name = 'Xiaomi Smart Band 11 AB12';
  const bands = {'A': name, 'B': 'Smart Band 10', 'C': 'Band headphones'};

  test('Only a standard Band 11 can be selected automatically', () {
    for (final s in [
      name,
      'Mi Band 11',
      'SMART BAND 11',
      'Xiaomi Smart Band 11_ab23',
    ]) {
      expect(isBand11(s), isTrue, reason: s);
    }
    for (final s in [
      'Band',
      'Broadband',
      'Mi Band 110',
      'Smart Band 11 Pro',
      'Huawei Band 11',
      'Smart Band 10',
    ]) {
      expect(isBand11(s), isFalse, reason: s);
    }
  });

  testWidgets('One saved band checks once on launch and on a mobile reopen', (
    t,
  ) async {
    final f = Fixture();
    f.vault.data['A'] = Bytes(16);
    final calls = <String>[];
    final history = History();
    await t.pumpWidget(
      BandLink(
        initialLanguage: 'en',
        home: Home(
          findKnown: () async => bands,
          vault: f.vault,
          appleHistory: history,
          session: (id, key, package, _) async {
            expect(package, isNull);
            calls.add(id);
            return stored;
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(calls, ['A']);
    expect(history.last, 'A');
    expect(find.text('My band'), findsWidgets);
    expect(find.byType(FileChoice), findsNWidgets(2));
    void state(AppLifecycleState value) =>
        t.binding.handleAppLifecycleStateChanged(value);
    state(AppLifecycleState.inactive);
    state(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(calls, ['A']);
    void reopen() {
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.hidden);
      state(AppLifecycleState.paused);
      state(AppLifecycleState.hidden);
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.resumed);
    }

    reopen();
    await t.pumpAndSettle();
    expect(calls, ['A', 'A']);
    await f.press(t, 'Advanced');
    await f.press(t, 'Disconnect');
    reopen();
    await t.pumpAndSettle();
    expect(calls, ['A', 'A']);
    expect(find.byType(FileChoice), findsNothing);
  });

  testWidgets(
    'Apple UUID reconnects with Keychain even when absent from connected devices',
    (t) async {
      const uuid = 'cccccccc-0000-4000-8000-aaaaaaaaaaaa';
      final history = History(uuid);
      final f = Fixture();
      f.vault.data[uuid] = Bytes(16);
      var attempts = 0;
      await t.pumpWidget(
        BandLink(
          initialLanguage: 'en',
          home: Home(
            findKnown: () async => {},
            vault: f.vault,
            appleHistory: history,
            session: (id, key, package, _) async {
              expect(id, uuid);
              expect(package, isNull);
              attempts++;
              if (attempts == 1) throw TimeoutException('read');
              return stored;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(attempts, 1);
      expect(find.text('Check band'), findsOneWidget);
      expect(find.byType(FileChoice), findsNothing);
      await f.press(t, 'Check band');
      expect(attempts, 2);
      expect(find.byType(FileChoice), findsNWidgets(2));
      await f.press(t, 'Advanced');
      await f.press(t, 'Forget key');
      await f.press(t, 'Forget');
      expect(history.last, isNull);
    },
  );

  testWidgets('Missing Apple key clears stale preference, no automatic login', (
    t,
  ) async {
    final f = Fixture();
    final history = History('old');
    await t.pumpWidget(
      BandLink(
        initialLanguage: 'vi',
        home: Home(
          findKnown: () async => bands,
          vault: f.vault,
          appleHistory: history,
          account: () => throw TestFailure('unexpected login'),
          session: (_, _, _, _) async =>
              throw TestFailure('unexpected connection'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(history.last, isNull);
    expect(find.text('Bước 2 / 3'), findsOneWidget);
    expect(find.text('Đồng bộ với Xiaomi'), findsOneWidget);
    expect(find.byType(FileChoice), findsNothing);
  });

  testWidgets(
    'Multiple paired bands skip instructions without choosing a target',
    (t) async {
      final f = Fixture();
      f.vault.data['A'] = Bytes(16);
      await t.pumpWidget(
        BandLink(
          initialLanguage: 'en',
          home: Home(
            findKnown: () async => {...bands, 'D': 'Smart Band 11 CD34'},
            vault: f.vault,
            session: (_, _, _, _) async =>
                throw TestFailure('unexpected connection'),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Connect to a new phone'), findsNothing);
      final choose = find.widgetWithText(FilledButton, 'Choose your band');
      await t.ensureVisible(choose);
      await t.pumpAndSettle();
      await t.tap(choose);
      await t.pumpAndSettle();
      expect(find.text('Smart Band 10'), findsNothing);
      await f.press(t, 'Smart Band 11 CD34');
      expect(find.text('Sync with Xiaomi'), findsOneWidget);
    },
  );

  testWidgets('A locked vault leaves manual recovery available', (t) async {
    final f = Fixture();
    f.vault.locked = true;
    await t.pumpWidget(
      BandLink(
        initialLanguage: 'en',
        home: Home(findKnown: () async => bands, vault: f.vault),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('More setup options'), findsOneWidget);
    expect(find.byType(FileChoice), findsNothing);
    expect(find.text('Secure storage unavailable'), findsOneWidget);
  });

  testWidgets('Returning from Bluetooth settings detects the new pairing', (
    t,
  ) async {
    final f = Fixture();
    var paired = false;
    await t.pumpWidget(
      BandLink(
        initialLanguage: 'en',
        home: Home(
          findKnown: () async => paired ? bands : {},
          vault: f.vault,
          openSettings: () async => paired = true,
        ),
      ),
    );
    await t.pumpAndSettle();
    await f.press(t, 'Set up a new band');
    await f.press(t, 'Xiaomi Smart Band 11');
    await f.press(t, 'Open Bluetooth settings');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('Step 2 of 3'), findsOneWidget);
    expect(find.text('Open Bluetooth settings'), findsNothing);
  }, skip: !Platform.isWindows && !Platform.isAndroid);
}
