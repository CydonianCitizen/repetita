import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';

part 'timebox_controller.g.dart';

@Riverpod(keepAlive: true)
class TimeboxController extends _$TimeboxController {
  static const _key = 'study_timebox_minutes';

  @override
  int build() {
    loadDbSetting(ref, _key, int.tryParse, (v) => state = v);
    return 0; // 0 = disabled
  }

  Future<void> setMinutes(int minutes) async {
    state = minutes;
    await saveDbSetting(ref, _key, minutes.toString());
  }
}
