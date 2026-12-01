import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';
import '../../domain/study_gesture_config.dart';

part 'study_gesture_controller.g.dart';

@Riverpod(keepAlive: true)
class StudyGestureController extends _$StudyGestureController {
  static const _settingKey = 'study_gestures_config';

  Future<void>? _loadFuture;

  Future<void> ensureLoaded() => _loadFuture ??= loadDbSetting(
    ref,
    _settingKey,
    StudyGestureConfig.decode,
    (config) => state = config,
  );

  @override
  StudyGestureConfig build() {
    ensureLoaded();
    return const StudyGestureConfig();
  }

  Future<void> setConfig(StudyGestureConfig config) async {
    state = config;
    await saveDbSetting(ref, _settingKey, config.encode());
  }

  Future<void> toggleEnabled() async {
    await setConfig(state.copyWith(enableGestures: !state.enableGestures));
  }

  Future<void> updateAction({
    StudyGestureAction? swipeLeft,
    StudyGestureAction? swipeRight,
    StudyGestureAction? swipeUp,
    StudyGestureAction? swipeDown,
    StudyGestureAction? doubleTap,
  }) async {
    await setConfig(
      state.copyWith(
        swipeLeft: swipeLeft,
        swipeRight: swipeRight,
        swipeUp: swipeUp,
        swipeDown: swipeDown,
        doubleTap: doubleTap,
      ),
    );
  }
}
