import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/db_setting_helper.dart';

final autoAdvanceControllerProvider = NotifierProvider<IntSettingNotifier, int>(
  () => IntSettingNotifier('study_auto_advance_seconds'),
);

final autoPlayAudioControllerProvider =
    NotifierProvider<BoolSettingNotifier, bool>(
      () => BoolSettingNotifier('autoplay_audio_enabled', defaultValue: true),
    );

final timeboxControllerProvider = NotifierProvider<IntSettingNotifier, int>(
  () => IntSettingNotifier('study_timebox_minutes'),
);

final typeInPracticeControllerProvider =
    NotifierProvider<BoolSettingNotifier, bool>(
      () => BoolSettingNotifier('type_in_answer_enabled', defaultValue: false),
    );
