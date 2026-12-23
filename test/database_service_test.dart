import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/data/models/planned_meal.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/utils/macro_split.dart';
import 'package:calorize/utils/meal_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final db = DatabaseService();
  final goal = MacroSplit.normalized(30, 40, 30).toGoal(2400);

  setUp(() async {
    await openTestDatabase();
    await db.isar.writeTxn(() => db.isar.userProfiles.put(UserProfile()..tdeeGoal = 2000));
  });
  tearDown(closeTestDatabase);

  FoodLog food(String name, DateTime at, int calories) => FoodLog()
    ..foodName = name
    ..calories = calories
    ..timestamp = at
    ..macros = Macros();

  test('targets work without a meal plan, and survive a reload', () async {
    await db.setDayGoals([6, 7], goal);
    final profile = (await db.getUserProfile())!;
    expect([for (var d = 1; d <= 7; d++) profile.getTdeeGoalForDay(d)], [2000, 2000, 2000, 2000, 2000, 2400, 2400]);
    expect(await db.getMealPlan(), isEmpty);
  });

  test('copying a day replaces the other days without touching the source', () async {
    await db.replaceDayMeals([1], mealTemplates[0].build(1, goal));
    await db.replaceDayMeals([2], mealTemplates[2].build(2, goal));
    await db.replaceDayMeals([2, 3], (await db.getMealPlan()).forDay(1));
    final plan = await db.getMealPlan();
    expect([for (var d = 1; d <= 4; d++) plan.forDay(d).length], [3, 3, 3, 0]);
    expect(plan.map((m) => m.id).toSet(), hasLength(9));
  });

  test('logging a planned meal counts today and links back to the plan', () async {
    await db.replaceDayMeals([1], mealTemplates[0].build(1, goal));
    final meal = (await db.getMealPlan()).first;
    await db.logPlannedMeal(meal);
    final logs = await db.getTodayFoodLogs();
    expect((logs.single.plannedMealId, logs.single.calories), (meal.id, meal.calories));
  });

  test('the logger suggests planned meals and ticks them off by name', () async {
    final today = DateTime.now().weekday;
    PlannedMeal planned(String name, String? foods, int minute) => PlannedMeal()
      ..dayOfWeek = today
      ..minuteOfDay = minute
      ..name = name
      ..foods = foods
      ..calories = 400
      ..fiber = 7;
    await db.replaceDayMeals([today], [planned('Breakfast', 'Oats', 480), planned('Lunch', null, 780)]);
    await db.addFoodLog(food('Oat milk', DateTime(2026, 1, 1), 60));

    Future<List<String>> suggest(String text) async =>
        [for (final f in await db.suggestFoodsToLog(text)) f.foodName];
    expect(await suggest(''), ['Oats', 'Lunch']);
    expect(await suggest('oat'), ['Oat milk', 'Oats']);
    expect((await db.suggestFoodsToLog('')).first.macros.fiber, 7);

    await db.addFoodLog(food(' oats ', DateTime.now(), 390));
    expect(await suggest(''), ['Lunch']);
    // A second helping is not another planned meal.
    await db.addFoodLog(food('Oats', DateTime.now(), 390));
    expect((await db.getTodayFoodLogs()).where((l) => l.plannedMealId != null), hasLength(1));
    // Logging for another day leaves today's plan alone.
    await db.addFoodLog(food('Lunch', DateTime(2026, 1, 2), 500));
    expect(await suggest(''), ['Lunch']);
  });

  test('search finds old foods behind frequent ones and keeps brands apart', () async {
    await db.addFoodLog(food('Coffee cake', DateTime(2025, 1, 1), 400));
    await db.addFoodLog(food('Yoghurt', DateTime(2025, 1, 2), 90)..brandName = 'A');
    await db.addFoodLog(food('Yoghurt', DateTime(2025, 1, 3), 150)..brandName = 'B');
    await db.isar.writeTxn(() => db.isar.foodLogs.putAll([
          for (var i = 0; i < 200; i++) food('Coffee', DateTime(2025, 2, 1, i), i),
        ]));
    final coffees = await db.searchFoods('coffee');
    expect([for (final f in coffees) (f.foodName, f.calories)], [('Coffee', 199), ('Coffee cake', 400)]);
    expect([for (final f in await db.searchFoods('YOG')) f.brandName], ['B', 'A']);
    expect([for (final f in await db.getDistinctRecentFoods()) f.foodName], ['Coffee', 'Yoghurt', 'Yoghurt', 'Coffee cake']);
    expect(await db.isar.foodLogs.count(), 203); // Searching saves nothing.
  });

  test('food at midnight belongs only to the new day', () async {
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day);
    await db.addFoodLog(food('Late snack', DateTime(now.year, now.month, now.day - 1, 23, 59), 100));
    await db.addFoodLog(food('Midnight snack', midnight, 300));
    final stats = await db.getWeeklyStats();
    expect(stats.map((s) => s.totalCalories).toList().sublist(5), [100, 300]);
  });

  test('recent foods are newest first without repeats', () async {
    for (final (index, name) in ['Oats', 'Rice', 'oats', 'Eggs'].indexed) {
      await db.addFoodLog(food(name, DateTime(2026, 1, 1, index), 100));
    }
    expect((await db.getDistinctRecentFoods()).map((f) => f.foodName), ['Eggs', 'oats', 'Rice']);
    expect((await db.watchLatestFoodLogs().first).map((f) => f.foodName), ['Eggs', 'oats', 'Rice']);
  });

  test('export and import restore targets and the plan', () async {
    await db.setDayGoals([5], goal);
    await db.replaceDayMeals([5], mealTemplates[1].build(5, goal));
    await db.addFoodLog(food('Toast', DateTime(2026, 1, 1, 8), 180));
    final json = await db.exportFoodLogsAsJson();

    await db.resetAllData();
    expect(await db.getMealPlan(), isEmpty);
    await db.isar.writeTxn(() => db.isar.userProfiles.put(UserProfile()));
    await db.importFoodLogsFromJson(json);
    await db.importFoodLogsFromJson(json); // Importing twice must not duplicate.

    expect((await db.getMealPlan()).forDay(5).totalCalories, 2400);
    expect(await db.getMealPlan(), hasLength(4));
    expect((await db.getUserProfile())!.getTdeeGoalForDay(5), 2400);
    expect(await db.isar.foodLogs.count(), 1);
  });
}
