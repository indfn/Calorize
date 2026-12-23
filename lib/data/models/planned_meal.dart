import 'package:isar/isar.dart';

part 'planned_meal.g.dart';

/// One meal slot in the repeating weekly plan.
@collection
class PlannedMeal {
  Id id = Isar.autoIncrement;

  @Index()
  late int dayOfWeek; // 1-7, where 1 = Monday, 7 = Sunday
  late int minuteOfDay; // Minutes from midnight

  late String name; // 'Breakfast'
  String? foods; // 'Oats with berries'

  late int calories;
  double protein = 0;
  double carbs = 0;
  double fat = 0;

  // Carried over from a food picked out of the diary.
  String? brandName;
  double? fiber;
  double? sugar;
  double? sodium;
}
