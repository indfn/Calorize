import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/data/models/planned_meal.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/widgets/food_name_field.dart';
import 'package:calorize/widgets/section_card.dart';

/// Adds or edits a planned meal and saves it. Pops true if anything changed.
class PlannedMealSheet extends StatefulWidget {
  final PlannedMeal meal;
  final bool isNew;

  const PlannedMealSheet({super.key, required this.meal, required this.isNew});

  static Future<bool> show(BuildContext context, PlannedMeal meal, {bool isNew = false}) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => PlannedMealSheet(meal: meal, isNew: isNew),
    );
    return changed ?? false;
  }

  @override
  State<PlannedMealSheet> createState() => _PlannedMealSheetState();
}

class _PlannedMealSheetState extends State<PlannedMealSheet> {
  late final _name = TextEditingController(text: widget.meal.name);
  late final _foods = TextEditingController(text: widget.meal.foods ?? '');
  late final _calories = TextEditingController(text: widget.isNew ? '' : '${widget.meal.calories}');
  late final _protein = TextEditingController(text: _format(widget.meal.protein));
  late final _carbs = TextEditingController(text: _format(widget.meal.carbs));
  late final _fat = TextEditingController(text: _format(widget.meal.fat));
  late var _time = TimeOfDay(hour: widget.meal.minuteOfDay ~/ 60, minute: widget.meal.minuteOfDay % 60);

  // Details without a field of their own, and the food they belong to.
  late String _detailsFor = widget.meal.foods ?? '';
  late String? _brand = widget.meal.brandName;
  late Macros? _details = Macros()
    ..fiber = widget.meal.fiber
    ..sugar = widget.meal.sugar
    ..sodium = widget.meal.sodium;
  bool _isSaving = false;
  bool _showErrors = false;

  static String _format(double value) =>
      value == 0 ? '' : value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1);

  @override
  void dispose() {
    for (final controller in [_name, _foods, _calories, _protein, _carbs, _fat]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _useFood(FoodLog food) => setState(() {
        _detailsFor = food.foodName;
        _brand = food.brandName;
        _details = food.macros;
        _foods.text = food.foodName;
        _calories.text = '${food.calories}';
        _protein.text = _format(food.macros.protein ?? 0);
        _carbs.text = _format(food.macros.carbs ?? 0);
        _fat.text = _format(food.macros.fat ?? 0);
      });

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final calories = int.tryParse(_calories.text);
    if (_name.text.trim().isEmpty || calories == null) {
      setState(() => _showErrors = true);
      return;
    }
    _isSaving = true;
    double grams(TextEditingController controller) => double.tryParse(controller.text) ?? 0;

    widget.meal
      ..name = _name.text.trim()
      ..foods = _foods.text.trim().isEmpty ? null : _foods.text.trim()
      ..minuteOfDay = _time.hour * 60 + _time.minute
      ..calories = calories
      ..protein = grams(_protein)
      ..carbs = grams(_carbs)
      ..fat = grams(_fat);
    if (_foods.text.trim() != _detailsFor) {
      // A different food was typed in, so the old one's details don't apply.
      _details = null;
      _brand = null;
    }
    widget.meal
      ..brandName = _brand
      ..fiber = _details?.fiber
      ..sugar = _details?.sugar
      ..sodium = _details?.sodium;
    await DatabaseService().savePlannedMeal(widget.meal);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    await DatabaseService().deletePlannedMeal(widget.meal.id);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                  widget.isNew ? 'Add meal' : 'Edit meal',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (!widget.isNew)
                IconButton(
                  onPressed: _delete,
                  tooltip: 'Remove from plan',
                  icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _field(
                  _name,
                  'Meal',
                  errorText: _showErrors && _name.text.trim().isEmpty ? 'Give it a name' : null,
                ),
              ),
              const SizedBox(width: 12),
              Semantics(
                button: true,
                label: 'Meal time ${_time.format(context)}',
                excludeSemantics: true,
                onTap: _pickTime,
                child: OutlinedButton.icon(
                  onPressed: _pickTime,
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text(_time.format(context)),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 56),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FoodNameField(
            controller: _foods,
            search: DatabaseService().suggestFoodsToPlan,
            onSelected: _useFood,
            decoration: _decoration('Food').copyWith(suffixIcon: const Icon(Icons.search)),
          ),
          const SizedBox(height: 12),
          _field(
            _calories,
            'Calories',
            suffix: 'kcal',
            digitsOnly: true,
            errorText: _showErrors && int.tryParse(_calories.text) == null ? 'Enter the calories' : null,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _field(_protein, 'Protein', suffix: 'g', number: true)),
              const SizedBox(width: 8),
              Expanded(child: _field(_carbs, 'Carbs', suffix: 'g', number: true)),
              const SizedBox(width: 8),
              Expanded(child: _field(_fat, 'Fat', suffix: 'g', number: true)),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: Text(widget.isNew ? 'Add' : 'Save'),
          ),
        ],
      ),
    );
  }

  InputDecoration _decoration(String label) => InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    String? suffix,
    String? errorText,
    bool digitsOnly = false,
    bool number = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: digitsOnly || number ? TextInputType.numberWithOptions(decimal: number) : null,
      inputFormatters: [
        if (digitsOnly) FilteringTextInputFormatter.digitsOnly,
        if (number) FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
      ],
      decoration: _decoration(label).copyWith(suffixText: suffix, errorText: errorText),
      onChanged: (_) => setState(() {}),
    );
  }
}
