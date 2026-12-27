// « Années précédentes »: a year added, its result and its balance sheet
// typed, a payment of that year on the imported account, and what « Année »
// and « Fortune » show of it.
import 'package:batz/app.dart';
import 'package:batz/domain/calendar_date.dart';
import 'package:batz/domain/journal/journal_entry.dart';
import 'package:batz/domain/ledger/account.dart';
import 'package:batz/domain/ledger/category.dart';
import 'package:batz/domain/ledger/ledger.dart';
import 'package:batz/domain/ledger/prior_year.dart';
import 'package:batz/domain/views/balances.dart';
import 'package:batz/domain/views/wealth.dart';
import 'package:batz/domain/views/year_view.dart';
import 'package:batz/pages/ledger_cubit.dart';
import 'package:batz/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/ledger_fixture.dart' show d, entry;
import '../../support/services.dart';
import '../../support/statements.dart';
import '../accounts/accounts_page_test.dart' show settle, tapInList;

final today = CalendarDate(2026, 12, 27);

Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

void main() {
  late AppServices services;

  /// PostFinance (imported, January 2026), Épargne, and a tree of 2026:
  /// Salaire, Nourriture.
  Future<void> start(WidgetTester tester, {Size size = const Size(420, 1000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    services = (await tester.runAsync(() => testServices(today: () => today)))!;
    addTearDown(() => tester.runAsync(services.database.close));
    final january = fixtureStatement('2026-01');
    await tester.runAsync(() async {
      for (final build in <Modification Function(Ledger)>[
        (l) => l.createAccount(
          'bank',
          const AccountDraft(
            name: 'PostFinance',
            type: AccountType.privateAccount,
            importFormat: ImportFormat.postfinance,
          ),
        ),
        (l) => l.createAccount('savings', const AccountDraft(name: 'Épargne', type: AccountType.savings)),
        (l) => l.createTree(2026),
        (l) =>
            l.addCategory('salary', year: 2026, name: 'Salaire', parentId: defaultGroupId(2026, CategoryNature.income)),
        (l) => l.addCategory(
          'food',
          year: 2026,
          name: 'Nourriture',
          parentId: defaultGroupId(2026, CategoryNature.expense),
        ),
        (l) => l.importStatement('bank', january.statement, fingerprint: january.fingerprint).modification,
      ]) {
        await services.ledger.write(build(await services.ledger.load()));
      }
    });
    await tester.pumpWidget(BatzApp(services: services));
    await settle(tester);
  }

  Future<void> write(WidgetTester tester, Modification Function(Ledger l) build) async {
    final cubit = tester.element(find.byType(NavigationBar, skipOffstage: false)).read<LedgerCubit>();
    await tester.runAsync(() => cubit.write(build(cubit.state.ledger)));
    await settle(tester);
  }

  Future<Ledger> ledger(WidgetTester tester) async => (await tester.runAsync(services.ledger.load))!;

  String text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  Future<void> show(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 150, scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String value) async {
    await show(tester, find.byKey(ValueKey(key)));
    await tester.enterText(find.byKey(ValueKey(key)), value);
    await tester.pumpAndSettle();
  }

  final food = copiedCategoryId('food', 2025), salary = copiedCategoryId('salary', 2025);

  testWidgets('a year is added, its totals and balances typed, and « Année » and « Fortune » show them', (
    tester,
  ) async {
    await start(tester);
    final before = await ledger(tester);
    await tester.tap(tab('Plus'));
    await tester.pumpAndSettle();
    await tapInList(tester, find.byKey(const Key('morePriorYears')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aucune année précédente'), findsOneWidget);
    await tester.tap(find.byKey(const Key('priorYearAdd')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('priorYearAddTransactions')), findsNothing);
    await tester.tap(find.byKey(const Key('priorYearAddConfirm')));
    await settle(tester);

    // The most recent past year; its fields are those of the tree of 2026.
    expect(find.text('Année 2025'), findsOneWidget);
    await type(tester, 'priorYearTotal-$salary', "80'000");
    await type(tester, 'priorYearTotal-$food', '9000.50');
    await show(tester, find.byKey(const Key('priorYearResult')));
    expect(text(tester, 'priorYearResult'), "+70'999.50");
    await type(tester, 'priorYearBalance-savings', "10'000");
    // The bank account: the opening balance of its first statement.
    final opening = before.statementsOf('bank').single.openingBalance;
    await show(tester, find.byKey(const Key('priorYearWealth')));
    expect(find.text('Donné par les relevés'), findsOneWidget);
    expect(tester.widget(find.byKey(const ValueKey('priorYearBalance-bank'))), isA<Text>());

    // An amount that cannot be read stops everything.
    await type(tester, 'priorYearBalance-savings', 'dix mille');
    await show(tester, find.byKey(const Key('priorYearSave')));
    await tester.tap(find.byKey(const Key('priorYearSave')));
    await settle(tester);
    expect(find.text('Montant invalide : Épargne.'), findsOneWidget);
    expect((await ledger(tester)).priorYearTotals, isEmpty);

    await type(tester, 'priorYearBalance-savings', "10'000");
    await show(tester, find.byKey(const Key('priorYearSave')));
    await tester.tap(find.byKey(const Key('priorYearSave')));
    await settle(tester);
    final after = await ledger(tester);
    expect(after.priorYearTotals[food]!.amount, -900050, reason: 'a cost is typed without sign');
    expect(after.wealth(today).fortuneAt(d(2025, 12, 31)), opening + 1000000);
    expect(after.balances.of('bank').balanceAt(today), before.balances.of('bank').balanceAt(today));
    expect(after.views.of(2026, ViewKind.cash)!.totals, before.views.of(2026, ViewKind.cash)!.totals);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(text(tester, 'priorYearSummary-2025'), contains("Résultat +70'999.50"));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    // « Année » 2025: the totals, without months nor views.
    await tester.tap(tab('Année'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('yearPick')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2025').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('yearPrior')), findsOneWidget);
    expect(find.byKey(const Key('viewKind')), findsNothing);
    expect(text(tester, 'yearSavings'), "70'999.50");
    expect(text(tester, 'yearAmount-$food'), "9'000.50");
    expect(find.byKey(ValueKey('yearMonths-$food')), findsNothing);
    await tester.tap(find.byKey(const Key('yearFlow')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('flowKind')), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('yearLine-$food')));
    await tester.pumpAndSettle();
    expect(find.text('Année 2025'), findsOneWidget, reason: 'an amount leads to its form');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    // « Fortune »: without 2024, 2025 has its result and its wealth.
    await tester.tap(tab('Fortune'));
    await tester.pumpAndSettle();
    await show(tester, find.byKey(const Key('wealthYear')));
    await tester.tap(find.byKey(const Key('wealthYear')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2025').last);
    await tester.pumpAndSettle();
    await show(tester, find.byKey(const ValueKey('explain-end')));
    expect(text(tester, 'explain-economic'), "70'999.50");
    expect(find.byKey(const Key('explainPriorNoStart')), findsOneWidget);
    expect(find.byKey(const ValueKey('explain-change')), findsNothing);
  });

  testWidgets('with the year before, « Fortune » compares the result with the change', (tester) async {
    await start(tester);
    for (final year in [2025, 2024]) {
      await write(tester, (l) => l.addPriorYear(year, today: today));
    }
    await write(
      tester,
      (l) => l.savePriorYear(2024, const PriorYearDraft(balances: {'bank': 0, 'savings': 500000}), today: today),
    );
    await write(
      tester,
      (l) => l.savePriorYear(
        2025,
        PriorYearDraft(totals: {salary: 70000}, balances: {'savings': 600000}),
        today: today,
      ),
    );
    final opening = (await ledger(tester)).statementsOf('bank').single.openingBalance;
    await tester.tap(tab('Fortune'));
    await tester.pumpAndSettle();
    await show(tester, find.byKey(const Key('wealthYear')));
    await tester.tap(find.byKey(const Key('wealthYear')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2025').last);
    await tester.pumpAndSettle();
    await show(tester, find.byKey(const ValueKey('explain-end')));
    final table = (await ledger(tester)).wealth(today).explain(2025);
    expect((table.wealthChange, table.otherChanges), (opening + 100000, opening + 30000));
    expect(text(tester, 'explain-economic'), '700.00');
    expect(find.byKey(const ValueKey('explain-other')), findsOneWidget);
    expect(find.byKey(const ValueKey('explain-change')), findsOneWidget);
    expect(find.byKey(const Key('explainPriorNoStart')), findsNothing);
  });

  testWidgets('a subscription of November 2025 is typed on the imported account, and only its shares count in 2026', (
    tester,
  ) async {
    await start(tester);
    final before = await ledger(tester);
    await write(tester, (l) => l.addPriorYear(2025, today: today));
    await tester.tap(tab('Plus'));
    await tester.pumpAndSettle();
    await tapInList(tester, find.byKey(const Key('morePriorYears')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('priorYear-2025')));
    await tester.pumpAndSettle();
    await show(tester, find.byKey(const Key('priorYearEntryAdd')));
    await tester.tap(find.byKey(const Key('priorYearEntryAdd')));
    await tester.pumpAndSettle();

    // Dated at the end of the year, on any account of the time.
    await tester.enterText(find.byKey(const Key('amount')), '120');
    await tester.enterText(find.byKey(const Key('date')), '15.11.2025');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('entryPriorYear')), findsOneWidget);
    Future<void> choose(String label, String item) async {
      final field = find.widgetWithText(DropdownButtonFormField<String>, label);
      await show(tester, field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item).last);
      await tester.pumpAndSettle();
    }

    await choose('Compte', 'PostFinance');
    await choose('Catégorie', 'Nourriture · dépenses');
    await show(tester, find.byKey(const Key('customPeriod')));
    await tester.tap(find.byKey(const Key('customPeriod')));
    await tester.pumpAndSettle();
    await show(tester, find.byKey(const Key('periodEnd')));
    await tester.enterText(find.byKey(const Key('periodEnd')), '14.11.2026');
    await tester.pumpAndSettle();
    await show(tester, find.byKey(const Key('save')));
    await tester.tap(find.byKey(const Key('save')));
    await settle(tester);

    final after = await ledger(tester);
    final entry = after.priorYearEntries(2025).single;
    expect((entry.accountId, entry.amount, entry.date), ('bank', -12000, d(2025, 11, 15)));
    expect(after.wealth(today).fortuneAt(today), before.wealth(today).fortuneAt(today));
    expect(
      after.views.of(2026, ViewKind.economic)!.totalOf('food') -
          before.views.of(2026, ViewKind.economic)!.totalOf('food'),
      -10467,
    );
    // It is listed under its year, and stays modifiable.
    await show(tester, find.byKey(ValueKey('priorYearEntry-${entry.id}')));
    await tester.tap(find.byKey(ValueKey('priorYearEntry-${entry.id}')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    // The year cannot be taken back while the imported account holds it.
    await tester.tap(find.byKey(const Key('priorYearRemove')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('priorYearRemoveConfirm')));
    await settle(tester);
    expect(find.textContaining('un paiement a été saisi à la main sur un compte importé'), findsOneWidget);
    await write(tester, (l) => l.deleteTransaction(entry.id));
    await tester.tap(find.byKey(const Key('priorYearRemove')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('priorYearRemoveConfirm')));
    await settle(tester);
    expect((await ledger(tester)).priorYears, isEmpty);
  });

  testWidgets('a past year never used says how to keep a payment out of the balances; a year with transactions says '
      'what becomes of them', (tester) async {
    await start(tester);
    await tester.tap(tab('Transactions'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nouvelle transaction'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dépense ou revenu'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('entryPastYear')), findsNothing);
    await tester.enterText(find.byKey(const Key('date')), '15.11.2025');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('entryPastYear')), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await write(
      tester,
      (l) => l.recordEntry('old', 'old-l', entry(account: 'savings', date: d(2025, 6, 1), category: food)),
    );
    await tester.tap(tab('Plus'));
    await tester.pumpAndSettle();
    await tapInList(tester, find.byKey(const Key('morePriorYears')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('priorYearAdd')));
    await tester.pumpAndSettle();
    expect(text(tester, 'priorYearAddTransactions'), startsWith('2025 contient déjà une transaction.'));
  });
}
