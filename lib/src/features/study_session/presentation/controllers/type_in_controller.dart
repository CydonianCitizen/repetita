import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';

part 'type_in_controller.g.dart';

@Riverpod(keepAlive: true)
class TypeInPracticeController extends _$TypeInPracticeController {
  static const _key = 'type_in_answer_enabled';

  @override
  bool build() {
    loadDbSetting(ref, _key, (s) => s == 'true', (v) => state = v);
    return false;
  }

  Future<void> toggle() => setValue(!state);

  Future<void> setValue(bool value) async {
    state = value;
    await saveDbSetting(ref, _key, value.toString());
  }
}
