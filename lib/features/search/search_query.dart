import '../../data/models/app_transaction.dart';
import '../../data/models/transaction_split.dart';

/// Such- und Filterlogik für Buchungen, ohne Flutter und ohne Riverpod, damit
/// sie sich direkt testen lässt. Zwei Teile, die sich ergänzen:
///   * [SearchQuery]: der getippte Text („rewe unter 50 #urlaub -kino")
///   * [TransactionFilter]: die Auswahl aus dem Filter-Sheet

/// Klein geschrieben und ohne Akzente, damit „cafe" auch „Café" findet und
/// „muller" auch „Müller".
String foldText(String s) {
  final out = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    out.write(_folded[r] ?? String.fromCharCode(r));
  }
  return out.toString();
}

final Map<int, String> _folded = {
  for (final MapEntry(key: plain, value: accented) in const {
    'a': 'äáàâãå',
    'c': 'çć',
    'e': 'éèêë',
    'g': 'ğ',
    'i': 'íìîïı',
    'n': 'ñ',
    'o': 'öóòôõø',
    's': 'şš',
    'u': 'üúùû',
    'y': 'ýÿ',
    'z': 'ž',
    'ss': 'ß',
  }.entries)
    for (final r in accented.runes) r: plain,
};

/// Liest einen Betrag („12", „12,5", „1.234,56 €", „12.50") als Cent-Spanne.
/// Weggelassene Nachkommastellen bleiben offen: „12" steht für 12,00–12,99,
/// „12,5" für 12,50–12,59. [min] ist der Betrag, wie er dasteht.
/// Gibt null zurück, wenn der Text kein reiner Betrag ist.
({int min, int max})? parseAmountSpan(String input) {
  var s = input
      .toLowerCase()
      .replaceAll(RegExp(r'\p{Sc}|\s', unicode: true), '')
      .replaceFirst(RegExp(r'(eur|euro)$'), '');
  // Tausenderpunkte („1.234") bzw. -kommas („1,234") entfernen.
  final grouped = RegExp(
    r'^(\d{1,3}(?:([.,])\d{3})(?:\2\d{3})*)([.,]\d{0,2})?$',
  ).firstMatch(s);
  if (grouped != null && !(grouped[3]?.startsWith(grouped[2]!) ?? false)) {
    s = grouped[1]!.replaceAll(grouped[2]!, '') + (grouped[3] ?? '');
  }
  final m = RegExp(r'^(\d{1,12})(?:[.,](\d{0,2}))?$').firstMatch(s);
  if (m == null) return null;
  final whole = int.parse(m[1]!) * 100;
  final decimals = m[2] ?? '';
  return switch (decimals.length) {
    0 => (min: whole, max: whole + 99),
    1 => (
      min: whole + int.parse(decimals) * 10,
      max: whole + int.parse(decimals) * 10 + 9,
    ),
    _ => (min: whole + int.parse(decimals), max: whole + int.parse(decimals)),
  };
}

/// Betrag aus einem Eingabefeld in Cent (null = leer oder unlesbar).
int? parseAmountField(String input) => parseAmountSpan(input)?.min;

/// Eine Buchung mit allem, wonach gesucht wird. Einmal vorbereitet, damit
/// beim Tippen nicht jedes Mal Namen nachgeschlagen und umgewandelt werden.
class SearchEntry {
  SearchEntry({
    required this.tx,
    required this.baseCents,
    this.splits = const [],
    Iterable<String> names = const [],
    this.categoryIds = const {},
  }) : _tags = [for (final t in tx.tags) foldText(t)],
       _text = foldText(
         [
           tx.title,
           tx.note,
           ...tx.tags,
           ...names,
           for (final s in splits) s.note,
         ].join('\n'),
       );

  final AppTransaction tx;

  /// Betrag in der Hauptwährung, damit „unter 50" über Konten in
  /// verschiedenen Währungen hinweg vergleichbar ist.
  final int baseCents;
  final List<TransactionSplit> splits;

  /// Kategorien der Buchung und ihrer Aufteilungen samt Oberkategorien.
  final Set<String> categoryIds;

  final List<String> _tags;
  final String _text;
}

typedef _Term = bool Function(SearchEntry e);

/// Der getippte Suchtext, zerlegt in Bedingungen, die alle zutreffen müssen.
///
///   rewe markt        beide Wörter, egal in welchem Feld und welcher Form
///   "rewe city"       genau diese Folge
///   -kino             ohne dieses Wort
///   #urlaub           nur im Tag
///   12,50   12        dieser Betrag bzw. 12,00–12,99 (oder im Text)
///   -12,50  +12,50    als Ausgabe bzw. Einnahme
///   5-20   5 bis 20   Betragsspanne
///   unter 500   >50   Betragsgrenze
///   24.12.2026  12.2026   Tag bzw. Monat
class SearchQuery {
  SearchQuery._(this._terms);

  factory SearchQuery.parse(String input) => SearchQuery._(_parse(input));

  final List<_Term> _terms;

  bool get isEmpty => _terms.isEmpty;

  bool matches(SearchEntry e) => _terms.every((t) => t(e));

  // „unter/über" schließen die Grenze aus, „bis/ab" schließen sie ein.
  static const _below = {'<', 'unter', 'under', 'below'};
  static const _atMost = {'<=', '≤', 'bis', 'max', 'maximal', 'höchstens'};
  static const _above = {'>', 'über', 'ueber', 'over', 'above'};
  static const _atLeast = {'>=', '≥', 'ab', 'min', 'mindestens'};
  static const _between = {'zwischen', 'between', 'von', 'from'};
  static const _to = {'bis', 'to', 'und', 'and', '-', '–'};

  static final _token = RegExp(r'(-?)"([^"]*)"?|(\S+)');
  static final _operator = RegExp(r'^(<=|>=|<|>|≤|≥)(.+)$');
  static final _span = RegExp(
    r'^([\d.,]+)\p{Sc}?(?:-|–|\.\.)([\d.,]+)\p{Sc}?$',
    unicode: true,
  );
  static final _day = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})?$');
  static final _month = RegExp(r'^(\d{1,2})[./](\d{4})$');
  static final _currency = RegExp(r'^(\p{Sc}|euro?)$', unicode: true);

  static List<_Term> _parse(String input) {
    final terms = <_Term>[];
    // Wörter; Anführungszeichen ergeben sofort eine wörtliche Bedingung.
    final words = <String>[];
    for (final m in _token.allMatches(input)) {
      final phrase = m[2];
      if (phrase == null) {
        words.add(m[3]!.toLowerCase());
      } else if (phrase.trim().isNotEmpty) {
        final text = _text(phrase.trim());
        terms.add(m[1] == '-' ? (e) => !text(e) : text);
      }
    }

    var i = 0;

    /// Betrag an Position [at] und die Position dahinter (samt „€"/„Euro").
    (int, int)? amountAt(int at) {
      if (at >= words.length) return null;
      final cents = parseAmountField(words[at]);
      if (cents == null) return null;
      final next = at + 1;
      final skip = next < words.length && _currency.hasMatch(words[next]);
      return (cents, skip ? next + 1 : next);
    }

    /// „5 bis 20" ab Position [at].
    (_Term, int)? spanAt(int at) {
      final a = amountAt(at);
      if (a == null || a.$2 >= words.length || !_to.contains(words[a.$2])) {
        return null;
      }
      final b = amountAt(a.$2 + 1);
      if (b == null || b.$1 < a.$1) return null;
      return (_cents(a.$1, b.$1), b.$2);
    }

    while (i < words.length) {
      final w = words[i];

      final span = spanAt(_between.contains(w) ? i + 1 : i);
      if (span != null) {
        terms.add(span.$1);
        i = span.$2;
        continue;
      }

      final limit = amountAt(i + 1);
      if (limit != null) {
        final term = _limit(w, limit.$1);
        if (term != null) {
          terms.add(term);
          i = limit.$2;
          continue;
        }
      }

      i++;
      if (_currency.hasMatch(w) && i > 1 && amountAt(i - 2) != null) {
        continue; // „12,50 €": das Zeichen gehört zum Betrag davor.
      }
      final term = _single(w);
      if (term != null) terms.add(term);
    }
    return terms;
  }

  static _Term? _limit(String word, int cents) {
    if (_below.contains(word)) return _cents(null, cents - 1);
    if (_atMost.contains(word)) return _cents(null, cents);
    if (_above.contains(word)) return _cents(cents + 1, null);
    if (_atLeast.contains(word)) return _cents(cents, null);
    return null;
  }

  /// Bedingung aus einem einzelnen Wort; null, wenn (noch) nichts dahinter
  /// steht, etwa ein gerade getipptes „#", „-" oder „>".
  static _Term? _single(String w) {
    if (const {
      '-',
      '–',
      '+',
      '#',
      '-#',
      '<',
      '>',
      '<=',
      '>=',
      '≤',
      '≥',
    }.contains(w)) {
      return null;
    }

    final op = _operator.firstMatch(w);
    if (op != null) {
      final cents = parseAmountField(op[2]!);
      if (cents != null) return _limit(op[1]!, cents);
    }

    final span = _span.firstMatch(w);
    if (span != null) {
      final a = parseAmountField(span[1]!);
      final b = parseAmountField(span[2]!);
      if (a != null && b != null && a <= b) {
        final inSpan = _cents(a, b);
        final literal = _text(w); // „2024-2026" kann auch im Titel stehen.
        return (e) => inSpan(e) || literal(e);
      }
    }

    if (w.startsWith('-') || w.startsWith('+')) {
      final rest = w.substring(1);
      final amount = parseAmountSpan(rest);
      if (amount != null) {
        final type = w.startsWith('-')
            ? TransactionType.expense
            : TransactionType.income;
        return (e) => e.tx.type == type && _hasAmount(e, amount);
      }
      if (w.startsWith('-')) {
        final term = _single(rest);
        return term == null ? null : (e) => !term(e);
      }
    }

    if (w.startsWith('#')) {
      final tag = foldText(w.substring(1));
      return (e) => e._tags.any((t) => t.contains(tag));
    }

    final day = _day.firstMatch(w);
    if (day != null) {
      return _date(
        day: int.parse(day[1]!),
        month: int.parse(day[2]!),
        year: day[3] == null ? null : int.parse(day[3]!),
      );
    }
    final month = _month.firstMatch(w);
    if (month != null) {
      return _date(month: int.parse(month[1]!), year: int.parse(month[2]!));
    }

    final text = _text(w);
    final amount = parseAmountSpan(w);
    if (amount == null) return text;
    return (e) => _hasAmount(e, amount) || text(e);
  }

  static _Term _text(String s) {
    final folded = foldText(s);
    return (e) => e._text.contains(folded);
  }

  static _Term _cents(int? min, int? max) =>
      (e) =>
          (min == null || e.baseCents >= min) &&
          (max == null || e.baseCents <= max);

  static _Term _date({int? day, required int month, int? year}) => (e) {
    final d = e.tx.occurredOn;
    return d.month == month &&
        (day == null || d.day == day) &&
        (year == null || d.year == year);
  };

  /// Betrag wie angezeigt (Kontowährung), auch der einer Teilzeile.
  static bool _hasAmount(SearchEntry e, ({int min, int max}) a) {
    bool within(int c) => c >= a.min && c <= a.max;
    return within(e.tx.amountCents) ||
        e.splits.any((s) => within(s.amountCents));
  }
}

enum SearchSort { newest, oldest, highest, lowest }

/// Auswahl aus dem Filter-Sheet. Innerhalb einer Gruppe genügt ein Treffer
/// (Lebensmittel ODER Freizeit), zwischen den Gruppen müssen alle passen.
class TransactionFilter {
  const TransactionFilter({
    this.types = const {},
    this.from,
    this.to,
    this.minCents,
    this.maxCents,
    this.categoryIds = const {},
    this.withoutCategory = false,
    this.accountIds = const {},
    this.tags = const {},
    this.withReceipt = false,
    this.withNote = false,
    this.splitOnly = false,
  });

  final Set<TransactionType> types;

  /// Erster und letzter Tag, beide eingeschlossen.
  final DateTime? from;
  final DateTime? to;

  /// Grenzen in der Hauptwährung, beide eingeschlossen.
  final int? minCents;
  final int? maxCents;
  final Set<String> categoryIds;

  /// Zählt zur Kategorie-Gruppe: „Ohne Kategorie" ODER eine der gewählten.
  final bool withoutCategory;

  /// Trifft bei Überträgen auch das Zielkonto.
  final Set<String> accountIds;
  final Set<String> tags;
  final bool withReceipt;
  final bool withNote;
  final bool splitOnly;

  bool get hasDate => from != null || to != null;
  bool get hasAmount => minCents != null || maxCents != null;
  bool get hasCategory => categoryIds.isNotEmpty || withoutCategory;

  /// Zahl der belegten Filtergruppen (Zähler am Filter-Knopf).
  int get activeCount => [
    types.isNotEmpty,
    hasDate,
    hasAmount,
    hasCategory,
    accountIds.isNotEmpty,
    tags.isNotEmpty,
    withReceipt,
    withNote,
    splitOnly,
  ].where((on) => on).length;

  bool get isEmpty => activeCount == 0;

  /// Vertauschte Grenzen (Von nach Bis, Min über Max) richtig herum.
  TransactionFilter normalized() {
    final swapDate = from != null && to != null && from!.isAfter(to!);
    final swapCents =
        minCents != null && maxCents != null && minCents! > maxCents!;
    if (!swapDate && !swapCents) return this;
    return copyWith(
      from: () => swapDate ? to : from,
      to: () => swapDate ? from : to,
      minCents: () => swapCents ? maxCents : minCents,
      maxCents: () => swapCents ? minCents : maxCents,
    );
  }

  bool matches(SearchEntry e) {
    final t = e.tx;
    if (types.isNotEmpty && !types.contains(t.type)) return false;
    final day = DateTime(
      t.occurredOn.year,
      t.occurredOn.month,
      t.occurredOn.day,
    );
    if (from != null && day.isBefore(from!)) return false;
    if (to != null && day.isAfter(to!)) return false;
    if (minCents != null && e.baseCents < minCents!) return false;
    if (maxCents != null && e.baseCents > maxCents!) return false;
    if (hasCategory) {
      final none =
          withoutCategory &&
          e.categoryIds.isEmpty &&
          t.type != TransactionType.transfer;
      if (!none && !e.categoryIds.any(categoryIds.contains)) return false;
    }
    if (accountIds.isNotEmpty &&
        !accountIds.contains(t.accountId) &&
        !accountIds.contains(t.transferAccountId)) {
      return false;
    }
    if (tags.isNotEmpty) {
      final wanted = {for (final x in tags) foldText(x.trim())};
      if (!e._tags.any((x) => wanted.contains(x.trim()))) return false;
    }
    if (withReceipt && t.receiptPath == null) return false;
    if (withNote && t.note.trim().isEmpty) return false;
    if (splitOnly && e.splits.isEmpty) return false;
    return true;
  }

  /// Nullbare Felder als Funktion, damit sie sich auch leeren lassen.
  TransactionFilter copyWith({
    Set<TransactionType>? types,
    DateTime? Function()? from,
    DateTime? Function()? to,
    int? Function()? minCents,
    int? Function()? maxCents,
    Set<String>? categoryIds,
    bool? withoutCategory,
    Set<String>? accountIds,
    Set<String>? tags,
    bool? withReceipt,
    bool? withNote,
    bool? splitOnly,
  }) => TransactionFilter(
    types: types ?? this.types,
    from: from == null ? this.from : from(),
    to: to == null ? this.to : to(),
    minCents: minCents == null ? this.minCents : minCents(),
    maxCents: maxCents == null ? this.maxCents : maxCents(),
    categoryIds: categoryIds ?? this.categoryIds,
    withoutCategory: withoutCategory ?? this.withoutCategory,
    accountIds: accountIds ?? this.accountIds,
    tags: tags ?? this.tags,
    withReceipt: withReceipt ?? this.withReceipt,
    withNote: withNote ?? this.withNote,
    splitOnly: splitOnly ?? this.splitOnly,
  );
}

/// Treffer in der gewünschten Reihenfolge. [entries] kommt neueste zuerst;
/// bei gleichem Betrag bleibt deshalb die neuere Buchung vorn.
List<SearchEntry> searchTransactions(
  Iterable<SearchEntry> entries, {
  required SearchQuery query,
  TransactionFilter filter = const TransactionFilter(),
  SearchSort sort = SearchSort.newest,
}) {
  final f = filter.normalized();
  final hits = [
    for (final e in entries)
      if (f.matches(e) && query.matches(e)) e,
  ];
  if (sort == SearchSort.newest) return hits;
  if (sort == SearchSort.oldest) return hits.reversed.toList();
  final sign = sort == SearchSort.highest ? -1 : 1;
  final order = {for (final (i, e) in hits.indexed) e: i};
  return hits..sort((a, b) {
    final c = sign * a.baseCents.compareTo(b.baseCents);
    return c != 0 ? c : order[a]!.compareTo(order[b]!);
  });
}
