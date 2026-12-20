import 'dart:async';
import 'package:beszel_pro/providers/app_provider.dart';
import 'package:beszel_pro/screens/dashboard_screen.dart';
import 'package:beszel_pro/screens/login_screen.dart';
import 'package:beszel_pro/screens/setup_screen.dart';
import 'package:beszel_pro/screens/language_screen.dart';
import 'package:beszel_pro/services/pocketbase_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:beszel_pro/services/pin_service.dart';
import 'package:beszel_pro/screens/pin_screen.dart';
import 'package:beszel_pro/services/alert_manager.dart';
import 'package:beszel_pro/widgets/language_menu.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  runApp(
    EasyLocalization(
      supportedLocales: supportedLocales,
      path: 'assets/translations',
      fallbackLocale: const Locale('en'),
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AppProvider(prefs)),
          ChangeNotifierProvider(create: (_) => AlertManager()),
        ],
        child: const MyApp(),
      ),
    ),
  );
}

/// Dark theme on a true black background (AMOLED): black screen, very dark
/// grey cards with a thin border, blue accent.
ThemeData _amoledTheme() {
  final base = ColorScheme.fromSeed(
    seedColor: Colors.blueAccent,
    brightness: Brightness.dark,
  );
  final scheme = base.copyWith(
    surface: Colors.black,
    surfaceDim: Colors.black,
    surfaceBright: const Color(0xFF1A1A1D),
    surfaceContainerLowest: Colors.black,
    surfaceContainerLow: const Color(0xFF0B0B0D),
    surfaceContainer: const Color(0xFF111114),
    surfaceContainerHigh: const Color(0xFF161619),
    surfaceContainerHighest: const Color(0xFF1C1C20),
    outlineVariant: const Color(0xFF26262B),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.black,
    canvasColor: Colors.black,
    fontFamily: 'Inter',
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.black,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.transparent,
      selectedColor: const Color(0xFF1C1C20),
      side: const BorderSide(color: Color(0xFF26262B)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    tabBarTheme: TabBarThemeData(
      indicatorColor: scheme.primary,
      labelColor: scheme.primary,
      unselectedLabelColor: scheme.outline,
      dividerColor: const Color(0xFF26262B),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: const WidgetStatePropertyAll(
          BorderSide(color: Color(0xFF26262B)),
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? const Color(0xFF1C1C20)
              : Colors.transparent,
        ),
      ),
    ),
    cardTheme: CardThemeData(
      color: const Color(0xFF111114),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFF26262B)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFF111114),
      surfaceTintColor: Colors.transparent,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xFF111114),
      surfaceTintColor: Colors.transparent,
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.black,
      surfaceTintColor: Colors.transparent,
    ),
    dividerColor: const Color(0xFF26262B),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AppProvider>(
      builder: (context, appProvider, child) {
        return MaterialApp(
          title: 'Haven Monitor',
          debugShowCheckedModeBanner: false,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale, // Uses EasyLocalization's locale
          themeMode: appProvider.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.light,
            colorSchemeSeed: Colors.blueAccent,
            fontFamily: 'Inter', // Will resolve via GoogleFonts later or system
          ),
          darkTheme: _amoledTheme(),
          home: const SplashScreen(),
        );
      },
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    // Artificial delay for splash effect
    await Future.delayed(const Duration(seconds: 1));
    debugPrint('Splash: Checking session...');

    try {
      final prefs = await SharedPreferences.getInstance();

      // Check for first run
      final isFirstRun = prefs.getBool('is_first_run') ?? true;
      if (isFirstRun) {
        _navigate(const LanguageScreen());
        return;
      }

      final url = prefs.getString('pb_url');
      debugPrint('Splash: URL from prefs: $url');

      if (url == null || url.isEmpty) {
        _navigate(const SetupScreen());
        return;
      }

      // Initialize PocketBase
      debugPrint('Splash: Connecting to PocketBase...');
      await PocketBaseService().connectAuto(url);

      // Check Auth Status
      if (PocketBaseService().pb.authStore.isValid) {
        // Keep the session alive: renew the token (in the background).
        unawaited(PocketBaseService().refreshAuth(force: true));
        final isPinSet = await PinService().isPinSet();
        if (isPinSet) {
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => PinScreen(
                  isSetup: false,
                  onSuccess: (ctx) {
                    Navigator.of(ctx).pushReplacement(
                      MaterialPageRoute(
                        builder: (_) => const DashboardScreen(),
                      ),
                    );
                  },
                ),
              ),
            );
          }
        } else {
          _navigate(const DashboardScreen());
        }
      } else {
        _navigate(const LoginScreen());
      }
    } catch (e) {
      debugPrint('Splash: Error: $e');
      // If error (e.g. malformed URL in prefs), go to Setup
      _navigate(const SetupScreen());
    }
  }

  void _navigate(Widget screen) {
    if (mounted) {
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => screen));
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
