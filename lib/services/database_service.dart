import 'dart:convert';
import 'dart:math';
import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/data/models/macro_goal.dart';
import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/data/models/daily_stat.dart';
import 'package:calorize/data/models/planned_meal.dart';
import 'package:calorize/data/models/ai_provider.dart';
import 'package:calorize/services/background_service.dart';
import 'package:calorize/services/food_thumbnails.dart';
import 'package:calorize/utils/macro_calculator.dart';
import 'package:calorize/utils/meal_plan.dart';
import 'package:flutter/foundation.dart';

class DatabaseService {
  static const schemas = [UserProfileSchema, FoodLogSchema, DailyStatSchema, PlannedMealSchema];

  late Isar isar;

  // Singleton pattern
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  Future<void> init() async {
    final dir = await getApplicationDocumentsDirectory();
    isar = await Isar.open(
      schemas,
      directory: dir.path,
    );

    await FoodThumbnails.init(dir.path);

    // All entries retained indefinitely for autofill
  }

  /// Home screen widgets are best effort: a failure must not fail the save.
  Future<void> _syncWidgets() async {
    try {
      await BackgroundService().updateWidgetData();
    } catch (e) {
      debugPrint('Failed to update widgets: $e');
    }
  }

  Stream<List<FoodLog>> watchLatestFoodLogs({int limit = 3}) {
    return isar.foodLogs.where(sort: Sort.desc)
        .anyTimestamp()
        .limit(limit)
        .watch(fireImmediately: true);
  }

  Future<UserProfile?> getUserProfile() async {
    return await isar.userProfiles.where().findFirst();
  }

  Future<List<FoodLog>> getTodayFoodLogs() async {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final endOfDay = DateTime(now.year, now.month, now.day + 1);
    
    return await isar.foodLogs.where()
        .timestampBetween(startOfDay, endOfDay, includeUpper: false)
        .findAll();
  }

  Stream<List<FoodLog>> watchTodayFoodLogs() {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final endOfDay = DateTime(now.year, now.month, now.day + 1);
    
    return isar.foodLogs.where()
        .timestampBetween(startOfDay, endOfDay, includeUpper: false)
        .watch(fireImmediately: true);
  }

  /// Recalculates the DailyStat for a given date by summing all FoodLogs for that day.
  /// Also calls [evaluateDaySuccess] to update goal tracking.
  Future<void> _recalculateDailyStat(DateTime timestamp) async {
    final date = DateTime(timestamp.year, timestamp.month, timestamp.day);
    final endOfDay = DateTime(date.year, date.month, date.day + 1);

    int totalCalories = 0;
    double totalProtein = 0;
    double totalCarbs = 0;
    double totalFat = 0;

    await isar.writeTxn(() async {
      final logs = await isar.foodLogs.where()
          .timestampBetween(date, endOfDay, includeUpper: false)
          .findAll();

      for (final log in logs) {
        totalCalories += log.calories;
        totalProtein += log.macros.protein ?? 0;
        totalCarbs += log.macros.carbs ?? 0;
        totalFat += log.macros.fat ?? 0;
      }
      var stat = await isar.dailyStats.where()
          .dateEqualTo(date)
          .findFirst();

      if (stat != null) {
        stat.totalCalories = totalCalories;
        stat.totalProtein = totalProtein;
        stat.totalCarbs = totalCarbs;
        stat.totalFat = totalFat;
      } else {
        stat = DailyStat()
          ..date = date
          ..totalCalories = totalCalories
          ..totalProtein = totalProtein
          ..totalCarbs = totalCarbs
          ..totalFat = totalFat;
      }
      await isar.dailyStats.put(stat);
    });

    await evaluateDaySuccess(date);
  }

  Future<void> addFoodLog(FoodLog log) async {
    await _linkToPlan(log);
    await _attachThumbnail(log);
    await isar.writeTxn(() async {
      await isar.foodLogs.put(log);
    });

    await _recalculateDailyStat(log.timestamp);

    await _syncWidgets();
  }

  /// Saves the entry's own photo, or reuses the last one of the same food.
  Future<void> _attachThumbnail(FoodLog log) async {
    if (log.newThumbnail case final photo?) {
      log.thumbnail = await FoodThumbnails.save(photo);
      log.newThumbnail = null;
    }
    if (log.thumbnail != null) return;
    final sameFood = await isar.foodLogs
        .where(sort: Sort.desc)
        .anyTimestamp()
        .filter()
        .thumbnailIsNotNull()
        .foodNameEqualTo(log.foodName.trim(), caseSensitive: false)
        .brandNameEqualTo(log.brandName, caseSensitive: false)
        .findFirst();
    log.thumbnail = sameFood?.thumbnail;
  }

  Future<void> updateFoodLog(FoodLog log) async {
    await isar.writeTxn(() async {
      await isar.foodLogs.put(log);
    });

    await _recalculateDailyStat(log.timestamp);

    await _syncWidgets();
  }

  Future<void> deleteFoodLog(Id id) async {
    final log = await isar.foodLogs.get(id);
    if (log == null) return;

    await isar.writeTxn(() async {
      await isar.foodLogs.delete(id);
    });
    if (log.thumbnail case final name?) {
      final isShared = await isar.foodLogs.filter().thumbnailEqualTo(name).isNotEmpty();
      if (!isShared) await FoodThumbnails.delete(name);
    }

    await _recalculateDailyStat(log.timestamp);

    await _syncWidgets();
  }

  Future<void> logWeight(double weight) async {
    await isar.writeTxn(() async {
      // 1. Update UserProfile
      final profile = await isar.userProfiles.where().findFirst();
      if (profile != null) {
        profile.weight = weight;
        await isar.userProfiles.put(profile);
      }

      // 2. Update DailyStat
      final now = DateTime.now();
      final date = DateTime(now.year, now.month, now.day);
      
      final stat = await isar.dailyStats.where()
          .dateEqualTo(date)
          .findFirst();

      if (stat != null) {
        stat.weightEntry = weight;
        await isar.dailyStats.put(stat);
      } else {
        final newStat = DailyStat()
          ..date = date
          ..totalCalories = 0
          ..weightEntry = weight;
        await isar.dailyStats.put(newStat);
      }
    });
  }

  // Analytics & Stats

  Future<DailyStat> _getOrCreateDailyStat(DateTime date) async {
    var stat = await isar.dailyStats.where().dateEqualTo(date).findFirst();
    if (stat == null) {
      stat = DailyStat()..date = date..totalCalories = 0;
      await isar.writeTxn(() => isar.dailyStats.put(stat!));
    }
    return stat;
  }

  Future<void> evaluateDaySuccess(DateTime date) async {
    final profile = await getUserProfile();
    if (profile == null) return;
    
    final dateOnly = DateTime(date.year, date.month, date.day);
    final stat = await _getOrCreateDailyStat(dateOnly);
    
    // Get previous day's rollover
    final yesterday = DateTime(date.year, date.month, date.day - 1);
    final yesterdayStat = await isar.dailyStats
        .where()
        .dateEqualTo(yesterday)
        .findFirst();
    
    final rolloverFromYesterday = (profile.rolloverEnabled && yesterdayStat != null)
        ? yesterdayStat.rolloverToNextDay
        : 0.0;
    
    stat.rolloverFromPreviousDay = rolloverFromYesterday;
    
    // Calculate success based on DAY goal
    final baseGoal = profile.getTdeeGoalForDay(dateOnly.weekday);
    final tolerance = profile.successTolerance;
    final actualCalories = stat.totalCalories;
    
    // Success = within tolerance of DAY goal
    stat.goalMetWithinRange = (actualCalories > 0) &&
        (actualCalories >= baseGoal - tolerance) &&
        (actualCalories <= baseGoal + tolerance);
    
    // Calculate rollover for tomorrow (guidance)
    if (profile.rolloverEnabled && actualCalories > 0) {
      final rolloverLimit = profile.maxRollover;
      // INVERTED: baseGoal - actual (compensation logic)
      final deficit = baseGoal - actualCalories;
      stat.rolloverToNextDay = deficit.clamp(-rolloverLimit.toDouble(), rolloverLimit.toDouble()).toDouble();
    } else {
      stat.rolloverToNextDay = 0;
    }
    
    await isar.writeTxn(() => isar.dailyStats.put(stat));
  }

  Future<int> getCurrentStreak() async {
    final profile = await getUserProfile();
    if (profile == null) return 0;
    
    final stats = await isar.dailyStats.where().sortByDateDesc().findAll();
    if (stats.isEmpty) return 0;

    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final yesterdayDate = DateTime(today.year, today.month, today.day - 1);

    final tolerance = profile.successTolerance;

    final datesMetGoal = stats
        .where((stat) {
          final actualCalories = stat.totalCalories;
          final baseGoal = profile.getTdeeGoalForDay(stat.date.weekday);
          return (actualCalories > 0) &&
              (actualCalories >= baseGoal - tolerance) &&
              (actualCalories <= baseGoal + tolerance);
        })
        .map((stat) => DateTime(stat.date.year, stat.date.month, stat.date.day))
        .toSet()
        .toList()
        ..sort((a, b) => b.compareTo(a));

    if (datesMetGoal.isEmpty) return 0;

    if (datesMetGoal.first != todayDate && datesMetGoal.first != yesterdayDate) {
      return 0;
    }

    int streak = 0;
    DateTime currentCheck = datesMetGoal.first;
    
    for (var date in datesMetGoal) {
      if (date == currentCheck) {
        streak++;
        currentCheck = DateTime(currentCheck.year, currentCheck.month, currentCheck.day - 1);
      } else {
        break;
      }
    }
    
    return streak;
  }

  Future<Map<DateTime, bool>> getWeeklySuccessStatus() async {
    final now = DateTime.now();
    final profile = await getUserProfile();
    
    // Get start of current week (Monday)
    final startOfWeek = DateTime(now.year, now.month, now.day - now.weekday + 1);
    final endOfWeek = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day + 7);

    final stats = await isar.dailyStats
        .where()
        .dateBetween(startOfWeek, endOfWeek, includeUpper: false)
        .findAll();

    final Map<DateTime, bool> status = {};
    
    // Default values if profile is missing
    final tolerance = profile?.successTolerance ?? 50;

    for (var stat in stats) {
      final date = DateTime(stat.date.year, stat.date.month, stat.date.day);
      
      // Dynamic calculation to ensure settings changes are reflected immediately
      final actualCalories = stat.totalCalories;
      final baseGoal = profile?.getTdeeGoalForDay(date.weekday) ?? 2000;
      final isSuccess = (actualCalories > 0) &&
          (actualCalories >= baseGoal - tolerance) &&
          (actualCalories <= baseGoal + tolerance);
          
      status[date] = isSuccess;
    }
    return status;
  }

  Future<List<DailyStat>> getWeeklyStats() async {
    final now = DateTime.now();
    final stats = <DailyStat>[];

    for (int i = 6; i >= 0; i--) {
      final date = DateTime(now.year, now.month, now.day - i);
      
      final stat = await isar.dailyStats.where()
          .dateEqualTo(date)
          .findFirst();
          
      if (stat != null) {
        stats.add(stat);
      } else {
        stats.add(DailyStat()
          ..date = date
          ..totalCalories = 0
          ..weightEntry = 0
          ..bmi = 0
        );
      }
    }
    return stats;
  }

  Future<List<DailyStat>> getWeightHistory(int days) async {
    final now = DateTime.now();
    final cutoff = now.subtract(Duration(days: days));
    
    return isar.dailyStats.where()
        .dateGreaterThan(cutoff)
        .sortByDate()
        .findAll();
  }

  Future<List<DailyStat>> getCalorieHistory(int days) async {
    final now = DateTime.now();
    final cutoff = now.subtract(Duration(days: days));
    
    return isar.dailyStats.where()
        .dateGreaterThan(cutoff)
        .sortByDate()
        .findAll();
  }



  Stream<List<FoodLog>> watchRecentFoodLogs() {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    return isar.foodLogs.where()
        .timestampGreaterThan(cutoff)
        .sortByTimestampDesc()
        .watch(fireImmediately: true);
  }

  // Helper function for BMI
  // Assumes weight in kg and height in cm
  double calculateBMI(double weight, double height) {
    if (height <= 0) return 0;
    final heightM = height / 100;
    return weight / (heightM * heightM);
  }

  /// Gives [days] their own goal, or resets them to the default when null.
  Future<void> setDayGoals(Iterable<int> days, MacroGoal? goal) async {
    await isar.writeTxn(() async {
      final profile = await isar.userProfiles.where().findFirst();
      if (profile == null) return;
      profile.setDayGoals(days, goal);
      await isar.userProfiles.put(profile);
    });
    await _onTargetsChanged();
  }

  /// Saves recalculated targets for [days]. See [UserProfileGoalsExtension.applyTargets].
  Future<void> applyTargets(Set<int> days, MacroGoal goal, {required String diet}) async {
    await isar.writeTxn(() async {
      final profile = await isar.userProfiles.where().findFirst();
      if (profile == null) return;
      final micros = MacroCalculator.calculateMacros(
        targetCalories: goal.tdeeGoal!,
        weightKg: profile.weight!,
        goalType: profile.goalType!,
        gender: profile.gender!,
        age: MacroCalculator.calculateAge(profile.dob!),
      );
      profile.applyTargets(days, goal, diet: diet, fiber: micros['fiber']!, sugar: micros['sugar']!);
      await isar.userProfiles.put(profile);
    });
    await _onTargetsChanged();
  }

  Future<void> _onTargetsChanged() async {
    // Today's rollover and success depend on today's goal.
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (await isar.dailyStats.where().dateEqualTo(today).count() > 0) {
      await evaluateDaySuccess(today);
    }
    await _syncWidgets();
  }

  // Meal plan

  Future<List<PlannedMeal>> getMealPlan() => isar.plannedMeals.where().findAll();

  Future<void> savePlannedMeal(PlannedMeal meal) =>
      isar.writeTxn(() => isar.plannedMeals.put(meal));

  Future<void> deletePlannedMeal(Id id) =>
      isar.writeTxn(() => isar.plannedMeals.delete(id));

  /// Replaces everything planned on [days] with copies of [meals].
  Future<void> replaceDayMeals(Iterable<int> days, List<PlannedMeal> meals) {
    return isar.writeTxn(() async {
      for (final day in days) {
        await isar.plannedMeals.where().dayOfWeekEqualTo(day).deleteAll();
        await isar.plannedMeals.putAll([for (final meal in meals) meal.copyToDay(day)]);
      }
    });
  }

  Future<void> logPlannedMeal(PlannedMeal meal) =>
      addFoodLog(meal.toFoodLog(DateTime.now()));

  Future<List<FoodLog>> getAllFoodLogs() async {
    return await isar.foodLogs.where(sort: Sort.desc).anyTimestamp().findAll();
  }

  /// Diary foods whose name contains [query], newest first, each food once.
  Future<List<FoodLog>> searchFoodLogs(String query) async {
    final text = query.trim();
    if (text.isEmpty) return [];
    // Isar applies limit() before distinct, so the limit comes afterwards.
    final foods = await isar.foodLogs
        .where(sort: Sort.desc)
        .anyTimestamp()
        .filter()
        .foodNameContains(text, caseSensitive: false)
        .distinctByFoodName(caseSensitive: false)
        .distinctByBrandName(caseSensitive: false)
        .findAll();
    return foods.take(20).toList();
  }

  /// Suggestions for the food logger. Before anything is typed these are
  /// today's planned meals that have not been logged yet.
  Future<List<FoodLog>> suggestFoodsToLog(String query) async {
    if (query.isEmpty) return _asFoods(await _unloggedMealsToday());
    return searchFoods(query);
  }

  /// Suggestions for the meal planner, starting with recent foods.
  Future<List<FoodLog>> suggestFoodsToPlan(String query) =>
      query.isEmpty ? getDistinctRecentFoods() : searchFoods(query);

  /// Foods from the diary and the meal plan whose name contains [query].
  Future<List<FoodLog>> searchFoods(String query) async {
    final text = query.toLowerCase();
    final planned = (await getMealPlan()).where((m) => m.foodName.toLowerCase().contains(text));
    return _eachFoodOnce([...await searchFoodLogs(query), ..._asFoods(planned)]);
  }

  static List<FoodLog> _asFoods(Iterable<PlannedMeal> meals) =>
      [for (final meal in meals) meal.toFoodLog(DateTime.now())];

  Future<List<PlannedMeal>> _unloggedMealsToday() async {
    final meals = (await getMealPlan()).forDay(DateTime.now().weekday);
    if (meals.isEmpty) return meals;
    final logged = {for (final log in await getTodayFoodLogs()) log.plannedMealId};
    return meals.where((meal) => !logged.contains(meal.id)).toList();
  }

  /// Ticks off today's planned meal when the same food is logged another way.
  Future<void> _linkToPlan(FoodLog log) async {
    final now = DateTime.now();
    final at = log.timestamp;
    if (log.plannedMealId != null || at.year != now.year || at.month != now.month || at.day != now.day) {
      return;
    }
    final name = log.foodName.trim().toLowerCase();
    for (final meal in await _unloggedMealsToday()) {
      if (meal.foodName.toLowerCase() == name) {
        log.plannedMealId = meal.id;
        return;
      }
    }
  }

  /// The latest different foods in the diary, newest first.
  Future<List<FoodLog>> getDistinctRecentFoods({int limit = 10}) async {
    final foods = await isar.foodLogs
        .where(sort: Sort.desc)
        .anyTimestamp()
        .distinctByFoodName(caseSensitive: false)
        .distinctByBrandName(caseSensitive: false)
        .findAll();
    return foods.take(limit).toList();
  }

  static List<FoodLog> _eachFoodOnce(Iterable<FoodLog> foods) {
    final seen = <(String, String)>{};
    return [
      for (final food in foods)
        if (seen.add((food.foodName.toLowerCase(), (food.brandName ?? '').toLowerCase()))) food,
    ];
  }

  Future<Map<String, String>> _exportThumbnails(List<FoodLog> logs) async {
    final result = <String, String>{};
    for (final name in {for (final log in logs) log.thumbnail}) {
      final file = FoodThumbnails.file(name);
      if (file != null && await file.exists()) result[name!] = base64Encode(await file.readAsBytes());
    }
    return result;
  }

  /// Restores exported photos and returns the names that are now available.
  Future<Set<String>> _importThumbnails(Object? data) async {
    final names = <String>{};
    if (data is! Map<String, dynamic>) return names;
    for (final MapEntry(key: name, value: photo) in data.entries) {
      try {
        if (await FoodThumbnails.save(base64Decode(photo as String), name: name) != null) names.add(name);
      } catch (e) {
        debugPrint('Skipped a damaged thumbnail: $e');
      }
    }
    return names;
  }

  Future<String> exportFoodLogsAsJson() async {
    final logs = await getAllFoodLogs();
    final profile = await getUserProfile();
    final stats = await isar.dailyStats.where().sortByDateDesc().findAll();

    final exportData = {
      'exportDate': DateTime.now().toIso8601String(),
      'profile': profile != null ? {
        'goalType': profile.goalType,
        'tdeeGoal': profile.tdeeGoal,
        'proteinGoal': profile.proteinGoal,
        'carbsGoal': profile.carbsGoal,
        'fatGoal': profile.fatGoal,
        'dietPreference': profile.dietPreference,
        'height': profile.height,
        'weight': profile.weight,
        'activityLevel': profile.activityLevel,
        'weeklyGoals': [
          for (final goal in profile.weeklyGoals ?? const <MacroGoal>[])
            {
              'dayOfWeek': goal.dayOfWeek,
              'calories': goal.tdeeGoal,
              'protein': goal.proteinGoal,
              'carbs': goal.carbsGoal,
              'fat': goal.fatGoal,
            },
        ],
      } : null,
      'mealPlan': [
        for (final meal in await getMealPlan())
          {
            'dayOfWeek': meal.dayOfWeek,
            'minuteOfDay': meal.minuteOfDay,
            'name': meal.name,
            'foods': meal.foods,
            'calories': meal.calories,
            'protein': meal.protein,
            'carbs': meal.carbs,
            'fat': meal.fat,
            'brandName': meal.brandName,
            'fiber': meal.fiber,
            'sugar': meal.sugar,
            'sodium': meal.sodium,
          },
      ],
      'foodLogs': logs.map((log) => {
        'foodName': log.foodName,
        'brandName': log.brandName,
        'calories': log.calories,
        'protein': log.macros.protein,
        'carbs': log.macros.carbs,
        'fat': log.macros.fat,
        'fiber': log.macros.fiber,
        'sugar': log.macros.sugar,
        'sodium': log.macros.sodium,
        'timestamp': log.timestamp.toIso8601String(),
        'thumbnail': log.thumbnail,
      }).toList(),
      'thumbnails': await _exportThumbnails(logs),
      'dailyStats': stats.map((stat) => {
        'date': stat.date.toIso8601String(),
        'totalCalories': stat.totalCalories,
        'totalProtein': stat.totalProtein,
        'totalCarbs': stat.totalCarbs,
        'totalFat': stat.totalFat,
        'goalMetWithinRange': stat.goalMetWithinRange,
      }).toList(),
    };

    final encoder = JsonEncoder.withIndent('  ');
    return encoder.convert(exportData);
  }

  Future<void> generateSampleData() async {
    final now = DateTime.now();
    final random = Random();
    final sevenDaysAgo = DateTime(now.year, now.month, now.day - 7);

    await isar.writeTxn(() async {
      await isar.foodLogs.where()
          .timestampGreaterThan(sevenDaysAgo)
          .deleteAll();
      await isar.dailyStats.where()
          .dateGreaterThan(sevenDaysAgo)
          .deleteAll();
    });

    final sampleFoods = [
      {'name': 'Oatmeal with Berries', 'cal': 350, 'p': 12, 'c': 58, 'f': 8},
      {'name': 'Grilled Chicken Salad', 'cal': 450, 'p': 35, 'c': 15, 'f': 22},
      {'name': 'Salmon with Rice', 'cal': 550, 'p': 40, 'c': 45, 'f': 18},
      {'name': 'Greek Yogurt Parfait', 'cal': 280, 'p': 15, 'c': 35, 'f': 8},
      {'name': 'Turkey Sandwich', 'cal': 400, 'p': 28, 'c': 35, 'f': 14},
      {'name': 'Protein Smoothie', 'cal': 320, 'p': 25, 'c': 40, 'f': 5},
      {'name': 'Beef Stir Fry', 'cal': 500, 'p': 35, 'c': 30, 'f': 20},
      {'name': 'Mixed Nuts', 'cal': 180, 'p': 6, 'c': 8, 'f': 16},
    ];

    UserProfile profile;
    final existingProfile = await getUserProfile();
    if (existingProfile != null) {
      profile = existingProfile;
    } else {
      profile = UserProfile()
        ..tdeeGoal = 2000
        ..proteinGoal = 150
        ..carbsGoal = 250
        ..fatGoal = 65;
      await isar.writeTxn(() => isar.userProfiles.put(profile));
    }

    await isar.writeTxn(() async {
      for (int day = 6; day >= 0; day--) {
        final date = DateTime(now.year, now.month, now.day - day);
        int totalCal = 0;
        double totalP = 0, totalC = 0, totalF = 0;

        final meals = random.nextInt(3) + 3;
        for (int m = 0; m < meals; m++) {
          final food = sampleFoods[random.nextInt(sampleFoods.length)];
          final timestamp = DateTime(date.year, date.month, date.day,
              7 + m * 4 + random.nextInt(2), random.nextInt(60));

          final macros = Macros()
            ..protein = (food['p'] as int).toDouble()
            ..carbs = (food['c'] as int).toDouble()
            ..fat = (food['f'] as int).toDouble();

          final log = FoodLog()
            ..foodName = food['name'] as String
            ..calories = food['cal'] as int
            ..macros = macros
            ..timestamp = timestamp;

          await isar.foodLogs.put(log);

          totalCal += food['cal'] as int;
          totalP += (food['p'] as int).toDouble();
          totalC += (food['c'] as int).toDouble();
          totalF += (food['f'] as int).toDouble();
        }

        final stat = DailyStat()
          ..date = date
          ..totalCalories = totalCal
          ..totalProtein = totalP
          ..totalCarbs = totalC
          ..totalFat = totalF
          ..goalMetWithinRange = (totalCal - profile.getTdeeGoalForDay(date.weekday)).abs() < 200;

        await isar.dailyStats.put(stat);
      }
    });
  }

  Future<void> saveAiProviders(List<AIProvider> providers) async {
    await isar.writeTxn(() async {
      final profile = await isar.userProfiles.where().findFirst();
      if (profile != null) {
        profile.aiProviders = providers;
        await isar.userProfiles.put(profile);
      }
    });
  }

  static bool _isWeekday(Object? value) => value is int && value >= 1 && value <= 7;

  Future<void> importFoodLogsFromJson(String jsonString) async {
    final Map<String, dynamic> data = json.decode(jsonString);
    
    // Parse Profile if present
    if (data['profile'] != null) {
      final profileData = data['profile'] as Map<String, dynamic>;
      final profile = await getUserProfile();
      if (profile != null) {
        profile.goalType = profileData['goalType'] ?? profile.goalType;
        profile.tdeeGoal = (profileData['tdeeGoal'] as num?)?.toInt() ?? profile.tdeeGoal;
        profile.proteinGoal = (profileData['proteinGoal'] as num?)?.toDouble() ?? profile.proteinGoal;
        profile.carbsGoal = (profileData['carbsGoal'] as num?)?.toDouble() ?? profile.carbsGoal;
        profile.fatGoal = (profileData['fatGoal'] as num?)?.toDouble() ?? profile.fatGoal;
        profile.dietPreference = profileData['dietPreference'] as String? ?? profile.dietPreference;
        profile.height = (profileData['height'] as num?)?.toDouble() ?? profile.height;
        profile.weight = (profileData['weight'] as num?)?.toDouble() ?? profile.weight;
        profile.activityLevel = profileData['activityLevel'] ?? profile.activityLevel;
        final weeklyGoals = profileData['weeklyGoals'];
        if (weeklyGoals is List) {
          profile.weeklyGoals = [
            for (final goal in weeklyGoals.whereType<Map<String, dynamic>>())
              if (_isWeekday(goal['dayOfWeek']))
                MacroGoal()
                  ..dayOfWeek = goal['dayOfWeek'] as int
                  ..tdeeGoal = (goal['calories'] as num?)?.toInt()
                  ..proteinGoal = (goal['protein'] as num?)?.toDouble()
                  ..carbsGoal = (goal['carbs'] as num?)?.toDouble()
                  ..fatGoal = (goal['fat'] as num?)?.toDouble(),
          ];
        }
        await isar.writeTxn(() => isar.userProfiles.put(profile));
      }
    }

    final mealPlan = [
      for (final meal in (data['mealPlan'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>())
        if (_isWeekday(meal['dayOfWeek']))
          PlannedMeal()
            ..dayOfWeek = meal['dayOfWeek'] as int
            ..minuteOfDay = ((meal['minuteOfDay'] as num?)?.toInt() ?? 720).clamp(0, 1439)
            ..name = meal['name'] as String? ?? 'Meal'
            ..foods = meal['foods'] as String?
            ..calories = (meal['calories'] as num?)?.toInt() ?? 0
            ..protein = (meal['protein'] as num?)?.toDouble() ?? 0
            ..carbs = (meal['carbs'] as num?)?.toDouble() ?? 0
            ..fat = (meal['fat'] as num?)?.toDouble() ?? 0
            ..brandName = meal['brandName'] as String?
            ..fiber = (meal['fiber'] as num?)?.toDouble()
            ..sugar = (meal['sugar'] as num?)?.toDouble()
            ..sodium = (meal['sodium'] as num?)?.toDouble(),
    ];
    if (mealPlan.isNotEmpty) {
      await isar.writeTxn(() async {
        await isar.plannedMeals.clear();
        await isar.plannedMeals.putAll(mealPlan);
      });
    }

    final thumbnails = await _importThumbnails(data['thumbnails']);
    final foodLogsList = data['foodLogs'] as List<dynamic>? ?? [];
    final dailyStatsList = data['dailyStats'] as List<dynamic>? ?? [];

    await isar.writeTxn(() async {
      // Import Food Logs
      for (final logItem in foodLogsList) {
        if (logItem is! Map<String, dynamic>) continue;
        final timestampStr = logItem['timestamp'] as String?;
        final foodName = logItem['foodName'] as String? ?? '';
        final brandName = logItem['brandName'] as String?;
        final calories = (logItem['calories'] as num?)?.toInt() ?? 0;
        final protein = (logItem['protein'] as num?)?.toDouble();
        final carbs = (logItem['carbs'] as num?)?.toDouble();
        final fat = (logItem['fat'] as num?)?.toDouble();
        final fiber = (logItem['fiber'] as num?)?.toDouble();
        final sugar = (logItem['sugar'] as num?)?.toDouble();
        final sodium = (logItem['sodium'] as num?)?.toDouble();

        if (timestampStr == null) continue;
        final timestamp = DateTime.parse(timestampStr);

        // Duplicate check based on name and timestamp
        final existingLog = await isar.foodLogs.where()
            .timestampEqualTo(timestamp)
            .filter()
            .foodNameEqualTo(foodName)
            .findFirst();

        if (existingLog == null) {
          final macros = Macros()
            ..protein = protein
            ..carbs = carbs
            ..fat = fat
            ..fiber = fiber
            ..sugar = sugar
            ..sodium = sodium;

          final newLog = FoodLog()
            ..foodName = foodName
            ..brandName = brandName
            ..calories = calories
            ..timestamp = timestamp
            ..macros = macros
            ..thumbnail = thumbnails.contains(logItem['thumbnail']) ? logItem['thumbnail'] as String : null;

          await isar.foodLogs.put(newLog);
        }
      }

      // Import Daily Stats
      for (final statItem in dailyStatsList) {
        if (statItem is! Map<String, dynamic>) continue;
        final dateStr = statItem['date'] as String?;
        if (dateStr == null) continue;
        final date = DateTime.parse(dateStr);

        final totalCalories = (statItem['totalCalories'] as num?)?.toInt() ?? 0;
        final totalProtein = (statItem['totalProtein'] as num?)?.toDouble() ?? 0.0;
        final totalCarbs = (statItem['totalCarbs'] as num?)?.toDouble() ?? 0.0;
        final totalFat = (statItem['totalFat'] as num?)?.toDouble() ?? 0.0;
        final goalMetWithinRange = statItem['goalMetWithinRange'] as bool? ?? false;
        final weightEntry = (statItem['weightEntry'] as num?)?.toDouble();
        final bmi = (statItem['bmi'] as num?)?.toDouble();

        // Duplicate check based on date
        final existingStat = await isar.dailyStats.where()
            .dateEqualTo(date)
            .findFirst();

        if (existingStat != null) {
          // Update existing with imported values or cumulative
          existingStat.totalCalories = totalCalories;
          existingStat.totalProtein = totalProtein;
          existingStat.totalCarbs = totalCarbs;
          existingStat.totalFat = totalFat;
          existingStat.goalMetWithinRange = goalMetWithinRange;
          if (weightEntry != null) existingStat.weightEntry = weightEntry;
          if (bmi != null) existingStat.bmi = bmi;
          await isar.dailyStats.put(existingStat);
        } else {
          final newStat = DailyStat()
            ..date = date
            ..totalCalories = totalCalories
            ..totalProtein = totalProtein
            ..totalCarbs = totalCarbs
            ..totalFat = totalFat
            ..goalMetWithinRange = goalMetWithinRange
            ..weightEntry = weightEntry
            ..bmi = bmi;
          await isar.dailyStats.put(newStat);
        }
      }
    });

    await _syncWidgets();
  }

  Future<void> resetAllData() async {
    await isar.writeTxn(() async {
      await isar.userProfiles.clear();
      await isar.foodLogs.clear();
      await isar.dailyStats.clear();
      await isar.plannedMeals.clear();
    });
    await FoodThumbnails.deleteAll();
    await _syncWidgets();
  }
}
