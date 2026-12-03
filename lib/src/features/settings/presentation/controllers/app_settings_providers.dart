import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/db_setting_helper.dart';
import '../../data/display_refresh_rate_service.dart';
import '../../domain/animation_level.dart';
import '../../domain/app_theme_mode.dart';
import '../../domain/haptic_intensity.dart';
import '../../domain/refresh_rate_preference.dart';
import '../../domain/srs_algorithm.dart';

final displayRefreshRateServiceProvider = Provider<DisplayRefreshRateService>(
  (ref) => const DisplayRefreshRateService(),
);

final animationLevelControllerProvider =
    NotifierProvider<EnumSettingNotifier<AnimationLevel>, AnimationLevel>(
      () => EnumSettingNotifier(
        'app_animation_level',
        defaultValue: AnimationLevel.standard,
        values: AnimationLevel.values,
      ),
    );

final autoBurySiblingsControllerProvider =
    NotifierProvider<BoolSettingNotifier, bool>(
      () => BoolSettingNotifier('auto_bury_siblings', defaultValue: true),
    );

final hapticFeedbackControllerProvider =
    NotifierProvider<EnumSettingNotifier<HapticIntensity>, HapticIntensity>(
      () => EnumSettingNotifier(
        'app_haptic_intensity',
        defaultValue: HapticIntensity.medium,
        values: HapticIntensity.values,
      ),
    );

final localeControllerProvider =
    NotifierProvider<DbSettingNotifier<Locale?>, Locale?>(
      () => DbSettingNotifier<Locale?>(
        key: 'app_locale',
        defaultValue: null,
        decode: (s) => (s == 'system' || s.isEmpty) ? null : Locale(s),
        encode: (v) => v?.languageCode ?? 'system',
      ),
    );

final refreshRateControllerProvider =
    NotifierProvider<
      EnumSettingNotifier<RefreshRatePreference>,
      RefreshRatePreference
    >(
      () => _RefreshRateSettingNotifier(),
    );

class _RefreshRateSettingNotifier
    extends EnumSettingNotifier<RefreshRatePreference> {
  _RefreshRateSettingNotifier()
    : super(
        'app_refresh_rate',
        defaultValue: RefreshRatePreference.system,
        values: RefreshRatePreference.values,
      );

  @override
  Future<void> setValue(RefreshRatePreference value) async {
    await super.setValue(value);
    if (ref.mounted) {
      await ref.read(displayRefreshRateServiceProvider).setRefreshRate(value);
    }
  }
}

final srsAlgorithmControllerProvider =
    NotifierProvider<EnumSettingNotifier<SrsAlgorithm>, SrsAlgorithm>(
      () => EnumSettingNotifier(
        'app_srs_algorithm',
        defaultValue: SrsAlgorithm.fsrs,
        values: SrsAlgorithm.values,
      ),
    );

final themeModeControllerProvider =
    NotifierProvider<EnumSettingNotifier<AppThemeMode>, AppThemeMode>(
      () => EnumSettingNotifier(
        'app_theme_mode',
        defaultValue: AppThemeMode.system,
        values: AppThemeMode.values,
      ),
    );
