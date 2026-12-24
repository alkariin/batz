import 'package:flutter/material.dart';

import '../domain/calendar_date.dart';
import '../helpers/formats.dart';
import '../l10n/app_localizations.dart';

/// Asks for several dates, checked one by one on a calendar that stays open
/// from month to month, starting from those [selected]. Returns null when
/// the user cancels.
Future<Set<CalendarDate>?> pickDates(BuildContext context, {Set<CalendarDate> selected = const {}}) =>
    showDialog<Set<CalendarDate>>(
      context: context,
      builder: (_) => _DatesDialog(selected: selected),
    );

class _DatesDialog extends StatefulWidget {
  const _DatesDialog({required this.selected});

  final Set<CalendarDate> selected;

  @override
  State<_DatesDialog> createState() => _DatesDialogState();
}

class _DatesDialogState extends State<_DatesDialog> {
  static const _firstYear = 2000, _lastYear = 2100;

  /// Rows enough for any month, so that the calendar keeps its height.
  static const _weeks = 6;

  final _today = CalendarDate.today();
  late final _selected = {...widget.selected};

  /// The first day of the month shown: at first, that of the last date.
  late CalendarDate _month = () {
    final last = _selected.fold<CalendarDate?>(null, (a, b) => a == null || b.isAfter(a) ? b : a) ?? _today;
    return CalendarDate(last.year, last.month, 1);
  }();

  CalendarDate? _monthAt(int offset) {
    final months = _month.year * 12 + _month.month - 1 + offset;
    final year = months ~/ 12;
    return year < _firstYear || year > _lastYear ? null : CalendarDate(year, months % 12 + 1, 1);
  }

  Widget _arrow(String key, IconData icon, String tooltip, int offset) {
    final month = _monthAt(offset);
    return IconButton(
      key: Key(key),
      icon: Icon(icon),
      tooltip: tooltip,
      onPressed: month == null ? null : () => setState(() => _month = month),
    );
  }

  Widget _day(BuildContext context, int day) {
    final colors = Theme.of(context).colorScheme;
    final date = CalendarDate(_month.year, _month.month, day);
    final selected = _selected.contains(date);
    return Semantics(
      button: true,
      selected: selected,
      label: formatDate(date.toDateTime()),
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey('day-${date.encode()}'),
        radius: 22,
        onTap: () => setState(() => selected ? _selected.remove(date) : _selected.add(date)),
        child: Container(
          margin: const EdgeInsets.all(2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? colors.primary : null,
            border: date == _today ? Border.all(color: colors.primary) : null,
          ),
          child: Text('$day', style: selected ? TextStyle(color: colors.onPrimary) : null),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final material = MaterialLocalizations.of(context);
    final firstWeekday = material.firstDayOfWeekIndex;
    // The cells before the first of the month: `weekday` counts from Monday
    // (1) to Sunday (7), the localizations from Sunday (0).
    final before = (_month.toDateTime().weekday - firstWeekday) % 7;
    final days = CalendarDate.daysInMonth(_month.year, _month.month);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _arrow('previousMonth', Icons.chevron_left, material.previousMonthTooltip, -1),
                Expanded(
                  child: Text(
                    material.formatMonthYear(_month.toDateTime()),
                    key: const Key('shownMonth'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                _arrow('nextMonth', Icons.chevron_right, material.nextMonthTooltip, 1),
              ],
            ),
            Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Text(
                      material.narrowWeekdays[(firstWeekday + i) % 7],
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            for (var week = 0; week < _weeks; week++)
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    for (var i = week * 7 - before + 1; i <= week * 7 - before + 7; i++)
                      Expanded(child: i < 1 || i > days ? const SizedBox() : _day(context, i)),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Text(l.datesPicked(_selected.length), key: const Key('datesPicked')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l.cancel)),
        FilledButton(
          key: const Key('datesConfirm'),
          onPressed: () => Navigator.of(context).pop(_selected),
          child: Text(l.confirm),
        ),
      ],
    );
  }
}
