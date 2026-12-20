import 'dart:async';

import 'package:band_link/bluetooth.dart';
import 'package:band_link/installer.dart';
import 'package:band_link/main.dart';
import 'package:band_link/vault.dart';
import 'package:band_link/windows_spp.dart';
import 'package:band_link/wire.dart';
import 'package:band_link/xiaomi.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide matches, fail;
import 'package:material_ui/material_ui.dart';

import 'vault_test.dart' show Fixture;

const address = '02:00:00:00:AA:BB';
Map row(String mac, String? key) => {
  'name': 'Test band',
  'detail': {'mac': mac, 'encrypt_key': key, 'beaconkey': 'ab' * 16},
};
Map response(List<Map> rows) => {
  'code': 0,
  'result': {'list': rows},
};

class FakeAccount implements XiaomiSync {
  bool closed = false;
  final ready = Completer<XiaomiApproval>();
  final String key;
  FakeAccount(this.key);
  void approve() => ready.complete(
    XiaomiApproval(Uri(), Uri(), Bytes(0), const Duration(seconds: 10)),
  );
  @override
  void close() {
    closed = true;
  }

  @override
  Future<XiaomiApproval> begin() => ready.future;
  @override
  Future<List<XiaomiBand>> complete(
    XiaomiApproval approval,
    String region,
    String deviceId,
    void Function() approved,
  ) async {
    expect(region, 'sg');
    approved();
    return accountBands(response([row(address, key)]), deviceId);
  }
}

Future<void> launch(
  WidgetTester t,
  Fixture f,
  FakeAccount account, {
  String device = 'A',
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Home(
        initialDevice: device,
        vault: f.vault,
        session: f.session,
        account: () => account,
      ),
    ),
  );
  await t.pumpAndSettle();
  if (f.vault.data.containsKey(device)) await f.press(t, 'Advanced');
  await f.press(t, 'Sync with Xiaomi');
  expect(find.textContaining('Vietnam'), findsWidgets);
}

void main() {
  for (final retry in [true, false]) {
    testWidgets(
      'Windows connection timeout can be ${retry ? "retried" : "cancelled"} without another approval',
      (t) async {
        final f = Fixture();
        final account = FakeAccount(f.input)..approve();
        var approvals = 0, attempts = 0;
        Bytes? candidate;
        await t.pumpWidget(
          MaterialApp(
            home: Home(
              initialDevice: address,
              vault: f.vault,
              account: () {
                approvals++;
                return account;
              },
              session: (id, key, p, report) async {
                candidate = key;
                attempts++;
                expect(p, isNull);
                if (attempts == 1) throw WindowsConnectError(10060);
                return f.session(id, key, p, report);
              },
            ),
          ),
        );
        await t.pumpAndSettle();
        await f.press(t, 'Sync with Xiaomi');
        await t.tap(find.text('Continue'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.pump(const Duration(milliseconds: 400));
        expect(find.textContaining('10060'), findsOneWidget);
        expect(f.vault.data, isEmpty);
        await t.tap(find.text(retry ? 'Retry connection' : 'Cancel'));
        await t.pumpAndSettle();
        expect(approvals, 1);
        expect(attempts, retry ? 2 : 1);
        expect(candidate, Bytes(16));
        expect(f.vault.data[address], retry ? parseKey(f.input) : null);
        expect(
          find.text(
            retry
                ? 'This device will remember your band.'
                : 'Verification cancelled. Your existing key is unchanged.',
          ),
          findsOneWidget,
        );
      },
    );
  }
  test('Exact MAC or explicit selection, no matching by a shared suffix', () {
    final key = '11' * 16;
    final result = response([
      row(address, key),
      row('02:00:00:01:aa:bb', '22' * 16),
      row(address, key),
    ]);
    expect(accountBands(result, '02000000aabb').single.key, parseKey(key));
    expect(accountBands(result, 'apple-peripheral').length, 2);
    expect(
      () => accountBands(result, '02000000ccdd'),
      throwsA(
        isA<BandError>().having(
          (e) => e.message,
          'message',
          contains('missing'),
        ),
      ),
    );
  });
  test('Reject empty, unrelated, malformed or ambiguous device keys', () {
    for (final value in [null, '', 'zz' * 16, '00' * 16, 'ab' * 17]) {
      expect(
        () => accountBands(response([row(address, value)]), address),
        throwsA(
          isA<BandError>().having(
            (e) => e.message,
            'message',
            contains('without a usable'),
          ),
        ),
      );
    }
    expect(
      () => accountBands(
        response([row(address, '11' * 16), row(address, '22' * 16)]),
        address,
      ),
      throwsA(isA<BandError>()),
    );
    expect(
      () => accountBands(response([]), address),
      throwsA(isA<BandError>()),
    );
  });
  test('Approval destinations stay on expected HTTPS hosts and paths', () {
    expect(
      xiaomiEndpoint(
        'https://sgp.lp.account.xiaomi.com/lp/s?q=x',
        '/lp/s',
      ).port,
      443,
    );
    for (final uri in [
      'http://account.xiaomi.com/lp/s',
      'https://account.xiaomi.com.evil.test/lp/s',
      'https://fake@account.xiaomi.com/lp/s',
      'https://account.xiaomi.com:8080/lp/s',
      'https://account.xiaomi.com/logout',
    ]) {
      expect(() => xiaomiEndpoint(uri, '/lp/s'), throwsA(isA<BandError>()));
    }
    expect(
      () => xiaomiEndpoint(
        'https://account.xiaomi.com/healthapp/sts',
        '/healthapp/sts',
      ),
      throwsA(isA<BandError>()),
    );
  });
  test('Synthetic health request agrees with an independent fixture', () {
    final msg = HealthEnvelope(
      bytes(List.generate(16, (i) => i)),
      bytes(List.generate(12, (i) => i)),
    );
    expect(msg.request(), {
      'data': 'Gjcp2s7UcCuQW/Gd6CvTStUrJeUjmCnJKNhK',
      'rc4_hash__': 'OXsuz4b2bhnSaKTwunKGIaIcHNcBtTiyQMJ2QA==',
      'signature': 'Dfg3Kv/TV0zuvqY/fOWiWZntKcA=',
      '_nonce': 'AAECAwQFBgcICQoL',
    });
    msg.clear();
  });
  test('Keychain errors give only the status, never platform details', () {
    final err = PlatformException(
      code: 'keychain',
      details: -34018,
      message: 'sensitive',
    );
    expect(storageMessage(err), contains('34018'));
    expect(storageMessage(err), isNot(contains('sensitive')));
    expect(
      storageMessage(MissingPluginException()),
      contains('plugin missing'),
    );
  });
  test(
    'Interrupted read opens one fresh transport and stops after two attempts',
    () async {
      final calls = <bool>[];
      Future<Inventory> invoke(bool retry) async {
        calls.add(retry);
        throw const BandInterrupted('sleeping');
      }

      await expectLater(
        withIdleRecovery(invoke, (_, _) {}, writing: false),
        throwsA(isA<BandInterrupted>()),
      );
      expect(calls, [false, true]);
    },
  );
  test('No install or key rejection retry', () async {
    for (final installing in [false, true]) {
      var calls = 0;
      await expectLater(
        withIdleRecovery(
          (retry) async {
            calls++;
            if (installing) throw const BandInterrupted('interrupted');
            throw const BandError('rejected');
          },
          (_, _) {},
            writing: installing,
        ),
        throwsA(isA<BandError>()),
      );
      expect(calls, 1);
    }
  });
  testWidgets(
    'Cancelling stops a pending approval and ignores late completion',
    (t) async {
      final f = Fixture();
      final account = FakeAccount(f.input);
      await launch(t, f, account);
      await t.tap(find.text('Continue'));
      await t.pump();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(account.closed, isTrue);
      account.approve();
      await t.pumpAndSettle();
      expect(find.text('Sync with Xiaomi'), findsOneWidget);
      expect(f.vault.data, isEmpty);
    },
  );
  testWidgets(
    'Apple selection automatically stores the key after verification and restores it',
    (t) async {
      final f = Fixture();
      final account = FakeAccount(f.input)..approve();
      await launch(t, f, account);
      await f.press(t, 'Continue');
      expect(account.closed, isTrue);
      expect(f.vault.data, isEmpty);
      await f.press(t, 'Test band');
      expect(find.text('This device will remember your band.'), findsOneWidget);
      expect(f.vault.data['A'], parseKey(f.input));
      await f.start(t);
      expect(find.byType(TextField), findsNothing);
      await f.press(t, 'Check band');
      expect(find.text('See what’s installed'), findsOneWidget);
    },
  );
  testWidgets('Xiaomi temporary session stays unsaved after refresh', (
    t,
  ) async {
    final f = Fixture();
    final account = FakeAccount(f.input)..approve();
    await launch(t, f, account, device: address);
    await f.press(t, 'Cancel');
    await f.press(t, 'Remember this band');
    await f.press(t, 'Sync with Xiaomi');
    await f.press(t, 'Continue');
    expect(find.text('Band checked for this session only.'), findsOneWidget);
    await f.press(t, 'Refresh');
    expect(f.vault.data, isEmpty);
  });
  testWidgets('Rejected cloud key cannot displace saved working key', (
    t,
  ) async {
    final f = Fixture();
    f.vault.data[address] = parseKey(f.input);
    final account = FakeAccount('22' * 16)..approve();
    await launch(t, f, account, device: address);
    await f.press(t, 'Continue');
    expect(find.text('Key rejected.'), findsOneWidget);
    expect(f.vault.data[address], parseKey(f.input));
    await f.press(t, 'Back to my band');
    await f.press(t, 'Check band');
    expect(find.text('See what’s installed'), findsOneWidget);
  });
  testWidgets(
    'A changed key requires explicit replacement after verification',
    (t) async {
      final f = Fixture();
      final previous = parseKey('22' * 16);
      f.vault.data[address] = bytes(previous);
      final account = FakeAccount(f.input)..approve();
      await launch(t, f, account, device: address);
      await t.tap(find.text('Continue'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Replace saved AuthKey?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(f.vault.data[address], previous);
      await f.press(t, 'Refresh');
      expect(find.text('See what’s installed'), findsOneWidget);
    },
  );
}
