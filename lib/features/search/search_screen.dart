import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../data/models/account.dart';
import '../../data/models/app_transaction.dart';
import '../../data/models/category.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/bento.dart';
import '../../shared/money.dart';
import '../../shared/money_text.dart';
import '../../shared/responsive.dart';
import '../accounts/account_providers.dart';
import '../categories/category_providers.dart';
import '../transactions/transaction_tile.dart';
import 'search_filter_sheet.dart';
import 'search_providers.dart';
import 'search_query.dart';

/// Suche über alle Buchungen (zeitraumübergreifend) und Konten: Text mit
/// Suchsprache ([SearchQuery]) plus Filter ([TransactionFilter]), Summen der
/// Treffer und Sortierung.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final _query = TextEditingController(text: ref.read(searchTextProvider));
  TransactionFilter _filter = const TransactionFilter();
  SearchSort _sort = SearchSort.newest;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _setText(String text) => ref.read(searchTextProvider.notifier).set(text);

  Future<void> _openFilters(SearchQuery query) async {
    FocusScope.of(context).unfocus();
    final chosen = await showSearchFilterSheet(
      context,
      filter: _filter,
      query: query,
    );
    if (chosen != null && mounted) setState(() => _filter = chosen);
  }

  @override
  Widget build(BuildContext context) {
    // Von außen gesetzter Text (Beispiel, Übergabe aus „Buchungen").
    ref.listen(searchTextProvider, (_, text) {
      if (_query.text == text) return;
      _query.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
    final text = ref.watch(searchTextProvider);
    final query = SearchQuery.parse(text);
    final index = ref.watch(searchIndexProvider);
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final categories = {
      for (final c
          in ref.watch(categoriesRawProvider).value ?? const <Category>[])
        c.id: c,
    };
    final categoryNames = ref.watch(categoryNamesProvider);
    final l = AppLocalizations.of(context);

    final idle = query.isEmpty && _filter.isEmpty;
    final hits = idle
        ? const <SearchEntry>[]
        : searchTransactions(
            index.values,
            query: query,
            filter: _filter,
            sort: _sort,
          );
    final needle = foldText(text.trim());
    final matchedAccounts = needle.isEmpty || !_filter.isEmpty
        ? const <Account>[]
        : [
            for (final a in accounts)
              if (foldText(a.name).contains(needle)) a,
          ];

    const side = EdgeInsets.symmetric(horizontal: Bento.margin);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _setText,
          decoration: InputDecoration(
            hintText: l.searchFieldHint,
            border: InputBorder.none,
          ),
        ),
        actions: [
          if (text.isNotEmpty)
            IconButton(
              tooltip: l.searchClear,
              icon: const Icon(Icons.clear),
              onPressed: () => _setText(''),
            ),
          IconButton(
            tooltip: l.searchFilter,
            icon: Badge(
              isLabelVisible: !_filter.isEmpty,
              backgroundColor: Theme.of(context).colorScheme.primary,
              textColor: Theme.of(context).colorScheme.onPrimary,
              label: Text('${_filter.activeCount}'),
              child: const Icon(Icons.tune),
            ),
            onPressed: () => _openFilters(query),
          ),
        ],
      ),
      body: Column(
        children: [
          _FilterBar(
            filter: _filter,
            accounts: accounts,
            categoryNames: categoryNames,
            onChanged: (f) => setState(() => _filter = f),
          ),
          Expanded(
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (idle)
                  SliverPadding(
                    padding: BentoListView.paddingOf(context),
                    sliver: SliverToBoxAdapter(child: _Tips(onTap: _setText)),
                  ),
                if (!idle && hits.isEmpty && matchedAccounts.isEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.only(top: 64),
                    sliver: SliverToBoxAdapter(
                      child: Center(child: Text(l.noResults)),
                    ),
                  ),
                if (matchedAccounts.isNotEmpty)
                  SliverPadding(
                    padding: side.copyWith(top: 8),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          BentoSectionHeader(label: l.navAccounts),
                          BentoList(
                            children: [
                              for (final a in matchedAccounts)
                                BentoRow(
                                  leading: const BentoGlyph(
                                    child: Icon(
                                      Icons.account_balance_wallet_outlined,
                                    ),
                                  ),
                                  title: Text(a.name),
                                  onTap: () => context.go('/account/${a.id}'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                if (hits.isNotEmpty) ...[
                  SliverPadding(
                    padding: side.copyWith(top: 8),
                    sliver: SliverToBoxAdapter(child: _Totals(hits)),
                  ),
                  SliverPadding(
                    padding: side.copyWith(top: 6),
                    sliver: SliverToBoxAdapter(
                      child: _ResultsHeader(
                        count: hits.length,
                        sort: _sort,
                        onSort: (s) => setState(() => _sort = s),
                      ),
                    ),
                  ),
                  _results(hits, accounts, categories, categoryNames),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Treffer als eine durchgehende Kachel; Zeilen entstehen erst beim
  /// Scrollen, daher ohne Obergrenze.
  Widget _results(
    List<SearchEntry> hits,
    List<Account> accounts,
    Map<String, Category> categories,
    Map<String, String> categoryNames,
  ) {
    final accountById = {for (final a in accounts) a.id: a};
    final wide = context.isWide;
    final df = DateFormat('dd.MM.yyyy');
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(
        Bento.margin,
        0,
        Bento.margin,
        16,
      ).withBarInset(context),
      sliver: SliverList.builder(
        itemCount: hits.length,
        itemBuilder: (context, i) {
          final t = hits[i].tx;
          final account = accountById[t.accountId];
          return BentoSegment(
            index: i,
            count: hits.length,
            child: TransactionTile(
              tx: t,
              date: df.format(t.occurredOn),
              accountName: account?.name ?? '',
              category: categories[t.categoryId],
              categoryName: categoryNames[t.categoryId],
              currency: account?.currency ?? gBaseCurrency,
              hasSplit: hits[i].splits.isNotEmpty,
              wide: wide,
              onTap: () => context.go('/transactions/${t.id}'),
            ),
          );
        },
      ),
    );
  }
}

/// Zeile unter dem Suchfeld: gesetzte Filter zum Entfernen, sonst häufige
/// Filter zum schnellen Setzen.
class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.filter,
    required this.accounts,
    required this.categoryNames,
    required this.onChanged,
  });

  final TransactionFilter filter;
  final List<Account> accounts;
  final Map<String, String> categoryNames;
  final ValueChanged<TransactionFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final chips = filter.isEmpty ? _quick(l) : _active(l);
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(Bento.margin, 4, Bento.margin, 0),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) => Center(child: chips[i]),
      ),
    );
  }

  List<Widget> _quick(AppLocalizations l) {
    final f = filter;
    return [
      for (final (label, next) in [
        (l.expenses, f.copyWith(types: {TransactionType.expense})),
        (l.income, f.copyWith(types: {TransactionType.income})),
        for (final (label, from, to) in searchPeriods(l, clock.now()).skip(2))
          (label, f.copyWith(from: () => from, to: () => to)),
        (l.noCategory, f.copyWith(withoutCategory: true)),
        (l.searchWithReceipt, f.copyWith(withReceipt: true)),
      ])
        ActionChip(label: Text(label), onPressed: () => onChanged(next)),
    ];
  }

  List<Widget> _active(AppLocalizations l) {
    final f = filter;
    final df = DateFormat('dd.MM.yyyy');

    /// „von – bis", „ab von", „bis bis" oder ein einzelner Wert.
    String range<T>(T? from, T? to, String Function(T) show) {
      if (from == null) return l.searchToValue(show(to as T));
      if (to == null) return l.searchFromValue(show(from));
      return from == to ? show(from) : '${show(from)} – ${show(to)}';
    }

    return [
      for (final (label, next) in [
        for (final t in f.types)
          (
            switch (t) {
              TransactionType.expense => l.expenses,
              TransactionType.income => l.income,
              TransactionType.transfer => l.searchTransfers,
            },
            f.copyWith(types: {...f.types}..remove(t)),
          ),
        if (f.hasDate)
          (
            range(f.from, f.to, df.format),
            f.copyWith(from: () => null, to: () => null),
          ),
        if (f.hasAmount)
          (
            range(f.minCents, f.maxCents, formatCents),
            f.copyWith(minCents: () => null, maxCents: () => null),
          ),
        if (f.withoutCategory)
          (l.noCategory, f.copyWith(withoutCategory: false)),
        for (final id in f.categoryIds)
          (
            categoryNames[id] ?? '',
            f.copyWith(categoryIds: {...f.categoryIds}..remove(id)),
          ),
        for (final a in accounts)
          if (f.accountIds.contains(a.id))
            (a.name, f.copyWith(accountIds: {...f.accountIds}..remove(a.id))),
        for (final t in f.tags)
          ('#$t', f.copyWith(tags: {...f.tags}..remove(t))),
        if (f.withReceipt)
          (l.searchWithReceipt, f.copyWith(withReceipt: false)),
        if (f.withNote) (l.searchWithNote, f.copyWith(withNote: false)),
        if (f.splitOnly) (l.splitLabel, f.copyWith(splitOnly: false)),
      ])
        InputChip(
          label: Text(label),
          deleteButtonTooltipMessage: l.searchFilterRemove,
          onDeleted: () => onChanged(next),
        ),
    ];
  }
}

/// Summen der Treffer in der Hauptwährung; Überträge zählen nicht mit.
class _Totals extends StatelessWidget {
  const _Totals(this.hits);
  final List<SearchEntry> hits;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = AppColors.of(context);
    var income = 0;
    var expense = 0;
    for (final e in hits) {
      switch (e.tx.type) {
        case TransactionType.income:
          income += e.baseCents;
        case TransactionType.expense:
          expense += e.baseCents;
        case TransactionType.transfer:
          break;
      }
    }
    final net = income - expense;
    return BentoGrid(
      cells: [
        BentoCell(
          child: BentoStat(
            label: l.income,
            value: MoneyText(income, style: TextStyle(color: colors.income)),
          ),
        ),
        BentoCell(
          child: BentoStat(label: l.expenses, value: MoneyText(expense)),
        ),
        BentoCell(
          span: 2,
          child: BentoStat(
            label: l.balance,
            value: MoneyText(
              net,
              prefix: net > 0 ? '+' : '',
              style: TextStyle(color: net < 0 ? colors.expense : null),
            ),
          ),
        ),
      ],
    );
  }
}

class _ResultsHeader extends StatelessWidget {
  const _ResultsHeader({
    required this.count,
    required this.sort,
    required this.onSort,
  });

  final int count;
  final SearchSort sort;
  final ValueChanged<SearchSort> onSort;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    String label(SearchSort s) => switch (s) {
      SearchSort.newest => l.searchSortNewest,
      SearchSort.oldest => l.searchSortOldest,
      SearchSort.highest => l.searchSortHighest,
      SearchSort.lowest => l.searchSortLowest,
    };
    return Row(
      children: [
        const SizedBox(width: 6),
        Expanded(
          child: Text(l.searchHits(count), style: Bento.section(context)),
        ),
        PopupMenuButton<SearchSort>(
          tooltip: l.searchSort,
          initialValue: sort,
          onSelected: onSort,
          itemBuilder: (_) => [
            for (final s in SearchSort.values)
              PopupMenuItem(value: s, child: Text(label(s))),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label(sort), style: Bento.section(context)),
                const SizedBox(width: 4),
                Icon(
                  Icons.swap_vert,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Startansicht: Beispiele der Suchsprache, antippen übernimmt sie.
class _Tips extends StatelessWidget {
  const _Tips({required this.onTap});
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BentoSectionHeader(label: l.searchTips),
        BentoList(
          children: [
            for (final (example, meaning) in l.searchExamples)
              BentoRow(
                title: Text(example),
                subtitle: Text(meaning),
                trailing: const Icon(Icons.north_west, size: 18),
                onTap: () => onTap(example),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
          child: Text(l.searchTipsMore, style: Bento.sub(context)),
        ),
      ],
    );
  }
}
