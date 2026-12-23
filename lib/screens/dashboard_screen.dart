import 'dart:async';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:calorize/widgets/date_strip.dart';
import 'package:calorize/widgets/streak_icon.dart';
import 'package:isar/isar.dart';
import 'package:calorize/data/models/planned_meal.dart';
import 'package:calorize/utils/meal_plan.dart';
import 'package:calorize/widgets/today_plan_card.dart';

import 'package:calorize/services/database_service.dart';
import 'package:calorize/services/food_sourcing_service.dart';
import 'package:calorize/widgets/dashboard_carousel.dart';
import 'package:calorize/widgets/recently_uploaded_list.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/data/models/daily_stat.dart';
import 'package:calorize/widgets/food_edit_sheet.dart';
import 'package:calorize/screens/camera_logging_screen.dart';
import 'package:calorize/widgets/fab_sheet.dart';
import 'package:calorize/widgets/analyze_view.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with WidgetsBindingObserver {
  int _streak = 0;
  UserProfile? _userProfile;
  DailyStat? _todayStat;
  Map<DateTime, bool> _weeklySuccess = {};
  List<PlannedMeal> _todayMeals = [];

  final _db = DatabaseService();
  final _subscriptions = <StreamSubscription<void>>[];
  late Stream<List<FoodLog>> _todayLogs;
  late DateTime _today;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startDay();

    for (final changes in [
      _db.isar.dailyStats.watchLazy(),
      _db.isar.userProfiles.watchLazy(),
      _db.isar.plannedMeals.watchLazy(),
    ]) {
      _subscriptions.add(changes.listen((_) => _refresh()));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back after midnight must show the new day.
    if (state == AppLifecycleState.resumed && _dateToday() != _today) {
      setState(_startDay);
    }
  }

  static DateTime _dateToday() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  void _startDay() {
    _today = _dateToday();
    _todayLogs = _db.watchTodayFoodLogs();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final (streak, profile, stat, success, plan) = await (
        _db.getCurrentStreak(),
        _db.getUserProfile(),
        _db.isar.dailyStats.where().dateEqualTo(_today).findFirst(),
        _db.getWeeklySuccessStatus(),
        _db.getMealPlan(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _streak = streak;
        _userProfile = profile;
        _todayStat = stat;
        _weeklySuccess = success;
        _todayMeals = plan.forDay(_today.weekday);
      });
    } catch (e) {
      debugPrint('Failed to load dashboard: $e');
    }
  }

  void _showStreakDetails() {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.local_fire_department_rounded,
                color: Color(0xFFFF9F43),
                size: 48,
              ),
              const SizedBox(height: 16),
              Text(
                '$_streak Day Streak!',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).textTheme.bodyLarge?.color,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'You have maintained a streak of $_streak days.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  color: Theme.of(context).textTheme.bodyMedium?.color,
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '🔥 Keep logging your meals every day to keep the flame burning! Consistency is key to reaching your goals.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Theme.of(context).textTheme.bodyMedium?.color,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'Got it!',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _handleManualEntry() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const FoodEditSheet(),
    );
  }

  void _showAddOptionsSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => AddOptionsSheet(
        onManualEntry: () {
          Navigator.pop(context);
          _handleManualEntry();
        },
        onBarcodeScan: () {
          Navigator.pop(context);
          _handleBarcodeScan();
        },
        onAiAnalysis: () {
          Navigator.pop(context);
          _handleAiAnalysis();
        },
      ),
    );
  }

  void _handleBarcodeScan() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const CameraLoggingScreen(initialBarcodeMode: true),
      ),
    );
  }

  Future<void> _handleAiAnalysis() async {
    try {
      final imageFile = await FoodSourcingService.pickPhoto(ImageSource.camera);
      if (imageFile != null && mounted) {
        try {
          await showDialog(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => AnalyzeView(
              imageFile: imageFile,
              onCancel: () => Navigator.pop(ctx),
              onSuccess: (log) {
                Navigator.pop(ctx);
                if (mounted) {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (context) => FoodEditSheet(initialLog: log),
                  );
                }
              },
              onAnalyze: (contextText, onStatusChanged) async {
                return await FoodSourcingService().analyzeImage(
                  imageFile,
                  contextText,
                  onStatusChanged: onStatusChanged,
                );
              },
            ),
          );
        } finally {
          try {
            await imageFile.delete();
          } catch (_) {}
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error picking image: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: FloatingActionButton(
          backgroundColor: Theme.of(context).brightness == Brightness.dark 
            ? Colors.white 
            : Colors.black,
          foregroundColor: Theme.of(context).brightness == Brightness.dark 
            ? Colors.black 
            : Colors.white,
          onPressed: _showAddOptionsSheet,
          child: const Icon(Icons.add),
        ),
      ),
      body: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              children: [
                const SizedBox(height: 16),
                // Header Row
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Logo & Title
                      Flexible(
                        child: Image.asset(
                          Theme.of(context).brightness == Brightness.dark 
                            ? 'assets/logo_text_dark.png' 
                            : 'assets/logo_text.png',
                          height: 40,
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(width: 16),
                      // Streak Icon
                      StreakIcon(
                        streakCount: _streak,
                        onTap: _showStreakDetails,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                // Date Strip
                DateStrip(successStatus: _weeklySuccess),
                
                // Rest of the dashboard content will go here
                const SizedBox(height: 24),
                StreamBuilder<List<FoodLog>>(
                  stream: _todayLogs,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Center(
                        child: Text(
                          'Failed to load meals: ${snapshot.error}',
                          style: TextStyle(fontFamily: 'Inter', color: Colors.red),
                        ),
                      );
                    }
                    final todayLogs = snapshot.data ?? [];
                    return Column(
                      children: [
                        DashboardCarousel(
                          userProfile: _userProfile,
                          todayLogs: todayLogs,
                          todayStat: _todayStat,
                        ),
                        const SizedBox(height: 24),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: TodayPlanCard(meals: _todayMeals, todayLogs: todayLogs),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),
                const RecentlyUploadedList(),
                const SizedBox(height: 96),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
