import 'dart:async';

import 'package:batz/app.dart';
import 'package:batz/domain/calendar_date.dart';
import 'package:batz/domain/ledger/account.dart';
import 'package:batz/domain/ledger/category.dart';
import 'package:batz/domain/ledger/debt.dart';
import 'package:batz/domain/ledger/transaction.dart';
import 'package:batz/pages/debts/debts_page.dart';
import 'package:batz/pages/ledger_cubit.dart';
import 'package:batz/pages/shell.dart';
import 'package:batz/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/services.dart';
import '../accounts/accounts_page_test.dart' show settle, tapInList;

void main() {
  late AppServices services;
  final today = CalendarDate(2026, 11, 21);

  String text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    services = (await tester.runAsync(() => testServices(today: () => today)))!;
    addTearDown(() => tester.runAsync(services.database.close));
    await tester.runAsync(() async {
      final ledger = await services.ledger.load();
      await services.ledger.write(
        ledger.createAccount('savings', const AccountDraft(name: 'Épargne', type: AccountType.savings)),
      );
    });
    await tester.pumpWidget(BatzApp(services: services));
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Fortune')));
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byType(BackButton));
    await settle(tester);
  }

  Future<List<Debt>> debts(WidgetTester tester) async =>
      (await tester.runAsync(() async => (await services.ledger.load()).sortedDebts))!;

  testWidgets('a debt entered, split, then one part checked: the line « Dettes » of the wealth follows', (
    tester,
  ) async {
    await start(tester);
    expect(text(tester, 'wealthDebts'), '0.00');
    await tester.tap(find.byKey(const Key('wealthDebtsLine')));
    await settle(tester);
    expect(find.byType(DebtsPage), findsOneWidget);

    // Entered: 200 at 50 %, the total computed as it is typed.
    await tester.tap(find.byKey(const Key('newDebt')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('debtPerson')), 'Alex Modèle');
    await tester.enterText(find.byKey(const Key('debtAmount')), '200');
    await tester.pump();
    expect(text(tester, 'debtTotal'), 'Total : 200.00', reason: '100 % by default');
    await tester.enterText(find.byKey(const Key('debtPercent')), '50');
    await tester.pump();
    expect(text(tester, 'debtTotal'), 'Total : 100.00');
    await tester.enterText(find.byKey(const Key('debtDescription')), 'Restaurant');
    await tester.enterText(find.byKey(const Key('debtEventDate')), '14.03.2026');
    await tester.enterText(find.byKey(const Key('debtInvoiceDate')), '15.03.2026');
    await tester.ensureVisible(find.byKey(const Key('saveDebt')));
    await tester.tap(find.byKey(const Key('saveDebt')));
    await settle(tester);
    var list = await debts(tester);
    final id = list.single.id;
    expect(
      (list.single.amount, list.single.basisPoints, list.single.eventDate, list.single.invoiceDate),
      (20000, 5000, CalendarDate(2026, 3, 14), CalendarDate(2026, 3, 15)),
    );
    expect(list.single.enteredOn, today);
    expect(text(tester, 'debtTotal-$id'), '+100.00');
    expect(
      (text(tester, 'debtsOwedToMe'), text(tester, 'debtsIOwe'), text(tester, 'debtsNet')),
      ('100.00', '0.00', '100.00'),
    );
    await back(tester);
    expect(text(tester, 'wealthDebts'), '100.00');
    expect(text(tester, 'wealthNet'), '100.00');

    // Split: 40 for the first part, the rest on a second line.
    await tester.tap(find.byKey(const Key('wealthDebtsLine')));
    await settle(tester);
    await tester.tap(find.byKey(ValueKey('debtMenu-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scinder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('debtSplitAmount')), '100');
    await tester.tap(find.byKey(const Key('debtSplitConfirm')));
    await tester.pumpAndSettle();
    expect(
      find.text('La première part doit être supérieure à zéro et inférieure au total de la dette.'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const Key('debtSplitAmount')), '40');
    await tester.tap(find.byKey(const Key('debtSplitConfirm')));
    await settle(tester);
    expect(find.text('Dette scindée en 40.00 et 60.00.'), findsOneWidget);
    list = await debts(tester);
    expect(list.map((d) => d.total).toList()..sort(), [4000, 6000]);
    expect(list.every((d) => d.basisPoints == 10000 && d.eventDate == CalendarDate(2026, 3, 14)), isTrue);
    final second = list.firstWhere((d) => d.id != id).id;
    expect(text(tester, 'debtTotal-$second'), '+60.00');
    expect(text(tester, 'debtsNet'), '100.00');

    // The part of 60 checked: today is proposed as the date of receipt.
    await tester.tap(find.byKey(ValueKey('debtCheck-$second')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('debtCheckDate'))).controller!.text, '21.11.2026');
    await tester.tap(find.byKey(const Key('debtCheckConfirm')));
    await settle(tester);
    list = await debts(tester);
    final checked = list.firstWhere((d) => d.id == second);
    expect((checked.repaid, checked.receivedDate, checked.checkedOn), (true, today, today));
    expect(text(tester, 'debtsNet'), '40.00');
    await back(tester);
    expect(text(tester, 'wealthDebts'), '40.00');

    // Unchecked, it counts again; the other part deleted.
    await tester.tap(find.byKey(const Key('wealthDebtsLine')));
    await settle(tester);
    await tester.tap(find.byKey(ValueKey('debtCheck-$second')));
    await settle(tester);
    expect(text(tester, 'debtsNet'), '100.00');
    await tester.tap(find.byKey(ValueKey('debtMenu-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer').last);
    await settle(tester);
    expect((await debts(tester)).map((d) => d.id), [second]);
    await back(tester);
    expect(text(tester, 'wealthDebts'), '60.00');
  });

  testWidgets('the form refuses with their reason a debt without person, and a receipt before the event; « je dois » '
      'takes from the wealth', (tester) async {
    await start(tester);
    await tester.tap(find.byKey(const Key('wealthDebtsLine')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('newDebt')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('debtAmount')), '80');
    await tester.ensureVisible(find.byKey(const Key('saveDebt')));
    await tester.tap(find.byKey(const Key('saveDebt')));
    await settle(tester);
    expect(find.text('Indiquez la personne.'), findsOneWidget);

    await tester.tap(find.text('Je dois'));
    await tester.enterText(find.byKey(const Key('debtPerson')), 'Camille Exemple');
    await tester.enterText(find.byKey(const Key('debtEventDate')), '10.10.2026');
    await tester.enterText(find.byKey(const Key('debtReceivedDate')), '09.10.2026');
    await tester.ensureVisible(find.byKey(const Key('saveDebt')));
    await tester.tap(find.byKey(const Key('saveDebt')));
    await settle(tester);
    expect(find.text("La date du remboursement ne peut pas précéder la date de l'événement."), findsOneWidget);
    await tester.enterText(find.byKey(const Key('debtReceivedDate')), '');
    await tester.ensureVisible(find.byKey(const Key('saveDebt')));
    await tester.tap(find.byKey(const Key('saveDebt')));
    await settle(tester);
    expect(text(tester, 'debtsIOwe'), '80.00');
    expect(text(tester, 'debtsNet'), '-80.00');
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    expect(text(tester, 'wealthDebts'), '-80.00');
  });

  testWidgets('from « Plus », a search keeps the debts of one person, with their totals', (tester) async {
    await start(tester);
    await tester.runAsync(() async {
      for (final (id, person, amount, direction, repaid) in [
        ('a1', 'Alex Modèle', 4000, DebtDirection.owedToMe, false),
        ('a2', 'Alex Modèle', 1500, DebtDirection.owedToMe, true),
        ('c', 'Camille Exemple', 2500, DebtDirection.iOwe, false),
      ]) {
        final ledger = await services.ledger.load();
        await services.ledger.write(
          ledger.createDebt(
            id,
            DebtDraft(direction: direction, person: person, amount: amount, repaid: repaid),
            today: today,
          ),
        );
      }
    });
    unawaited(tester.element(find.byType(AppShell)).read<LedgerCubit>().load());
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Plus')));
    await settle(tester);
    await tapInList(tester, find.byKey(const Key('moreDebts')));
    await settle(tester);
    expect(find.byType(DebtsPage), findsOneWidget);
    expect(text(tester, 'debtsNet'), '15.00');
    expect(find.text('Net, dans la fortune'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('debtsSearch')), 'modele');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('debt-a1')), findsOneWidget);
    expect(find.byKey(const ValueKey('debt-a2')), findsOneWidget);
    expect(find.byKey(const ValueKey('debt-c')), findsNothing);
    expect(text(tester, 'debtsNet'), '40.00');
    expect(find.text('Net des dettes trouvées'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('debtsSearch')), 'personne');
    await tester.pumpAndSettle();
    expect(find.text('Aucune dette trouvée.'), findsOneWidget);
    await tester.tap(find.byTooltip('Effacer la recherche'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('debt-c')), findsOneWidget);
    expect(text(tester, 'debtsNet'), '15.00');
  });

  testWidgets('a debt created from a dinner paid for two, then repaid by the transfer of the friend: the repayment '
      'becomes the refund of the dinner', (tester) async {
    await start(tester);
    await tester.runAsync(() async {
      var ledger = await services.ledger.load();
      await services.ledger.write(
        ledger.createAccount('cash', const AccountDraft(name: 'Espèces', type: AccountType.cash)),
      );
      ledger = await services.ledger.load();
      await services.ledger.write(ledger.createTree(2026));
      ledger = await services.ledger.load();
      await services.ledger.write(
        ledger.addCategory(
          'food',
          year: 2026,
          name: 'Restaurant',
          parentId: defaultGroupId(2026, CategoryNature.expense),
        ),
      );
      for (final (id, cents, direction, description, day) in [
        ('dinner', 12000, Direction.outflow, 'Souper au restaurant', 10),
        ('back', 6000, Direction.inflow, 'Virement de Alex', 15),
      ]) {
        ledger = await services.ledger.load();
        await services.ledger.write(
          ledger.recordEntry(
            id,
            '$id-line',
            EntryDraft(
              accountId: 'cash',
              date: CalendarDate(2026, 11, day),
              cents: cents,
              direction: direction,
              categoryId: 'food',
              description: description,
            ),
          ),
        );
      }
    });
    unawaited(tester.element(find.byType(AppShell)).read<LedgerCubit>().load());
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Transactions')));
    await settle(tester);

    // The dinner gives rise to the debt: the form starts from it.
    await tester.tap(find.text('Souper au restaurant'));
    await settle(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('createDebt')), 200);
    await tester.tap(find.byKey(const Key('createDebt')));
    await settle(tester);
    expect(tester.widget<TextField>(find.byKey(const Key('debtAmount'))).controller!.text, '120.00');
    expect(tester.widget<TextField>(find.byKey(const Key('debtEventDate'))).controller!.text, '10.11.2026');
    expect(find.text('Date de la transaction de la facture : 10.11.2026'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('debtPerson')), 'Alex');
    await tester.enterText(find.byKey(const Key('debtPercent')), '50');
    await tester.tap(find.byKey(const Key('saveDebt')));
    await settle(tester);
    expect(find.text('Alex · 60.00'), findsOneWidget);
    expect(find.textContaining('née de cette transaction'), findsOneWidget);
    final debt = (await debts(tester)).single;
    expect((debt.sourceTransactionId, debt.invoiceDate, debt.total), ('dinner', CalendarDate(2026, 11, 10), 6000));
    await back(tester);

    // The transfer of the friend repays it.
    await tester.tap(find.text('Virement de Alex'));
    await settle(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('repayDebt')), 200);
    await tester.tap(find.byKey(const Key('repayDebt')));
    await settle(tester);
    expect(find.text('Quelle dette cette transaction rembourse-t-elle ?'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('repayable-${debt.id}')));
    await settle(tester);
    expect(find.text('Dette de Alex remboursée par cette transaction.'), findsOneWidget);
    expect(find.byKey(const Key('refundedExpense')), findsOneWidget, reason: 'the refund of the dinner');
    final repaid = (await debts(tester)).single;
    expect(
      (repaid.repaid, repaid.receivedDate, repaid.refundTransactionId),
      (true, CalendarDate(2026, 11, 15), 'back'),
    );

    // The debt shows both transactions.
    await tester.scrollUntilVisible(find.byKey(ValueKey('linkedDebt-${debt.id}')), 200);
    await tester.tap(find.byKey(ValueKey('linkedDebt-${debt.id}')));
    await settle(tester);
    expect(find.byKey(const Key('debtSourceTransaction')), findsOneWidget);
    expect(find.text('Date de la transaction du remboursement : 15.11.2026'), findsOneWidget);
  });
}
