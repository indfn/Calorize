import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:calorize/theme/app_theme.dart';
import 'package:calorize/providers/theme_provider.dart';
import 'package:calorize/services/database_service.dart';

import 'package:calorize/screens/onboarding/get_started_screen.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/screens/home_screen.dart';

import 'package:openfoodfacts/openfoodfacts.dart';
import 'package:calorize/screens/camera_logging_screen.dart';
import 'package:calorize/widgets/food_edit_sheet.dart';
import 'package:calorize/services/background_service.dart';
import 'package:calorize/services/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  OpenFoodAPIConfiguration.userAgent = UserAgent(name: 'calorize', url: '');
  OpenFoodAPIConfiguration.globalCountry = OpenFoodFactsCountry.USA;

  // Android 15 and later always do this. Older versions need asking.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  await DatabaseService().init();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Inter'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });

  final profile = await DatabaseService().getUserProfile();

  runApp(MyApp(showOnboarding: profile == null, themeMode: profile?.themeMode));

  // Neither of these is needed to draw the first frame.
  WidgetsBinding.instance.addPostFrameCallback((_) => _finishStartup(profile));
}

Future<void> _finishStartup(UserProfile? profile) async {
  try {
    if (profile != null) await NotificationService().scheduleDailyNotifications(profile);
    await BackgroundService().updateWidgetData();
  } catch (e) {
    debugPrint('Startup task failed: $e');
  }
}

class MyApp extends StatefulWidget {
  final bool showOnboarding;
  final String? themeMode;

  const MyApp({super.key, required this.showOnboarding, this.themeMode});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  static const platform = MethodChannel('com.calorize.app/widget');

  @override
  void initState() {
    super.initState();
    _setupMethodChannel();
  }

  void _setupMethodChannel() {
    platform.setMethodCallHandler((call) async {
      if (call.method == 'onWidgetClick') {
        final String? uriString = call.arguments as String?;
        if (uriString != null && uriString.isNotEmpty) {
          await Future.delayed(const Duration(milliseconds: 300));
          _handleLaunch(Uri.parse(uriString));
        }
      }
    });
  }

  void _handleLaunch(Uri? uri) {
    if (uri == null) return;
    
    Future.delayed(const Duration(milliseconds: 300), () {
      final context = _navigatorKey.currentContext;
      if (context == null) return;

      final scheme = uri.scheme;
      final host = uri.host;

      if (scheme == 'calorize' || host.isNotEmpty) {
        final action = host.isEmpty ? uri.path.replaceFirst('/', '') : host;
        
        if (action == 'scan_barcode') {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const CameraLoggingScreen(initialBarcodeMode: true),
            ),
          ).catchError((e) {
            debugPrint('Navigation error scan_barcode: $e');
          });
        } else if (action == 'scan_ai') {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const CameraLoggingScreen(initialBarcodeMode: false),
            ),
          ).catchError((e) {
            debugPrint('Navigation error scan_ai: $e');
          });
        } else if (action == 'manual_log') {
          showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (context) => const FoodEditSheet(),
          ).catchError((e) {
            debugPrint('BottomSheet error manual_log: $e');
          });
        } else if (action == 'dashboard') {
          // Just open the app to its normal state — no navigation needed
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider(widget.themeMode),
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, _) {
          return MaterialApp(
            navigatorKey: _navigatorKey,
            title: 'Calorize',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeProvider.themeMode,
            builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppTheme.systemBars(Theme.of(context).brightness),
              child: child!,
            ),
            home: widget.showOnboarding ? const GetStartedScreen() : const HomeScreen(),
          );
        },
      ),
    );
  }
}
