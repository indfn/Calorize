import 'package:flutter/material.dart';
import 'package:calorize/utils/meal_plan.dart';
import 'package:calorize/widgets/section_card.dart';

/// Asks which other days should become the same as [fromDay].
Future<Set<int>?> showDayPicker(BuildContext context, {required String title, required int fromDay}) {
  return showModalBottomSheet<Set<int>>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _DayPickerSheet(title: title, fromDay: fromDay),
  );
}

class _DayPickerSheet extends StatefulWidget {
  final String title;
  final int fromDay;
  const _DayPickerSheet({required this.title, required this.fromDay});

  @override
  State<_DayPickerSheet> createState() => _DayPickerSheetState();
}

class _DayPickerSheetState extends State<_DayPickerSheet> {
  Set<int> _days = {};

  void _select(Iterable<int> days) => setState(() => _days = days.toSet()..remove(widget.fromDay));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            Text(widget.title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(label: const Text('Weekdays'), onPressed: () => _select([1, 2, 3, 4, 5])),
                ActionChip(label: const Text('Weekend'), onPressed: () => _select([6, 7])),
                ActionChip(label: const Text('Every day'), onPressed: () => _select([1, 2, 3, 4, 5, 6, 7])),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (var day = 1; day <= 7; day++)
                  if (day != widget.fromDay)
                    FilterChip(
                      label: Text(dayNames[day - 1].substring(0, 3)),
                      tooltip: dayNames[day - 1],
                      selected: _days.contains(day),
                      onSelected: (on) => setState(() => on ? _days.add(day) : _days.remove(day)),
                    ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _days.isEmpty ? null : () => Navigator.pop(context, _days),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              child: Text(_days.isEmpty ? 'Choose days' : 'Replace ${_days.length} ${_days.length == 1 ? 'day' : 'days'}'),
            ),
          ],
        ),
      ),
    );
  }
}
