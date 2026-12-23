import 'package:calorize/data/models/macro_goal.dart';
import 'package:calorize/data/models/user_profile.dart';

/// Whole-number protein/carbs/fat percentages that always add up to 100.
class MacroSplit {
  final int protein;
  final int carbs;
  final int fat;

  const MacroSplit._(this.protein, this.carbs, this.fat);

  /// Scales any three non-negative weights to a split totalling 100.
  factory MacroSplit.normalized(double protein, double carbs, double fat) {
    final total = protein + carbs + fat;
    if (!total.isFinite || total <= 0) return const MacroSplit._(27, 49, 24);
    final p = (protein / total * 100).round();
    final c = (carbs / total * 100).round().clamp(0, 100 - p);
    return MacroSplit._(p, c, 100 - p - c);
  }

  /// The split a day currently resolves to, derived from its gram targets.
  factory MacroSplit.ofDay(UserProfile profile, int day) => MacroSplit.normalized(
        profile.getProteinGoalForDay(day) * 4,
        profile.getCarbsGoalForDay(day) * 4,
        profile.getFatGoalForDay(day) * 9,
      );

  // Changing one macro shares what is left between the other two, in proportion.
  MacroSplit withProtein(int value) {
    final (c, f) = _share(100 - value, carbs, fat);
    return MacroSplit._(value, c, f);
  }

  MacroSplit withCarbs(int value) {
    final (p, f) = _share(100 - value, protein, fat);
    return MacroSplit._(p, value, f);
  }

  MacroSplit withFat(int value) {
    final (p, c) = _share(100 - value, protein, carbs);
    return MacroSplit._(p, c, value);
  }

  static (int, int) _share(int remaining, int a, int b) {
    final first = a + b == 0 ? remaining ~/ 2 : (remaining * a / (a + b)).round();
    return (first, remaining - first);
  }

  MacroGoal toGoal(int calories) => MacroGoal()
    ..tdeeGoal = calories
    ..proteinPercentage = protein.toDouble()
    ..carbsPercentage = carbs.toDouble()
    ..fatPercentage = fat.toDouble()
    ..proteinGoal = calories * protein / 100 / 4
    ..carbsGoal = calories * carbs / 100 / 4
    ..fatGoal = calories * fat / 100 / 9;
}
