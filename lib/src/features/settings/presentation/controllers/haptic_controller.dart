import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';
import '../../domain/haptic_intensity.dart';

part 'haptic_controller.g.dart';

@Riverpod(keepAlive: true)
class HapticFeedbackController extends _$HapticFeedbackController {
  static const _key = 'app_haptic_intensity';

  @override
  HapticIntensity build() {
    loadDbSetting(
      ref,
      _key,
      (s) => decodeEnumByName(HapticIntensity.values, s),
      (v) => state = v,
    );
    return HapticIntensity.medium;
  }

  Future<void> setIntensity(HapticIntensity intensity) async {
    state = intensity;
    await saveDbSetting(ref, _key, intensity.name);
  }
}
