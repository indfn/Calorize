import 'package:flutter/material.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/theme/app_theme.dart';
import 'package:calorize/utils/macro_calculator.dart';
import 'package:calorize/utils/macro_split.dart';
import 'package:calorize/utils/meal_plan.dart';
import 'package:calorize/widgets/day_goal_sheet.dart';
import 'package:calorize/widgets/macro_preset_sheet.dart';
import 'package:calorize/widgets/section_card.dart';

/// Points out that the person's details now give a different target.
void offerRecalculation(
  BuildContext context,
  UserProfile profile, {
  required Future<void> Function() onSaved,
}) {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final target = MacroCalculator.targetFor(profile);
  final current = profile.tdeeGoal;
  // Day-to-day weight changes move the target by a few kcal, not worth asking.
  if (target == null || (current != null && (target - current).abs() < 20)) return;

  final navigator = Navigator.of(context);
  messenger.showSnackBar(
    SnackBar(
      content: Text('New target: $target kcal'),
      duration: const Duration(seconds: 6),
      persist: false,
      action: SnackBarAction(
        label: 'Review',
        onPressed: () async {
          if (navigator.mounted && await RecalculateSheet.show(navigator.context)) await onSaved();
        },
      ),
    ),
  );
}

typedef _Diet = ({String name, MacroSplit split});

/// Works out calories from the person's details, then saves them with a diet
/// split to the chosen days.
class RecalculateSheet extends StatefulWidget {
  final UserProfile profile;
  final int calories;
  final List<_Diet> diets;

  const RecalculateSheet._({required this.profile, required this.calories, required this.diets});

  /// Returns whether new targets were saved.
  static Future<bool> show(BuildContext context) async {
    final profile = await DatabaseService().getUserProfile();
    final presets = await loadCustomMacroPresets();
    if (!context.mounted) return false;

    final calories = profile == null ? null : MacroCalculator.targetFor(profile);
    if (profile == null || calories == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Complete your profile first')),
      );
      return false;
    }
    final diets = [
      for (final name in MacroCalculator.diets) (name: name, split: MacroSplit.ofDiet(name)),
      for (final preset in presets) (name: '${preset['name'] ?? 'Preset'}', split: MacroSplit.ofPreset(preset)),
    ];
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => RecalculateSheet._(profile: profile, calories: calories, diets: diets),
    );
    return saved ?? false;
  }

  @override
  State<RecalculateSheet> createState() => _RecalculateSheetState();
}

class _RecalculateSheetState extends State<RecalculateSheet> {
  late MacroSplit _split = widget.profile.defaultSplit;

  /// Index into the listed diets, or -1 for a split of the person's own.
  late int _diet = _currentDiet();

  late final Set<int> _days = _daysOnDefault();
  bool _isSaving = false;

  int _currentDiet() {
    final diets = widget.diets;
    final named = diets.indexWhere((d) => d.split == _split && d.name == widget.profile.dietPreference);
    return named >= 0 ? named : diets.indexWhere((d) => d.split == _split);
  }

  /// Days with a target of their own start unselected, so saving keeps them.
  Set<int> _daysOnDefault() {
    final days = {for (var day = 1; day <= 7; day++) if (!widget.profile.hasCustomGoal(day)) day};
    return days.isEmpty ? {1, 2, 3, 4, 5, 6, 7} : days;
  }

  Future<void> _save() async {
    setState(() => _isSaving = true);
    try {
      await DatabaseService().applyTargets(
        _days,
        _split.toGoal(widget.calories),
        diet: _diet < 0 ? 'Custom' : widget.diets[_diet].name,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Failed to save targets: $e');
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final goal = _split.toGoal(widget.calories);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewPaddingOf(context).bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          Text(
            '${widget.calories} kcal',
            style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          if (_diet >= 0)
            Row(
              children: [
                _macro('Protein', goal.proteinGoal!, MacroColors.protein),
                _macro('Carbs', goal.carbsGoal!, MacroColors.carbs),
                _macro('Fat', goal.fatGoal!, MacroColors.fat),
              ],
            )
          else ...[
            MacroSlider(
              label: 'Protein',
              color: MacroColors.protein,
              percent: _split.protein,
              grams: goal.proteinGoal!,
              onChanged: (value) => setState(() => _split = _split.withProtein(value)),
            ),
            MacroSlider(
              label: 'Carbs',
              color: MacroColors.carbs,
              percent: _split.carbs,
              grams: goal.carbsGoal!,
              onChanged: (value) => setState(() => _split = _split.withCarbs(value)),
            ),
            MacroSlider(
              label: 'Fat',
              color: MacroColors.fat,
              percent: _split.fat,
              grams: goal.fatGoal!,
              onChanged: (value) => setState(() => _split = _split.withFat(value)),
            ),
          ],
          const SizedBox(height: 24),
          _heading('Diet'),
          Wrap(
            spacing: 8,
            children: [
              for (final (index, diet) in widget.diets.indexed)
                ChoiceChip(
                  label: Text(diet.name),
                  selected: _diet == index,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    _diet = index;
                    _split = diet.split;
                  }),
                ),
              ChoiceChip(
                label: const Text('Custom'),
                selected: _diet < 0,
                showCheckmark: false,
                onSelected: (_) => setState(() => _diet = -1),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _heading('Days'),
          Row(children: [for (var day = 1; day <= 7; day++) Expanded(child: _day(day))]),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _days.isEmpty || _isSaving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: Text(switch (_days.length) {
              0 => 'Choose days',
              1 => 'Save for ${dayNames[_days.first - 1]}',
              7 => 'Save for every day',
              final count => 'Save for $count days',
            }),
          ),
        ],
      ),
    );
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
      );

  Widget _macro(String label, double grams, Color color) {
    final textTheme = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${grams.round()} g', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Row(
            children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Flexible(child: Text(label, style: textTheme.bodyMedium, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _day(int day) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isSelected = _days.contains(day);
    void toggle() => setState(() => isSelected ? _days.remove(day) : _days.add(day));

    return Semantics(
      button: true,
      selected: isSelected,
      label: dayNames[day - 1],
      excludeSemantics: true,
      onTap: toggle,
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: AspectRatio(
            aspectRatio: 1,
            child: Material(
              color: isSelected ? scheme.primary : scheme.surfaceContainerHighest,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: toggle,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      dayNames[day - 1].substring(0, 3),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: isSelected ? scheme.onPrimary : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
