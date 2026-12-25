// Suchseite mit Beispieldaten: Suchtext, Filter-Sheet, Sortierung und
// Übergabe aus „Buchungen".
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:money_manager/core/theme.dart';
import 'package:money_manager/dev_preview.dart';
import 'package:money_manager/dev_preview_data.dart';
import 'package:money_manager/features/transactions/transaction_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester,
  String route, {
  Size size = const Size(390, 844),
  DateTime? now,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final p = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: previewOverrides(p, now: now ?? DateTime(2026, 11, 15)),
      child: PreviewApp(initialLocation: route, palette: AppPalette.sage),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await tester.pumpAndSettle();
}

Future<void> _tapChip(WidgetTester tester, String label) async {
  final chip = find.widgetWithText(FilterChip, label);
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('de', null));

  testWidgets('Text und Betragsgrenze zusammen, Summe der Treffer', (
    tester,
  ) async {
    await _pump(tester, '/more/search');
    expect(find.text('So kannst du suchen'), findsOneWidget);
    await _type(tester, 'lebensmittel unter 40');
    // dm Drogerie 18,49 und die titellose Buchung 36,50; REWE (42,18) nicht.
    expect(find.text('2 Treffer'), findsOneWidget);
    expect(find.text('dm Drogerie'), findsOneWidget);
    expect(find.text('REWE City'), findsNothing);
    expect(find.textContaining('54,99'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Beispiel antippen füllt das Suchfeld', (tester) async {
    await _pump(tester, '/more/search');
    await tester.tap(find.text('5 bis 20'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '5 bis 20'), findsOneWidget);
    // Café 7,90, dm 18,49, Spotify 10,99, Bäckerei 12,90.
    expect(find.text('4 Treffer'), findsOneWidget);
  });

  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('Filter-Sheet: Art, Betrag, Kategorie ($size)', (tester) async {
      await _pump(tester, '/more/search', size: size);
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();
      await _tapChip(tester, 'Ausgaben');
      await tester.ensureVisible(find.byKey(const ValueKey('search-min')));
      await tester.enterText(find.byKey(const ValueKey('search-min')), '5');
      await tester.enterText(find.byKey(const ValueKey('search-max')), '20');
      await tester.pumpAndSettle();
      expect(find.text('4 Treffer anzeigen'), findsOneWidget);
      await _tapChip(tester, 'Ohne Kategorie');
      await tester.tap(find.text('1 Treffer anzeigen'));
      await tester.pumpAndSettle();
      expect(find.text('Bäckerei'), findsOneWidget);
      expect(find.byType(TransactionTile), findsOneWidget);
      expect(find.text('5,00\u00a0€ – 20,00\u00a0€'), findsOneWidget);
      // Schmal liegt der dritte Chip rechts außerhalb.
      await tester.drag(find.byType(InputChip).first, const Offset(-300, 0));
      await tester.pumpAndSettle();
      // Chip entfernen lockert die Suche wieder.
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(InputChip, 'Ohne Kategorie'),
          matching: find.byTooltip('Filter entfernen'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4 Treffer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Unlesbarer Betrag sperrt den Knopf, Zurücksetzen löst ihn', (
    tester,
  ) async {
    await _pump(tester, '/more/search');
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    final min = find.byKey(const ValueKey('search-min'));
    await tester.ensureVisible(min);
    await tester.enterText(min, 'abc');
    await tester.pumpAndSettle();
    expect(find.text('ungültig'), findsOneWidget);
    FilledButton button() => tester.widget(find.byType(FilledButton).last);
    expect(button().onPressed, isNull);
    await tester.tap(find.text('Zurücksetzen'));
    await tester.pumpAndSettle();
    expect(button().onPressed, isNotNull);
  });

  testWidgets('Sortieren nach höchstem Betrag', (tester) async {
    await _pump(tester, '/more/search');
    await _type(tester, 'unter 5000');
    await tester.tap(find.text('Neueste zuerst'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Höchster Betrag'));
    await tester.pumpAndSettle();
    final first = tester.widget<TransactionTile>(
      find.byType(TransactionTile).first,
    );
    expect(first.tx.title, 'Gehalt');
  });

  testWidgets('Buchungen: gleiche Suchsprache und Übergabe an die Suche', (
    tester,
  ) async {
    // „Buchungen" öffnet den laufenden Monat, die Tagesansicht zeigt heute.
    await _pump(
      tester,
      '/transactions',
      size: const Size(1280, 800),
      now: DateTime.now(),
    );
    await tester.tap(find.text('Tag'));
    await tester.pumpAndSettle();
    await _type(tester, 'unter 10');
    expect(find.byType(TransactionTile), findsOneWidget);
    expect(find.text('Café Extrablatt'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'unter 10'), findsOneWidget);
    expect(find.text('1 Treffer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
