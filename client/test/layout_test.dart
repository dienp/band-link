import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:band_link/companion.dart';
import 'package:band_link/installer.dart';
import 'package:band_link/main.dart';

import 'protocol_test.dart' show example;
import 'vault_test.dart' show Fixture;

const data = Inventory(
  200000,
  133562368,
  [Item('dev.labs.mytempo', 'My Tempo', 5, false)],
  [Item('391672084', 'Night Climb', 1028, true)],
);

void main() {
  test('Visible sizes use decimal units', () {
    expect(capacity(0), '0 bytes');
    expect(capacity(1000), '1.0 KB');
    expect(capacity(1500000), '1.5 MB');
  });
  for (final width in [320.0, 390.0, 740.0, 1080.0]) {
    testWidgets('Review and browse at $width logical pixels', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 810);
      addTearDown(t.view.reset);
      final f = Fixture();
      await t.pumpWidget(
        MaterialApp(
          theme: companionTheme(),
          home: Home(
            initial: data,
            package: example(true),
            initialDevice: 'Test band',
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Review file'), findsOneWidget);
      expect(find.textContaining('dev.labs.mytempo'), findsNothing);
      await f.press(t, 'File details');
      expect(
        find.textContaining('dev.labs.mytempo', findRichText: true),
        findsWidgets,
      );
      await f.press(t, 'Install Quick App');
      expect(find.textContaining('This replaces'), findsOneWidget);
      await f.press(t, 'Cancel');
      await t.ensureVisible(find.byTooltip('Back'));
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Night Climb'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      await f.press(t, 'See what’s installed');
      expect(find.text('Night Climb').hitTestable(), findsOneWidget);
      await f.press(t, 'Quick Apps (1)');
      await f.press(t, 'My Tempo');
      expect(
        find.textContaining('Version code  5', findRichText: true),
        findsWidgets,
      );
      await f.press(t, 'Done');
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'First use on a narrow screen keeps account and manual setup accessible',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.reset);
      final f = Fixture();
      var found = false;
      await t.pumpWidget(
        MaterialApp(
          theme: companionTheme(),
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx)
                .copyWith(textScaler: TextScaler.linear(1.45)),
            child: child!,
          ),
          home: Home(
            vault: f.vault,
            findKnown: () async => {},
            discoverBands: () async =>
                found ? {'A123': 'Xiaomi Smart Band 11 A123'} : {},
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Set up your band'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      found = true;
      await f.press(t, 'Find my band');
      await f.press(t, 'Xiaomi Smart Band 11 A123');
      expect(find.text('Sync with Xiaomi'), findsOneWidget);
      expect(find.text('Band selected'), findsOneWidget);
      expect(find.textContaining('A123'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      await f.press(t, 'More setup options');
      expect(find.byType(TextField), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('File that will not fit cannot be installed', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: companionTheme(),
        home: Home(
          initial: const Inventory(10, 10, [], []),
          package: example(false),
          initialDevice: 'Test band',
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('enough space'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Install watch face'),
          )
          .onPressed,
      isNull,
    );
  });
}
