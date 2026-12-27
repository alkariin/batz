/// The prior years: the years before the user kept batz, known by their
/// result and their balance sheet rather than by their transactions.
///
/// A prior year shows the total entered for each category, and nothing
/// else. What is typed by hand in it (a subscription paid in November for
/// twelve months) moves no balance: it is there for the shares it leaves to
/// the years after. The balances of its 31 December are ordinary declared
/// balances. The rules are described in docs/features.md, « Prior years ».
library;

import 'package:equatable/equatable.dart';

import '../calendar_date.dart';
import '../ids.dart';
import '../journal/journal_entry.dart';
import 'balance.dart';
import 'ledger.dart';
import 'ledger_exception.dart';
import 'transaction.dart';

/// Journal entity and fields of a prior year.
abstract final class PriorYearFields {
  static const entity = 'priorYear';
  static const year = 'year';
}

/// Journal entity and fields of the total of a category in a prior year.
/// The year is that of the category, which belongs to one tree.
abstract final class PriorYearTotalFields {
  static const entity = 'priorYearTotal';
  static const categoryId = 'categoryId';

  /// Signed as a result, in cents: negative for an expense.
  static const amount = 'amount';
}

class PriorYear extends Equatable {
  const PriorYear({required this.id, required this.year});

  final String id;
  final int year;

  @override
  List<Object?> get props => [id, year];
}

/// What was received or spent in [categoryId] over its whole year.
class PriorYearTotal extends Equatable {
  const PriorYearTotal({required this.id, required this.categoryId, required this.amount});

  final String id;
  final String categoryId;
  final int amount;

  @override
  List<Object?> get props => [id, categoryId, amount];
}

/// Identifiers computed from the year and from the category, so that two
/// devices entering the same one write one record.
String priorYearId(int year) => derivedId('prior-year/$year');
String priorYearTotalId(String categoryId) => derivedId('prior-year-total/$categoryId');

/// What the user enters for a prior year. A null amount erases what was
/// entered; what is absent stays as it is.
class PriorYearDraft {
  const PriorYearDraft({this.totals = const {}, this.balances = const {}});

  /// By category, signed as a result: negative for an expense.
  final Map<String, int?> totals;

  /// By account, its balance at the end of 31 December.
  final Map<String, int?> balances;
}

/// The prior years of a [Ledger] and their operations.
extension PriorYearOperations on Ledger {
  /// The day the balance sheet of [year] is closed on.
  static CalendarDate closingDay(int year) => CalendarDate(year, 12, 31);

  /// The manual transactions of the prior year [year], by date: they count
  /// only by the shares they leave to other years.
  List<LedgerTransaction> priorYearEntries(int year) => [
    for (final t in transactionList(year: year).reversed)
      if (!t.isImported) t,
  ];

  /// Makes [year] a prior year, with the copy of the category tree when it
  /// has none. Refused for the current year and those to come.
  Modification addPriorYear(int year, {required CalendarDate today}) {
    if (year >= today.year) throw const LedgerException(LedgerError.priorYearNotPast);
    if (isPriorYear(year)) throw const LedgerException(LedgerError.priorYearExists);
    return Modification([
      FieldChange(PriorYearFields.entity, priorYearId(year), PriorYearFields.year, year),
      // A prior year taken back comes back.
      FieldChange(PriorYearFields.entity, priorYearId(year), deletedField, false),
      ...treeChangesFor(year),
    ]);
  }

  /// Writes the totals and the balances of [draft] in one modification.
  /// Refused, with its reason: a year that is not a prior year, a category
  /// that cannot hold transactions in its tree, a balance that cannot be
  /// declared ([BalanceOperations.declareBalance]).
  Modification savePriorYear(int year, PriorYearDraft draft, {required CalendarDate today}) {
    final tree = trees[year];
    if (!isPriorYear(year) || tree == null) throw const LedgerException(LedgerError.unknownPriorYear);
    final changes = <FieldChange>[FieldChange(PriorYearFields.entity, priorYearId(year), PriorYearFields.year, year)];
    for (final MapEntry(key: categoryId, value: amount) in draft.totals.entries) {
      final id = priorYearTotalId(categoryId);
      if (amount == null) {
        if (priorYearTotals.containsKey(categoryId)) {
          changes.add(FieldChange(PriorYearTotalFields.entity, id, deletedField, true));
        }
        continue;
      }
      if (!tree.canHoldTransactions(categoryId)) throw const LedgerException(LedgerError.categoryNotAssignable);
      for (final field in {
        PriorYearTotalFields.categoryId: categoryId,
        PriorYearTotalFields.amount: amount,
        deletedField: false,
      }.entries) {
        changes.add(FieldChange(PriorYearTotalFields.entity, id, field.key, field.value));
      }
    }
    final closing = closingDay(year);
    for (final MapEntry(key: accountId, value: amount) in draft.balances.entries) {
      final existing = declaredBalances[balanceId(accountId, closing)];
      if (amount == null) {
        if (existing != null) changes.addAll(deleteBalance(existing.id).changes);
      } else if (amount != existing?.amount) {
        changes.addAll(declareBalance(accountId, closing, amount, note: existing?.note ?? '', today: today).changes);
      }
    }
    return Modification(changes);
  }

  /// Makes [year] an ordinary year again and erases its totals; its tree,
  /// its transactions and its balances stay, except the balances a statement
  /// replaced: they would count again, over those of the bank. Refused while
  /// it holds manual transactions on a detailed account, which only a prior
  /// year accepts.
  Modification removePriorYear(int year) {
    if (!isPriorYear(year)) throw const LedgerException(LedgerError.unknownPriorYear);
    final onDetailed = priorYearEntries(year).where((t) => accounts[t.accountId]?.isDetailed ?? false).length;
    if (onDetailed > 0) throw LedgerException(LedgerError.priorYearHasEntries, count: onDetailed);
    return Modification([
      FieldChange(PriorYearFields.entity, priorYearId(year), deletedField, true),
      for (final total in priorYearTotals.values)
        if ((categories[total.categoryId] ?? forest.detached[total.categoryId]?.category)?.year == year)
          FieldChange(PriorYearTotalFields.entity, total.id, deletedField, true),
      for (final balance in declaredBalances.values)
        if (balance.date.year == year && _isReplaced(balance)) ...deleteBalance(balance.id).changes,
    ]);
  }

  /// Whether the statements give the balance of the day of [balance].
  bool _isReplaced(DeclaredBalance balance) {
    final account = accounts[balance.accountId];
    return account != null && account.isDetailed && !acceptsBalance(account, balance.date);
  }
}
