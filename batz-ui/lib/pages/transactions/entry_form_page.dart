import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../components/date_field.dart';
import '../../components/dates_picker.dart';
import '../../domain/calendar_date.dart';
import '../../domain/ids.dart';
import '../../domain/ledger/account.dart';
import '../../domain/ledger/category.dart';
import '../../domain/ledger/ledger.dart';
import '../../domain/ledger/transaction.dart';
import '../../helpers/formats.dart';
import '../../l10n/app_localizations.dart';
import '../ledger_cubit.dart';
import '../ledger_texts.dart';
import '../refunds/refund_target_page.dart';
import 'dates_editor.dart';
import 'split_editor.dart';

/// Records an expense or an income, or modifies [transaction]: in one
/// category, or split between several, each line with its amount and
/// period. A new entry in one category may have several dates: it records
/// one transaction per date.
class EntryFormPage extends StatefulWidget {
  const EntryFormPage({super.key, this.transaction, this.initialDate});

  final LedgerTransaction? transaction;

  /// The date proposed for a new entry; today by default.
  final CalendarDate? initialDate;

  @override
  State<EntryFormPage> createState() => _EntryFormPageState();
}

class _EntryFormPageState extends State<EntryFormPage> {
  late final LedgerTransaction? _existing = widget.transaction;
  late final _amount = TextEditingController(text: _existing == null ? '' : formatAmount(_existing.amount.abs()));
  late final _date = TextEditingController(text: DateField.text(_initialDate));
  late final _description = TextEditingController(text: _existing?.description);
  late final _note = TextEditingController(text: _existing?.note);
  late final _periodStart = TextEditingController(text: DateField.text(_existing?.line?.periodStart ?? _initialDate));
  late final _periodEnd = TextEditingController(text: DateField.text(_existing?.line?.periodEnd ?? _initialDate));

  late String? _accountId = _existing?.accountId;
  late String? _categoryId = _existing?.line?.categoryId;
  late Direction? _direction = _existing == null ? null : (_existing.amount < 0 ? Direction.outflow : Direction.inflow);

  /// The expense line this entry refunds, when attached.
  late String? _refundedLineId = _existing?.line?.refundedLineId;
  late bool _refund = _refundedLineId != null;

  late bool _customPeriod =
      _existing?.line != null &&
      (_existing!.line!.periodStart != _existing.date || _existing.line!.periodEnd != _existing.date);

  /// The lines of a split entry, the main one first; empty while the entry
  /// has one category.
  late final List<SplitLineEdit> _splitLines = _existing != null && _existing.isSplit
      ? SplitLineEdit.of(_existing)
      : [];

  bool get _split => _splitLines.isNotEmpty;

  /// The dates of an entry recorded at several dates, in order; empty while
  /// it has one, that of [_date]. [_date] then holds the last one, whose year
  /// gives the categories offered.
  final List<EntryDateEdit> _dates = [];

  bool get _severalDates => _dates.isNotEmpty;

  /// The line an entry in one category keeps: the one left when a split
  /// entry is brought back to one line.
  late String? _mainLineId = _existing?.line?.id;

  /// The year whose categories are offered: that of the date typed last.
  late int _year = _initialDate.year;

  /// The payment date read last, that split lines over it follow.
  late CalendarDate _paymentDate = _initialDate;

  CalendarDate get _initialDate => _existing?.date ?? widget.initialDate ?? CalendarDate.today();

  @override
  void dispose() {
    for (final c in [_amount, _date, _description, _note, _periodStart, _periodEnd]) {
      c.dispose();
    }
    for (final line in _splitLines) {
      line.dispose();
    }
    for (final date in _dates) {
      date.dispose();
    }
    super.dispose();
  }

  /// Chooses the dates on a calendar. The date typed is one of them, but not
  /// the day proposed by default.
  Future<void> _pickDates() async {
    final typed = DateField.read(_date);
    final picked = await pickDates(
      context,
      selected: _severalDates ? {for (final d in _dates) d.date} : {if (typed != null && typed != _initialDate) typed},
    );
    if (picked != null && mounted) _setDates(picked);
  }

  /// Gives the entry these [dates], those it already has with their amount;
  /// with one date, it is an entry of one transaction again.
  void _setDates(Set<CalendarDate> dates) {
    final before = {for (final d in _dates) d.date: d};
    final edits = [for (final date in dates.toList()..sort()) before.remove(date) ?? EntryDateEdit(date)];
    final removed = before.values.toList();
    if (edits.isNotEmpty) _date.text = DateField.text(edits.last.date);
    if (edits.length == 1) {
      final own = edits.single.amount.text.trim();
      if (own.isNotEmpty) _amount.text = own;
      removed.add(edits.removeLast());
    }
    _dates
      ..clear()
      ..addAll(edits);
    _dateChanged(context.read<LedgerCubit>().state.ledger);
    // Their fields leave the screen with this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final date in removed) {
        date.dispose();
      }
    });
  }

  /// Splits the entry: its category and period become the first line, a
  /// second line starts over the same period.
  void _startSplit() {
    final date = DateField.read(_date) ?? _paymentDate;
    final start = _customPeriod ? DateField.read(_periodStart) ?? date : date;
    final end = _customPeriod ? DateField.read(_periodEnd) ?? start : date;
    final mainId = _mainLineId ??= newId();
    setState(() {
      _splitLines.addAll([
        SplitLineEdit(id: mainId, categoryId: _categoryId, start: start, end: end),
        SplitLineEdit(id: newId(), start: start, end: end),
      ]);
    });
  }

  /// A new line, over the period of the first one.
  void _addLine() {
    final first = _splitLines.first;
    final date = DateField.read(_date) ?? _paymentDate;
    setState(() {
      _splitLines.add(
        SplitLineEdit(id: newId(), start: DateField.read(first.start) ?? date, end: DateField.read(first.end) ?? date),
      );
    });
  }

  /// Removes the line [index]; with one line left, the entry is in one
  /// category again, that line's.
  void _removeLine(int index) {
    final removed = [_splitLines.removeAt(index)];
    if (_splitLines.length == 1) {
      final last = _splitLines.removeLast();
      removed.add(last);
      final date = DateField.read(_date) ?? _paymentDate;
      final start = DateField.read(last.start) ?? date, end = DateField.read(last.end) ?? start;
      _categoryId = last.categoryId;
      _mainLineId = last.id;
      _customPeriod = start != date || end != date;
      _periodStart.text = DateField.text(start);
      _periodEnd.text = DateField.text(end);
    }
    setState(() {});
    // Their fields leave the screen with this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final line in removed) {
        line.dispose();
      }
    });
  }

  /// Accounts that accept a manual expense or income on the date typed last:
  /// a detailed account only in a prior year.
  List<Account> _accounts(Ledger ledger) => [
    for (final a in ledger.sortedAccounts)
      if ((!a.archived || a.id == _existing?.accountId) && ledger.acceptsManualEntry(a, _paymentDate)) a,
  ];

  /// The account chosen, when it accepts an entry on the date typed last.
  String? _accountIn(List<Account> accounts) => accounts.any((a) => a.id == _accountId) ? _accountId : null;

  /// A new payment date: split lines over the previous one follow it. A new
  /// payment year: each category becomes the one of the same name in that
  /// year's tree, if any.
  void _dateChanged(Ledger ledger) {
    final date = DateField.read(_date);
    if (date != null && date != _paymentDate) {
      for (final line in _splitLines) {
        if (DateField.read(line.start) == _paymentDate && DateField.read(line.end) == _paymentDate) {
          line.start.text = DateField.text(date);
          line.end.text = DateField.text(date);
        }
      }
      _paymentDate = date;
    }
    if (date == null || date.year == _year) {
      setState(() {});
      return;
    }
    setState(() {
      _categoryId = ledger.sameCategoryIn(date.year, _categoryId, from: _year);
      for (final line in _splitLines) {
        line.categoryId = ledger.sameCategoryIn(date.year, line.categoryId, from: _year);
      }
      _year = date.year;
    });
  }

  Direction _effectiveDirection(CategoryTree tree) {
    if (_direction != null) return _direction!;
    final category = tree.byId[_split ? _splitLines.first.categoryId : _categoryId];
    return category == null ? Direction.outflow : defaultDirection(tree.natureOf(category.id));
  }

  /// Records one transaction per date, all of them or none: each with the
  /// amount of its date and, in another year, the category of the same name.
  Future<void> _saveDates(Ledger ledger) async {
    final l = AppLocalizations.of(context);
    final common = _commonCents;
    final amounts = [for (final date in _dates) date.cents(common)];
    final categoryIds = {
      for (final year in {for (final date in _dates) date.date.year})
        year: ledger.sameCategoryIn(year, _categoryId, from: _year),
    };
    final category = ledger.treeOrPreview(_year).byId[_categoryId];
    final yearWithout = categoryIds.keys.where((year) => categoryIds[year] == null).firstOrNull;
    final String? problem;
    if (amounts.contains(null)) {
      problem = l.errorAmountInvalid;
    } else if (_accountIn(_accounts(ledger)) == null) {
      problem = l.errorAccountMissing;
    } else if (category == null) {
      problem = l.errorCategoryMissing;
    } else if (yearWithout != null) {
      problem = l.entryDatesNoCategory(category.name, yearWithout);
    } else {
      problem = null;
    }
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    final direction = _effectiveDirection(ledger.treeOrPreview(_year));
    final entries = [
      for (final (i, date) in _dates.indexed)
        (
          id: date.transactionId,
          lineId: date.lineId,
          draft: EntryDraft(
            accountId: _accountId!,
            date: date.date,
            cents: amounts[i]!,
            direction: direction,
            categoryId: categoryIds[date.date.year],
            description: _description.text,
            note: _note.text,
          ),
        ),
    ];
    final saved = await applyToLedger(context, (ledger) => ledger.recordEntries(entries));
    if (!saved || !mounted) return;
    showMessage(context, l.entryDatesSaved(entries.length));
    Navigator.of(context).pop();
  }

  /// The amount typed for the entry, or null when it is not above zero.
  int? get _commonCents {
    final cents = parseAmount(_amount.text);
    return cents == null || cents <= 0 || _amount.text.trim().startsWith('-') ? null : cents;
  }

  Future<void> _save(Ledger ledger) async {
    if (_severalDates) return _saveDates(ledger);
    final l = AppLocalizations.of(context);
    final cents = _commonCents;
    final date = DateField.read(_date);
    final direction = date == null ? Direction.outflow : _effectiveDirection(ledger.treeOrPreview(date.year));
    // Only money that comes in refunds an expense; its period is then its
    // date, its category that of the expense.
    final refund = _refund && direction == Direction.inflow;
    final split = _split && !refund;
    final start = _customPeriod && !refund && !split ? DateField.read(_periodStart) : null;
    final end = _customPeriod && !refund && !split ? DateField.read(_periodEnd) : null;
    final String? problem;
    if (cents == null) {
      problem = l.errorAmountInvalid;
    } else if (date == null || (_customPeriod && !refund && !split && (start == null || end == null))) {
      problem = l.errorDateInvalid;
    } else if (_accountIn(_accounts(ledger)) == null) {
      problem = l.errorAccountMissing;
    } else if (refund && _refundedLineId == null) {
      problem = l.refundExpenseMissing;
    } else if (!refund && !split && _categoryId == null) {
      problem = l.errorCategoryMissing;
    } else {
      problem = null;
    }
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    var lines = const <LineDraft>[];
    if (split) {
      final drafts = splitDrafts(context, _splitLines, cents!);
      if (drafts == null) return;
      lines = drafts;
    } else if (!refund && (_existing?.isSplit ?? false)) {
      // A split entry brought back to one category keeps the line left.
      lines = [
        LineDraft(id: _mainLineId!, categoryId: _categoryId!, cents: cents!, periodStart: start, periodEnd: end),
      ];
    }
    final draft = EntryDraft(
      accountId: _accountId!,
      date: date!,
      cents: cents!,
      direction: direction,
      categoryId: _categoryId,
      description: _description.text,
      note: _note.text,
      periodStart: start,
      periodEnd: end,
      refundedLineId: refund ? _refundedLineId : null,
      lines: lines,
    );
    final existing = _existing;
    final saved = await applyToLedger(
      context,
      (ledger) =>
          existing == null ? ledger.recordEntry(newId(), newId(), draft) : ledger.updateEntry(existing.id, draft),
    );
    if (saved && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final ledger = context.watch<LedgerCubit>().state.ledger;
    final accounts = _accounts(ledger);
    if (_accountId == null && accounts.length == 1) _accountId = accounts.single.id;
    final tree = ledger.treeOrPreview(_year);
    final categories = tree.assignable;
    final categoryId = categories.any((c) => c.id == _categoryId) ? _categoryId : null;
    final direction = _effectiveDirection(tree);
    final refund = _refund && direction == Direction.inflow && !_severalDates;

    return Scaffold(
      appBar: AppBar(title: Text(_existing == null ? l.entryNewTitle : l.entryEditTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (accounts.isEmpty) _Notice(l.entryNoAccount),
          if (categories.isEmpty) _Notice(l.entryNoCategory(_year)),
          TextField(
            key: const Key('amount'),
            controller: _amount,
            autofocus: _existing == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: l.fieldAmount, suffixText: 'CHF'),
            // The first line of a split takes the rest.
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          SegmentedButton<Direction>(
            key: const Key('direction'),
            segments: [
              ButtonSegment(
                value: Direction.outflow,
                label: Text(l.directionOutflow),
                icon: const Icon(Icons.south_east),
              ),
              ButtonSegment(
                value: Direction.inflow,
                label: Text(l.directionInflow),
                icon: const Icon(Icons.north_west),
              ),
            ],
            selected: {direction},
            onSelectionChanged: (s) => setState(() => _direction = s.single),
          ),
          const SizedBox(height: 12),
          if (_severalDates)
            DatesEditor(
              dates: _dates,
              commonCents: _commonCents,
              onChanged: () => setState(() {}),
              onPick: _pickDates,
              onRemove: (removed) => _setDates({
                for (final d in _dates)
                  if (d != removed) d.date,
              }),
            )
          else ...[
            DateField(
              fieldKey: const Key('date'),
              controller: _date,
              label: l.fieldDate,
              onChanged: () => _dateChanged(ledger),
            ),
            // A split, a period or a refund belongs to one payment.
            if (_existing == null && !_split && !_customPeriod && !refund)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('severalDates'),
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(l.entrySeveralDates),
                  onPressed: _pickDates,
                ),
              ),
          ],
          if (ledger.isPriorYear(_year))
            _Notice(l.entryPriorYear('$_year'), key: const Key('entryPriorYear'))
          // A past year never used so far: most likely before batz.
          else if (_existing == null && _year < CalendarDate.today().year && !ledger.trees.containsKey(_year))
            _Notice(l.entryPastYear('$_year'), key: const Key('entryPastYear')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('account-${accounts.length}'),
            initialValue: _accountIn(accounts),
            isExpanded: true,
            decoration: InputDecoration(labelText: l.fieldAccount),
            items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
            onChanged: (id) => setState(() => _accountId = id),
          ),
          if (direction == Direction.inflow && !_severalDates) ...[
            SwitchListTile(
              key: const Key('entryRefund'),
              contentPadding: EdgeInsets.zero,
              title: Text(l.entryRefund),
              subtitle: Text(l.refundHint),
              value: _refund,
              onChanged: (value) => setState(() => _refund = value),
            ),
            if (_refund) ...[
              if (ledger.linesById[_refundedLineId] case final expense?)
                expenseTile(context, ledger, expense, key: const Key('entryExpense'))
              else
                ListTile(contentPadding: EdgeInsets.zero, title: Text(l.refundExpenseMissing)),
              OutlinedButton.icon(
                key: const Key('entryPickExpense'),
                icon: const Icon(Icons.search),
                label: Text(l.refundPick),
                onPressed: () async {
                  final lineId = await Navigator.of(context).push(
                    MaterialPageRoute<String>(builder: (_) => RefundTargetPage(excludeTransactionId: _existing?.id)),
                  );
                  if (lineId != null && mounted) setState(() => _refundedLineId = lineId);
                },
              ),
            ],
          ],
          const SizedBox(height: 12),
          if (!refund && _split)
            SplitEditor(
              lines: _splitLines,
              tree: tree,
              totalCents: parseAmount(_amount.text),
              onChanged: () => setState(() {}),
              onAdd: _addLine,
              onRemove: _removeLine,
            )
          else if (!refund) ...[
            DropdownButtonFormField<String>(
              key: ValueKey('category-$_year-$categoryId'),
              initialValue: categoryId,
              isExpanded: true,
              decoration: InputDecoration(labelText: l.fieldCategory),
              items: [
                for (final c in categories)
                  DropdownMenuItem(
                    value: c.id,
                    child: Text('${c.name} · ${natureText(l, tree.natureOf(c.id))}', overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) => setState(() => _categoryId = id),
            ),
            if (!_severalDates)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('split'),
                  icon: const Icon(Icons.call_split),
                  label: Text(l.splitAction),
                  onPressed: categories.isEmpty ? null : _startSplit,
                ),
              ),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const Key('description'),
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: l.fieldDescription),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            maxLines: null,
            decoration: InputDecoration(labelText: l.fieldNote),
          ),
          if (!refund && !_split && !_severalDates)
            SwitchListTile(
              key: const Key('customPeriod'),
              contentPadding: EdgeInsets.zero,
              title: Text(l.periodCustom),
              subtitle: Text(l.periodCustomHint),
              value: _customPeriod,
              onChanged: (value) => setState(() {
                _customPeriod = value;
                if (value) {
                  // Starts from the payment date typed so far.
                  final date = DateField.read(_date);
                  if (date != null && _existing == null) {
                    _periodStart.text = DateField.text(date);
                    _periodEnd.text = DateField.text(date);
                  }
                }
              }),
            ),
          if (_customPeriod && !refund && !_split && !_severalDates) ...[
            DateField(fieldKey: const Key('periodStart'), controller: _periodStart, label: l.periodStart),
            const SizedBox(height: 12),
            DateField(fieldKey: const Key('periodEnd'), controller: _periodEnd, label: l.periodEnd),
          ],
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('save'),
            onPressed: () => _save(ledger),
            child: Text(_severalDates ? l.entryDatesSave(_dates.length) : l.save),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(text, style: TextStyle(color: colors.onSecondaryContainer)),
      ),
    );
  }
}
