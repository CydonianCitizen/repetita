import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/l10n/generated/app_localizations.dart';
import 'core/theme/app_theme.dart';
import 'features/home/presentation/main_navigation_screen.dart';
import 'features/settings/presentation/controllers/app_settings_providers.dart';

class RepetitaApp extends ConsumerWidget {
  const RepetitaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentLocale = ref.watch(localeControllerProvider);
    final themeMode = ref.watch(themeModeControllerProvider);
    ref.watch(refreshRateControllerProvider);

    return MaterialApp(
      title: 'repetita',
      locale: currentLocale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.lightTheme,
      darkTheme: themeMode.isAmoled ? AppTheme.amoledTheme : AppTheme.darkTheme,
      themeMode: themeMode.flutterThemeMode,
      home: const MainNavigationScreen(),
    );
  }
}
