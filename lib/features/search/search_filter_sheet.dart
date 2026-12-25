import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/models/account.dart';
import '../../data/models/app_transaction.dart';
import '../../data/models/category.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/bento.dart';
import '../../shared/category_icons.dart';
import '../../shared/glass.dart';
import '../../shared/money.dart';
import '../accounts/account_providers.dart';
import '../categories/category_providers.dart';
import '../transactions/transaction_providers.dart';
import 'search_providers.dart';
import 'search_query.dart';

/// Übliche Zeiträume, beide Tage eingeschlossen.
List<(String, DateTime, DateTime)> searchPeriods(
  AppLocalizations l,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  final y = now.year;
  final m = now.month;
  return [
    (l.today, today, today),
    (l.searchLast7Days, DateTime(y, m, now.day - 6), today),
    (l.thisMonth, DateTime(y, m), DateTime(y, m + 1, 0)),
    (l.searchLastMonth, DateTime(y, m - 1), DateTime(y, m, 0)),
    (l.thisYear, DateTime(y), DateTime(y, 12, 31)),
    (l.searchLastYear, DateTime(y - 1), DateTime(y - 1, 12, 31)),
  ];
}

/// Öffnet die Filterauswahl. Gibt die neue Auswahl zurück oder null, wenn das
/// Sheet ohne „Treffer anzeigen" geschlossen wurde.
Future<TransactionFilter?> showSearchFilterSheet(
  BuildContext context, {
  required TransactionFilter filter,
  required SearchQuery query,
}) => showGlassSheet<TransactionFilter>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _FilterSheet(initial: filter, query: query),
);

class _FilterSheet extends ConsumerStatefulWidget {
  const _FilterSheet({required this.initial, required this.query});

  final TransactionFilter initial;
  final SearchQuery query;

  @override
  ConsumerState<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends ConsumerState<_FilterSheet> {
  late TransactionFilter _filter = widget.initial;
  late final _min = TextEditingController(text: _amount(_filter.minCents));
  late final _max = TextEditingController(text: _amount(_filter.maxCents));

  static String _amount(int? cents) => cents == null ? '' : centsToInput(cents);

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _set(TransactionFilter f) => setState(() => _filter = f);

  void _reset() {
    _min.clear();
    _max.clear();
    _set(const TransactionFilter());
  }

  Future<void> _pickDate({required bool from}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate:
          (from ? _filter.from ?? _filter.to : _filter.to ?? _filter.from) ??
          clock.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    _set(
      from
          ? _filter.copyWith(from: () => picked)
          : _filter.copyWith(to: () => picked),
    );
  }

  Set<T> _toggled<T>(Set<T> set, T value) =>
      set.contains(value) ? ({...set}..remove(value)) : {...set, value};

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final f = _filter;
    final index = ref.watch(searchIndexProvider);
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final names = ref.watch(categoryNamesProvider);
    final tags = ref.watch(allTagsProvider);
    // Nur Kategorien mit Buchungen: jede Auswahl kann etwas finden.
    final used = {
      ...f.categoryIds,
      for (final e in index.values) ...e.categoryIds,
    };
    final categories =
        [
          for (final c
              in ref.watch(categoriesRawProvider).value ?? const <Category>[])
            if (used.contains(c.id)) c,
        ]..sort(
          (a, b) => foldText(
            names[a.id] ?? a.name,
          ).compareTo(foldText(names[b.id] ?? b.name)),
        );
    final hits = searchTransactions(
      index.values,
      query: widget.query,
      filter: f,
    ).length;
    final badMin =
        _min.text.trim().isNotEmpty && parseAmountField(_min.text) == null;
    final badMax =
        _max.text.trim().isNotEmpty && parseAmountField(_max.text) == null;

    Widget chip(
      String label,
      bool selected,
      VoidCallback onTap, {
      Widget? avatar,
    }) => FilterChip(
      label: Text(label),
      avatar: selected ? null : avatar,
      selected: selected,
      onSelected: (_) => onTap(),
    );

    return Padding(
      // Felder bleiben über der Bildschirmtastatur sichtbar.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l.searchFilter,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                TextButton(
                  onPressed: f.isEmpty && _min.text.isEmpty && _max.text.isEmpty
                      ? null
                      : _reset,
                  child: Text(l.searchFilterReset),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Section(l.searchType, [
                    for (final (type, label) in [
                      (TransactionType.expense, l.expenses),
                      (TransactionType.income, l.income),
                      (TransactionType.transfer, l.searchTransfers),
                    ])
                      chip(
                        label,
                        f.types.contains(type),
                        () => _set(f.copyWith(types: _toggled(f.types, type))),
                      ),
                  ]),
                  _Section(l.searchPeriod, [
                    for (final (label, from, to) in searchPeriods(
                      l,
                      clock.now(),
                    ))
                      chip(label, f.from == from && f.to == to, () {
                        final on = f.from == from && f.to == to;
                        _set(
                          f.copyWith(
                            from: () => on ? null : from,
                            to: () => on ? null : to,
                          ),
                        );
                      }),
                  ]),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _DateField(
                          label: l.searchFrom,
                          value: f.from,
                          onTap: () => _pickDate(from: true),
                          onClear: () => _set(f.copyWith(from: () => null)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _DateField(
                          label: l.searchTo,
                          value: f.to,
                          onTap: () => _pickDate(from: false),
                          onClear: () => _set(f.copyWith(to: () => null)),
                        ),
                      ),
                    ],
                  ),
                  _SectionLabel(
                    l.searchAmountIn(currencySymbol(gBaseCurrency)),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _AmountField(
                          key: const ValueKey('search-min'),
                          controller: _min,
                          label: l.searchFrom,
                          error: badMin ? l.calcInvalid : null,
                          onChanged: (c) => _set(f.copyWith(minCents: () => c)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _AmountField(
                          key: const ValueKey('search-max'),
                          controller: _max,
                          label: l.searchTo,
                          error: badMax ? l.calcInvalid : null,
                          onChanged: (c) => _set(f.copyWith(maxCents: () => c)),
                        ),
                      ),
                    ],
                  ),
                  _Section(l.moreCategories, [
                    chip(
                      l.noCategory,
                      f.withoutCategory,
                      () =>
                          _set(f.copyWith(withoutCategory: !f.withoutCategory)),
                    ),
                    for (final c in categories)
                      chip(
                        names[c.id] ?? c.name,
                        f.categoryIds.contains(c.id),
                        () => _set(
                          f.copyWith(
                            categoryIds: _toggled(f.categoryIds, c.id),
                          ),
                        ),
                        avatar: categoryGlyph(c, size: 16),
                      ),
                  ]),
                  if (accounts.length > 1)
                    _Section(l.navAccounts, [
                      for (final a in accounts)
                        chip(
                          a.name,
                          f.accountIds.contains(a.id),
                          () => _set(
                            f.copyWith(
                              accountIds: _toggled(f.accountIds, a.id),
                            ),
                          ),
                        ),
                    ]),
                  if (tags.isNotEmpty)
                    _Section('Tags', [
                      for (final t in tags)
                        chip(
                          '#$t',
                          f.tags.contains(t),
                          () => _set(f.copyWith(tags: _toggled(f.tags, t))),
                        ),
                    ]),
                  _Section(l.searchMoreFilters, [
                    chip(
                      l.searchWithReceipt,
                      f.withReceipt,
                      () => _set(f.copyWith(withReceipt: !f.withReceipt)),
                    ),
                    chip(
                      l.searchWithNote,
                      f.withNote,
                      () => _set(f.copyWith(withNote: !f.withNote)),
                    ),
                    chip(
                      l.splitLabel,
                      f.splitOnly,
                      () => _set(f.copyWith(splitOnly: !f.splitOnly)),
                    ),
                  ]),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: FilledButton(
                onPressed: badMin || badMax
                    ? null
                    : () => Navigator.pop(context, f.normalized()),
                child: Text(l.searchShowHits(hits)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(label, style: Bento.section(context)),
  );
}

class _Section extends StatelessWidget {
  const _Section(this.label, this.chips);
  final String label;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _SectionLabel(label),
      // Chips bringen ihre Tippfläche schon als Abstand mit.
      Wrap(spacing: 8, children: chips),
    ],
  );
}

/// Datumsfeld im Stil der Eingabefelder; Antippen öffnet den Kalender.
class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onTap,
    required this.onClear,
  });

  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: InputDecorator(
        isEmpty: value == null,
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: value == null
              ? const Icon(Icons.event)
              : IconButton(
                  tooltip: AppLocalizations.of(context).searchFilterRemove,
                  icon: const Icon(Icons.clear),
                  onPressed: onClear,
                ),
        ),
        child: value == null
            ? null
            : Text(
                DateFormat('dd.MM.yyyy').format(value!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
      ),
    );
  }
}

class _AmountField extends StatelessWidget {
  const _AmountField({
    super.key,
    required this.controller,
    required this.label,
    required this.error,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? error;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(labelText: label, errorText: error),
    onChanged: (v) => onChanged(parseAmountField(v)),
  );
}
