import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/models/app_transaction.dart';
import '../../data/models/category.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/bento.dart';
import '../../shared/category_icons.dart';
import '../../shared/money_text.dart';

/// Eine Buchung als Listenzeile („Buchungen" und Suche).
class TransactionTile extends StatelessWidget {
  const TransactionTile({
    super.key,
    required this.tx,
    required this.accountName,
    required this.category,
    required this.categoryName,
    required this.onTap,
    required this.currency,
    required this.wide,
    this.hasSplit = false,
    this.date,
  });

  final AppTransaction tx;
  final String accountName;
  final Category? category;
  final String? categoryName;
  final VoidCallback onTap;
  final String currency;

  /// Breit: Kategorie und Konto als eigene Spalten statt in der Unterzeile.
  final bool wide;
  final bool hasSplit;

  /// Datum vorn in der Unterzeile, wo keine Tagesüberschrift steht.
  final String? date;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final ink2 = Theme.of(context).colorScheme.onSurfaceVariant;
    final income = tx.type == TransactionType.income;
    final transfer = tx.type == TransactionType.transfer;
    final extras = [if (hasSplit) l.splitLabel, for (final t in tx.tags) '#$t'];
    final sub = [
      ?date,
      if (!wide) ?categoryName,
      if (!wide && accountName.isNotEmpty) accountName,
      ...extras,
    ].join('  ·  ');
    final prefix = switch (tx.type) {
      TransactionType.income => '+',
      TransactionType.expense => '-',
      TransactionType.transfer => '',
    };
    return BentoRow(
      onTap: onTap,
      leading: BentoGlyph(
        child: transfer
            ? const Icon(Icons.swap_horiz)
            : category != null
            ? categoryGlyph(category!, size: 22, color: ink2)
            : Icon(income ? Icons.south_west : Icons.north_east),
      ),
      title: Text(
        tx.title.isEmpty
            ? (categoryName ?? l.transactionType(tx.type))
            : tx.title,
      ),
      subtitle: sub.isEmpty ? null : Text(sub),
      columns: wide ? [Text(categoryName ?? ''), Text(accountName)] : const [],
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasSplit)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(Icons.call_split, size: 16, color: ink2),
            ),
          if (tx.receiptPath != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(Icons.attach_file, size: 16, color: ink2),
            ),
          MoneyText(
            tx.amountCents,
            prefix: prefix,
            currency: currency,
            style: TextStyle(
              color: income ? AppColors.of(context).income : null,
            ),
          ),
        ],
      ),
    );
  }
}
