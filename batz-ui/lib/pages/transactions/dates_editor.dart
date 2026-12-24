import 'package:flutter/material.dart';

import '../../components/date_field.dart';
import '../../domain/calendar_date.dart';
import '../../domain/ids.dart';
import '../../helpers/formats.dart';
import '../../l10n/app_localizations.dart';

/// One date of an entry recorded at several dates, as it is being typed:
/// the identifiers of the transaction it becomes, and its own amount, empty
/// when it is that of the entry.
class EntryDateEdit {
  EntryDateEdit(this.date);

  final CalendarDate date;
  final String transactionId = newId();
  final String lineId = newId();
  final amount = TextEditingController();

  /// The amount of this date, [common] when it has none of its own; null
  /// when it cannot be read or is not above zero.
  int? cents(int? common) {
    final text = amount.text.trim();
    if (text.isEmpty) return common;
    final cents = parseAmount(text);
    return cents == null || cents <= 0 || text.startsWith('-') ? null : cents;
  }

  void dispose() => amount.dispose();
}

/// The dates of an entry recorded at several dates, one transaction each:
/// for each, the amount when it differs from [commonCents], the one of the
/// entry. Removing down to one date is the parent's to handle ([onRemove]).
class DatesEditor extends StatelessWidget {
  const DatesEditor({
    super.key,
    required this.dates,
    required this.commonCents,
    required this.onChanged,
    required this.onPick,
    required this.onRemove,
  });

  final List<EntryDateEdit> dates;
  final int? commonCents;
  final VoidCallback onChanged;

  /// Opens the calendar again.
  final VoidCallback onPick;
  final void Function(EntryDateEdit date) onRemove;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final amounts = [for (final date in dates) date.cents(commonCents)];
    final total = amounts.contains(null) ? null : amounts.fold(0, (sum, cents) => sum + cents!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.entryDatesTitle, style: theme.textTheme.titleSmall),
        Text(l.entryDatesHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        for (final date in dates)
          Row(
            key: ValueKey('entryDate-${date.date.encode()}'),
            children: [
              Expanded(child: Text(DateField.text(date.date), style: theme.textTheme.bodyLarge)),
              SizedBox(
                width: 110,
                child: TextField(
                  key: ValueKey('entryDateAmount-${date.date.encode()}'),
                  controller: date.amount,
                  textAlign: TextAlign.end,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: commonCents == null ? l.fieldAmount : formatAmount(commonCents!),
                  ),
                  onChanged: (_) => onChanged(),
                ),
              ),
              IconButton(
                key: ValueKey('entryDateRemove-${date.date.encode()}'),
                tooltip: l.entryDateRemove,
                icon: const Icon(Icons.close),
                onPressed: () => onRemove(date),
              ),
            ],
          ),
        const SizedBox(height: 4),
        Row(
          children: [
            TextButton.icon(
              key: const Key('entryDatesPick'),
              icon: const Icon(Icons.edit_calendar_outlined),
              label: Text(l.entryDatesEdit),
              onPressed: onPick,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l.entryDatesTotal(total == null ? '—' : formatAmount(total)),
                key: const Key('entryDatesTotal'),
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
