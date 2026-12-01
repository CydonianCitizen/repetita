import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';

part 'auto_advance_controller.g.dart';

@Riverpod(keepAlive: true)
class AutoAdvanceController extends _$AutoAdvanceController {
  static const _key = 'study_auto_advance_seconds';

  @override
  int build() {
    loadDbSetting(ref, _key, int.tryParse, (v) => state = v);
    return 0; // 0 = disabled
  }

  Future<void> setSeconds(int seconds) async {
    state = seconds;
    await saveDbSetting(ref, _key, seconds.toString());
  }
}
