import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One colour per macro, used everywhere macros appear.
abstract final class MacroColors {
  static const protein = Color(0xFFE57373);
  static const carbs = Color(0xFFFFB74D);
  static const fat = Color(0xFF64B5F6);
}

const _sheetShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
);

class AppTheme {
  /// Clear system bars, so the app shows behind them, with icons that stand out on [background].
  static SystemUiOverlayStyle systemBars(Brightness background) {
    final icons = background == Brightness.dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarBrightness: background,
      statusBarIconBrightness: icons,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }

  static final ThemeData lightTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: const Color(0xFFF6F6F8),
    primaryColor: Colors.black,
    
    // Color Scheme
    colorScheme: const ColorScheme.light(
      primary: Colors.black,
      onPrimary: Colors.white,
      secondary: Colors.black87,
      onSecondary: Colors.white,
      surface: Colors.white,
      onSurface: Colors.black,
      onSurfaceVariant: Color(0xFF5F5F68),
      surfaceContainerLow: Colors.white,
      surfaceContainer: Color(0xFFF3F3F5),
      surfaceContainerHigh: Color(0xFFF1F1F4),
      surfaceContainerHighest: Color(0xFFECECF0),
      outline: Color(0xFF8A8A94),
      outlineVariant: Color(0xFFE2E2E8),
      primaryContainer: Color(0xFFECECF0),
      onPrimaryContainer: Colors.black,
      secondaryContainer: Color(0xFFE6E6EB),
      onSecondaryContainer: Colors.black,
      error: Color(0xFFB00020),
      onError: Colors.white,
    ),

    // Typography
    fontFamily: 'Inter',

    // Card Theme
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0, // Flat by default, use shadows manually or increase if needed
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24.0),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.1), width: 1),
      ),
      margin: const EdgeInsets.all(8),
    ),

    // Button Themes
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(30),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        textStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),

    bottomSheetTheme: const BottomSheetThemeData(shape: _sheetShape),

    // AppBar Theme
    appBarTheme: AppBarTheme(
      backgroundColor: const Color(0xFFF6F6F8),
      foregroundColor: Colors.black,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        color: Colors.black,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
      iconTheme: const IconThemeData(color: Colors.black),
    ),
  );

  // Dark Theme
  static final ThemeData darkTheme = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: const Color(0xFF121212),
    primaryColor: const Color(0xFF00E676), // Neon Green
    
    // Color Scheme
    colorScheme: const ColorScheme.dark(
      primary: Color(0xFF00E676), // Neon Green
      onPrimary: Colors.black,
      secondary: Color(0xFF00E676),
      onSecondary: Colors.black,
      surface: Color(0xFF1E1E1E),
      onSurface: Colors.white,
      onSurfaceVariant: Color(0xFFABABB4),
      surfaceContainerLow: Color(0xFF1E1E1E),
      surfaceContainer: Color(0xFF232323),
      surfaceContainerHigh: Color(0xFF272727),
      surfaceContainerHighest: Color(0xFF2C2C2C),
      outline: Color(0xFF7A7A83),
      outlineVariant: Color(0xFF333333),
      primaryContainer: Color(0xFF123D27),
      onPrimaryContainer: Color(0xFF7DF5B4),
      secondaryContainer: Color(0xFF123D27),
      onSecondaryContainer: Color(0xFF7DF5B4),
      error: Color(0xFFCF6679),
      onError: Colors.black,
    ),

    // Typography
    fontFamily: 'Inter',

    // Card Theme
    cardTheme: CardThemeData(
      color: const Color(0xFF1E1E1E),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24.0),
        side: BorderSide(color: const Color(0xFF2E2E2E), width: 1),
      ),
      margin: const EdgeInsets.all(8),
    ),

    // Button Themes
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF00E676),
        foregroundColor: Colors.black,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(30),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        textStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),

    bottomSheetTheme: const BottomSheetThemeData(shape: _sheetShape),

    // AppBar Theme
    appBarTheme: AppBarTheme(
      backgroundColor: const Color(0xFF121212),
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
      iconTheme: const IconThemeData(color: Colors.white),
    ),
  );
}
