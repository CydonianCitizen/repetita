import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';
import '../../data/display_refresh_rate_service.dart';
import '../../domain/refresh_rate_preference.dart';

part 'refresh_rate_controller.g.dart';

@Riverpod(keepAlive: true)
class RefreshRateController extends _$RefreshRateController {
  static const _key = 'app_refresh_rate';
  static const _service = DisplayRefreshRateService();

  @override
  RefreshRatePreference build() {
    loadDbSetting(
      ref,
      _key,
      (s) => decodeEnumByName(RefreshRatePreference.values, s),
      (pref) {
        state = pref;
        _service.setRefreshRate(pref);
      },
    );
    return RefreshRatePreference.system;
  }

  Future<void> setPreference(RefreshRatePreference preference) async {
    state = preference;
    await _service.setRefreshRate(preference);
    await saveDbSetting(ref, _key, preference.name);
  }
}
