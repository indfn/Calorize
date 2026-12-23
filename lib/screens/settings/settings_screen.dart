import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/utils/macro_calculator.dart';
import 'package:calorize/providers/theme_provider.dart';
import 'package:intl/intl.dart';
import 'package:isar/isar.dart';
import 'package:calorize/services/notification_service.dart';
import 'package:calorize/screens/onboarding/get_started_screen.dart';
import 'package:calorize/screens/weekly_plan_screen.dart';
import 'package:calorize/widgets/section_card.dart';
import 'package:calorize/screens/settings/ai_providers_screen.dart';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  UserProfile? _userProfile;
  bool _isLoading = true;
  bool _hasUnsavedChanges = false;
  int? _suggestedTdee;
  int? _suggestedProtein;
  int? _suggestedCarbs;
  int? _suggestedFat;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final isar = DatabaseService().isar;
    final profile = await isar.userProfiles.where().findFirst();
    
    // Legacy Data Fix: Ensure valid times and Timezone
    if (profile != null) {
      bool needsUpdate = false;
      
      // Fix 1: Timezone Migration (The -9223... fix)
      // If offset is outside reasonable bounds (-12 to +14), reset to 8 (Singapore)
      if (profile.utcOffset < -12 || profile.utcOffset > 14) {
        profile.utcOffset = 8; 
        needsUpdate = true;
      }

      // Fix 2: Notification Times
      if (profile.breakfastTime < 0 || profile.breakfastTime > 1439) {
        profile.breakfastTime = 480; needsUpdate = true;
      }
      if (profile.lunchTime < 0 || profile.lunchTime > 1439) {
        profile.lunchTime = 780; needsUpdate = true;
      }
      if (profile.dinnerTime < 0 || profile.dinnerTime > 1439) {
        profile.dinnerTime = 1140; needsUpdate = true;
      }

      if (needsUpdate) {
        await isar.writeTxn(() => isar.userProfiles.put(profile));
      }
    }
    
    if (!mounted) return;
    setState(() {
      _userProfile = profile;
      _isLoading = false;
    });
  }

  Future<void> _updateProfile() async {
    if (_userProfile == null) return;

    final age = MacroCalculator.calculateAge(_userProfile!.dob!);
    final bmr = MacroCalculator.calculateBMR(
      weightKg: _userProfile!.weight!,
      heightCm: _userProfile!.height!,
      age: age,
      gender: _userProfile!.gender!,
    );
    final tdee = MacroCalculator.calculateTDEE(
      bmr: bmr,
      activityLevel: _userProfile!.activityLevel!,
    );
    final dailyTarget = MacroCalculator.calculateDailyTarget(
      tdee: tdee,
      goalType: _userProfile!.goalType!,
      weightLossRate: _userProfile!.weightLossRate ?? 0.5,
    );
    
    // Validate Percentages
    if (_userProfile!.proteinPercentage <= 0 || _userProfile!.carbsPercentage <= 0 || _userProfile!.fatPercentage <= 0) {
      final ratios = MacroCalculator.getRatiosForDiet(_userProfile!.dietPreference ?? 'Balanced');
      _userProfile!.proteinPercentage = ratios['protein']! * 100;
      _userProfile!.carbsPercentage = ratios['carbs']! * 100;
      _userProfile!.fatPercentage = ratios['fat']! * 100;
    }

    final micros = MacroCalculator.calculateMacros(
      targetCalories: dailyTarget,
      weightKg: _userProfile!.weight!,
      goalType: _userProfile!.goalType!,
      dietPreference: _userProfile!.dietPreference ?? 'Balanced',
      gender: _userProfile!.gender!,
      age: age,
    );

    _userProfile!
      ..tdeeGoal = dailyTarget
      ..proteinGoal = (dailyTarget * _userProfile!.proteinPercentage / 100) / 4
      ..fatGoal = (dailyTarget * _userProfile!.fatPercentage / 100) / 9
      ..carbsGoal = (dailyTarget * _userProfile!.carbsPercentage / 100) / 4
      ..fiberGoal = micros['fiber']
      ..sugarGoal = micros['sugar']
      ..sodiumGoal = micros['sodium'];

    final isar = DatabaseService().isar;
    await isar.writeTxn(() async {
      await isar.userProfiles.put(_userProfile!);
    });

    setState(() {}); 
  }

  Future<void> _lightSaveProfile() async {
    final isar = DatabaseService().isar;
    await isar.writeTxn(() => isar.userProfiles.put(_userProfile!));
  }

  bool get _hasCustomDays => _userProfile?.weeklyGoals?.isNotEmpty ?? false;

  void _calculateSuggested() {
    if (_userProfile == null ||
        _userProfile!.dob == null ||
        _userProfile!.weight == null ||
        _userProfile!.height == null ||
        _userProfile!.gender == null ||
        _userProfile!.activityLevel == null) return;
    final age = MacroCalculator.calculateAge(_userProfile!.dob!);
    final bmr = MacroCalculator.calculateBMR(
      weightKg: _userProfile!.weight!,
      heightCm: _userProfile!.height!,
      age: age,
      gender: _userProfile!.gender!,
    );
    final tdee = MacroCalculator.calculateTDEE(
      bmr: bmr,
      activityLevel: _userProfile!.activityLevel!,
    );
    _suggestedTdee = MacroCalculator.calculateDailyTarget(
      tdee: tdee,
      goalType: _userProfile!.goalType!,
      weightLossRate: _userProfile!.weightLossRate ?? 0.5,
    );
    final ratios = MacroCalculator.getRatiosForDiet(_userProfile!.dietPreference ?? 'Balanced');
    _suggestedProtein = ((_suggestedTdee! * ratios['protein']!) / 4).round();
    _suggestedCarbs = ((_suggestedTdee! * ratios['carbs']!) / 4).round();
    _suggestedFat = ((_suggestedTdee! * ratios['fat']!) / 9).round();
  }

  Future<void> _applyRecalculation(BuildContext ctx, {required bool applyToAllDays}) async {
    final oldTdee = _userProfile?.tdeeGoal ?? _suggestedTdee ?? 2000;

    await _updateProfile();

    if (applyToAllDays && _userProfile?.weeklyGoals != null && _userProfile!.weeklyGoals!.isNotEmpty) {
      final newTdee = _suggestedTdee ?? oldTdee;
      if (oldTdee > 0 && oldTdee != newTdee) {
        final ratio = newTdee / oldTdee;
        for (final goal in _userProfile!.weeklyGoals!) {
          if (goal.tdeeGoal != null) {
            goal
              ..tdeeGoal = (goal.tdeeGoal! * ratio).round()
              ..proteinGoal = goal.proteinGoal == null ? null : goal.proteinGoal! * ratio
              ..carbsGoal = goal.carbsGoal == null ? null : goal.carbsGoal! * ratio
              ..fatGoal = goal.fatGoal == null ? null : goal.fatGoal! * ratio;
          }
        }
        final isar = DatabaseService().isar;
        await isar.writeTxn(() => isar.userProfiles.put(_userProfile!));
      }
    }

    if (ctx.mounted) Navigator.pop(ctx);
    setState(() {
      _hasUnsavedChanges = false;
      _suggestedTdee = null;
      _suggestedProtein = null;
      _suggestedCarbs = null;
      _suggestedFat = null;
    });
  }

  void _showRecalculationSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Suggested Goals',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                _buildSuggestionRow('Calories', '$_suggestedTdee kcal', scheme),
                const SizedBox(height: 8),
                _buildSuggestionRow('Protein', '${_suggestedProtein ?? 0}g', scheme),
                const SizedBox(height: 8),
                _buildSuggestionRow('Carbs', '${_suggestedCarbs ?? 0}g', scheme),
                const SizedBox(height: 8),
                _buildSuggestionRow('Fat', '${_suggestedFat ?? 0}g', scheme),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => _applyRecalculation(ctx, applyToAllDays: true),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  child: Text(_hasCustomDays ? 'Update every day' : 'Use these goals'),
                ),
                if (_hasCustomDays) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => _applyRecalculation(ctx, applyToAllDays: false),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    child: const Text('Keep my custom days'),
                  ),
                ],
                const SizedBox(height: 8),
                Center(
                  child: TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Dismiss'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showCalculationBreakdown(UserProfile p, ColorScheme scheme) {
    if (p.dob == null || p.weight == null || p.height == null || p.gender == null || p.activityLevel == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Complete your profile first')),
      );
      return;
    }

    final age = MacroCalculator.calculateAge(p.dob!);
    final bmr = MacroCalculator.calculateBMR(
      weightKg: p.weight!,
      heightCm: p.height!,
      age: age,
      gender: p.gender!,
    );
    final tdee = MacroCalculator.calculateTDEE(
      bmr: bmr,
      activityLevel: p.activityLevel!,
    );
    final dailyTarget = MacroCalculator.calculateDailyTarget(
      tdee: tdee,
      goalType: p.goalType!,
      weightLossRate: p.weightLossRate ?? 0.5,
    );

    final genderAdjustment = p.gender == 'Male' ? '+5' : '-161';
    final activityMultiplier = _activityMultiplierLabel(p.activityLevel!);
    final goalLabel = p.goalType == 'lose'
        ? 'Deficit'
        : p.goalType == 'gain'
            ? 'Surplus'
            : 'Maintain';
    final adjustment = p.goalType == 'maintain'
        ? 0
        : ((p.weightLossRate ?? 0.5) * 7700 / 7).round();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final s = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40, height: 4,
                    decoration: BoxDecoration(
                      color: s.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text('Calculation Breakdown',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text('How your numbers are calculated',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: s.onSurfaceVariant),
                ),
                const SizedBox(height: 20),
                _buildBreakdownSection('Basal Metabolic Rate (BMR)', s, children: [
                  Text(
                    '10 × weight + 6.25 × height − 5 × age $genderAdjustment',
                    style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: s.onSurfaceVariant, fontStyle: FontStyle.italic),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '10 × ${p.weight!.toStringAsFixed(0)} + 6.25 × ${p.height!.toStringAsFixed(0)} − 5 × $age $genderAdjustment',
                    style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: s.onSurfaceVariant),
                  ),
                  const SizedBox(height: 6),
                  _buildBreakdownRow('BMR', '$bmr kcal/day', s, bold: true),
                ]),
                const SizedBox(height: 16),
                _buildBreakdownSection('Total Daily Energy Expenditure', s, children: [
                  Text(
                    'BMR × Activity Multiplier ($activityMultiplier)',
                    style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: s.onSurfaceVariant, fontStyle: FontStyle.italic),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$bmr × ${_activityMultiplierValue(p.activityLevel!)}',
                    style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: s.onSurfaceVariant),
                  ),
                  const SizedBox(height: 6),
                  _buildBreakdownRow('TDEE (Maintenance)', '$tdee kcal/day', s, bold: true),
                ]),
                const SizedBox(height: 16),
                _buildBreakdownSection('Daily Calorie Target', s, children: [
                  Text(
                    goalLabel == 'Maintain'
                        ? 'TDEE (no adjustment needed)'
                        : 'TDEE $goalLabel Adjustment',
                    style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: s.onSurfaceVariant, fontStyle: FontStyle.italic),
                  ),
                  if (goalLabel != 'Maintain') ...[
                    const SizedBox(height: 4),
                    Text(
                      '${p.goalType == 'lose' ? '-' : '+'}$adjustment kcal/day (${(p.weightLossRate ?? 0.5).toStringAsFixed(1)} kg/week × 7700 ÷ 7)',
                      style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: s.onSurfaceVariant),
                    ),
                  ],
                  const SizedBox(height: 6),
                  _buildBreakdownRow('Daily Target', '$dailyTarget kcal/day', s, bold: true),
                  const SizedBox(height: 4),
                  _buildBreakdownRow('Diet Preference', p.dietPreference ?? 'Balanced', s),
                  _buildBreakdownRow('Protein', '${p.proteinPercentage.toStringAsFixed(0)}% ÷ 4 kcal/g = ${((dailyTarget * p.proteinPercentage / 100) / 4).toStringAsFixed(0)}g', s),
                  _buildBreakdownRow('Carbs', '${p.carbsPercentage.toStringAsFixed(0)}% ÷ 4 kcal/g = ${((dailyTarget * p.carbsPercentage / 100) / 4).toStringAsFixed(0)}g', s),
                  _buildBreakdownRow('Fat', '${p.fatPercentage.toStringAsFixed(0)}% ÷ 9 kcal/g = ${((dailyTarget * p.fatPercentage / 100) / 9).toStringAsFixed(0)}g', s),
                ]),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Close'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(height: MediaQuery.of(ctx).padding.bottom + 16),
              ],
            ),
          ),
        );
      },
    );
  }

  String _activityMultiplierLabel(String level) {
    switch (level) {
      case 'Sedentary': return '1.2 (Little or no exercise)';
      case 'Light': return '1.375 (Light exercise 1-3 days/week)';
      case 'Moderate': return '1.55 (Moderate exercise 3-5 days/week)';
      case 'Active': return '1.725 (Hard exercise 6-7 days/week)';
      case 'Very Active': return '1.93 (Very hard exercise & physical job)';
      case 'Extra Active': return '1.93 (Extra active lifestyle)';
      default: return '1.2';
    }
  }

  double _activityMultiplierValue(String level) {
    switch (level) {
      case 'Sedentary': return 1.2;
      case 'Light': return 1.375;
      case 'Moderate': return 1.55;
      case 'Active': return 1.725;
      case 'Very Active': return 1.93;
      case 'Extra Active': return 1.93;
      default: return 1.2;
    }
  }

  Widget _buildSuggestionRow(String label, String value, ColorScheme scheme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: scheme.onSurfaceVariant)),
        Text(value, style: TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _buildBreakdownSection(String title, ColorScheme s, {required List<Widget> children}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: s.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: s.outlineVariant.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600, color: s.primary)),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Widget _buildBreakdownRow(String label, String value, ColorScheme s, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(label, style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: s.onSurfaceVariant)),
          ),
          Expanded(
            child: Text(value, style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
              color: s.onSurface,
            )),
          ),
        ],
      ),
    );
  }

  Future<void> _updateTheme(String mode) async {
    setState(() => _userProfile!.themeMode = mode);
    final isar = DatabaseService().isar;
    await isar.writeTxn(() async {
      await isar.userProfiles.put(_userProfile!);
    });
    if (mounted) {
      Provider.of<ThemeProvider>(context, listen: false).setThemeMode(mode);
    }
  }

  Widget _buildRecalBanner(ColorScheme scheme) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Suggested goals available',
                  style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 15),
                ),
              ),
              IconButton(
                icon: Icon(Icons.close, size: 18),
                onPressed: () => setState(() => _hasUnsavedChanges = false),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'New goals: $_suggestedTdee cal/day  ·  P${_suggestedProtein ?? 0}g  ·  C${_suggestedCarbs ?? 0}g  ·  F${_suggestedFat ?? 0}g',
            style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonal(
              onPressed: _showRecalculationSheet,
              child: const Text('View & Apply'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveAndSuggest() async {
    await _lightSaveProfile();
    _calculateSuggested();
    if (mounted) setState(() => _hasUnsavedChanges = true);
  }

  Widget _buildGoalsSection() {
    final p = _userProfile!;
    return SectionCard(
      title: 'Goals',
      children: [
        SettingsRow(
          icon: Icons.calendar_month_outlined,
          label: 'Weekly plan',
          value: '${p.getTdeeGoalForDay(DateTime.now().weekday)} kcal today',
          onTap: () => WeeklyPlanScreen.open(context).then((_) => _loadProfile()),
        ),
        SettingsRow(
          icon: Icons.calculate_outlined,
          label: 'Goal breakdown',
          onTap: () => _showCalculationBreakdown(p, Theme.of(context).colorScheme),
        ),
      ],
    );
  }

  Widget _buildAiSection() {
    final providers = _userProfile!.aiProviders ?? [];
    final active = providers.where((p) => p.isEnabled ?? true).toList();
    return SectionCard(
      title: 'AI',
      children: [
        SettingsRow(
          icon: Icons.auto_awesome,
          label: 'AI providers',
          subtitle: active.isEmpty
              ? 'None yet'
              : active.map((p) => p.name ?? 'Provider').join(', '),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AiProvidersScreen()),
            ).then((_) => _loadProfile());
          },
        ),
      ],
    );
  }

  Widget _buildProfileSection(bool isMetric) {
    final p = _userProfile!;
    return SectionCard(
      title: 'About you',
      children: [
        SettingsRow(
          icon: Icons.flag_outlined,
          label: 'Goal',
          value: toBeginningOfSentenceCase(p.goalType!),
          onTap: () => _showOptionsPicker('Goal', ['LOSE', 'MAINTAIN', 'GAIN'], (val) async {
            final newGoal = val.toLowerCase();
            setState(() {
              p.goalType = newGoal;
              final currentWeight = p.weight!;
              final targetWeight = p.targetWeight ?? currentWeight;
              if (newGoal == 'maintain' ||
                  (newGoal == 'lose' && targetWeight > currentWeight) ||
                  (newGoal == 'gain' && targetWeight < currentWeight)) {
                p.targetWeight = currentWeight;
              }
            });
            await _saveAndSuggest();
          }),
        ),
        SettingsRow(
          icon: Icons.monitor_weight_outlined,
          label: 'Weight',
          value: _formatWeight(p.weight!, isMetric),
          onTap: () => _showWeightPicker(isMetric),
        ),
        SettingsRow(
          icon: Icons.track_changes,
          label: 'Target weight',
          value: _formatWeight(p.targetWeight ?? p.weight!, isMetric),
          onTap: () => _showTargetWeightPicker(isMetric),
        ),
        if (p.goalType != 'maintain')
          SettingsRow(
            icon: Icons.speed,
            label: 'Weekly pace',
            value: _formatWeeklyPace(p.weightLossRate ?? 0.5, isMetric),
            onTap: () => _showWeeklyPacePicker(isMetric),
          ),
        SettingsRow(
          icon: Icons.height,
          label: 'Height',
          value: _formatHeight(p.height!, isMetric),
          onTap: () => _showHeightPicker(isMetric),
        ),
        SettingsRow(
          icon: Icons.person_outline,
          label: 'Gender',
          value: p.gender!,
          onTap: () => _showOptionsPicker('Gender', ['Male', 'Female'], (val) async {
            setState(() => p.gender = val);
            await _saveAndSuggest();
          }),
        ),
        SettingsRow(
          icon: Icons.directions_run,
          label: 'Activity level',
          value: p.activityLevel!,
          onTap: () => _showOptionsPicker(
            'Activity Level',
            ['Sedentary', 'Light', 'Moderate', 'Active', 'Very Active', 'Extra Active'],
            (val) async {
              setState(() => p.activityLevel = val);
              await _saveAndSuggest();
            },
          ),
        ),
        SettingsRow(
          icon: Icons.pie_chart_outline,
          label: 'Diet preference',
          value: p.dietPreference ?? 'Balanced',
          onTap: () => _showOptionsPicker(
            'Diet Preference',
            ['Balanced', 'Low Fat', 'Low Carb', 'High Protein', 'Custom'],
            (val) async {
              setState(() {
                p.dietPreference = val;
                final ratios = MacroCalculator.getRatiosForDiet(val);
                p.proteinPercentage = ratios['protein']! * 100;
                p.carbsPercentage = ratios['carbs']! * 100;
                p.fatPercentage = ratios['fat']! * 100;
              });
              await _saveAndSuggest();
            },
          ),
        ),
      ],
    );
  }

  Widget _buildRemindersSection() {
    final p = _userProfile!;

    Future<void> saveAndSchedule() async {
      await _lightSaveProfile();
      await NotificationService().scheduleDailyNotifications(p);
    }

    Widget timeRow(IconData icon, String meal, int minutes, void Function(int) assign) {
      return SettingsRow(
        icon: icon,
        label: meal,
        value: _formatTime(minutes),
        onTap: () => _showTimePicker('$meal reminder', minutes, (picked) async {
          setState(() => assign(picked));
          await saveAndSchedule();
        }),
      );
    }

    return SectionCard(
      title: 'Reminders',
      children: [
        _switchRow(
          icon: Icons.notifications_none,
          label: 'Meal reminders',
          value: p.notificationsEnabled,
          onChanged: (value) async {
            setState(() => p.notificationsEnabled = value);
            await saveAndSchedule();
          },
        ),
        if (p.notificationsEnabled) ...[
          timeRow(Icons.wb_twilight, 'Breakfast', p.breakfastTime, (m) => p.breakfastTime = m),
          timeRow(Icons.wb_sunny_outlined, 'Lunch', p.lunchTime, (m) => p.lunchTime = m),
          timeRow(Icons.nights_stay_outlined, 'Dinner', p.dinnerTime, (m) => p.dinnerTime = m),
        ],
      ],
    );
  }

  Widget _switchRow({
    required IconData icon,
    required String label,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return MergeSemantics(
      child: SettingsRow(
        icon: icon,
        label: label,
        subtitle: subtitle,
        onTap: () => onChanged(!value),
        trailing: Switch(value: value, onChanged: onChanged),
      ),
    );
  }

  Widget _buildPreferencesSection() {
    final p = _userProfile!;
    return SectionCard(
      title: 'Preferences',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'system', label: Text('Auto'), icon: Icon(Icons.brightness_auto_outlined)),
              ButtonSegment(value: 'light', label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
              ButtonSegment(value: 'dark', label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
            ],
            selected: {p.themeMode},
            showSelectedIcon: false,
            onSelectionChanged: (selection) => _updateTheme(selection.first),
          ),
        ),
        _switchRow(
          icon: Icons.sync_alt,
          label: 'Calorie rollover',
          subtitle: 'Adjusts the next day',
          value: p.rolloverEnabled,
          onChanged: (value) {
            setState(() => p.rolloverEnabled = value);
            _lightSaveProfile();
          },
        ),
        if (p.rolloverEnabled)
          _calorieSlider(
            label: 'Up to',
            value: p.maxRollover,
            onChanged: (value) => p.maxRollover = value,
          ),
        SettingsRow(
          icon: Icons.local_fire_department_outlined,
          label: 'Streak tolerance',
          trailing: const SizedBox.shrink(),
        ),
        _calorieSlider(
          label: 'Within',
          value: p.successTolerance,
          onChanged: (value) => p.successTolerance = value,
        ),
      ],
    );
  }

  Widget _calorieSlider({
    required String label,
    required int value,
    required ValueChanged<int> onChanged,
  }) {
    final shown = value.clamp(50, 200);
    return Padding(
      padding: const EdgeInsets.fromLTRB(66, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('$label $shown kcal', style: Theme.of(context).textTheme.bodyMedium),
          Slider(
            value: shown.toDouble(),
            min: 50,
            max: 200,
            divisions: 30,
            label: '$shown kcal',
            semanticFormatterCallback: (value) => '$label ${value.round()} kilocalories',
            onChanged: (value) => setState(() => onChanged(value.round())),
            onChangeEnd: (_) => _lightSaveProfile(),
          ),
        ],
      ),
    );
  }

  Widget _buildDataSection() {
    return SectionCard(
      title: 'Your data',
      children: [
        SettingsRow(
          icon: Icons.ios_share,
          label: 'Export',
          onTap: _exportFoodLogs,
        ),
        SettingsRow(
          icon: Icons.download_outlined,
          label: 'Import',
          onTap: _importFoodLogs,
        ),
        SettingsRow(
          icon: Icons.delete_forever_outlined,
          label: 'Reset all data',
          color: Theme.of(context).colorScheme.error,
          onTap: _confirmReset,
        ),
      ],
    );
  }

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset all data?'),
        content: const Text(
          'This deletes your diary, progress, meal plan and profile. It cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset all data'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await DatabaseService().resetAllData();
    await NotificationService().cancelAll();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const GetStartedScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (_userProfile == null) return const Center(child: Text('No Profile Found'));

    final isMetric = _userProfile!.isMetric ?? true;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.paddingOf(context).bottom + 24),
        children: [
          if (_hasUnsavedChanges && _suggestedTdee != null)
            _buildRecalBanner(Theme.of(context).colorScheme),
          for (final section in [
            _buildGoalsSection(),
            _buildAiSection(),
            _buildProfileSection(isMetric),
            _buildRemindersSection(),
            _buildPreferencesSection(),
            _buildDataSection(),
          ]) ...[section, const SizedBox(height: 24)],
        ],
      ),
    );
  }

  Future<void> _exportFoodLogs() async {
    try {
      final json = await DatabaseService().exportFoodLogsAsJson();
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/calorize_export_${DateTime.now().millisecondsSinceEpoch}.json');
      await file.writeAsString(json);
      await Share.shareXFiles([XFile(file.path)], text: 'Calorize Food Logs Export');
      await file.delete();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<void> _importFoodLogs() async {
    try {
      final FilePickerResult? result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (result != null && result.files.single.path != null) {
        final file = File(result.files.single.path!);
        final jsonString = await file.readAsString();
        
        await DatabaseService().importFoodLogsFromJson(jsonString);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Food logs imported successfully!')),
          );
          _loadProfile();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    }
  }

  // --- HELPER METHODS & PICKERS ---

  String _formatHeight(double cm, bool isMetric) {
    if (isMetric) {
      return '${cm.toStringAsFixed(1)} cm';
    } else {
      final inchesTotal = cm / 2.54;
      final feet = (inchesTotal / 12).floor();
      final inches = (inchesTotal % 12).round();
      return '$feet\' $inches"';
    }
  }

  String _formatWeight(double kg, bool isMetric) {
    if (isMetric) {
      return '${kg.toStringAsFixed(1)} kg';
    } else {
      final lbs = kg * 2.20462;
      return '${lbs.toStringAsFixed(1)} lbs';
    }
  }

  void _showOptionsPicker(String title, List<String> options, Function(String) onSave) {
    String? currentValue;
    int initialIndex = 0;
    
    if (title == 'Gender') currentValue = _userProfile!.gender;
    if (title == 'Activity Level') currentValue = _userProfile!.activityLevel;
    if (title == 'Goal') currentValue = _userProfile!.goalType!.toUpperCase();
    if (title == 'Diet Preference') currentValue = _userProfile!.dietPreference;
    
    if (currentValue != null && options.contains(currentValue)) {
      initialIndex = options.indexOf(currentValue);
    }
    
    String selectedValue = options[initialIndex];
    
    showModalBottomSheet(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          return SafeArea(
            child: SizedBox(
            height: 300,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                Expanded(
                  child: CupertinoPicker(
                    itemExtent: 32,
                    scrollController: FixedExtentScrollController(initialItem: initialIndex),
                    onSelectedItemChanged: (index) {
                      setModalState(() => selectedValue = options[index]);
                    },
                    children: options.map((o) => Center(child: Text(o))).toList(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () {
                          onSave(selectedValue);
                          Navigator.pop(context);
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            ),
          );
        }
      ),
    );
  }

  void _showHeightPicker(bool initialMetric) {
    bool isMetric = initialMetric;
    double currentCm = _userProfile!.height!;
    
    showModalBottomSheet(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          return SafeArea(
            child: SizedBox(
              height: 300,
              child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('CM'),
                    Switch(
                      value: !isMetric,
                      onChanged: (val) => setModalState(() => isMetric = !val),
                    ),
                    const Text('FT'),
                  ],
                ),
                Expanded(
                  child: isMetric
                    ? CupertinoPicker(
                        itemExtent: 32,
                        scrollController: FixedExtentScrollController(initialItem: currentCm.toInt() - 100),
                        onSelectedItemChanged: (index) {
                          currentCm = (index + 100).toDouble();
                        },
                        children: List.generate(150, (index) => Center(child: Text('${index + 100} cm'))),
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: CupertinoPicker(
                              itemExtent: 32,
                              scrollController: FixedExtentScrollController(initialItem: (currentCm / 2.54 / 12).floor() - 1),
                              onSelectedItemChanged: (index) {
                                int feet = index + 1;
                                int inches = ((currentCm / 2.54) % 12).round();
                                currentCm = ((feet * 12) + inches) * 2.54;
                              },
                              children: List.generate(8, (index) => Center(child: Text('${index + 1} ft'))),
                            ),
                          ),
                          Expanded(
                            child: CupertinoPicker(
                              itemExtent: 32,
                              scrollController: FixedExtentScrollController(initialItem: ((currentCm / 2.54) % 12).round()),
                              onSelectedItemChanged: (index) {
                                int feet = (currentCm / 2.54 / 12).floor();
                                currentCm = ((feet * 12) + index) * 2.54;
                              },
                              children: List.generate(12, (index) => Center(child: Text('$index in'))),
                            ),
                          ),
                        ],
                      ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () async {
                          setState(() {
                            _userProfile!.height = currentCm;
                            _userProfile!.isMetric = isMetric;
                          });
                          await _lightSaveProfile();
                          _calculateSuggested();
                          if (mounted) {
                            setState(() => _hasUnsavedChanges = true);
                            Navigator.pop(context);
                          }
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
          );
        }
      ),
    );
  }

  void _showWeightPicker(bool initialMetric) {
    bool isMetric = initialMetric;
    double currentKg = _userProfile!.weight!;

    showModalBottomSheet(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          return SafeArea(
            child: SizedBox(
              height: 300,
              child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('KG'),
                    Switch(
                      value: !isMetric,
                      onChanged: (val) => setModalState(() => isMetric = !val),
                    ),
                    const Text('LBS'),
                  ],
                ),
                Expanded(
                  child: CupertinoPicker(
                    itemExtent: 32,
                    scrollController: FixedExtentScrollController(
                      initialItem: isMetric ? currentKg.toInt() - 30 : (currentKg * 2.20462).round() - 66
                    ),
                    onSelectedItemChanged: (index) {
                      if (isMetric) {
                        currentKg = (index + 30).toDouble();
                      } else {
                        currentKg = (index + 66) * 0.453592;
                      }
                    },
                    children: List.generate(
                      300, 
                      (index) => Center(child: Text(isMetric ? '${index + 30} kg' : '${index + 66} lbs'))
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () async {
                          setState(() {
                            _userProfile!.weight = currentKg;
                            _userProfile!.isMetric = isMetric;
                          });
                          await _lightSaveProfile();
                          _calculateSuggested();
                          if (mounted) {
                            setState(() => _hasUnsavedChanges = true);
                            Navigator.pop(context);
                          }
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
          );
        }
      ),
    );
  }

  String _formatWeeklyPace(double kgPerWeek, bool isMetric) {
    if (isMetric) {
      return '${kgPerWeek.toStringAsFixed(2)} kg/week';
    } else {
      final lbsPerWeek = kgPerWeek * 2.20462;
      return '${lbsPerWeek.toStringAsFixed(2)} lbs/week';
    }
  }

  void _showTargetWeightPicker(bool initialMetric) {
    bool isMetric = initialMetric;
    final goalType = _userProfile!.goalType!;
    final userWeightKg = _userProfile!.weight!;
    double currentKg = _userProfile!.targetWeight ?? userWeightKg;

    if (goalType == 'lose' && currentKg > userWeightKg) {
      currentKg = userWeightKg;
    } else if (goalType == 'gain' && currentKg < userWeightKg) {
      currentKg = userWeightKg;
    }

    showModalBottomSheet(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          int minVal, maxVal;
          int currentVal;

          if (isMetric) {
            if (goalType == 'lose') {
              minVal = 30;
              maxVal = userWeightKg.floor();
            } else if (goalType == 'gain') {
              minVal = userWeightKg.ceil();
              maxVal = 300;
            } else { 
              minVal = 30;
              maxVal = 300;
            }
            currentVal = currentKg.round();
          } else {
            int weightLbs = (userWeightKg * 2.20462).round();
            if (goalType == 'lose') {
              minVal = 66;
              maxVal = weightLbs;
            } else if (goalType == 'gain') {
              minVal = weightLbs;
              maxVal = 660;
            } else { 
              minVal = 66;
              maxVal = 660;
            }
            currentVal = (currentKg * 2.20462).round();
          }

          if (currentVal < minVal) currentVal = minVal;
          if (currentVal > maxVal) currentVal = maxVal;

          int itemCount = maxVal - minVal + 1;

          return SafeArea(
            child: SizedBox(
              height: 300,
              child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('KG'),
                    Switch(
                      value: !isMetric,
                      onChanged: (val) => setModalState(() => isMetric = !val),
                    ),
                    const Text('LBS'),
                  ],
                ),
                Expanded(
                  child: CupertinoPicker(
                    itemExtent: 32,
                    scrollController: FixedExtentScrollController(
                      initialItem: currentVal - minVal
                    ),
                    onSelectedItemChanged: (index) {
                      if (isMetric) {
                        currentKg = (minVal + index).toDouble();
                      } else {
                        double valLbs = (minVal + index).toDouble();
                        currentKg = valLbs * 0.453592;
                      }
                    },
                    children: List.generate(
                      itemCount, 
                      (index) => Center(child: Text(isMetric ? '${minVal + index} kg' : '${minVal + index} lbs'))
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () async {
                          setState(() {
                            _userProfile!.targetWeight = currentKg;
                            _userProfile!.isMetric = isMetric;
                          });
                          await _lightSaveProfile();
                          _calculateSuggested();
                          if (mounted) {
                            setState(() => _hasUnsavedChanges = true);
                            Navigator.pop(context);
                          }
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
          );
        }
      ),
    );
  }

  void _showWeeklyPacePicker(bool initialMetric) {
    bool isMetric = initialMetric;
    final goalType = _userProfile!.goalType!;
    
    double minKg = 0.2;
    double maxKg = goalType == 'lose' ? 0.9 : 0.5;

    double currentKg = _userProfile!.weightLossRate ?? 0.5;
    if (currentKg < minKg) currentKg = minKg;
    if (currentKg > maxKg) currentKg = maxKg;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          int divisions;
          if (isMetric) {
            divisions = goalType == 'lose' 
              ? ((maxKg - minKg) / 0.1).round() 
              : ((maxKg - minKg) / 0.05).round();
          } else {
            double minLbs = minKg * 2.20462;
            double maxLbs = maxKg * 2.20462;
            divisions = ((maxLbs - minLbs) / 0.1).round();
          }

          String rateDisplay;
          if (isMetric) {
            rateDisplay = '${currentKg.toStringAsFixed(2)} kg / week';
          } else {
            double rateLbs = currentKg * 2.20462;
            rateDisplay = '${rateLbs.toStringAsFixed(1)} lbs / week';
          }

          return AlertDialog(
            title: const Text('Weekly Pace'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('KG'),
                    Switch(
                      value: !isMetric,
                      onChanged: (val) => setDialogState(() => isMetric = !val),
                    ),
                    const Text('LBS'),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  rateDisplay,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.blue),
                ),
                const SizedBox(height: 16),
                Slider(
                  value: currentKg,
                  min: minKg,
                  max: maxKg,
                  divisions: divisions > 0 ? divisions : 1,
                  label: isMetric 
                    ? '${currentKg.toStringAsFixed(2)} kg'
                    : '${(currentKg * 2.20462).toStringAsFixed(1)} lbs',
                  onChanged: (val) => setDialogState(() => currentKg = val),
                ),
                const SizedBox(height: 8),
                Text(
                  goalType == 'lose' 
                    ? (isMetric ? 'Recommended: 0.5 kg/week' : 'Recommended: 1.1 lbs/week')
                    : (isMetric ? 'Recommended: 0.25 kg/week' : 'Recommended: 0.5 lbs/week'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  setState(() {
                    _userProfile!.weightLossRate = currentKg;
                    _userProfile!.isMetric = isMetric;
                  });
                          await _lightSaveProfile();
                          _calculateSuggested();
                          if (mounted) {
                            setState(() => _hasUnsavedChanges = true);
                            Navigator.pop(context);
                          }
                },
                child: const Text('Save'),
              ),
            ],
          );
        }
      ),
    );
  }

  Future<void> _showTimePicker(String title, int initialMinutes, Function(int) onSaved) async {
    final validMinutes = initialMinutes.clamp(0, 1439);
    int selectedHour = validMinutes ~/ 60;
    int selectedMinute = validMinutes % 60;

    await showModalBottomSheet(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          return SafeArea(
            child: SizedBox(
              height: 300,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      title,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Expanded(
                          child: CupertinoPicker(
                            itemExtent: 32,
                            scrollController: FixedExtentScrollController(
                              initialItem: selectedHour,
                            ),
                            onSelectedItemChanged: (index) {
                              setModalState(() => selectedHour = index);
                            },
                            children: List.generate(
                              24,
                              (index) => Center(
                                child: Text(
                                  index.toString().padLeft(2, '0'),
                                  style: const TextStyle(fontSize: 20),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Text(':', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                        Expanded(
                          child: CupertinoPicker(
                            itemExtent: 32,
                            scrollController: FixedExtentScrollController(
                              initialItem: selectedMinute,
                            ),
                            onSelectedItemChanged: (index) {
                              setModalState(() => selectedMinute = index);
                            },
                            children: List.generate(
                              60,
                              (index) => Center(
                                child: Text(
                                  index.toString().padLeft(2, '0'),
                                  style: const TextStyle(fontSize: 20),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () {
                            final newMinutes = selectedHour * 60 + selectedMinute;
                            onSaved(newMinutes);
                            Navigator.pop(context);
                          },
                          child: const Text('Save'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _formatTime(int minutes) {
    final validMinutes = minutes.clamp(0, 1439);
    final h = validMinutes ~/ 60;
    final m = validMinutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }
}
