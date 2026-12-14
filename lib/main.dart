import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'screens/landing_screen.dart';
import 'services/auth_service.dart';
import 'services/library_service.dart';
import 'services/storage_service.dart';
import 'services/theme_controller.dart';
import 'theme/app_theme.dart';
import 'widgets/brand_mark.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BrieflyApp());
}

class BrieflyApp extends StatefulWidget {
  const BrieflyApp({super.key});

  @override
  State<BrieflyApp> createState() => _BrieflyAppState();
}

class _BrieflyAppState extends State<BrieflyApp> {
  bool _ready = false;
  String? _bootError;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    try {
      await StorageService.instance.init();
      ThemeController.instance.init();
      await AuthService.instance.init();
      await LibraryService.instance.init();
      if (mounted) setState(() => _ready = true);
    } catch (e, stack) {
      debugPrint('Bootstrap failed: $e\n$stack');
      if (mounted) setState(() => _bootError = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        return MaterialApp(
          title: 'Briefly',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeController.instance.mode,
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            dragDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.stylus,
              PointerDeviceKind.trackpad,
              PointerDeviceKind.invertedStylus,
            },
          ),
          home: !_ready
              ? _BootScreen(error: _bootError)
              : const _AuthGate(),
        );
      },
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AuthService.instance,
      builder: (context, _) {
        final auth = AuthService.instance;
        if (!auth.ready) return const _BootScreen();
        if (auth.signedIn || auth.guestMode) {
          return HomeScreen(key: ValueKey(auth.ownerKey));
        }
        return const LandingScreen();
      },
    );
  }
}

class _BootScreen extends StatelessWidget {
  final String? error;
  const _BootScreen({this.error});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandMark(size: 54),
            const SizedBox(height: 16),
            Text(
              'Briefly',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
                color: context.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            if (error == null) ...[
              Text(
                'Loading your workspace…',
                style: TextStyle(fontSize: 12.5, color: context.textSoft),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: 140,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    backgroundColor: context.border,
                    color: context.accent,
                  ),
                ),
              ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  'Could not start Briefly:\n$error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: AppTheme.error),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
