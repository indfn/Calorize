import 'dart:io';
import 'dart:math';
import 'package:calorize/data/models/planned_meal.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/screens/camera_logging_screen.dart';
import 'package:calorize/screens/home_screen.dart';
import 'package:calorize/screens/onboarding/get_started_screen.dart';
import 'package:calorize/screens/onboarding/onboarding_screen.dart';
import 'package:calorize/screens/onboarding/plan_review_screen.dart';
import 'package:calorize/screens/settings/ai_providers_screen.dart';
import 'package:calorize/screens/settings/settings_screen.dart';
import 'package:calorize/screens/weekly_plan_screen.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/theme/app_theme.dart';
import 'package:calorize/utils/macro_split.dart';
import 'package:calorize/widgets/ai_provider_form.dart';
import 'package:calorize/widgets/day_goal_sheet.dart';
import 'package:calorize/widgets/day_picker_sheet.dart';
import 'package:calorize/widgets/dev_options_sheet.dart';
import 'package:calorize/widgets/fab_sheet.dart';
import 'package:calorize/widgets/food_edit_sheet.dart';
import 'package:calorize/widgets/macro_preset_sheet.dart';
import 'package:calorize/widgets/planned_meal_sheet.dart';
import 'package:calorize/widgets/recalculate_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'test_database.dart';

const screen = Size(360, 640);
const navigationButtons = 48.0;
const keyboard = 280.0;

/// Nothing tappable may end up under Android's navigation buttons.
void main() {
  setUpAll(() async {
    final inter = FontLoader('Inter');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      inter.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Inter-$weight.ttf').readAsBytesSync())));
    }
    await inter.load();

    // The barcode screen needs a camera. 2 means permission denied.
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const scanner = 'dev.steenbakker.mobile_scanner/scanner';
    messenger.setMockMethodCallHandler(const MethodChannel('$scanner/method'), (call) async => call.method == 'state' ? 2 : null);
    for (final events in ['event', 'deviceOrientation']) {
      messenger.setMockMethodCallHandler(MethodChannel('$scanner/$events'), (_) async => null);
    }
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> start(WidgetTester tester, Widget home) async {
    SharedPreferences.setMockInitialValues({
      'custom_macro_presets': '[{"name": "Mine", "calories": 2000}]',
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = screen;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: navigationButtons);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: navigationButtons);
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await openTestDatabase();
      final db = DatabaseService();
      await db.isar.writeTxn(() => db.isar.userProfiles.put(UserProfile()
        ..weight = 80
        ..height = 180
        ..gender = 'Male'
        ..dob = DateTime(1995)
        ..activityLevel = 'Sedentary'
        ..goalType = 'lose'
        ..targetWeight = 70
        ..isMetric = true
        ..tdeeGoal = 2000));
    });
    await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: home));
    await settle(tester);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    var isClosed = false;
    closeTestDatabase().then((_) => isClosed = true);
    while (!isClosed) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
  }

  /// Bottom edge of the lowest control once everything is scrolled into view.
  Future<double> lowestControl(WidgetTester tester, Finder area) async {
    final scrollables = find.descendant(of: area, matching: find.byType(Scrollable));
    for (final element in scrollables.evaluate().toList()) {
      final position = ((element as StatefulElement).state as ScrollableState).position;
      if (position.axis == Axis.vertical) {
        position.jumpTo(position.maxScrollExtent);
      }
    }
    await settle(tester);
    final controls = find.descendant(
      of: area,
      matching: find.byWidgetPredicate((w) => w is InkResponse || w is ButtonStyleButton || w is Switch || w is TextField),
    );
    expect(controls, findsWidgets);
    return [for (final e in controls.evaluate()) tester.getRect(find.byWidget(e.widget).first).bottom].reduce(max);
  }

  void sheet(String name, void Function(BuildContext) open, {bool typing = false}) {
    testWidgets('$name sheet', (tester) async {
      await start(tester, Builder(builder: (context) => TextButton(onPressed: () => open(context), child: const Text('open'))));
      await tester.tap(find.text('open'));
      await settle(tester);
      final area = find.byType(BottomSheet);
      final bottom = await lowestControl(tester, area);
      printOnFailure('$name ends at $bottom');
      expect(bottom, lessThanOrEqualTo(screen.height - navigationButtons - 8));
      expect(bottom, greaterThan(screen.height - navigationButtons - 60), reason: 'too much empty space');

      if (typing) {
        tester.view.padding = const FakeViewPadding(top: 24);
        tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
        await settle(tester);
        final raised = await lowestControl(tester, area);
        expect(raised, inInclusiveRange(screen.height - keyboard - 32, screen.height - keyboard - 8));
      }
      await finish(tester);
    });
  }

  void page(String name, Widget widget) {
    testWidgets('$name page', (tester) async {
      await start(tester, widget);
      final bottom = await lowestControl(tester, find.byType(Scaffold).first);
      expect(bottom, lessThanOrEqualTo(screen.height - navigationButtons));
      await finish(tester);
    });
  }

  void plain(BuildContext context, Widget child, {bool safe = false}) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: safe,
        builder: (_) => child,
      );

  sheet('add', (c) => showModalBottomSheet<void>(
        context: c,
        builder: (_) => AddOptionsSheet(onManualEntry: () {}, onBarcodeScan: () {}, onAiAnalysis: () {}),
      ));
  sheet('food', (c) => plain(c, const FoodEditSheet()), typing: true);
  sheet('day goal', (c) => DayGoalSheet.show(c, dayName: 'Monday', calories: 2000, split: MacroSplit.ofDiet('Balanced')),
      typing: true);
  sheet('day picker', (c) => showDayPicker(c, title: 'Repeat', fromDay: 1));
  sheet('planned meal', (c) => PlannedMealSheet.show(
        c,
        PlannedMeal()..dayOfWeek = 1..minuteOfDay = 480..name = 'Breakfast'..calories = 300,
      ), typing: true);
  sheet('recalculate', RecalculateSheet.show);
  sheet('presets', (c) => plain(
        c,
        MacroPresetSheet(currentCalories: 2000, proteinPct: 27, carbsPct: 49, fatPct: 24, onPresetSelected: (_, _, _, _) {}),
        safe: true,
      ));
  sheet('AI provider', (c) => plain(c, const AiProviderForm(), safe: true), typing: true);
  sheet('developer', showDevOptionsSheet);

  for (final row in ['Goal', 'Weight', 'Target weight', 'Height', 'Gender', 'Activity level', 'Goal breakdown']) {
    testWidgets('$row picker', (tester) async {
      await start(tester, const SettingsScreen());
      await tester.scrollUntilVisible(find.text(row), 80, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.text(row));
      await settle(tester);
      await tester.tap(find.text(row));
      await settle(tester);
      final button = find.descendant(of: find.byType(BottomSheet), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
      expect(button, findsWidgets);
      if (row == 'Goal breakdown') await tester.ensureVisible(button.last);
      await settle(tester);
      expect(tester.getRect(button.last).bottom, lessThanOrEqualTo(screen.height - navigationButtons - 8));
      await finish(tester);
    });
  }

  page('barcode', const CameraLoggingScreen());
  page('home', const HomeScreen());
  page('settings', const SettingsScreen());
  page('weekly plan', const WeeklyPlanScreen());
  page('AI providers', const AiProvidersScreen());
  page('get started', const GetStartedScreen());
  page('onboarding', const OnboardingScreen());
  page('plan review', const PlanReviewScreen(
    calories: 2000,
    macros: {'protein': 135, 'carbs': 245, 'fat': 53, 'fiber': 38, 'sugar': 50, 'sodium': 2300},
    weeksToGoal: 10,
    userProfileData: {},
  ));
}
