import 'package:flutter_test/flutter_test.dart';
import 'package:repetita/src/features/media/data/services/tts_service.dart';

class FakeTtsEngine implements TtsEngine {
  String? lastSpoken;
  String? currentLanguage;
  double currentRate = 0.5;
  bool isStopped = false;

  @override
  Future<void> speak(String text) async {
    lastSpoken = text;
    isStopped = false;
  }

  @override
  Future<void> stop() async {
    isStopped = true;
  }

  @override
  Future<void> setLanguage(String language) async {
    currentLanguage = language;
  }

  @override
  Future<void> setSpeechRate(double rate) async {
    currentRate = rate;
  }
}

void main() {
  group('TtsService Text Sanitization Tests', () {
    test('cleanTextForSpeech strips audio [sound:...] tags', () {
      const input = 'Word [sound:sample.mp3] pronunciation [sound:alt.wav]';
      expect(
        TtsService.cleanTextForSpeech(input),
        equals('Word pronunciation'),
      );
    });

    test('cleanTextForSpeech strips Markdown images and unwraps links', () {
      const input =
          'See ![anatomy](media://heart.png) and [read study](https://example.com)';
      expect(
        TtsService.cleanTextForSpeech(input),
        equals('See and read study'),
      );
    });

    test('cleanTextForSpeech strips HTML tags', () {
      const input =
          '<div><b>Important</b>: <span>Cellular respiration</span></div>';
      expect(
        TtsService.cleanTextForSpeech(input),
        equals('Important : Cellular respiration'),
      );
    });

    test('cleanTextForSpeech extracts visible text from Cloze syntax', () {
      const input =
          'The capital is {{c1::Rome::capital}} and region is {{c2::Lazio}}';
      expect(
        TtsService.cleanTextForSpeech(input),
        equals('The capital is Rome and region is Lazio'),
      );
    });

    test('cleanTextForSpeech strips LaTeX math delimiters', () {
      const input = r'Formula $$E=mc^2$$ with $x \in \mathbb{R}$ and \(y > 0\)';
      expect(
        TtsService.cleanTextForSpeech(input),
        equals(r'Formula E=mc^2 with x \in \mathbb{R} and y > 0'),
      );
    });

    test(
      'cleanTextForSpeech handles empty, whitespace-only and mixed text',
      () {
        expect(TtsService.cleanTextForSpeech('   '), isEmpty);
        expect(TtsService.cleanTextForSpeech(''), isEmpty);
        const mixed = '  [sound:a.mp3]   Hello   world!  <br>  ';
        expect(TtsService.cleanTextForSpeech(mixed), equals('Hello world!'));
      },
    );
  });

  group('TtsService Engine Interaction Tests', () {
    late FakeTtsEngine engine;
    late TtsService service;

    setUp(() {
      engine = FakeTtsEngine();
      service = TtsService(engine: engine);
    });

    tearDown(() {
      service.dispose();
    });

    test(
      'speak sanitizes text, forwards language/rate, and triggers engine speak',
      () async {
        await service.speak(
          'Question: [sound:q.mp3] What is DNA?',
          language: 'it-IT',
          speechRate: 0.8,
        );
        expect(engine.lastSpoken, equals('Question: What is DNA?'));
        expect(engine.currentLanguage, equals('it-IT'));
        expect(engine.currentRate, equals(0.8));
      },
    );

    test('stop halts engine', () async {
      await service.speak('Testing speech');
      await service.stop();
      expect(engine.isStopped, isTrue);
    });
  });
}
