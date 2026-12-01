import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';
import '../../domain/animation_level.dart';

part 'animation_level_controller.g.dart';

@Riverpod(keepAlive: true)
class AnimationLevelController extends _$AnimationLevelController {
  static const _key = 'app_animation_level';

  @override
  AnimationLevel build() {
    loadDbSetting(
      ref,
      _key,
      (s) => decodeEnumByName(AnimationLevel.values, s),
      (v) => state = v,
    );
    return AnimationLevel.standard;
  }

  Future<void> setLevel(AnimationLevel level) async {
    state = level;
    await saveDbSetting(ref, _key, level.name);
  }
}
