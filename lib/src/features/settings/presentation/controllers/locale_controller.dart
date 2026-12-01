import 'dart:ui';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';

part 'locale_controller.g.dart';

@Riverpod(keepAlive: true)
class LocaleController extends _$LocaleController {
  static const _key = 'app_locale';

  @override
  Locale? build() {
    loadDbSetting(
      ref,
      _key,
      (s) => (s == 'system' || s.isEmpty) ? null : Locale(s),
      (v) => state = v,
    );
    return null; // null indicates system default locale
  }

  Future<void> setLocale(Locale? locale) async {
    state = locale;
    await saveDbSetting(ref, _key, locale?.languageCode ?? 'system');
  }
}
