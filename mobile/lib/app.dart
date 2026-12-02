import 'package:flutter/material.dart';
import 'core/constants/app_colors.dart';
import 'core/services/auth_session_service.dart';
import 'features/dashboard/presentation/screens/gojek_style_home_screen.dart';
import 'features/auth/presentation/screens/unified_login_screen.dart';
import 'features/auth/presentation/screens/smart_farm_splash_screen.dart';

class PertanianApp extends StatefulWidget {
  const PertanianApp({super.key});

  @override
  State<PertanianApp> createState() => _PertanianAppState();
}

class _PertanianAppState extends State<PertanianApp> {
  bool _showSplash = true;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GIS Pertanian Lembeyan',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          primary: AppColors.primary,
          surface: AppColors.surface,
        ),
        scaffoldBackgroundColor: AppColors.background,
        appBarTheme: const AppBarTheme(
          elevation: 0,
          centerTitle: false,
        ),
      ),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 500),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: _showSplash
            ? SmartFarmSplashScreen(
                key: const ValueKey('smart_farm_splash'),
                onFinished: () {
                  if (mounted) setState(() => _showSplash = false);
                },
              )
            : ValueListenableBuilder<AuthUser?>(
                key: const ValueKey('app_root'),
                valueListenable: AuthSessionService.instance.currentUserNotifier,
                builder: (context, user, _) {
                  if (user != null) {
                    return const GojekStyleHomeScreen();
                  }
                  return const UnifiedLoginScreen();
                },
              ),
      ),
    );
  }
}
