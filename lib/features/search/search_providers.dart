import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/account.dart';
import '../../data/models/app_transaction.dart';
import '../../data/models/category.dart';
import '../../shared/money.dart';
import '../accounts/account_providers.dart';
import '../categories/category_providers.dart';
import '../currency/currency_providers.dart';
import '../transactions/transaction_providers.dart';
import 'search_query.dart';

/// Suchtext der Suchseite. Eigener Provider, damit „Buchungen" seinen Text
/// an die ausführliche Suche übergeben kann.
class SearchTextNotifier extends Notifier<String> {
  @override
  String build() => '';
  void set(String text) => state = text;
}

final searchTextProvider = NotifierProvider<SearchTextNotifier, String>(
  SearchTextNotifier.new,
);

/// Suchindex über alle Buchungen (ID -> Eintrag, neueste zuerst). Entsteht aus
/// den ohnehin geladenen Daten, ohne zusätzliche Abfragen, und wird neu
/// gebaut, sobald sich Buchungen, Namen oder Kurse ändern. Nur solange im
/// Speicher, wie eine Suche ihn nutzt.
final searchIndexProvider = Provider.autoDispose<Map<String, SearchEntry>>((
  ref,
) {
  final txs =
      ref.watch(allTransactionsProvider).value ?? const <AppTransaction>[];
  final accounts = {
    for (final a in ref.watch(accountsProvider).value ?? const <Account>[])
      a.id: a,
  };
  final categoryNames = ref.watch(categoryNamesProvider);
  final parentOf = {
    for (final c
        in ref.watch(categoriesRawProvider).value ?? const <Category>[])
      c.id: c.parentId,
  };
  final splitsByTx = ref.watch(splitsByTransactionProvider);
  final convert = ref.watch(converterProvider);

  final sorted = [...txs]..sort((a, b) => b.occurredOn.compareTo(a.occurredOn));
  final index = <String, SearchEntry>{};
  for (final t in sorted) {
    final splits = splitsByTx[t.id] ?? const [];
    final categoryIds = <String>{};
    for (final id in [t.categoryId, for (final s in splits) s.categoryId]) {
      var c = id;
      // `add` bricht zugleich einen (fehlerhaften) Kreis ab.
      while (c != null && categoryIds.add(c)) {
        c = parentOf[c];
      }
    }
    index[t.id] = SearchEntry(
      tx: t,
      baseCents: convert(
        t.amountCents,
        accounts[t.accountId]?.currency ?? gBaseCurrency,
      ),
      splits: splits,
      categoryIds: categoryIds,
      names: [
        ?accounts[t.accountId]?.name,
        ?accounts[t.transferAccountId]?.name,
        for (final id in categoryIds) ?categoryNames[id],
      ],
    );
  }
  return index;
});
