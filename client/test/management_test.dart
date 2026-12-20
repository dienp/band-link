import 'dart:io';

import 'package:band_link/companion.dart';
import 'package:band_link/installer.dart';
import 'package:band_link/main.dart';
import 'package:band_link/scrolling.dart';
import 'package:band_link/windows_spp.dart';
import 'package:band_link/wire.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'vault_test.dart' show Fixture;

const active = Item('001', 'Day', 1, true, canRemove: true);
const inactive = Item('002', 'Night', 2, false, canRemove: true);
const stored = Inventory(
  5000000,
  10000000,
  [Item('builtin', 'Clock', 4, false, canRemove: false)],
  [active, inactive],
);

void main() {
  testWidgets(
    'Only eligible items offer removal, cancel is safe and confirm refreshes space',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 720);
      addTearDown(t.view.reset);
      final f = Fixture();
      f.vault.data['AA'] = Bytes(16);
      var calls = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: companionTheme(),
          home: Home(
            initialDevice: 'AA',
            vault: f.vault,
            session: (_, _, _, _) async => stored,
            remove: (id, key, target, report) async {
              calls++;
              expect(id, 'AA');
              expect(target.item, inactive);
              expect(target.app, false);
              return const Inventory(4000000, 10000000, [], [active]);
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      await f.press(t, 'Check band');
      await f.press(t, 'See what’s installed');
      await f.press(t, 'Day');
      expect(find.text('Remove from band'), findsNothing);
      await f.press(t, 'Done');
      await f.press(t, 'Quick Apps (1)');
      await f.press(t, 'Clock');
      expect(find.text('Remove from band'), findsNothing);
      await f.press(t, 'Done');
      await f.press(t, 'Watch faces (2)');
      for (final button in ['Cancel', 'Remove']) {
        await f.press(t, 'Night');
        await f.press(t, 'Remove from band');
        expect(find.text('Remove Night?'), findsOneWidget);
        expect(calls, 0);
        await f.press(t, button);
      }
      expect(calls, 1);
      expect(find.text('Removed Night.'), findsOneWidget);
      expect(find.text('Night'), findsNothing);
      expect(find.text('6.0 MB free of 10.0 MB'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  test('Windows unpair address must be an exact paired band', () {
    const id = 'AA:BB:CC:DD:EE:FF';
    expect(pairedBandAddress(id, {id: 'Smart Band 11'}), 0xaabbccddeeff);
    expect(() => pairedBandAddress(id, {}), throwsA(isA<BandError>()));
    expect(
      () => pairedBandAddress(id, {id: 'Headphones'}),
      throwsA(isA<BandError>()),
    );
    expect(
      () => pairedBandAddress('123', {'123': 'Band'}),
      throwsA(isA<BandError>()),
    );
  });

  testWidgets(
    'Windows unpair requires a separate confirmation and leaves vault intact',
    (t) async {
      final f = Fixture();
      f.vault.data['AB'] = Bytes(16);
      final calls = <String>[];
      await t.pumpWidget(
        MaterialApp(
          theme: companionTheme(),
          home: Home(
            initialDevice: 'AB',
            vault: f.vault,
            unpair: (id) async {
              calls.add(id);
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      await f.press(t, 'Advanced');
      for (final button in ['Cancel', 'Unpair']) {
        await f.press(t, 'Unpair band');
        expect(calls, isEmpty);
        await f.press(t, button);
      }
      expect(calls, ['AB']);
      expect(f.vault.data['AB'], isNotNull);
      expect(find.text('Find my band'), findsOneWidget);
    },
    skip: !Platform.isWindows,
  );

  for (final reduced in [true, false]) {
    testWidgets(
      'Wheel scrolling, collapsing header and return to top, reduced motion $reduced',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(900, 530);
        addTearDown(t.view.reset);
        await t.pumpWidget(
          MaterialApp(
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(disableAnimations: reduced),
              child: child!,
            ),
            theme: companionTheme(),
            home: const Home(initialDevice: 'AB', initial: stored),
          ),
        );
        await t.pumpAndSettle();
        final scroll =
            t
                    .widget<SingleChildScrollView>(
                      find.byType(SingleChildScrollView).first,
                    )
                    .controller!
                as CompanionScrollController;
        scroll.position.pointerScroll(100);
        scroll.position.pointerScroll(100);
        await t.pump();
        await t.pump(const Duration(milliseconds: 45));
        if (reduced) {
          expect(scroll.offset, 200);
        } else {
          expect(scroll.offset, inExclusiveRange(0, 200));
        }
        await t.pumpAndSettle();
        expect(scroll.offset, 200);
        expect(find.text('5.0 MB free'), findsOneWidget);
        expect(find.text('Band Link'), findsNothing);
        await t.tap(find.text('My band').hitTestable());
        await t.pumpAndSettle();
        expect(scroll.offset, 0);
        expect(find.text('Band Link'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
