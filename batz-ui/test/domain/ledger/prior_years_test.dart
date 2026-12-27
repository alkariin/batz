// The prior years: totals and balance sheet entered, transactions that only
// leave their shares to the years after, and no effect on the current year.
import 'package:batz/domain/ids.dart';
import 'package:batz/domain/ledger/balance.dart';
import 'package:batz/domain/ledger/category.dart';
import 'package:batz/domain/ledger/ledger.dart';
import 'package:batz/domain/ledger/ledger_exception.dart';
import 'package:batz/domain/ledger/prior_year.dart';
import 'package:batz/domain/ledger/transaction.dart';
import 'package:batz/domain/modules/settings.dart';
import 'package:batz/domain/modules/taxes.dart';
import 'package:batz/domain/views/balances.dart';
import 'package:batz/domain/views/wealth.dart';
import 'package:batz/domain/views/year_view.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/ledger_fixture.dart';
import '../../support/ledger_harness.dart';
import '../../support/statements.dart';
import 'transactions_test.dart' show refusedWith;

final today = d(2026, 12, 27);

void main() {
  late LedgerHarness h;
  setUp(() async {
    h = await LedgerHarness.open();
    await seedLedger(h);
  });
  tearDown(() => h.close());

  /// The category of 2025 named as [id] of 2026.
  String copy(String id, [int year = 2025]) => copiedCategoryId(id, year);

  Future<Ledger> addYear([int year = 2025]) => h.apply((l) => l.addPriorYear(year, today: today));

  Future<Ledger> save({Map<String, int?> totals = const {}, Map<String, int?> balances = const {}, int year = 2025}) =>
      h.apply(
        (l) => l.savePriorYear(
          year,
          PriorYearDraft(totals: totals, balances: balances),
          today: today,
        ),
      );

  Future<Ledger> importJanuary() async {
    final january = fixtureStatement('2026-01');
    return h.apply((l) => l.importStatement('bank', january.statement, fingerprint: january.fingerprint).modification);
  }

  /// 120.00 paid by the imported account on 15.11.2025 for twelve months.
  EntryDraft subscription(Ledger l, {String account = 'bank'}) => entry(
    account: account,
    date: d(2025, 11, 15),
    cents: 12000,
    category: copy('food'),
    description: 'Abonnement',
    periodStart: d(2025, 11, 15),
    periodEnd: d(2026, 11, 14),
  );

  /// Everything 2026 shows of the wealth, whatever 2025 is.
  Map<String, Object?> wealthOf2026(Ledger l) {
    final wealth = l.wealth(today);
    return {
      for (final account in l.accounts.keys) account: l.balances.of(account).balanceAt(today),
      'start': wealth.fortuneAt(d(2025, 12, 31)),
      'today': wealth.fortuneAt(today),
      'change': wealth.explain(2026).wealthChange,
      'months': [
        for (final m in wealth.monthly)
          if (m.year == 2026) m.amount,
      ],
    };
  }

  group('a payment of a prior year', () {
    test(
      'a subscription paid in 2025 by the imported account leaves its shares to 2026, and moves no balance',
      () async {
        await importJanuary();
        final before = await h.apply((l) => l.declareBalance('cash', d(2025, 10, 31), 50000, today: today));
        // Without a prior year, the imported account refuses it.
        final categories = before.treeOrPreview(2025);
        expect(categories.byId.keys, contains(copy('food')));
        expect(
          () => before.recordEntry('sub', 'sub-l', subscription(before)),
          refusedWith(LedgerError.detailedAccountManual),
        );

        await addYear();
        final after = await h.apply((l) => l.recordEntry('sub', 'sub-l', subscription(l)));
        expect(wealthOf2026(after), wealthOf2026(before));
        expect(after.balances.of('bank').movements.map((m) => m.transaction.id), isNot(contains('sub')));

        // 120.00 over twelve months: 5.33 and 10.00 in 2025, the rest in 2026.
        final economic = after.views.of(2026, ViewKind.economic)!, cash = after.views.of(2026, ViewKind.cash)!;
        final economicBefore = before.views.of(2026, ViewKind.economic)!;
        expect(economic.totalOf('food') - economicBefore.totalOf('food'), -10467);
        expect(economic.categories['food']!.month(1), -1000);
        expect(cash.totals, before.views.of(2026, ViewKind.cash)!.totals);
        expect(economic.paidInOtherYears, -10467);

        // The table of 2026 explains the same change: the share, then the
        // offset that takes it back.
        final table = after.wealth(today).explain(2026), tableBefore = before.wealth(today).explain(2026);
        expect(table.economicResult - tableBefore.economicResult, -10467);
        expect(table.periodOffsets - tableBefore.periodOffsets, 10467);
        expect(table.cashResult, tableBefore.cashResult);
        expect(table.explained, table.wealthChange);
      },
    );

    test('on an account whose balance is known before, it moves nothing either; in an ordinary year it does', () async {
      await h.apply((l) => l.declareBalance('cash', d(2025, 10, 31), 50000, today: today));
      final ordinary = await h.apply((l) => l.recordEntry('sub', 'sub-l', subscription(l, account: 'cash')));
      expect(ordinary.balances.of('cash').balanceAt(today), 38000);
      final prior = await addYear();
      expect(prior.balances.of('cash').balanceAt(today), 50000);
      expect(prior.wealth(today).explain(2026).explained, prior.wealth(today).explain(2026).wealthChange);
    });

    test('it is modified and deleted, but not moved to the current year on the imported account', () async {
      await addYear();
      await h.apply((l) => l.recordEntry('sub', 'sub-l', subscription(l)));
      final l = await h.ledger();
      expect(l.isManual(l.transactions['sub']!), isTrue);
      expect(l.priorYearEntries(2025).map((t) => t.id), ['sub']);
      expect(
        () => l.updateEntry('sub', entry(account: 'bank', date: d(2026, 1, 15))),
        refusedWith(LedgerError.detailedAccountManual),
      );
      final updated = await h.apply(
        (l) => l.updateEntry('sub', entry(account: 'bank', date: d(2025, 12, 1), cents: 900, category: copy('food'))),
      );
      expect(updated.transactions['sub']!.amount, -900);
      expect((await h.apply((l) => l.deleteTransaction('sub'))).transactions, isEmpty);
    });

    test('the imported account refuses it from the first statement on, and any transfer', () async {
      final january = fixtureStatement('2026-01');
      await importJanuary();
      await h.apply((l) => l.addPriorYear(2025, today: today));
      final l = await h.ledger();
      final bank = l.accounts['bank']!;
      expect(january.statement.periodStart, d(2026, 1, 1));
      expect(l.acceptsManualEntry(bank, d(2025, 12, 31)), isTrue);
      expect(l.acceptsManualEntry(bank, d(2026, 1, 1)), isFalse);
      expect(l.acceptsManualEntry(bank, d(2024, 12, 31)), isFalse, reason: '2024 is an ordinary year');
      expect(l.acceptsManualEntry(l.accounts['debts']!, d(2025, 12, 31)), isFalse);
      expect(
        () => l.recordTransfer('t', transfer(from: 'bank', date: d(2025, 5, 1))),
        refusedWith(LedgerError.detailedAccountManual),
      );
      // In a prior year seen from later, the days its statements cover stay
      // those of the bank.
      final later = await h.apply((l) => l.addPriorYear(2026, today: d(2027, 6, 1)));
      expect(later.acceptsManualEntry(bank, d(2026, 6, 1)), isFalse);
      expect(later.balances.of('bank').balanceAt(d(2026, 1, 31)), january.statement.closingBalance);
    });
  });

  group('the result', () {
    test('both views show the totals entered, and only them; 2026 does not change', () async {
      await h.apply((l) => l.recordEntry('food', 'food-l', entry(cents: 7000)));
      // Paid in 2026 for 2025: it leaves 2026, and 2025 keeps its total.
      final before = await h.apply(
        (l) => l.recordEntry('late', 'late-l', entry(periodStart: d(2025, 12, 1), periodEnd: d(2025, 12, 31))),
      );
      await addYear();
      await h.apply((l) => l.recordEntry('sub', 'sub-l', entry(date: d(2025, 11, 15), category: copy('food'))));
      final l = await save(totals: {copy('salary'): 8000000, copy('rent'): -2400000, copy('food'): -900000});

      for (final kind in ViewKind.values) {
        final view = l.views.of(2025, kind)!;
        expect(view.isPrior, isTrue);
        expect((view.income.total, view.expenses.total, view.savings.total), (8000000, -3300000, 4700000));
        expect(view.totalOf(copy('housing')), -2400000, reason: 'a group adds up its categories');
        expect(view.totalOf(copy('food')), -900000, reason: 'the payment of November is not added to the total');
        expect((view.paidForOtherYears, view.paidInOtherYears, view.linesToValidate), (0, 0, 0));
        expect(view.unclassified.isZero && view.toClassify.values.every((m) => m.isZero), isTrue);
        expect(l.views.composition(2025, kind, CategoryRow(copy('food'))), isEmpty);
        expect(l.views.of(2026, kind)!.totals, before.views.of(2026, kind)!.totals);
      }
      expect(l.views.years(currentYear: 2026), [2025, 2026]);
    });

    test('a share that falls in a prior year asks no question', () async {
      await addYear();
      await h.apply((l) => l.renameCategory(copy('food'), 'Courses'));
      final l = await h.apply(
        (l) => l.recordEntry('late', 'late-l', entry(periodStart: d(2025, 12, 1), periodEnd: d(2026, 1, 31))),
      );
      expect(l.views.pendingShares, isEmpty);
      // The other way, 2026 still asks where the share of 2025 goes.
      final asked = await h.apply((l) => l.recordEntry('sub', 'sub-l', subscription(l, account: 'cash')));
      expect(asked.views.pendingShares.map((g) => (g.originYear, g.year)), [(2025, 2026)]);
    });

    test('a total is replaced and erased; a category with a total takes no child, and loses it when deleted', () async {
      await addYear();
      var l = await save(totals: {copy('food'): -900000, copy('rent'): -100});
      expect(
        () => l.addCategory('x', year: 2025, name: 'Marché', parentId: copy('food')),
        refusedWith(LedgerError.parentHasPriorYearTotal),
      );
      l = await save(totals: {copy('food'): -950000, copy('salary'): null});
      expect(
        {for (final t in l.priorYearTotals.values) t.categoryId: t.amount},
        {copy('food'): -950000, copy('rent'): -100},
      );
      l = await save(totals: {copy('food'): null});
      expect(l.priorYearTotals.keys, [copy('rent')]);
      expect(l.addCategory('x', year: 2025, name: 'Marché', parentId: copy('food')).changes, isNotEmpty);
      l = await save(totals: {copy('food'): -5});
      expect(l.priorYearTotals[copy('food')]!.amount, -5, reason: 'a total erased comes back');
      l = await h.apply((l) => l.removeCategory(copy('rent')));
      expect(l.priorYearTotals.keys, [copy('food')]);
      expect(
        () => l.savePriorYear(2025, PriorYearDraft(totals: {copy('housing', 2024): 1}), today: today),
        refusedWith(LedgerError.categoryNotAssignable),
      );
    });

    test('the control of the taxes reads the total of the year', () async {
      await addYear();
      await h.apply((l) => l.setModuleCategory(ModuleKind.taxes, 'Nourriture'));
      final l = await save(totals: {copy('food'): -1234500});
      expect(l.taxYear(2025).paid, 1234500);
    });
  });

  group('the balance sheet', () {
    test('two prior years: each balance on its 31 December, and the change explained by the result', () async {
      await importJanuary();
      final opening = (await h.ledger()).statementsOf('bank').single.openingBalance;
      final before = await h.ledger();
      await addYear();
      await addYear(2024);
      await save(year: 2024, totals: {copy(copy('food'), 2024): -100}, balances: {'bank': 300000, 'private': 100000});
      final l = await save(totals: {copy('salary'): 200000, copy('food'): -50000}, balances: {'private': 180000});
      final wealth = l.wealth(today);
      expect(wealth.years, [2024, 2025, 2026]);
      expect(wealth.fortuneAt(d(2024, 12, 31)), 400000);
      expect(wealth.fortuneAt(d(2025, 12, 31)), opening + 180000, reason: 'the statement gives the bank account');

      final table = wealth.explain(2025);
      expect((table.isPrior, table.economicResult, table.cashResult), (true, 150000, 150000));
      expect((table.wealthAtStart, table.wealthAtEnd), (400000, opening + 180000));
      expect(table.otherChanges, opening + 180000 - 400000 - 150000);
      expect(table.explained, table.wealthChange);
      final first = wealth.explain(2024);
      expect((first.addedAccountsTotal, first.otherChanges), (400000, 100));
      expect(first.explained, first.wealthChange);

      // The bank account of 2026 is what it was.
      expect(l.balances.of('bank').balanceAt(today), before.balances.of('bank').balanceAt(today));
      final current = wealth.explain(2026);
      expect(current.isPrior, isFalse);
      expect(current.explained, current.wealthChange);
      expect(current.wealthChange, before.wealth(today).explain(2026).wealthChange);
    });

    test('the balances of a detailed account: before its first statement, in a prior year only', () async {
      await importJanuary();
      final l = await addYear();
      final bank = l.accounts['bank']!;
      expect(l.acceptsBalance(bank, d(2025, 12, 30)), isTrue);
      expect(l.acceptsBalance(bank, d(2025, 12, 31)), isFalse, reason: 'the opening balance of the statement');
      expect(l.acceptsBalance(bank, d(2024, 12, 31)), isFalse);
      expect(
        () => l.savePriorYear(2025, const PriorYearDraft(balances: {'bank': 1}), today: today),
        refusedWith(LedgerError.balanceOnDetailedAccount),
      );
    });

    test('a balance entered before the first import gives way to the statement', () async {
      await addYear();
      await save(balances: {'bank': 777});
      expect((await h.ledger()).balances.of('bank').balanceAt(d(2025, 12, 31)), 777);
      final january = fixtureStatement('2026-01');
      final l = await importJanuary();
      final balances = l.balances.of('bank');
      expect(balances.balanceAt(d(2025, 12, 31)), january.statement.openingBalance);
      expect(balances.balanceAt(d(2026, 1, 31)), january.statement.closingBalance);
      expect(balances.ignored.map((b) => b.amount), [777]);

      // Taken back, the year does not bring the balance entered back.
      final ordinary = await h.apply((l) => l.removePriorYear(2025));
      expect(ordinary.declaredBalances, isEmpty);
      expect(ordinary.balances.of('bank').balanceAt(d(2026, 1, 31)), january.statement.closingBalance);
    });

    test('a balance keeps its note, and is erased with an empty field', () async {
      await h.apply((l) => l.declareBalance('private', d(2025, 12, 31), 100, note: 'Relevé', today: today));
      await addYear();
      var l = await save(balances: {'private': 200});
      expect(l.declaredBalances[balanceId('private', d(2025, 12, 31))]!.note, 'Relevé');
      expect(l.declaredBalances.values.single.amount, 200);
      l = await save(balances: {'private': null, 'cash': null});
      expect(l.declaredBalances, isEmpty);
    });
  });

  group('the year itself', () {
    test('only a past year, once; its tree is the copy of the closest one', () async {
      final l = await h.ledger();
      expect(() => l.addPriorYear(2026, today: today), refusedWith(LedgerError.priorYearNotPast));
      expect(
        () => l.savePriorYear(2025, const PriorYearDraft(), today: today),
        refusedWith(LedgerError.unknownPriorYear),
      );
      expect(() => l.removePriorYear(2025), refusedWith(LedgerError.unknownPriorYear));
      final added = await addYear();
      expect(added.isPriorYear(2025), isTrue);
      expect(added.trees[2025]!.named('Loyer')!.id, copy('rent'));
      expect(() => added.addPriorYear(2025, today: today), refusedWith(LedgerError.priorYearExists));
    });

    test('taken back, it is an ordinary year again, without its totals; refused while an imported account holds '
        'manual payments', () async {
      await addYear();
      await save(totals: {copy('food'): -900}, balances: {'cash': 50000});
      await h.apply((l) => l.recordEntry('sub', 'sub-l', subscription(l)));
      await h.apply((l) => l.recordEntry('other', 'other-l', subscription(l, account: 'cash')));
      expect(() => h.apply((l) => l.removePriorYear(2025)), refusedWith(LedgerError.priorYearHasEntries, count: 1));
      await h.apply((l) => l.deleteTransaction('sub'));
      var l = await h.apply((l) => l.removePriorYear(2025));
      expect(l.isPriorYear(2025), isFalse);
      expect(l.priorYearTotals, isEmpty);
      expect(l.views.of(2025, ViewKind.cash)!.totalOf(copy('food')), -12000);
      expect(l.declaredBalances.values.single.amount, 50000);
      l = await addYear();
      expect(l.isPriorYear(2025), isTrue, reason: 'it can be added again');
      expect(l.views.of(2025, ViewKind.cash)!.totalOf(copy('food')), 0);
    });

    test('two devices enter the same records', () {
      expect(priorYearId(2025), priorYearId(2025));
      expect(priorYearId(2025), isNot(priorYearId(2024)));
      expect(priorYearTotalId('food'), derivedId('prior-year-total/food'));
    });
  });
}
