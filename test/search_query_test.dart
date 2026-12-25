// Suchsprache und Filter der Suche, ohne Oberfläche.
import 'package:flutter_test/flutter_test.dart';
import 'package:money_manager/data/models/app_transaction.dart';
import 'package:money_manager/data/models/transaction_split.dart';
import 'package:money_manager/features/search/search_query.dart';

const _exp = TransactionType.expense;
const _inc = TransactionType.income;

SearchEntry _e(
  String id,
  int cents, {
  String title = '',
  String note = '',
  TransactionType type = _exp,
  DateTime? on,
  String account = 'giro',
  String? to,
  List<String> tags = const [],
  List<String> names = const [],
  Set<String> cats = const {},
  List<int> splits = const [],
  String? receipt,
  int? base,
}) => SearchEntry(
  tx: AppTransaction(
    id: id,
    accountId: account,
    type: type,
    amountCents: cents,
    occurredOn: on ?? DateTime(2026, 11, 15),
    categoryId: cats.isEmpty ? null : cats.first,
    transferAccountId: to,
    title: title,
    note: note,
    createdBy: null,
    receiptPath: receipt,
    tags: tags,
  ),
  baseCents: base ?? cents,
  categoryIds: cats,
  names: names,
  splits: [
    for (final c in splits)
      TransactionSplit(
        id: '$id-$c',
        transactionId: id,
        categoryId: null,
        amountCents: c,
        note: 'Teil',
      ),
  ],
);

void main() {
  bool hit(String q, SearchEntry e) => SearchQuery.parse(q).matches(e);

  group('Beträge lesen', () {
    test('offene Nachkommastellen ergeben eine Spanne', () {
      expect(parseAmountSpan('12'), (min: 1200, max: 1299));
      expect(parseAmountSpan('12,'), (min: 1200, max: 1299));
      expect(parseAmountSpan('12,5'), (min: 1250, max: 1259));
      expect(parseAmountSpan('12,05'), (min: 1205, max: 1205));
      expect(parseAmountSpan('12.50 €'), (min: 1250, max: 1250));
    });
    test('Tausendertrennzeichen deutsch und englisch', () {
      expect(parseAmountField('1.234,56'), 123456);
      expect(parseAmountField('1,234.56'), 123456);
      expect(parseAmountField('1.234'), 123400);
      expect(parseAmountField('1.234.567'), 123456700);
      expect(parseAmountField('1234,5 euro'), 123450);
    });
    test('kein Betrag', () {
      for (final s in ['', 'abc', '12a', '1.2.3', '-5', '1.234.5']) {
        expect(parseAmountSpan(s), isNull, reason: s);
      }
    });
  });

  group('Text', () {
    final e = _e(
      'a',
      4218,
      title: 'Café Müller',
      note: 'Geburtstag Oma',
      tags: ['Familie'],
      names: ['Girokonto', 'Essen gehen'],
    );
    test('findet Titel, Notiz, Tag, Konto und Kategorie', () {
      for (final q in ['café', 'oma', 'familie', 'girok', 'essen']) {
        expect(hit(q, e), isTrue, reason: q);
      }
    });
    test('ohne Akzente, Groß/klein und Reihenfolge egal', () {
      expect(hit('OMA cafe muller', e), isTrue);
      expect(hit('oma kino', e), isFalse);
    });
    test('Anführungszeichen, Ausschluss und Tag', () {
      expect(hit('"geburtstag oma"', e), isTrue);
      expect(hit('"oma geburtstag"', e), isFalse);
      expect(hit('café -oma', e), isFalse);
      expect(hit('café -kino', e), isTrue);
      expect(hit('café -"geburtstag oma"', e), isFalse);
      expect(hit('#fam', e), isTrue);
      expect(hit('#oma', e), isFalse);
      expect(hit('-#familie', e), isFalse);
    });
    test('halb getippte Zeichen schränken nicht ein', () {
      for (final q in ['', '  ', '#', '-', '>', '"', '""']) {
        expect(SearchQuery.parse(q).isEmpty, isTrue, reason: q);
      }
    });
  });

  group('Beträge suchen', () {
    test('Betrag wie angezeigt, auch in Teilzeilen und im Text', () {
      expect(hit('42,18', _e('a', 4218)), isTrue);
      expect(hit('42,18 €', _e('a', 4218)), isTrue);
      expect(hit('42', _e('a', 4218)), isTrue);
      expect(hit('42', _e('a', 14218)), isFalse);
      expect(hit('30', _e('a', 5000, splits: [3000, 2000])), isTrue);
      expect(hit('24', _e('a', 100, title: 'Filiale 24')), isTrue);
    });
    test('Vorzeichen legt Ausgabe oder Einnahme fest', () {
      expect(hit('-12,50', _e('a', 1250)), isTrue);
      expect(hit('+12,50', _e('a', 1250)), isFalse);
      expect(hit('+12,50', _e('a', 1250, type: _inc)), isTrue);
    });
    test('Spannen schließen beide Grenzen ein', () {
      for (final q in [
        '5-20',
        '5–20€',
        '5..20',
        '5 - 20',
        '5 bis 20',
        '5 € bis 20 €',
        'zwischen 5 und 20 Euro',
        'von 5 bis 20',
        '5 to 20',
      ]) {
        expect(hit(q, _e('a', 500)), isTrue, reason: q);
        expect(hit(q, _e('a', 2000)), isTrue, reason: q);
        expect(hit(q, _e('a', 499)), isFalse, reason: q);
        expect(hit(q, _e('a', 2001)), isFalse, reason: q);
      }
    });
    test('Grenzen: unter/über ohne, bis/ab mit dem Wert', () {
      for (final q in ['unter 500', '<500', '< 500 €', 'under 500']) {
        expect(hit(q, _e('a', 49999)), isTrue, reason: q);
        expect(hit(q, _e('a', 50000)), isFalse, reason: q);
      }
      for (final q in ['bis 500', '<=500', 'max 500']) {
        expect(hit(q, _e('a', 50000)), isTrue, reason: q);
        expect(hit(q, _e('a', 50001)), isFalse, reason: q);
      }
      expect(hit('über 50', _e('a', 5000)), isFalse);
      expect(hit('>50', _e('a', 5001)), isTrue);
      expect(hit('ab 50', _e('a', 5000)), isTrue);
    });
    test('Grenzen vergleichen in der Hauptwährung', () {
      // 1000 JPY, umgerechnet 6 €.
      expect(hit('unter 10', _e('a', 100000, base: 600)), isTrue);
    });
    test('gemischt mit Text; Signalwort ohne Betrag bleibt Text', () {
      final e = _e('a', 4218, title: 'REWE City', tags: ['Haushalt']);
      expect(hit('rewe unter 50 #haushalt', e), isTrue);
      expect(hit('unter 50 aldi', e), isFalse);
      expect(hit('unter wegs', _e('b', 1, title: 'Unterwegs')), isTrue);
      expect(hit('2024-2026', _e('c', 1, title: 'Vertrag 2024-2026')), isTrue);
    });
  });

  test('Datum im Suchtext', () {
    final e = _e('a', 100, on: DateTime(2026, 11, 5));
    for (final q in ['5.11.2026', '05.11.', '11.2026', '11/2026']) {
      expect(hit(q, e), isTrue, reason: q);
    }
    expect(hit('5.12.', e), isFalse);
    expect(hit('10.2026', e), isFalse);
  });

  group('Filter', () {
    List<String> ids(
      List<SearchEntry> all,
      TransactionFilter f, [
      SearchSort sort = SearchSort.newest,
    ]) => [
      for (final e in searchTransactions(
        all,
        query: SearchQuery.parse(''),
        filter: f,
        sort: sort,
      ))
        e.tx.id,
    ];

    final all = [
      _e('tag3', 1500, on: DateTime(2026, 11, 3)),
      _e('ende2', 2000, on: DateTime(2026, 11, 2, 23, 59)),
      _e('teuer', 2001, on: DateTime(2026, 11, 2)),
      _e('gehalt', 1000, on: DateTime(2026, 11, 2), type: _inc),
      _e('tag1', 500, on: DateTime(2026, 11, 1)),
      _e('billig', 499, on: DateTime(2026, 11, 1)),
    ];
    final wish = TransactionFilter(
      types: const {_exp},
      from: DateTime(2026, 11, 1),
      to: DateTime(2026, 11, 2),
      minCents: 500,
      maxCents: 2000,
    );

    test('Ausgaben vom 1. bis 2., 5 bis 20 €', () {
      expect(ids(all, wish), ['ende2', 'tag1']);
      expect(wish.activeCount, 3);
    });
    test('vertauschte Grenzen werden gedreht', () {
      final swapped = TransactionFilter(
        types: const {_exp},
        from: wish.to,
        to: wish.from,
        minCents: 2000,
        maxCents: 500,
      );
      expect(ids(all, swapped), ['ende2', 'tag1']);
    });
    test('Sortierung, bei Gleichstand neuere zuerst', () {
      const none = TransactionFilter();
      expect(ids(all, none, SearchSort.oldest).first, 'billig');
      expect(ids(all, none, SearchSort.highest).take(2), ['teuer', 'ende2']);
      expect(ids(all, none, SearchSort.lowest).take(2), ['billig', 'tag1']);
      final same = [_e('neu', 100), _e('alt', 100)];
      expect(ids(same, none, SearchSort.lowest), ['neu', 'alt']);
      expect(ids(same, none, SearchSort.highest), ['neu', 'alt']);
    });
    test('Kategorie, ohne Kategorie, Konto, Tag und Merkmale', () {
      final list = [
        _e('food', 1, cats: {'food'}, tags: ['Haushalt'], note: 'x'),
        _e('fun', 1, cats: {'fun'}, receipt: 'r', splits: [1]),
        _e('none', 1),
        _e('move', 1, type: TransactionType.transfer, to: 'spar'),
      ];
      expect(ids(list, const TransactionFilter(categoryIds: {'food'})), [
        'food',
      ]);
      expect(ids(list, const TransactionFilter(withoutCategory: true)), [
        'none',
      ]);
      expect(
        ids(
          list,
          const TransactionFilter(categoryIds: {'fun'}, withoutCategory: true),
        ),
        ['fun', 'none'],
      );
      expect(ids(list, const TransactionFilter(accountIds: {'spar'})), [
        'move',
      ]);
      expect(ids(list, const TransactionFilter(tags: {'haushalt'})), ['food']);
      expect(ids(list, const TransactionFilter(withReceipt: true)), ['fun']);
      expect(ids(list, const TransactionFilter(withNote: true)), ['food']);
      expect(ids(list, const TransactionFilter(splitOnly: true)), ['fun']);
    });
    test('copyWith kann Grenzen leeren', () {
      final f = wish.copyWith(from: () => null, minCents: () => null);
      expect(
        (f.from, f.to, f.minCents, f.maxCents),
        (null, wish.to, null, 2000),
      );
    });
  });
}
