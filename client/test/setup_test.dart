import 'dart:async';
import 'dart:io';

import 'package:band_link/main.dart';
import 'package:band_link/wire.dart';
import 'package:band_link/companion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'vault_test.dart' show Fixture;
import 'management_test.dart' show stored;

void main() {
  testWidgets(
    'Connection help is available before setup, Xiaomi startup can fail safely',
    (t) async {
      final f = Fixture();
      await t.pumpWidget(
        BandLink(
          initialLanguage: 'en',
          home: Home(
            initialDevice: 'B',
            vault: f.vault,
            account: () => throw StateError('failure'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await f.press(t, 'Help');
      await f.press(t, 'Done');
      await f.press(t, 'Sync with Xiaomi');
      await f.press(t, 'Continue');
      expect(find.text('Try again'), findsOneWidget);
      await f.press(t, 'Cancel');
      expect(f.vault.data, isEmpty);
      expect(find.byType(FileChoice), findsNothing);
    },
  );
  testWidgets(
    'LE unpair is scoped to one selected entry and separately confirmed',
    (t) async {
      final f = Fixture();
      final calls = <(String, String)>[];
      await t.pumpWidget(
        BandLink(
          initialLanguage: 'en',
          home: Home(
            vault: f.vault,
            findKnown: () async => {},
            discoverBands: () async => {},
            leList: () async => {
              'AB': 'Smart Band 11 A111',
              'EF': 'Huawei Band 11',
              'CD': 'Smart Band 11 B222',
            },
            leUnpair: (id, name) async {
              calls.add((id, name));
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      await f.press(t, 'Advanced');
      for (final action in ['Cancel', 'Unpair']) {
        await f.press(t, 'Low Energy pairings');
        expect(find.text('Huawei Band 11'), findsNothing);
        await f.press(t, 'Smart Band 11 B222');
        expect(find.text('Unpair Low Energy connection?'), findsOneWidget);
        expect(calls, isEmpty);
        await f.press(t, action);
      }
      expect(calls, [('CD', 'Smart Band 11 B222')]);
      expect(find.text('Low Energy pairing removed.'), findsOneWidget);
    },
    skip: !Platform.isWindows,
  );
  testWidgets(
    'A rejected Windows unpair retains key and requires a fresh check',
    (t) async {
      final f = Fixture();
      f.vault.data['AB'] = Bytes(16);
      await t.pumpWidget(
        BandLink(
          initialLanguage: 'en',
          home: Home(
            initialDevice: 'AB',
            vault: f.vault,
            session: (_, _, _, _) async => stored,
            unpair: (_) async => throw const BandError('Windows declined.'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await f.press(t, 'Check band');
      await f.press(t, 'Advanced');
      await f.press(t, 'Unpair band');
      await f.press(t, 'Unpair');
      expect(find.text('Windows declined.'), findsOneWidget);
      expect(f.vault.data['AB'], isNotNull);
      await f.press(t, 'Back to my band');
      expect(find.text('Check band'), findsOneWidget);
      expect(find.byType(FileChoice), findsNothing);
    },
    skip: !Platform.isWindows,
  );
  testWidgets(
    'Lost removal result never shows success or exposes stale inventory',
    (t) async {
      final f = Fixture();
      f.vault.data['AB'] = Bytes(16);
      var calls = 0;
      await t.pumpWidget(
        BandLink(
          initialLanguage: 'en',
          home: Home(
            initialDevice: 'AB',
            vault: f.vault,
            session: (_, _, _, _) async => stored,
            remove: (_, _, _, _) async {
              calls++;
              throw TimeoutException('reply');
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      await f.press(t, 'Check band');
      await f.press(t, 'See what’s installed');
      await f.press(t, 'Night');
      await f.press(t, 'Remove from band');
      await f.press(t, 'Remove');
      expect(calls, 1);
      expect(
        find.textContaining('Check your band before trying again'),
        findsOneWidget,
      );
      expect(find.byType(Library), findsNothing);
      expect(find.byType(FileChoice), findsNothing);
    },
  );

  for (final vi in [true, false]) {
    String l(String en, String vn) => vi ? vn : en;
    testWidgets(
      'Setup gates actions through failures, success and session loss, vi=$vi',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 800);
        addTearDown(t.view.reset);
        final f = Fixture();
        f.vault.data['ABC'] = Bytes(16);
        var ready = false;
        await t.pumpWidget(
          BandLink(
            initialLanguage: l('en', 'vi'),
            home: Home(
              initialDevice: 'ABC',
              vault: f.vault,
              session: (_, _, _, _) async {
                if (!ready) throw TimeoutException('read');
                return stored;
              },
            ),
          ),
        );
        await t.pumpAndSettle();
        final check = l('Check band', 'Kiểm tra vòng');
        expect(find.byType(FileChoice), findsNothing);
        expect(find.text(l('Step 3 of 3', 'Bước 3 / 3')), findsOneWidget);
        await f.press(t, check);
        expect(find.byType(FileChoice), findsNothing);
        expect(
          find.textContaining(l('Timed out', 'Vòng không phản hồi')),
          findsOneWidget,
        );
        ready = true;
        await f.press(t, check);
        expect(find.byType(FileChoice), findsNWidgets(2));
        await f.press(t, l('See what’s installed', 'Xem mục đã cài'));
        await f.press(t, 'Night');
        expect(
          find.text(l('Remove from band', 'Gỡ khỏi vòng')),
          findsOneWidget,
        );
        await f.press(t, l('Done', 'Xong'));
        ready = false;
        await f.press(t, l('Refresh', 'Cập nhật'));
        expect(find.byType(Library), findsNothing);
        expect(find.byType(FileChoice), findsNothing);
        expect(find.text(check), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
    testWidgets(
      'Start on the band, open settings, return and find the paired band vi=$vi',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        final f = Fixture();
        var opened = 0;
        var paired = false;
        await t.pumpWidget(
          BandLink(
            initialLanguage: l('en', 'vi'),
            home: Home(
              vault: f.vault,
              openSettings: () async {
                opened++;
              },
              findKnown: () async => paired ? {'B': 'Smart Band 11'} : {},
              discoverBands: () async => paired ? {'B': 'Smart Band 11'} : {},
            ),
          ),
        );
        await t.pumpAndSettle();
        final path = find.text(
          l(
            'Settings → System → Connect to a new phone',
            'Cài đặt → Hệ thống → Kết nối với điện thoại mới',
          ),
        );
        final settings = l('Open Bluetooth settings', 'Mở cài đặt Bluetooth');
        final findBand = l('Find my band', 'Tìm vòng đeo tay');
        expect(path, findsNothing);
        expect(find.widgetWithText(FilledButton, findBand), findsOneWidget);
        await f.press(t, l('Set up a new band', 'Kết nối vòng mới'));
        expect(
          find.text(l('Huawei bands', 'Vòng đeo tay Huawei')),
          findsOneWidget,
        );
        expect(
          find.text(l('Not supported yet', 'Chưa hỗ trợ')),
          findsNWidgets(2),
        );
        await f.press(t, 'Xiaomi Smart Band 11');
        expect(path, findsOneWidget);
        expect(
          t.getTopLeft(path).dy,
          lessThan(t.getTopLeft(find.text(settings)).dy),
        );
        expect(find.widgetWithText(FilledButton, settings), findsOneWidget);
        expect(find.text(findBand), findsOneWidget);
        await t.tap(find.byTooltip(l('Help', 'Trợ giúp')));
        await t.pumpAndSettle();
        expect(
          find.descendant(of: find.byType(AlertDialog), matching: path),
          findsOneWidget,
        );
        await f.press(t, l('Done', 'Xong'));
        await f.press(t, settings);
        expect(opened, 1);
        expect(find.widgetWithText(FilledButton, findBand), findsOneWidget);
        expect(find.byType(FileChoice), findsNothing);
        await f.press(t, findBand);
        expect(path, findsOneWidget);
        expect(find.widgetWithText(FilledButton, settings), findsOneWidget);
        paired = true;
        await f.press(t, findBand);
        await f.press(t, 'Smart Band 11');
        expect(opened, 1);
        expect(path, findsNothing);
        expect(find.text(l('Step 2 of 3', 'Bước 2 / 3')), findsOneWidget);
        expect(t.takeException(), isNull);
      },
      skip: !Platform.isWindows && !Platform.isAndroid,
    );
    testWidgets(
      'Discovery keeps unsupported bands out of Xiaomi setup vi=$vi',
      (t) async {
        final f = Fixture();
        await t.pumpWidget(
          BandLink(
            initialLanguage: l('en', 'vi'),
            home: Home(
              vault: f.vault,
              findKnown: () async => {'H': 'HUAWEI Band 11'},
              discoverBands: () async => {
                'H': 'HUAWEI Band 11',
                'X': 'Xiaomi Smart Band 11 Pro',
                'S': 'Xiaomi Smart Band 11 A012',
              },
            ),
          ),
        );
        await t.pumpAndSettle();
        final sync = l('Sync with Xiaomi', 'Đồng bộ với Xiaomi');
        expect(find.text(sync), findsNothing);
        await f.press(t, l('Find my band', 'Tìm vòng đeo tay'));
        expect(
          find.text(l('Not supported yet', 'Chưa hỗ trợ')),
          findsNWidgets(2),
        );
        for (final name in ['HUAWEI Band 11', 'Xiaomi Smart Band 11 Pro']) {
          final tile = t.widget<ListTile>(find.widgetWithText(ListTile, name));
          expect(tile.enabled, isFalse);
          expect(tile.onTap, isNull);
        }
        await f.press(t, 'Xiaomi Smart Band 11 A012');
        expect(find.text(sync), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
    testWidgets('First setup and empty discovery in both languages vi=$vi', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.reset);
      final f = Fixture();
      await t.pumpWidget(
        BandLink(
          initialLanguage: l('en', 'vi'),
          home: Home(
            vault: f.vault,
            findKnown: () async => {},
            discoverBands: () async => {},
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(l('Step 1 of 3', 'Bước 1 / 3')), findsOneWidget);
      await f.press(t, l('Find my band', 'Tìm vòng đeo tay'));
      expect(find.byType(FileChoice), findsNothing);
      await t.tap(find.byTooltip(l('Advanced', 'Nâng cao')));
      await t.pumpAndSettle();
      expect(find.text(l('Build project', 'Tạo bản cài đặt')), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'Switching languages keeps the selected band and opens Vietnamese sign-in',
    (t) async {
      final f = Fixture();
      await t.pumpWidget(
        BandLink(
          initialLanguage: 'en',
          home: Home(vault: f.vault, initialDevice: 'AB'),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('English / Tiếng Việt'));
      await t.pumpAndSettle();
      await f.press(t, 'Tiếng Việt');
      expect(find.text('Bước 2 / 3'), findsOneWidget);
      await f.press(t, 'Đồng bộ với Xiaomi');
      expect(find.textContaining('Đông Nam Á'), findsWidgets);
      await f.press(t, 'Hủy');
      expect(find.byType(FileChoice), findsNothing);
    },
  );
  testWidgets(
    'Discovery failure is recoverable and unrelated devices stay hidden',
    (t) async {
      final f = Fixture();
      var ok = false;
      await t.pumpWidget(
        BandLink(
          initialLanguage: 'en',
          home: Home(
            vault: f.vault,
            findKnown: () async => throw StateError('failure'),
            discoverBands: () async {
              if (!ok) throw StateError('failure');
              return {'A': 'Headphones', 'B': 'Smart Band 11'};
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.textContaining('Couldn’t check paired bands'),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
      expect(find.textContaining('Connect to a new phone'), findsNothing);
      ok = true;
      await f.press(t, 'Find my band');
      expect(find.text('Headphones'), findsNothing);
      await f.press(t, 'Smart Band 11');
      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(find.byType(FileChoice), findsNothing);
    },
    skip: !Platform.isWindows,
  );
}
