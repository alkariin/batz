import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../components/date_field.dart';
import '../../domain/ledger/account.dart';
import '../../domain/ledger/balance.dart';
import '../../domain/ledger/category.dart';
import '../../domain/ledger/debt.dart';
import '../../domain/ledger/ledger.dart';
import '../../domain/ledger/prior_year.dart';
import '../../domain/views/balances.dart';
import '../../helpers/formats.dart';
import '../../l10n/app_localizations.dart';
import '../../services.dart';
import '../categories/categories_page.dart';
import '../ledger_cubit.dart';
import '../ledger_texts.dart';
import '../transactions/entry_form_page.dart';
import '../transactions/transaction_detail_page.dart';
import '../transactions/transaction_texts.dart';
import '../year/year_texts.dart';

/// The form of a prior year: the total of each category, the balance of each
/// account on 31 December, both saved together, and the payments of the year
/// that concern the years after.
class PriorYearPage extends StatefulWidget {
  const PriorYearPage({super.key, required this.year});

  final int year;

  @override
  State<PriorYearPage> createState() => _PriorYearPageState();
}

class _PriorYearPageState extends State<PriorYearPage> {
  /// What is typed, by category and by account. A field is created the first
  /// time it is shown, so that a category added since has its own.
  final _totals = <String, TextEditingController>{};
  final _balances = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final c in [..._totals.values, ..._balances.values]) {
      c.dispose();
    }
    super.dispose();
  }

  static TextEditingController _controller(Map<String, TextEditingController> fields, String id, int? cents) =>
      fields.putIfAbsent(id, () => TextEditingController(text: cents == null ? '' : formatAmount(cents)));

  TextEditingController _totalOf(Ledger ledger, CategoryTree tree, String id) {
    final total = ledger.priorYearTotals[id];
    return _controller(_totals, id, total == null ? null : shownCents(total.amount, tree.natureOf(id)));
  }

  TextEditingController _balanceOf(Ledger ledger, String accountId) => _controller(
    _balances,
    accountId,
    ledger.declaredBalances[balanceId(accountId, PriorYearOperations.closingDay(widget.year))]?.amount,
  );

  /// The accounts of the balance sheet: a debts account has no balance of
  /// its own.
  static List<Account> _accounts(Ledger ledger) => [
    for (final a in ledger.sortedAccounts)
      if (a.type != AccountType.debts) a,
  ];

  /// The balance typed for [account], or the one its statements or an
  /// earlier balance give.
  int? _closingOf(Ledger ledger, Account account) {
    final closing = PriorYearOperations.closingDay(widget.year);
    if (ledger.acceptsBalance(account, closing)) {
      final typed = parseAmount(_balanceOf(ledger, account.id).text);
      if (typed != null) return typed;
      // A balance being erased no longer counts.
      if (ledger.declaredBalances.containsKey(balanceId(account.id, closing))) return null;
    }
    return ledger.balances.of(account.id).balanceAt(closing);
  }

  Future<void> _save(Ledger ledger, CategoryTree tree) async {
    final l = AppLocalizations.of(context);
    final closing = PriorYearOperations.closingDay(widget.year);
    final totals = <String, int?>{}, balances = <String, int?>{};
    String? invalid;
    int? read(TextEditingController field, String name) {
      if (field.text.trim().isEmpty) return null;
      final cents = parseAmount(field.text);
      if (cents == null) invalid ??= name;
      return cents;
    }

    for (final category in tree.assignable) {
      final cents = read(_totalOf(ledger, tree, category.id), category.name);
      totals[category.id] = cents == null ? null : shownCents(cents, tree.natureOf(category.id));
    }
    for (final account in _accounts(ledger)) {
      if (!ledger.acceptsBalance(account, closing)) continue;
      balances[account.id] = read(_balanceOf(ledger, account.id), account.name);
    }
    if (invalid != null) {
      showMessage(context, l.priorYearInvalidAmount(invalid!));
      return;
    }
    final today = context.read<AppServices>().today();
    final saved = await applyToLedger(
      context,
      (ledger) => ledger.savePriorYear(
        widget.year,
        PriorYearDraft(totals: totals, balances: balances),
        today: today,
      ),
    );
    if (saved && mounted) showMessage(context, l.priorYearSaved('${widget.year}'));
  }

  Future<void> _remove() async {
    final l = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l.priorYearRemoveConfirm('${widget.year}')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l.cancel)),
          TextButton(
            key: const Key('priorYearRemoveConfirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.priorYearRemove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (await applyToLedger(context, (ledger) => ledger.removePriorYear(widget.year)) && mounted) {
      showMessage(context, l.priorYearRemoved('${widget.year}'));
      Navigator.of(context).pop();
    }
  }

  void _push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final ledger = context.watch<LedgerCubit>().state.ledger;
    final year = widget.year;
    final tree = ledger.trees[year];
    if (!ledger.isPriorYear(year) || tree == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l.priorYearTitle('$year'))),
        body: Padding(padding: const EdgeInsets.all(16), child: Text(l.errorUnknownPriorYear)),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(l.priorYearTitle('$year')),
        actions: [
          IconButton(
            key: const Key('priorYearRemove'),
            tooltip: l.priorYearRemove,
            icon: const Icon(Icons.delete_outline),
            onPressed: _remove,
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            key: const Key('priorYearList'),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              ..._result(context, l, ledger, tree),
              const Divider(height: 32),
              ..._sheet(context, l, ledger),
              const SizedBox(height: 16),
              FilledButton(key: const Key('priorYearSave'), onPressed: () => _save(ledger, tree), child: Text(l.save)),
              const Divider(height: 32),
              ..._entries(context, l, ledger),
            ],
          ),
        ),
      ),
    );
  }

  /// The tree of the year, a field per category, the groups added up as
  /// they are typed.
  List<Widget> _result(BuildContext context, AppLocalizations l, Ledger ledger, CategoryTree tree) {
    final theme = Theme.of(context);
    // As shown: a cost is positive.
    int sum(Category category) => tree.canHoldTransactions(category.id)
        ? parseAmount(_totalOf(ledger, tree, category.id).text) ?? 0
        : tree.childrenOf(category.id).fold(0, (total, c) => total + sum(c));
    int natureTotal(CategoryNature nature) =>
        tree.roots.where((root) => root.nature == nature).fold(0, (total, root) => total + sum(root));

    final rows = <Widget>[];
    void visit(Category category, int depth) {
      rows.add(
        tree.canHoldTransactions(category.id)
            ? _AmountField(
                key: ValueKey('priorYearRow-${category.id}'),
                fieldKey: ValueKey('priorYearTotal-${category.id}'),
                label: category.name,
                depth: depth,
                controller: _totalOf(ledger, tree, category.id),
                onChanged: () => setState(() {}),
              )
            : _AmountRow(
                label: category.name,
                depth: depth,
                amount: formatAmount(sum(category)),
                amountKey: ValueKey('priorYearGroup-${category.id}'),
                style: theme.textTheme.titleSmall,
              ),
      );
      for (final child in tree.childrenOf(category.id)) {
        visit(child, depth + 1);
      }
    }

    for (final root in tree.roots) {
      visit(root, 0);
    }
    return [
      Text(l.priorYearResult, style: theme.textTheme.titleMedium),
      Text(l.priorYearResultHint, style: theme.textTheme.bodySmall),
      const SizedBox(height: 8),
      ...rows,
      _AmountRow(
        label: l.priorYearResult,
        amount: formatAmount(
          natureTotal(CategoryNature.income) - natureTotal(CategoryNature.expense),
          explicitPlus: true,
        ),
        amountKey: const Key('priorYearResult'),
        style: theme.textTheme.titleMedium,
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('priorYearCategories'),
          icon: const Icon(Icons.account_tree_outlined),
          label: Text(l.priorYearCategories('${widget.year}')),
          onPressed: () => _push(CategoriesPage(initialYear: widget.year)),
        ),
      ),
    ];
  }

  /// The balance of each account at the end of the year, the open debts and
  /// the wealth they make.
  List<Widget> _sheet(BuildContext context, AppLocalizations l, Ledger ledger) {
    final theme = Theme.of(context);
    final closing = PriorYearOperations.closingDay(widget.year);
    final accounts = _accounts(ledger);
    final debts = ledger.openDebtsAt(closing);
    final wealth = accounts.fold(debts, (total, a) => total + (_closingOf(ledger, a) ?? 0));
    String shown(int? cents) => cents == null ? '–' : formatAmount(cents);
    return [
      Text(l.priorYearBalance(DateField.text(closing)), style: theme.textTheme.titleMedium),
      Text(l.priorYearBalanceHint, style: theme.textTheme.bodySmall),
      const SizedBox(height: 8),
      for (final account in accounts)
        if (ledger.acceptsBalance(account, closing))
          _AmountField(
            key: ValueKey('priorYearAccount-${account.id}'),
            fieldKey: ValueKey('priorYearBalance-${account.id}'),
            label: account.name,
            subtitle: account.archived ? l.accountArchived : null,
            controller: _balanceOf(ledger, account.id),
            // What an earlier balance gives, while this one is not typed.
            hint: shown(_closingOf(ledger, account)),
            onChanged: () => setState(() {}),
          )
        else
          _AmountRow(
            label: account.name,
            subtitle: l.priorYearStatementBalance,
            amount: shown(_closingOf(ledger, account)),
            amountKey: ValueKey('priorYearBalance-${account.id}'),
          ),
      if (debts != 0)
        _AmountRow(label: l.wealthDebts, amount: formatAmount(debts), amountKey: const Key('priorYearDebts')),
      _AmountRow(
        label: l.priorYearWealth,
        amount: formatAmount(wealth),
        amountKey: const Key('priorYearWealth'),
        style: theme.textTheme.titleMedium,
      ),
    ];
  }

  List<Widget> _entries(BuildContext context, AppLocalizations l, Ledger ledger) {
    final theme = Theme.of(context);
    return [
      Text(l.priorYearEntries, style: theme.textTheme.titleMedium),
      Text(l.priorYearEntriesHint('${widget.year}'), style: theme.textTheme.bodySmall),
      for (final t in ledger.priorYearEntries(widget.year))
        ListTile(
          key: ValueKey('priorYearEntry-${t.id}'),
          contentPadding: EdgeInsets.zero,
          title: Text(titleText(l, ledger, t), overflow: TextOverflow.ellipsis),
          subtitle: Text('${DateField.text(t.date)} · ${accountsText(l, ledger, t)}'),
          trailing: Text(formatAmount(t.amount)),
          onTap: () => _push(TransactionDetailPage(transactionId: t.id)),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('priorYearEntryAdd'),
          icon: const Icon(Icons.add),
          label: Text(l.priorYearEntryAdd),
          onPressed: () => _push(EntryFormPage(initialDate: PriorYearOperations.closingDay(widget.year))),
        ),
      ),
    ];
  }
}

const _amountWidth = 140.0;

/// A name and an amount that is computed.
class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.amount,
    required this.amountKey,
    this.subtitle,
    this.depth = 0,
    this.style,
  });

  final String label;
  final String amount;
  final Key amountKey;
  final String? subtitle;
  final int depth;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16.0 * depth, 8, 0, 8),
    child: Row(
      children: [
        Expanded(
          child: _Label(label, subtitle: subtitle, style: style),
        ),
        const SizedBox(width: 12),
        Text(amount, key: amountKey, style: style),
      ],
    ),
  );
}

/// A name and an amount the user types.
class _AmountField extends StatelessWidget {
  const _AmountField({
    super.key,
    required this.fieldKey,
    required this.label,
    required this.controller,
    required this.onChanged,
    this.subtitle,
    this.hint,
    this.depth = 0,
  });

  final Key fieldKey;
  final String label;
  final TextEditingController controller;
  final VoidCallback onChanged;
  final String? subtitle;
  final String? hint;
  final int depth;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16.0 * depth, 4, 0, 4),
    child: Row(
      children: [
        Expanded(child: _Label(label, subtitle: subtitle)),
        const SizedBox(width: 12),
        SizedBox(
          width: _amountWidth,
          child: TextField(
            key: fieldKey,
            controller: controller,
            textAlign: TextAlign.right,
            textInputAction: TextInputAction.next,
            keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
            decoration: InputDecoration(isDense: true, hintText: hint ?? '–'),
            onChanged: (_) => onChanged(),
          ),
        ),
      ],
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.subtitle, this.style});

  final String text;
  final String? subtitle;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(text, style: style, overflow: TextOverflow.ellipsis),
      if (subtitle != null) Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
