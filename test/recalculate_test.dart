import 'dart:convert';
import 'dart:io';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/screens/progress_screen.dart';
import 'package:calorize/screens/settings/settings_screen.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/utils/macro_calculator.dart';
import 'package:calorize/utils/macro_split.dart';
import 'package:calorize/widgets/day_goal_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'test_database.dart';

const week = [1, 2, 3, 4, 5, 6, 7];

/// 80 kg, 180 cm, male, sedentary, 30: maintenance is 1780 * 1.2 = 2136 kcal.
UserProfile person() => UserProfile()
  ..weight = 80
  ..height = 180
  ..gender = 'Male'
  ..dob = DateTime(DateTime.now().year - 30)
  ..activityLevel = 'Sedentary'
  ..goalType = 'maintain'
  ..targetWeight = 80
  ..weightLossRate = 0.5
  ..isMetric = true
  ..dietPreference = 'Balanced'
  ..tdeeGoal = 2000
  ..proteinGoal = 135
  ..carbsGoal = 245
  ..fatGoal = 53.3;

void apply(UserProfile p, Set<int> days, int calories, String diet) =>
    p.applyTargets(days, MacroSplit.ofDiet(diet).toGoal(calories), diet: diet, fiber: 38, sugar: calories / 40);

List<int> calories(UserProfile p) => [for (final day in week) p.getTdeeGoalForDay(day)];

void main() {
  group('target', () {
    test('follows the goal and pace', () {
      expect(MacroCalculator.targetFor(person()), 2136);
      expect(MacroCalculator.targetFor(person()..goalType = 'lose'), 2136 - 550);
      expect(MacroCalculator.targetFor(person()..goalType = 'gain'), 2136 + 550);
      expect(MacroCalculator.targetFor(person()..weight = null), isNull);
    });

    test('a fast pace never suggests a starvation target', () {
      final small = person()
        ..gender = 'Female'
        ..weight = 45
        ..height = 150
        ..goalType = 'lose'
        ..weightLossRate = 0.9;
      // Maintenance is 1076 * 1.2 = 1291, so a 990 kcal deficit would leave 301.
      expect(MacroCalculator.targetFor(small), 1200);
      // Someone who already needs less than the minimum is never told to eat more.
      expect(MacroCalculator.calculateDailyTarget(tdee: 1100, goalType: 'lose', weightLossRate: 0.9), 1100);
    });
  });

  group('applying to days', () {
    test('every day replaces the default and all custom days', () {
      final p = person()..setDayGoals([6, 7], MacroSplit.ofDiet('Low Fat').toGoal(2500));
      apply(p, week.toSet(), 1800, 'High Protein');
      expect(calories(p), List.filled(7, 1800));
      expect(p.weeklyGoals, isEmpty);
      for (final day in week) {
        expect(MacroSplit.ofDay(p, day), MacroSplit.ofDiet('High Protein'));
      }
      expect((p.dietName, p.sugarGoal), ('High Protein', 45));
    });

    test('some days leave the others and the default alone', () {
      final p = person();
      apply(p, {1, 3}, 1800, 'Low Carb');
      expect(calories(p), [1800, 2000, 1800, 2000, 2000, 2000, 2000]);
      expect((p.tdeeGoal, p.dietName), (2000, 'Balanced'));
      expect(MacroSplit.ofDay(p, 1), MacroSplit.ofDiet('Low Carb'));
      expect(MacroSplit.ofDay(p, 2), MacroSplit.ofDiet('Balanced'));
    });

    test('every day on the default changes the default and keeps custom days', () {
      final p = person()..setDayGoals([6, 7], MacroSplit.ofDiet('Low Fat').toGoal(2500));
      apply(p, {1, 2, 3, 4, 5}, 1800, 'Low Carb');
      expect(calories(p), [1800, 1800, 1800, 1800, 1800, 2500, 2500]);
      expect(p.tdeeGoal, 1800);
      expect(MacroSplit.ofDay(p, 6), MacroSplit.ofDiet('Low Fat'));
    });

    test('a same-calorie diet change reaches custom days', () {
      final p = person()..setDayGoals([6], MacroSplit.ofDiet('Balanced').toGoal(2000));
      apply(p, week.toSet(), 2000, 'High Protein');
      expect(MacroSplit.ofDay(p, 6), MacroSplit.ofDiet('High Protein'));
    });

    test('any choice of days gives exactly those days the target', () {
      // Every mix of already custom days and chosen days.
      for (var custom = 0; custom < 128; custom++) {
        for (var chosen = 0; chosen < 128; chosen++) {
          Set<int> days(int bits) => {for (final d in week) if (bits & (1 << (d - 1)) != 0) d};
          final p = person()..setDayGoals(days(custom), MacroSplit.ofDiet('Low Fat').toGoal(2500));
          final before = calories(p);
          apply(p, days(chosen), 1800, 'Low Carb');
          expect(calories(p), [for (final d in week) days(chosen).contains(d) ? 1800 : before[d - 1]]);
        }
      }
    });
  });

  test('changing the goal keeps the target weight and pace valid', () {
    final p = person()..weightLossRate = 0.9;
    p.setGoalType('gain');
    expect((p.targetWeight, p.weightLossRate), (83, 0.5));
    p.setGoalType('lose');
    expect(p.targetWeight, 77);
    p.targetWeight = 70;
    p.setGoalType('lose');
    expect(p.targetWeight, 70);
    p.setGoalType('maintain');
    expect(p.targetWeight, 80);
  });

  test('every built-in diet is recognised from its saved grams', () {
    for (final diet in MacroCalculator.diets) {
      for (final kcal in [1200, 1777, 2136, 4000]) {
        final macros = MacroCalculator.calculateMacros(
          targetCalories: kcal, weightKg: 80, goalType: 'lose', gender: 'Male', age: 30, dietPreference: diet);
        final p = person()
          ..proteinGoal = macros['protein']
          ..carbsGoal = macros['carbs']
          ..fatGoal = macros['fat'];
        expect(p.dietName, diet);
      }
    }
  });

  group('screens', () {
    final db = DatabaseService();

    // The placeholder test font is far wider than the real one.
    setUpAll(() async {
      final inter = FontLoader('Inter');
      for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
        inter.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Inter-$weight.ttf').readAsBytesSync())));
      }
      await inter.load();
    });

    Future<void> waitFor(WidgetTester tester, Finder finder) async {
      for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(finder, findsWidgets);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<UserProfile> saved(WidgetTester tester) async =>
        (await tester.runAsync<UserProfile?>(db.getUserProfile))!;

    Future<void> open(WidgetTester tester, UserProfile profile,
        {Widget screen = const SettingsScreen(), String ready = 'Recalculate'}) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 1700);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        'custom_macro_presets': jsonEncode([
          {'name': 'Keto', 'calories': 3000, 'proteinPercentage': 25.0, 'carbsPercentage': 5.0, 'fatPercentage': 70.0},
        ]),
      });
      await tester.runAsync(() async {
        await openTestDatabase();
        await db.isar.writeTxn(() => db.isar.userProfiles.put(profile));
      });
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
      await waitFor(tester, find.text(ready));
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      var isClosed = false;
      closeTestDatabase().then((_) => isClosed = true);
      while (!isClosed) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
    }

    testWidgets('a saved preset goes to the chosen days only', (tester) async {
      await open(tester, person());
      expect(find.text('2000 → 2136 kcal'), findsOneWidget);
      await tester.tap(find.text('Recalculate'));
      await waitFor(tester, find.text('Save for every day'));

      await tester.tap(find.text('Keto'));
      for (final day in ['Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']) {
        await tester.tap(find.text(day));
      }
      await tester.pump();
      await tester.tap(find.text('Save for Monday'));
      await tester.pump();
      for (var i = 0; i < 100 && !(await saved(tester)).hasCustomGoal(1); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }

      final p = await saved(tester);
      expect(calories(p), [2136, 2000, 2000, 2000, 2000, 2000, 2000]);
      final keto = MacroSplit.ofDay(p, 1);
      expect((keto.protein, keto.carbs, keto.fat), (25, 5, 70));
      await close(tester);
    });

    testWidgets('custom days start unselected and a custom split is kept', (tester) async {
      await open(tester, person()..setDayGoals([7], MacroSplit.ofDiet('Low Fat').toGoal(2500)));
      await tester.tap(find.text('Diet preference'));
      await waitFor(tester, find.text('Save for 6 days'));
      await tester.tap(find.text('Custom'));
      await tester.pump();
      tester.widget<MacroSlider>(find.byType(MacroSlider).first).onChanged(40);
      await tester.pump();
      await tester.tap(find.text('Save for 6 days'));
      // The row stops offering a new number once the default matches.
      for (var i = 0; i < 100 && find.text('2000 → 2136 kcal').evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('2000 → 2136 kcal'), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Custom'), findsOneWidget);

      final p = await saved(tester);
      expect(calories(p), [2136, 2136, 2136, 2136, 2136, 2136, 2500]);
      expect(p.defaultSplit.protein, 40);
      await close(tester);
    });

    testWidgets('changing a detail offers new targets without applying them', (tester) async {
      await open(tester, person());
      await tester.tap(find.text('Goal'));
      await waitFor(tester, find.byType(ListWheelScrollView));
      await tester.drag(find.byType(ListWheelScrollView), const Offset(0, 32));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Save'));
      await waitFor(tester, find.text('New target: 1586 kcal'));
      final p = await saved(tester);
      expect((p.goalType, p.targetWeight, p.tdeeGoal), ('lose', 77, 2000));

      await tester.tap(find.text('Review'));
      await waitFor(tester, find.text('Save for every day'));
      expect(find.text('1586 kcal'), findsOneWidget);
      await close(tester);
    });

    Future<void> logWeight(WidgetTester tester, String kg) async {
      await tester.tap(find.text('Log Weight'));
      await waitFor(tester, find.byType(AlertDialog));
      await tester.enterText(find.byType(TextField), kg);
      await tester.tap(find.text('Save'));
      await tester.pump();
    }

    testWidgets('logging weight offers new targets', (tester) async {
      await open(tester, person()..goalType = 'lose'..targetWeight = 70..tdeeGoal = 1586,
          screen: const ProgressScreen(), ready: 'Log Weight');
      await logWeight(tester, '7');
      expect(find.byType(AlertDialog), findsOneWidget);
      expect((await saved(tester)).weight, 80);

      await tester.enterText(find.byType(TextField), '75');
      await tester.tap(find.text('Save'));
      // 50 kcal less at rest, 60 less a day.
      await waitFor(tester, find.text('New target: 1526 kcal'));
      expect((await saved(tester)).tdeeGoal, 1586);
      await close(tester);
    });

    testWidgets('reaching a goal and switching recalculates calories and macros', (tester) async {
      await open(tester, person()..goalType = 'lose'..targetWeight = 70..tdeeGoal = 1586,
          screen: const ProgressScreen(), ready: 'Log Weight');
      await logWeight(tester, '69.5');
      await waitFor(tester, find.text('Switch to Gain'));
      await tester.tap(find.text('Switch to Gain'));
      // (695 + 1125 - 150 + 5) * 1.2 = 2010, plus 550.
      await waitFor(tester, find.text('Save for every day'));
      expect(find.text('2560 kcal'), findsOneWidget);
      await tester.tap(find.text('Save for every day'));
      for (var i = 0; i < 100 && (await saved(tester)).tdeeGoal != 2560; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      final p = await saved(tester);
      expect((p.goalType, p.targetWeight, p.tdeeGoal), ('gain', 72.5, 2560));
      expect(p.proteinGoal, closeTo(2560 * 0.27 / 4, 0.01));
      await close(tester);
    });
  });
}
