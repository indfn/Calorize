import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeProvider with ChangeNotifier {
  static const _themeChannel = MethodChannel('com.calorize.app/theme');
  ThemeMode _themeMode;

  ThemeMode get themeMode => _themeMode;

  ThemeProvider(String? savedMode) : _themeMode = _parse(savedMode);

  static ThemeMode _parse(String? mode) => switch (mode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> setThemeMode(String mode) async {
    try {
      final profile = await DatabaseService().getUserProfile();
      if (profile != null) {
        profile.themeMode = mode;
        
        final isar = DatabaseService().isar;
        await isar.writeTxn(() async {
          await isar.userProfiles.put(profile);
        });

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('themeMode', mode);

        _themeMode = _parse(mode);

        try {
          await _themeChannel.invokeMethod('setThemeMode', {'themeMode': mode});
        } catch (e) {
          debugPrint('Failed to set native theme mode: $e');
        }
        
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error setting theme mode: $e');
    }
  }
}
