import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/database_provider.dart';
import '../../../../core/database/db_setting_helper.dart';

part 'tts_settings_controller.g.dart';

class TtsSettingsState {
  const TtsSettingsState({
    this.autoTtsEnabled = false,
    this.speechRate = 0.5,
    this.language,
  });

  final bool autoTtsEnabled;
  final double speechRate;
  final String? language;

  TtsSettingsState copyWith({
    bool? autoTtsEnabled,
    double? speechRate,
    String? language,
    bool clearLanguage = false,
  }) {
    return TtsSettingsState(
      autoTtsEnabled: autoTtsEnabled ?? this.autoTtsEnabled,
      speechRate: speechRate ?? this.speechRate,
      language: clearLanguage ? null : (language ?? this.language),
    );
  }
}

@Riverpod(keepAlive: true)
class TtsSettingsController extends _$TtsSettingsController {
  static const _keyEnabled = 'tts_auto_enabled';
  static const _keyRate = 'tts_speech_rate';
  static const _keyLang = 'tts_language';

  @override
  TtsSettingsState build() {
    _loadFromDb();
    return const TtsSettingsState();
  }

  Future<void> _loadFromDb() async {
    try {
      final db = ref.read(databaseProvider);
      final enabledStr = await db.getSetting(_keyEnabled);
      final rateStr = await db.getSetting(_keyRate);
      final langStr = await db.getSetting(_keyLang);

      if (ref.mounted) {
        state = state.copyWith(
          autoTtsEnabled: enabledStr == 'true',
          speechRate: double.tryParse(rateStr ?? '') ?? 0.5,
          language: (langStr != null && langStr.isNotEmpty) ? langStr : null,
        );
      }
    } catch (e) {
      debugPrint('Failed to load TTS settings: $e');
    }
  }

  Future<void> toggleAutoTts() async {
    final newValue = !state.autoTtsEnabled;
    state = state.copyWith(autoTtsEnabled: newValue);
    await saveDbSetting(ref, _keyEnabled, newValue.toString());
  }

  Future<void> setSpeechRate(double rate) async {
    state = state.copyWith(speechRate: rate);
    await saveDbSetting(ref, _keyRate, rate.toString());
  }

  Future<void> setLanguage(String? language) async {
    final normalized = (language != null && language.isNotEmpty)
        ? language
        : null;
    state = state.copyWith(
      language: normalized,
      clearLanguage: normalized == null,
    );
    await saveDbSetting(ref, _keyLang, normalized ?? '');
  }
}
