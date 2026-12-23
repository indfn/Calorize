import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:calorize/data/models/macro_goal.dart';
import 'package:calorize/theme/app_theme.dart';
import 'package:calorize/utils/macro_split.dart';
import 'package:calorize/widgets/macro_preset_sheet.dart';
import 'package:calorize/widgets/section_card.dart';

const minDayCalories = 500;
const maxDayCalories = 10000;

/// Edits one day's calories and macro split. Pops the new goal on save.
class DayGoalSheet extends StatefulWidget {
  final String dayName;
  final int calories;
  final MacroSplit split;

  const DayGoalSheet({super.key, required this.dayName, required this.calories, required this.split});

  static Future<MacroGoal?> show(
    BuildContext context, {
    required String dayName,
    required int calories,
    required MacroSplit split,
  }) {
    return showModalBottomSheet<MacroGoal>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DayGoalSheet(dayName: dayName, calories: calories, split: split),
    );
  }

  @override
  State<DayGoalSheet> createState() => _DayGoalSheetState();
}

class _DayGoalSheetState extends State<DayGoalSheet> {
  late final _caloriesController = TextEditingController(text: '${widget.calories}');
  late MacroSplit _split = widget.split;

  @override
  void dispose() {
    _caloriesController.dispose();
    super.dispose();
  }

  int? get _calories {
    final value = int.tryParse(_caloriesController.text);
    return value != null && value >= minDayCalories && value <= maxDayCalories ? value : null;
  }

  void _openPresets() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => MacroPresetSheet(
        currentCalories: _calories ?? widget.calories,
        proteinPct: _split.protein.toDouble(),
        carbsPct: _split.carbs.toDouble(),
        fatPct: _split.fat.toDouble(),
        onPresetSelected: (calories, protein, carbs, fat) => setState(() {
          if (calories != null) _caloriesController.text = '$calories';
          _split = MacroSplit.normalized(protein, carbs, fat);
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final calories = _calories;
    final goal = _split.toGoal(calories ?? widget.calories);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + MediaQuery.viewPaddingOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.dayName,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton.icon(
                onPressed: _openPresets,
                icon: const Icon(Icons.bookmark_outline, size: 18),
                label: const Text('Presets'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _caloriesController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              labelText: 'Calories',
              suffixText: 'kcal',
              errorText: calories == null ? 'Enter $minDayCalories to $maxDayCalories' : null,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 20),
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
          const SizedBox(height: 20),
          FilledButton(
            onPressed: calories == null ? null : () => Navigator.pop(context, goal),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

/// One macro's share of the calories, with its weight in grams.
class MacroSlider extends StatelessWidget {
  final String label;
  final Color color;
  final int percent;
  final double grams;
  final ValueChanged<int> onChanged;

  const MacroSlider({
    super.key,
    required this.label,
    required this.color,
    required this.percent,
    required this.grams,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
            ),
            Text('${grams.round()} g', style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            SizedBox(width: 44, child: Text('$percent%', textAlign: TextAlign.end)),
          ],
        ),
        Slider(
          value: percent.toDouble(),
          max: 100,
          divisions: 100,
          activeColor: color,
          semanticFormatterCallback: (value) => '$label ${value.round()} percent',
          onChanged: (value) => onChanged(value.round()),
        ),
      ],
    );
  }
}
