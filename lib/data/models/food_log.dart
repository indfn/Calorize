import 'dart:typed_data';
import 'package:isar/isar.dart';

part 'food_log.g.dart';

@collection
class FoodLog {
  Id id = Isar.autoIncrement;

  late String foodName;
  String? brandName;
  late int calories;
  @Index()
  late DateTime timestamp;

  /// The [PlannedMeal] this entry was logged from, if any.
  int? plannedMealId;

  late Macros macros;

  /// File name of the food's small photo. Entries of the same food share it.
  String? thumbnail;

  /// A photo taken for this entry, written to disk once the entry is saved.
  @ignore
  Uint8List? newThumbnail;
}

@embedded
class Macros {
  double? protein;
  double? carbs;
  double? fat;
  
  // Extended nutrition
  double? fiber;
  double? sugar;
  double? sodium;
}
