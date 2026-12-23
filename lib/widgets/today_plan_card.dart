import 'package:flutter/material.dart';
import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/data/models/planned_meal.dart';
import 'package:calorize/screens/weekly_plan_screen.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/utils/meal_plan.dart';
import 'package:calorize/widgets/food_edit_sheet.dart';
import 'package:calorize/widgets/section_card.dart';

/// Today's planned meals, each loggable in one tap.
class TodayPlanCard extends StatefulWidget {
  final List<PlannedMeal> meals;
  final List<FoodLog> todayLogs;

  const TodayPlanCard({super.key, required this.meals, required this.todayLogs});

  @override
  State<TodayPlanCard> createState() => _TodayPlanCardState();
}

class _TodayPlanCardState extends State<TodayPlanCard> {
  // Meals being saved, so a double tap cannot log one twice.
  final _saving = <int>{};

  Future<void> _log(PlannedMeal meal) async {
    if (!_saving.add(meal.id)) return;
    setState(() {});
    try {
      await DatabaseService().logPlannedMeal(meal);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text('Logged ${meal.name}, ${meal.calories} kcal'),
            behavior: SnackBarBehavior.floating,
          ));
      }
    } finally {
      _saving.remove(meal.id);
      if (mounted) setState(() {});
    }
  }

  /// Opens the logger, filled in from the plan or from what was logged.
  void _openLogger(FoodLog log) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FoodEditSheet(initialLog: log),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    void open() => WeeklyPlanScreen.open(context);

    if (widget.meals.isEmpty) {
      return SectionCard(
        children: [
          SettingsRow(
            icon: Icons.calendar_month_outlined,
            label: 'Weekly plan',
            onTap: open,
          ),
        ],
      );
    }

    final logged = {for (final log in widget.todayLogs) log.plannedMealId: log};
    return SectionCard(
      title: "Today's plan",
      action: TextButton(onPressed: open, child: const Text('Edit')),
      children: [
        for (final meal in widget.meals)
          PlannedMealTile(
            meal: meal,
            onTap: () => _openLogger(logged[meal.id] ?? meal.toFoodLog(DateTime.now())),
            trailing: logged.containsKey(meal.id)
                ? SizedBox.square(
                    dimension: 48,
                    child: Icon(Icons.check_circle, color: scheme.primary, semanticLabel: 'Logged'),
                  )
                : IconButton(
                    onPressed: _saving.contains(meal.id) ? null : () => _log(meal),
                    tooltip: 'Log ${meal.name}',
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
          ),
      ],
    );
  }
}
