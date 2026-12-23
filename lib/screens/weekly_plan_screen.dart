import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:calorize/data/models/macro_goal.dart';
import 'package:calorize/data/models/planned_meal.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/services/notification_service.dart';
import 'package:calorize/theme/app_theme.dart';
import 'package:calorize/utils/macro_split.dart';
import 'package:calorize/utils/meal_plan.dart';
import 'package:calorize/widgets/day_goal_sheet.dart';
import 'package:calorize/widgets/day_picker_sheet.dart';
import 'package:calorize/widgets/planned_meal_sheet.dart';
import 'package:calorize/widgets/section_card.dart';

/// Daily targets and the meal plan for a repeating week. The two are
/// independent: a day can have its own target with no meals planned.
class WeeklyPlanScreen extends StatefulWidget {
  const WeeklyPlanScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const WeeklyPlanScreen()),
      );

  @override
  State<WeeklyPlanScreen> createState() => _WeeklyPlanScreenState();
}

class _WeeklyPlanScreenState extends State<WeeklyPlanScreen> {
  static const _step = 50;

  final _db = DatabaseService();
  UserProfile? _profile;
  List<PlannedMeal> _plan = [];
  int _day = DateTime.now().weekday;
  bool _mealsChanged = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    // Reminders follow meal times, so refresh them once editing is over.
    final profile = _profile;
    if (_mealsChanged && profile != null && profile.notificationsEnabled) {
      NotificationService()
          .scheduleDailyNotifications(profile)
          .catchError((Object e) => debugPrint('Failed to update reminders: $e'));
    }
    super.dispose();
  }

  Future<void> _load() async {
    final profile = await _db.getUserProfile();
    final plan = await _db.getMealPlan();
    if (mounted) {
      setState(() {
        _profile = profile;
        _plan = plan;
      });
    }
  }

  Future<void> _reloadMeals() async {
    _mealsChanged = true;
    final plan = await _db.getMealPlan();
    if (mounted) setState(() => _plan = plan);
  }

  String get _dayName => dayNames[_day - 1];

  // Targets

  void _setGoals(Iterable<int> days, MacroGoal? goal) {
    // Update the screen right away; the database write follows.
    setState(() => _profile!.setDayGoals(days, goal));
    _db.setDayGoals(days, goal);
  }

  void _setCalories(int calories) {
    final clamped = calories.clamp(minDayCalories, maxDayCalories);
    _setGoals([_day], MacroSplit.ofDay(_profile!, _day).toGoal(clamped));
  }

  Future<void> _editGoal() async {
    final goal = await DayGoalSheet.show(
      context,
      dayName: _dayName,
      calories: _profile!.getTdeeGoalForDay(_day),
      split: MacroSplit.ofDay(_profile!, _day),
    );
    if (goal != null && mounted) _setGoals([_day], goal);
  }

  /// Gives other days this day's target, and its meals if it has any.
  Future<void> _repeatDay() async {
    final days = await showDayPicker(context, title: 'Repeat $_dayName on', fromDay: _day);
    if (days == null || !mounted) return;
    final profile = _profile!;
    _setGoals(
      days,
      profile.hasCustomGoal(_day)
          ? MacroSplit.ofDay(profile, _day).toGoal(profile.getTdeeGoalForDay(_day))
          : null,
    );
    final meals = _plan.forDay(_day);
    if (meals.isEmpty) return;
    await _db.replaceDayMeals(days, meals);
    await _reloadMeals();
  }

  // Meals

  Future<void> _addMeal() async {
    final meals = _plan.forDay(_day);
    // Start a few hours after the last planned meal.
    final minute = meals.isEmpty ? 8 * 60 : (meals.last.minuteOfDay + 180).clamp(0, 23 * 60);
    final meal = PlannedMeal()
      ..dayOfWeek = _day
      ..minuteOfDay = minute
      ..name = switch (minute) { < 11 * 60 => 'Breakfast', < 15 * 60 => 'Lunch', < 18 * 60 => 'Snack', _ => 'Dinner' }
      ..calories = 0;
    if (await PlannedMealSheet.show(context, meal, isNew: true)) await _reloadMeals();
  }

  Future<void> _editMeal(PlannedMeal meal) async {
    if (await PlannedMealSheet.show(context, meal)) await _reloadMeals();
  }

  Future<void> _removeMeal(PlannedMeal meal) async {
    setState(() => _plan = _plan.where((m) => m.id != meal.id).toList());
    await _db.deletePlannedMeal(meal.id);
    _mealsChanged = true;
    if (!mounted) return;
    _announce(
      'Removed ${meal.name}',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          await _db.savePlannedMeal(meal);
          await _reloadMeals();
        },
      ),
    );
  }

  Future<void> _applyTemplate(MealTemplate template) async {
    final goal = MacroSplit.ofDay(_profile!, _day).toGoal(_profile!.getTdeeGoalForDay(_day));
    await _db.replaceDayMeals([_day], template.build(_day, goal));
    await _reloadMeals();
  }

  Future<void> _confirm(String title, String message, String action, VoidCallback onConfirmed) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    if (confirmed == true && mounted) onConfirmed();
  }

  void _announce(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        action: action,
        persist: false,
        behavior: SnackBarBehavior.floating,
      ));
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Weekly plan'),
        actions: [
          PopupMenuButton<VoidCallback>(
            tooltip: 'More options',
            enabled: profile != null,
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(value: _repeatDay, child: Text('Repeat $_dayName')),
              PopupMenuItem(
                enabled: profile?.weeklyGoals?.isNotEmpty ?? false,
                value: () => _confirm(
                  'Reset all targets?',
                  'Every day goes back to your default of ${profile!.tdeeGoal ?? 2000} kcal. Planned meals stay.',
                  'Reset',
                  () => _setGoals([1, 2, 3, 4, 5, 6, 7], null),
                ),
                child: const Text('Reset all targets'),
              ),
              PopupMenuItem(
                enabled: _plan.isNotEmpty,
                value: () => _confirm(
                  'Clear the meal plan?',
                  'This removes all ${_plan.length} planned meals. Your targets and diary stay.',
                  'Clear',
                  () async {
                    await _db.replaceDayMeals([1, 2, 3, 4, 5, 6, 7], const []);
                    await _reloadMeals();
                  },
                ),
                child: const Text('Clear meal plan'),
              ),
            ],
          ),
        ],
      ),
      body: profile == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.viewPaddingOf(context).bottom + 32),
              children: [
                _WeekStrip(
                  goals: [for (var day = 1; day <= 7; day++) profile.getTdeeGoalForDay(day)],
                  selected: _day,
                  onSelected: (day) => setState(() => _day = day),
                ),
                const SizedBox(height: 20),
                _buildTarget(profile),
                const SizedBox(height: 24),
                _buildMeals(profile),
              ],
            ),
    );
  }

  Widget _buildTarget(UserProfile profile) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final calories = profile.getTdeeGoalForDay(_day);
    final isCustom = profile.hasCustomGoal(_day);

    return SectionCard(
      title: _dayName,
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            IconButton.filledTonal(
              onPressed: calories > minDayCalories ? () => _setCalories(calories - _step) : null,
              tooltip: '$_step kcal less',
              iconSize: 24,
              constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
              icon: const Icon(Icons.remove),
            ),
            Expanded(
              child: Semantics(
                button: true,
                label: '$_dayName target, $calories kilocalories. Tap to edit',
                excludeSemantics: true,
                onTap: _editGoal,
                child: InkWell(
                  onTap: _editGoal,
                  borderRadius: BorderRadius.circular(16),
                  child: Column(
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$calories',
                          style: theme.textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Text('kcal', style: muted),
                    ],
                  ),
                ),
              ),
            ),
            IconButton.filledTonal(
              onPressed: calories < maxDayCalories ? () => _setCalories(calories + _step) : null,
              tooltip: '$_step kcal more',
              iconSize: 24,
              constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _MacroBar(
          protein: profile.getProteinGoalForDay(_day),
          carbs: profile.getCarbsGoalForDay(_day),
          fat: profile.getFatGoalForDay(_day),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          children: [
            TextButton.icon(
              onPressed: _editGoal,
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Edit'),
            ),
            if (isCustom)
              TextButton.icon(
                onPressed: () => _setGoals([_day], null),
                icon: const Icon(Icons.restart_alt, size: 18),
                label: const Text('Reset'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildMeals(UserProfile profile) {
    final theme = Theme.of(context);
    final meals = _plan.forDay(_day);
    final goal = profile.getTdeeGoalForDay(_day);

    return SectionCard(
      title: 'Meals',
      action: meals.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '${meals.totalCalories} / $goal',
                semanticsLabel: '${meals.totalCalories} of $goal kilocalories planned',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: meals.totalCalories > goal
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
      children: [
        if (meals.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Wrap(
              spacing: 8,
              children: [
                for (final template in mealTemplates)
                  ActionChip(label: Text(template.name), onPressed: () => _applyTemplate(template)),
              ],
            ),
          ),
        for (final meal in meals)
          Dismissible(
            key: ValueKey(meal.id),
            direction: DismissDirection.endToStart,
            onDismissed: (_) => _removeMeal(meal),
            background: Container(
              color: theme.colorScheme.error,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              child: Icon(Icons.delete_outline, color: theme.colorScheme.onError),
            ),
            child: PlannedMealTile(meal: meal, onTap: () => _editMeal(meal)),
          ),
        SettingsRow(icon: Icons.add, label: 'Add meal', onTap: _addMeal, trailing: const SizedBox.shrink()),
      ],
    );
  }
}

/// A planned meal with its time on the left.
class PlannedMealTile extends StatelessWidget {
  final PlannedMeal meal;
  final VoidCallback? onTap;
  final Widget? trailing;

  const PlannedMealTile({super.key, required this.meal, this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final time = TimeOfDay(hour: meal.minuteOfDay ~/ 60, minute: meal.minuteOfDay % 60);
    final hasFoods = meal.foods?.isNotEmpty ?? false;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 68,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  time.format(context),
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(meal.name, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                  if (hasFoods)
                    Text(
                    meal.foods!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${meal.calories}',
              semanticsLabel: '${meal.calories} kilocalories',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (trailing != null)
              trailing!
            else
              Icon(Icons.chevron_right, size: 20, color: theme.colorScheme.outline),
          ],
        ),
      ),
    );
  }
}

/// Seven tappable days whose bars show how the targets compare.
class _WeekStrip extends StatelessWidget {
  final List<int> goals;
  final int selected;
  final ValueChanged<int> onSelected;

  const _WeekStrip({required this.goals, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final highest = goals.reduce((a, b) => a > b ? a : b);

    return SectionCard(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      children: [
        Row(
          children: [
            for (final (index, goal) in goals.indexed)
              Expanded(child: _day(context, index + 1, goal, highest)),
          ],
        ),
      ],
    );
  }

  Widget _day(BuildContext context, int day, int goal, int highest) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isSelected = day == selected;
    final isToday = day == DateTime.now().weekday;
    final foreground = isSelected ? scheme.onPrimary : scheme.onSurface;

    return Semantics(
      button: true,
      selected: isSelected,
      label: '${dayNames[day - 1]}${isToday ? ', today' : ''}, $goal kilocalories',
      excludeSemantics: true,
      onTap: () => onSelected(day),
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onSelected(day);
        },
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? scheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  dayNames[day - 1].substring(0, 3),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: foreground,
                    fontWeight: isToday || isSelected ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 56,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 10,
                    height: highest == 0 ? 0 : 56 * goal / highest,
                    decoration: BoxDecoration(
                      color: isSelected ? scheme.onPrimary : scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('$goal', style: theme.textTheme.labelMedium?.copyWith(color: foreground)),
              ),
              const SizedBox(height: 4),
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isToday ? foreground : Colors.transparent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MacroBar extends StatelessWidget {
  final double protein;
  final double carbs;
  final double fat;

  const _MacroBar({required this.protein, required this.carbs, required this.fat});

  @override
  Widget build(BuildContext context) {
    final macros = [
      ('Protein', protein, protein * 4, MacroColors.protein),
      ('Carbs', carbs, carbs * 4, MacroColors.carbs),
      ('Fat', fat, fat * 9, MacroColors.fat),
    ];
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: [
        ExcludeSemantics(
          child: Row(
            spacing: 3,
            children: [
              for (final (_, _, calories, color) in macros)
                if (calories >= 1)
                  Expanded(
                    flex: calories.round(),
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final (label, grams, _, color) in macros)
              Expanded(
                child: MergeSemantics(
                  child: Column(
                    children: [
                      Text(
                        '${grams.round()} g',
                        style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 5,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                          ),
                          Flexible(child: Text(label, style: textTheme.bodySmall)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
