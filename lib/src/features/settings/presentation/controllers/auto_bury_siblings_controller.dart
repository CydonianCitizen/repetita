import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';

part 'auto_bury_siblings_controller.g.dart';

@Riverpod(keepAlive: true)
class AutoBurySiblingsController extends _$AutoBurySiblingsController {
  static const _key = 'auto_bury_siblings';

  @override
  bool build() {
    loadDbSetting(ref, _key, (s) => s == 'true', (v) => state = v);
    return true;
  }

  Future<void> toggle() => setValue(!state);

  Future<void> setValue(bool value) async {
    state = value;
    await saveDbSetting(ref, _key, value.toString());
  }
}
