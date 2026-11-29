import 'package:flutter/material.dart';
import 'core/constants/app_colors.dart';
import 'core/services/auth_session_service.dart';
import 'features/dashboard/presentation/screens/gojek_style_home_screen.dart';
import 'features/auth/presentation/screens/unified_login_screen.dart';

class PertanianApp extends StatelessWidget {
  const PertanianApp({super.key});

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
      home: ValueListenableBuilder<AuthUser?>(
        valueListenable: AuthSessionService.instance.currentUserNotifier,
        builder: (context, user, _) {
          if (user != null) {
            return const GojekStyleHomeScreen();
          }
          return const UnifiedLoginScreen();
        },
      ),
    );
  }
}
