import 'package:calorize/data/models/macro_goal.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/utils/macro_split.dart';
import 'package:calorize/utils/meal_plan.dart';
import 'package:flutter_test/flutter_test.dart';

UserProfile _profile() => UserProfile()
  ..tdeeGoal = 2000
  ..proteinGoal = 150
  ..carbsGoal = 200
  ..fatGoal = 66.7;

void main() {
  test('every slider position keeps the split at exactly 100%', () {
    final start = MacroSplit.normalized(27, 49, 24);
    for (var value = 0; value <= 100; value++) {
      for (final split in [start.withProtein(value), start.withCarbs(value), start.withFat(value)]) {
        expect(split.protein + split.carbs + split.fat, 100);
        expect([split.protein, split.carbs, split.fat].every((v) => v >= 0), isTrue);
      }
    }
    final allProtein = start.withProtein(100).withProtein(40);
    expect((allProtein.carbs, allProtein.fat), (30, 30));
  });

  test('custom days override the default and can be reset', () {
    final profile = _profile();
    final goal = MacroSplit.normalized(30, 40, 30).toGoal(2600);
    profile.setDayGoals([6, 7], goal);

    expect(profile.getTdeeGoalForDay(6), 2600);
    expect(profile.getProteinGoalForDay(7), closeTo(195, 0.1));
    expect(profile.getTdeeGoalForDay(1), 2000);
    expect(profile.weeklyGoals!.map((g) => g.dayOfWeek), [6, 7]);

    profile.setDayGoals([6], null);
    expect(profile.hasCustomGoal(6), isFalse);
    expect(profile.getTdeeGoalForDay(6), 2000);
    expect(profile.hasCustomGoal(7), isTrue);
  });

  test('a day with only custom calories does not inherit default grams', () {
    final profile = _profile()
      ..weeklyGoals = [MacroGoal()..dayOfWeek = 3..tdeeGoal = 3000];
    expect(profile.getProteinGoalForDay(3), closeTo(3000 * .27 / 4, 0.1));
    expect(profile.getProteinGoalForDay(2), 150);
  });

  test('templates add up to the target exactly', () {
    for (final template in mealTemplates) {
      expect(template.slots.fold(0.0, (sum, slot) => sum + slot.share), closeTo(1, 1e-9));
      for (final calories in [1200, 1987, 2345, 4000]) {
        final meals = template.build(2, MacroSplit.normalized(30, 40, 30).toGoal(calories));
        expect(meals.totalCalories, calories);
        expect(meals.every((m) => m.dayOfWeek == 2 && m.calories > 0), isTrue);
      }
    }
  });
}
