import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/data/models/macro_goal.dart';
import 'package:calorize/data/models/planned_meal.dart';

const dayNames = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
];

extension PlannedMealList on Iterable<PlannedMeal> {
  int get totalCalories => fold(0, (sum, meal) => sum + meal.calories);
  double get totalProtein => fold(0, (sum, meal) => sum + meal.protein);
  double get totalCarbs => fold(0, (sum, meal) => sum + meal.carbs);
  double get totalFat => fold(0, (sum, meal) => sum + meal.fat);

  List<PlannedMeal> forDay(int day) => where((m) => m.dayOfWeek == day).toList()
    ..sort((a, b) => a.minuteOfDay.compareTo(b.minuteOfDay));
}

extension PlannedMealActions on PlannedMeal {
  PlannedMeal copyToDay(int day) => PlannedMeal()
    ..dayOfWeek = day
    ..minuteOfDay = minuteOfDay
    ..name = name
    ..foods = foods
    ..calories = calories
    ..protein = protein
    ..carbs = carbs
    ..fat = fat
    ..brandName = brandName
    ..fiber = fiber
    ..sugar = sugar
    ..sodium = sodium;

  /// What this meal is called in the diary.
  String get foodName => (foods?.isNotEmpty ?? false) ? foods! : name;

  FoodLog toFoodLog(DateTime timestamp) => FoodLog()
    ..foodName = foodName
    ..brandName = brandName
    ..calories = calories
    ..timestamp = timestamp
    ..plannedMealId = id
    ..macros = (Macros()
      ..protein = protein
      ..carbs = carbs
      ..fat = fat
      ..fiber = fiber
      ..sugar = sugar
      ..sodium = sodium);
}

typedef MealSlot = ({String name, int minute, double share});

/// A starting layout that divides a day's target across meal times.
class MealTemplate {
  final String name;
  final List<MealSlot> slots;

  const MealTemplate(this.name, this.slots);

  /// Meals for [day] whose calories add up to exactly the goal's calories.
  List<PlannedMeal> build(int day, MacroGoal goal) {
    final calories = goal.tdeeGoal ?? 0;
    var assigned = 0;
    return [
      for (final (index, slot) in slots.indexed)
        () {
          final mealCalories = index == slots.length - 1
              ? calories - assigned
              : (calories * slot.share / 10).round() * 10;
          assigned += mealCalories;
          return PlannedMeal()
            ..dayOfWeek = day
            ..minuteOfDay = slot.minute
            ..name = slot.name
            ..calories = mealCalories
            ..protein = ((goal.proteinGoal ?? 0) * slot.share).roundToDouble()
            ..carbs = ((goal.carbsGoal ?? 0) * slot.share).roundToDouble()
            ..fat = ((goal.fatGoal ?? 0) * slot.share).roundToDouble();
        }(),
    ];
  }
}

const mealTemplates = [
  MealTemplate('3 meals', [
    (name: 'Breakfast', minute: 8 * 60, share: 0.3),
    (name: 'Lunch', minute: 13 * 60, share: 0.35),
    (name: 'Dinner', minute: 19 * 60, share: 0.35),
  ]),
  MealTemplate('3 meals + snack', [
    (name: 'Breakfast', minute: 8 * 60, share: 0.25),
    (name: 'Lunch', minute: 13 * 60, share: 0.3),
    (name: 'Snack', minute: 16 * 60, share: 0.1),
    (name: 'Dinner', minute: 19 * 60, share: 0.35),
  ]),
  MealTemplate('5 meals', [
    (name: 'Breakfast', minute: 7 * 60 + 30, share: 0.2),
    (name: 'Morning snack', minute: 10 * 60 + 30, share: 0.15),
    (name: 'Lunch', minute: 13 * 60, share: 0.25),
    (name: 'Afternoon snack', minute: 16 * 60, share: 0.15),
    (name: 'Dinner', minute: 19 * 60, share: 0.25),
  ]),
  MealTemplate('16:8 fasting', [
    (name: 'First meal', minute: 12 * 60, share: 0.4),
    (name: 'Snack', minute: 16 * 60, share: 0.15),
    (name: 'Dinner', minute: 19 * 60 + 15, share: 0.45),
  ]),
];
