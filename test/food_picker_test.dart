import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/data/models/planned_meal.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/widgets/food_edit_sheet.dart';
import 'package:calorize/widgets/planned_meal_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_database.dart';

void main() {
  final db = DatabaseService();

  Future<void> waitUntil(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue);
  }

  Future<T> read<T>(WidgetTester tester, Future<T> Function() query) async =>
      (await tester.runAsync(query)) as T;

  Future<void> open(WidgetTester tester, Widget sheet) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1000);
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openTestDatabase();
      await db.addFoodLog(FoodLog()
        ..foodName = 'Greek yoghurt'
        ..brandName = 'Fage'
        ..calories = 146
        ..timestamp = DateTime(2026, 1, 1)
        ..macros = (Macros()
          ..protein = 15.5
          ..carbs = 6
          ..fat = 7.5
          ..fiber = 1
          ..sugar = 5
          ..sodium = 60));
    });
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    showModalBottomSheet<void>(
      context: tester.element(find.byType(Scaffold)),
      isScrollControlled: true,
      builder: (_) => sheet,
    );
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, Finder field) async {
    await tester.enterText(field, 'yog');
    await waitUntil(tester, () => find.text('Greek yoghurt, Fage').evaluate().isNotEmpty);
    await tester.tap(find.text('Greek yoghurt, Fage'));
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    var isClosed = false;
    closeTestDatabase().then((_) => isClosed = true);
    await waitUntil(tester, () => isClosed);
  }

  testWidgets('a picked food is logged once with all its values', (tester) async {
    await open(tester, const FoodEditSheet());
    await pick(tester, find.byType(TextFormField).first);
    await tester.tap(find.text('Log Meal'));
    await tester.tap(find.text('Log Meal'));
    await waitUntil(tester, () => find.byType(FoodEditSheet).evaluate().isEmpty);

    final logs = await read(tester, db.getAllFoodLogs);
    expect(logs, hasLength(2)); // The original and one new entry.
    final log = logs.first;
    final m = log.macros;
    expect((log.foodName, log.brandName, log.calories), ('Greek yoghurt', 'Fage', 146));
    expect((m.protein, m.carbs, m.fat, m.fiber, m.sugar, m.sodium), (15.5, 6, 7.5, 1, 5, 60));
    await close(tester);
  });

  for (final typesOver in [false, true]) {
    testWidgets('planner ${typesOver ? 'drops' : 'keeps'} the picked food\'s details', (tester) async {
      final meal = PlannedMeal()
        ..dayOfWeek = 1
        ..minuteOfDay = 480
        ..name = 'Breakfast'
        ..calories = 0;
      await open(tester, PlannedMealSheet(meal: meal, isNew: true));
      final field = find.widgetWithText(TextFormField, 'Food');
      await pick(tester, field);
      if (typesOver) await tester.enterText(field, 'Toast');
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await waitUntil(tester, () => find.byType(PlannedMealSheet).evaluate().isEmpty);

      final saved = (await read(tester, db.getMealPlan)).single;
      expect((saved.calories, saved.protein), (146, 15.5));
      expect(
        (saved.foods, saved.brandName, saved.fiber, saved.sodium),
        typesOver ? ('Toast', null, null, null) : ('Greek yoghurt', 'Fage', 1.0, 60.0),
      );
      await close(tester);
    });
  }
}
