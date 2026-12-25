import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/account.dart';
import '../../data/models/app_transaction.dart';
import '../../data/models/recurring_rule.dart';
import '../../data/models/savings_goal.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/money.dart';
import '../accounts/account_providers.dart';
import '../budgets/budget_providers.dart';
import '../categories/category_providers.dart';
import '../recurring/recurring_providers.dart';
import '../reservations/reservation_providers.dart';
import '../savings/savings_providers.dart';
import '../settings/settings_providers.dart';
import '../transactions/transaction_providers.dart';

enum ReminderLevel { info, warning, alert }

class Reminder {
  const Reminder({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.level,
    this.route,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final ReminderLevel level;
  final String? route;
}

/// Sammelt offene Hinweise: fällige Daueraufträge, Budget-Warnungen,
/// nahe Sparziel-Termine, fällige Reservierungen, überreservierte Konten.
final remindersProvider = Provider<List<Reminder>>((ref) {
  final now = clock.now();
  final today = DateTime(now.year, now.month, now.day);
  final localeCode = ref.watch(settingsProvider.select((s) => s.localeCode));
  final l = AppLocalizations(Locale(localeCode));
  final out = <Reminder>[];

  // Fällige / bald fällige Daueraufträge.
  final rules =
      ref.watch(recurringRulesProvider).value ?? const <RecurringRule>[];
  for (final r in rules.where((r) => r.active)) {
    final due = DateTime(r.nextDue.year, r.nextDue.month, r.nextDue.day);
    final diff = due.difference(today).inDays;
    if (diff <= 3) {
      out.add(
        Reminder(
          icon: Icons.repeat,
          title: r.title.isEmpty ? l.remDefaultTitle : r.title,
          subtitle: diff < 0
              ? l.remOverdueDetail(-diff)
              : diff == 0
              ? l.remDueTodayDetail
              : l.remDueInDaysDetail(diff),
          level: diff < 0 ? ReminderLevel.alert : ReminderLevel.info,
          route: '/more/recurring',
        ),
      );
    }
  }

  // Budget-Warnungen (>= 90 %).
  final budgets = ref.watch(budgetsByCategoryProvider);
  final spent = ref.watch(
    spentByCategoryProvider(ref.watch(budgetPeriodProvider)),
  );
  final catNames = ref.watch(categoryNamesProvider);
  budgets.forEach((catId, b) {
    if (b.amountCents <= 0) return;
    final s = spent[catId] ?? 0;
    final pct = s / b.amountCents;
    if (pct >= 0.9) {
      out.add(
        Reminder(
          icon: Icons.savings_outlined,
          title: l.remBudgetTitle(catNames[catId] ?? l.insCategoryFallback),
          subtitle: s > b.amountCents
              ? l.remBudgetExceededDetail(
                  formatCents(s),
                  formatCents(b.amountCents),
                )
              : l.remBudgetAlmostDetail((pct * 100).round()),
          level: s > b.amountCents
              ? ReminderLevel.alert
              : ReminderLevel.warning,
          route: '/more/budgets',
        ),
      );
    }
  });

  // Sparziele mit nahem Termin.
  final goals = ref.watch(savingsGoalsProvider).value ?? const <SavingsGoal>[];
  for (final g in goals) {
    if (g.reached || g.targetDate == null || g.targetCents <= 0) continue;
    final td = DateTime(
      g.targetDate!.year,
      g.targetDate!.month,
      g.targetDate!.day,
    );
    final daysLeft = td.difference(today).inDays;
    if (daysLeft <= 14) {
      out.add(
        Reminder(
          icon: Icons.flag_outlined,
          title: l.remSavingsGoalTitle(g.name),
          subtitle: daysLeft < 0
              ? l.remGoalOverdueDetail(formatCents(g.remainingCents))
              : l.remGoalDaysLeftDetail(
                  daysLeft,
                  formatCents(g.remainingCents),
                ),
          level: daysLeft < 0 ? ReminderLevel.alert : ReminderLevel.warning,
          route: '/more/goals',
        ),
      );
    }
  }

  // Fällige / bald fällige Reservierungen: „schon gekauft? → einlösen".
  final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
  final currencyOf = {for (final a in accounts) a.id: a.currency};
  for (final r in ref.watch(reservationsProvider)) {
    if (r.amountCents <= 0) continue;
    final days = r.daysUntilDue(today);
    if (days == null || days > 3) continue;
    final amount = formatMoney(
      r.amountCents,
      currencyOf[r.accountId] ?? gBaseCurrency,
    );
    out.add(
      Reminder(
        icon: Icons.bookmark_outline,
        title: l.remReservationTitle(r.name),
        subtitle: days < 0
            ? l.remReservationOverdue(-days, amount)
            : days == 0
            ? l.remReservationDue(amount)
            : l.remReservationSoon(days, amount),
        level: days < 0
            ? ReminderLevel.alert
            : days == 0
            ? ReminderLevel.warning
            : ReminderLevel.info,
        route: '/account/${r.accountId}',
      ),
    );
  }

  // Konten, auf denen mehr reserviert ist als vorhanden.
  final overReserved = ref.watch(overReservedAccountsProvider);
  if (overReserved.isNotEmpty) {
    final available = ref.watch(availableBalancesProvider);
    for (final a in accounts.where((a) => overReserved.contains(a.id))) {
      out.add(
        Reminder(
          icon: Icons.warning_amber_rounded,
          title: l.remOverReservedTitle(a.name),
          subtitle: l.remOverReservedDetail(
            formatMoney(available[a.id] ?? 0, a.currency),
          ),
          level: ReminderLevel.warning,
          route: '/account/${a.id}',
        ),
      );
    }
  }

  // Sortierung: alert > warning > info.
  out.sort((a, b) => b.level.index.compareTo(a.level.index));
  return out;
});

/// Erfassungs-Streak: aufeinanderfolgende Tage mit mindestens einer Buchung.
final streakProvider = Provider<({int days, bool bookedToday})>((ref) {
  final txs =
      ref.watch(allTransactionsProvider).value ?? const <AppTransaction>[];
  final daySet = <DateTime>{
    for (final t in txs)
      DateTime(t.occurredOn.year, t.occurredOn.month, t.occurredOn.day),
  };
  final now = clock.now();
  final today = DateTime(now.year, now.month, now.day);
  final bookedToday = daySet.contains(today);
  var cursor = bookedToday ? today : today.subtract(const Duration(days: 1));
  var streak = 0;
  while (daySet.contains(cursor)) {
    streak++;
    cursor = cursor.subtract(const Duration(days: 1));
  }
  return (days: streak, bookedToday: bookedToday);
});
