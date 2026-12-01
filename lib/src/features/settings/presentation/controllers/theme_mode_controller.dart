import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';
import '../../domain/app_theme_mode.dart';

part 'theme_mode_controller.g.dart';

@Riverpod(keepAlive: true)
class ThemeModeController extends _$ThemeModeController {
  static const _key = 'app_theme_mode';

  @override
  AppThemeMode build() {
    loadDbSetting(
      ref,
      _key,
      (s) => decodeEnumByName(AppThemeMode.values, s),
      (v) => state = v,
    );
    return AppThemeMode.system;
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    state = mode;
    await saveDbSetting(ref, _key, mode.name);
  }
}
