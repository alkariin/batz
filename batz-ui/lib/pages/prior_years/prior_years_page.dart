import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../components/date_field.dart';
import '../../domain/ledger/ledger.dart';
import '../../domain/ledger/prior_year.dart';
import '../../domain/views/wealth.dart';
import '../../domain/views/year_view.dart';
import '../../helpers/formats.dart';
import '../../l10n/app_localizations.dart';
import '../../services.dart';
import '../ledger_cubit.dart';
import '../ledger_texts.dart';
import 'prior_year_page.dart';

/// How many years back a prior year can be added.
const _yearsOffered = 40;

/// Plus › « Années précédentes »: the years known by their totals and their
/// balance sheet, the most recent first, and the way to add one.
class PriorYearsPage extends StatelessWidget {
  const PriorYearsPage({super.key});

  Future<void> _add(BuildContext context) async {
    final ledger = context.read<LedgerCubit>().state.ledger;
    final today = context.read<AppServices>().today();
    final year = await showDialog<int>(
      context: context,
      builder: (_) => _AddDialog(
        ledger: ledger,
        years: [
          for (var year = today.year - 1; year >= today.year - _yearsOffered; year--)
            if (!ledger.isPriorYear(year)) year,
        ],
      ),
    );
    if (year == null || !context.mounted) return;
    final added = await applyToLedger(context, (ledger) => ledger.addPriorYear(year, today: today));
    if (!added || !context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PriorYearPage(year: year)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final ledger = context.watch<LedgerCubit>().state.ledger;
    final wealth = ledger.wealth(context.read<AppServices>().today());
    final years = ledger.priorYears.keys.toList()..sort((a, b) => b.compareTo(a));
    return Scaffold(
      appBar: AppBar(title: Text(l.priorYearsTitle)),
      floatingActionButton: FloatingActionButton(
        key: const Key('priorYearAdd'),
        tooltip: l.priorYearAdd,
        onPressed: () => _add(context),
        child: const Icon(Icons.add),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          Padding(padding: const EdgeInsets.all(16), child: Text(l.priorYearsIntro)),
          if (years.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(l.priorYearsNone)),
          for (final year in years)
            ListTile(
              key: ValueKey('priorYear-$year'),
              leading: const Icon(Icons.history),
              title: Text('$year'),
              subtitle: Text(
                l.priorYearSummary(
                  formatAmount(ledger.views.of(year, ViewKind.economic)?.savings.total ?? 0, explicitPlus: true),
                  DateField.text(PriorYearOperations.closingDay(year)),
                  formatAmount(wealth.fortuneAt(PriorYearOperations.closingDay(year))),
                ),
                key: ValueKey('priorYearSummary-$year'),
              ),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PriorYearPage(year: year))),
            ),
        ],
      ),
    );
  }
}

/// Chooses the year to add, the most recent by default, and says what
/// becomes of the transactions it already has.
class _AddDialog extends StatefulWidget {
  const _AddDialog({required this.ledger, required this.years});

  final Ledger ledger;
  final List<int> years;

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  late int? _year = widget.years.firstOrNull;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final count = _year == null ? 0 : widget.ledger.transactionList(year: _year).length;
    return AlertDialog(
      title: Text(l.priorYearAdd),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<int>(
            key: const Key('priorYearPick'),
            initialValue: _year,
            decoration: InputDecoration(labelText: l.priorYearAddYear),
            items: [for (final year in widget.years) DropdownMenuItem(value: year, child: Text('$year'))],
            onChanged: (year) => setState(() => _year = year),
          ),
          if (count > 0) ...[
            const SizedBox(height: 12),
            Text(l.priorYearAddTransactions('$_year', count), key: const Key('priorYearAddTransactions')),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l.cancel)),
        FilledButton(
          key: const Key('priorYearAddConfirm'),
          onPressed: _year == null ? null : () => Navigator.of(context).pop(_year),
          child: Text(l.priorYearAddConfirm),
        ),
      ],
    );
  }
}
