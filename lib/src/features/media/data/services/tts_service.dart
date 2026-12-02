import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'audio_service.dart';

/// Abstraction over platform Text-to-Speech engines for testability and portability.
abstract class TtsEngine {
  Future<void> speak(String text);
  Future<void> stop();
  Future<void> setLanguage(String language);
  Future<void> setSpeechRate(double rate);
}

/// Production implementation of [TtsEngine] wrapping [FlutterTts].
class FlutterTtsEngine implements TtsEngine {
  FlutterTtsEngine({FlutterTts? tts}) : _tts = tts ?? FlutterTts();

  final FlutterTts _tts;

  @override
  Future<void> speak(String text) async {
    await _tts.speak(text);
  }

  @override
  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  @override
  Future<void> setLanguage(String language) async {
    await _tts.setLanguage(language);
  }

  @override
  Future<void> setSpeechRate(double rate) async {
    await _tts.setSpeechRate(rate);
  }
}

/// Offline Text-to-Speech service utilizing device-native speech synthesis engines.
///
/// Strips markdown formatting, KaTeX math symbols, clozes, and sound tags before speaking.
class TtsService {
  TtsService({TtsEngine? engine}) : _engine = engine ?? FlutterTtsEngine();

  final TtsEngine _engine;

  /// Cleans raw flashcard text for speech synthesis:
  /// removes [sound:...] tags, Markdown images/links, HTML tags,
  /// converts Clozes to visible text, and strips LaTeX math delimiters.
  static String cleanTextForSpeech(String rawText) {
    if (rawText.trim().isEmpty) return '';

    // 1. Remove [sound:...] tags
    var text = AudioService.stripSoundTags(rawText);

    // 2. Remove markdown images: ![alt](url)
    text = text.replaceAll(RegExp(r'!\[.*?\]\(.*?\)'), '');

    // 3. Convert markdown links [text](url) -> text
    text = text.replaceAllMapped(
      RegExp(r'\[(.*?)\]\(.*?\)'),
      (m) => m.group(1) ?? '',
    );

    // 4. Remove HTML tags
    text = text.replaceAll(RegExp(r'<[^>]*>'), ' ');

    // 5. Convert Cloze syntax: {{c1::answer::hint}} -> answer
    text = text.replaceAllMapped(
      RegExp(r'\{\{c\d+::(.*?)(?:::.*?)?\}\}'),
      (m) => m.group(1) ?? '',
    );

    // 6. Clean LaTeX math delimiters ($$, $, \[, \], \(, \))
    text = text.replaceAll(r'$$', ' ');
    text = text.replaceAll(r'$', ' ');
    text = text.replaceAll(r'\[', ' ');
    text = text.replaceAll(r'\]', ' ');
    text = text.replaceAll(r'\(', ' ');
    text = text.replaceAll(r'\)', ' ');

    // 7. Collapse extra whitespace
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();

    return text;
  }

  /// Speaks the provided text using the offline TTS engine after sanitization.
  Future<void> speak(
    String rawText, {
    String? language,
    double? speechRate,
  }) async {
    final cleaned = cleanTextForSpeech(rawText);
    if (cleaned.isEmpty) return;

    await stop();

    if (language != null && language.isNotEmpty) {
      await _engine.setLanguage(language);
    }
    if (speechRate != null) {
      await _engine.setSpeechRate(speechRate);
    }

    await _engine.speak(cleaned);
  }

  /// Stops current speech output.
  Future<void> stop() async {
    await _engine.stop();
  }

  void dispose() {
    _engine.stop();
  }
}

final ttsServiceProvider = Provider<TtsService>((ref) {
  final service = TtsService();
  ref.onDispose(service.dispose);
  return service;
});
