import 'package:band_link/installer.dart';
import 'package:band_link/main.dart';
import 'package:band_link/package.dart';
import 'package:band_link/vault.dart';
import 'package:band_link/wire.dart';
import 'package:flutter_test/flutter_test.dart' hide matches, fail;
import 'package:material_ui/material_ui.dart';

class TestVault implements KeyVault {
  final data = <String, Bytes>{};
  bool locked = false;
  @override
  Future<Bytes?> read(String id) async {
    if (locked) throw StateError('Locked');
    return data[id] == null ? null : bytes(data[id]!);
  }

  @override
  Future<void> save(String id, Bytes key) async {
    if (locked) throw StateError('Locked');
    data[id] = bytes(key);
  }

  @override
  Future<void> forget(String id) async {
    if (locked) throw StateError('Locked');
    data.remove(id);
  }
}

class Fixture {
  final vault = TestVault();
  final input = List.generate(
    16,
    (i) => i.toRadixString(16).padLeft(2, '0'),
  ).join();
  bool reject = false;
  Future<Inventory> session(
    String id,
    Bytes key,
    Package? p,
    Report report,
  ) async {
    if (reject || !matches(key, parseKey(input))) fail('Key rejected.');
    return const Inventory(7, 10, [], []);
  }

  Future<void> start(WidgetTester t, [String id = 'A']) async {
    await t.pumpWidget(
      MaterialApp(
        home: Home(
          key: UniqueKey(),
          initialDevice: id,
          vault: vault,
          session: session,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> press(WidgetTester t, String label) async {
    final finder = label == 'Advanced' && find.text(label).evaluate().isEmpty
        ? find.byTooltip(label)
        : find.text(label);
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }
}

void main() {
  test('Slots isolate paired devices and normalize identifiers', () {
    expect(bandSlot(' abc '), bandSlot('ABC'));
    expect(bandSlot('abc'), isNot(bandSlot('def')));
    expect(bandSlot('abc').length, 64);
  });
  testWidgets(
    'Unchecking automatic storage keeps a temporary session until explicitly saved.',
    (t) async {
      final f = Fixture();
      await f.start(t);
      expect(
        t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isTrue,
      );
      await f.press(t, 'Remember this band');
      await f.press(t, 'More setup options');
      await t.enterText(find.byType(TextField), f.input);
      await f.press(t, 'Check band');
      expect(f.vault.data, isEmpty);
      await f.press(t, 'Advanced');
      await f.press(t, 'Save AuthKey on this device');
      expect(f.vault.data['A'], parseKey(f.input));
      await f.press(t, 'Disconnect');
      expect(f.vault.data.length, 1);
    },
  );
  testWidgets(
    'Automatic storage survives restart for one band. Forget requires confirmation.',
    (t) async {
      final f = Fixture();
      await f.start(t);
      await f.press(t, 'More setup options');
      await t.enterText(find.byType(TextField), f.input);
      expect(f.vault.data, isEmpty);
      await f.press(t, 'Check band');
      expect(f.vault.data['A'], parseKey(f.input));
      await f.start(t, 'B');
      expect(find.text('Sync with Xiaomi'), findsOneWidget);
      await f.start(t);
      expect(find.byType(TextField), findsNothing);
      await f.press(t, 'Check band');
      expect(find.text('See what’s installed'), findsOneWidget);
      await f.press(t, 'Advanced');
      await f.press(t, 'Forget key');
      await f.press(t, 'Cancel');
      expect(f.vault.data.length, 1);
      await f.press(t, 'Forget key');
      await f.press(t, 'Forget');
      expect(f.vault.data, isEmpty);
      expect(find.byType(TextField), findsOneWidget);
    },
  );
  testWidgets('Failed verification never stores the candidate', (t) async {
    final f = Fixture()..reject = true;
    await f.start(t);
    await f.press(t, 'More setup options');
    await t.enterText(find.byType(TextField), f.input);
    await f.press(t, 'Check band');
    expect(f.vault.data, isEmpty);
    expect(find.text('Key rejected.'), findsOneWidget);
  });
  testWidgets('Locked vault allows manual use and reports failed saves', (
    t,
  ) async {
    final f = Fixture();
    f.vault.locked = true;
    await f.start(t);
    expect(find.text('Secure storage unavailable'), findsOneWidget);
    await f.press(t, 'More setup options');
    await t.enterText(find.byType(TextField), f.input);
    await f.press(t, 'Check band');
    expect(f.vault.data, isEmpty);
    expect(find.textContaining('Could not confirm saving'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
  });
  testWidgets('A key saved by another window while connecting is protected', (
    t,
  ) async {
    final f = Fixture();
    await f.start(t);
    await f.press(t, 'More setup options');
    await t.enterText(find.byType(TextField), f.input);
    final previous = parseKey('21' * 16);
    f.vault.data['A'] = bytes(previous);
    await t.ensureVisible(find.text('Check band'));
    await t.tap(find.text('Check band'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Replace saved AuthKey?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(f.vault.data['A'], previous);
    await f.press(t, 'Refresh');
    expect(f.vault.data['A'], previous);
  });
}
