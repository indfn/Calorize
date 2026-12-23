import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/data/models/planned_meal.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/screens/weekly_plan_screen.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/utils/meal_plan.dart';
import 'package:calorize/widgets/today_plan_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_database.dart';

void main() {
  final db = DatabaseService();

  /// Lets real database work finish until [finder] matches.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(finder, findsWidgets);
  }

  testWidgets('set a target, then plan the day from a template', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 1600);
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openTestDatabase();
      await db.isar.writeTxn(() => db.isar.userProfiles.put(
            UserProfile()..tdeeGoal = 2000..notificationsEnabled = false,
          ));
    });
    await tester.pumpWidget(const MaterialApp(home: WeeklyPlanScreen()));
    await waitFor(tester, find.text('Edit'));

    // Saturday gets its own target with no meals planned.
    await tester.tap(find.text('Sat'));
    await tester.pump();
    await tester.tap(find.byTooltip('50 kcal more'));
    await tester.pump();
    expect(find.text('Saturday'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);

    await tester.tap(find.text('3 meals + snack'));
    await waitFor(tester, find.text('2050 / 2050'));
    expect(find.text('Snack'), findsOneWidget);

    final (profile, plan) = (await tester.runAsync(
      () async => ((await db.getUserProfile())!, await db.getMealPlan()),
    ))!;
    expect((profile.getTdeeGoalForDay(6), profile.getTdeeGoalForDay(1)), (2050, 2000));
    expect((plan.length, plan.forDay(6).length), (4, 4));

    await tester.pumpWidget(const SizedBox());
    // Closing waits for work started in the test's fake clock, so keep pumping.
    var isClosed = false;
    closeTestDatabase().then((_) => isClosed = true);
    for (var i = 0; i < 100 && !isClosed; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(isClosed, isTrue);
  });

  testWidgets("today's card offers Log only for meals not logged yet", (tester) async {
    PlannedMeal meal(int id, String name) => PlannedMeal()
      ..id = id
      ..dayOfWeek = 1
      ..minuteOfDay = 480
      ..name = name
      ..calories = 500;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TodayPlanCard(
          meals: [meal(1, 'Breakfast'), meal(2, 'Lunch')],
          todayLogs: [FoodLog()..plannedMealId = 1],
        ),
      ),
    ));
    expect(find.byTooltip('Log Breakfast'), findsNothing);
    expect(find.byTooltip('Log Lunch'), findsOneWidget);
  });
}
