import 'package:path/path.dart' as p;

/// Pure Dart utility to clean HTML formatting from Anki notes
/// while preserving Cloze deletion syntax, safe media references, and plain text readability.
class AnkiHtmlSanitizer {
  const AnkiHtmlSanitizer._();

  static final RegExp _scriptStyleRegex = RegExp(
    r'<(script|style)\b[^>]*>[\s\S]*?(?:<\/\1\s*>|$)',
    caseSensitive: false,
  );

  static final RegExp _imgSrcRegex = RegExp(
    r'''<img\b[^>]*?\bsrc\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))[^>]*>''',
    caseSensitive: false,
  );

  static final RegExp _brRegex = RegExp(r'<br\s*\/?>', caseSensitive: false);
  static final RegExp _blockCloseRegex = RegExp(
    r'<\/(p|div|li|tr|h[1-6])\s*>',
    caseSensitive: false,
  );
  static final RegExp _blockOpenRegex = RegExp(
    r'<(p|div|li|tr|h[1-6])(?:\s[^>]*)?>',
    caseSensitive: false,
  );

  static final RegExp _boldOpenRegex = RegExp(
    r'<(b|strong)(?:\s[^>]*)?>',
    caseSensitive: false,
  );
  static final RegExp _boldCloseRegex = RegExp(
    r'<\/(b|strong)\s*>',
    caseSensitive: false,
  );

  static final RegExp _italicOpenRegex = RegExp(
    r'<(i|em)(?:\s[^>]*)?>',
    caseSensitive: false,
  );
  static final RegExp _italicCloseRegex = RegExp(
    r'<\/(i|em)\s*>',
    caseSensitive: false,
  );

  static final RegExp _anyTagRegex = RegExp(r'<[^>]+>');
  static final RegExp _dangerousTagRegex = RegExp(
    r'<\s*\/?\s*(?:img|script|style|iframe|object|embed|svg)\b[^>]*>',
    caseSensitive: false,
  );
  static final RegExp _multiNewlineRegex = RegExp(r'\n{3,}');

  static final RegExp _decimalEntityRegex = RegExp(r'&#(\d+);');
  static final RegExp _hexEntityRegex = RegExp(r'&#x([0-9a-fA-F]+);');

  static bool _isSafeCodePoint(int code) =>
      code > 0 && code <= 0x10FFFF && (code < 0xD800 || code > 0xDFFF);

  static String _stripAllTagsIteratively(String input) {
    var result = input;
    for (int i = 0; i < 8; i++) {
      final next = result.replaceAll(_anyTagRegex, '');
      if (next == result) break;
      result = next;
    }
    return result;
  }

  /// Sanitizes raw Anki HTML string into clean text/markdown format.
  static String sanitize(String html) {
    if (html.isEmpty) return '';

    String text = html;

    // 1. Remove <script> and <style> blocks entirely (including unclosed or spaced closing tags)
    text = text.replaceAll(_scriptStyleRegex, '');

    // 2. Preserve local Anki <img src="..."> tags as safe markdown media references
    text = text.replaceAllMapped(_imgSrcRegex, (match) {
      final rawSrc = (match.group(1) ?? match.group(2) ?? match.group(3) ?? '')
          .trim();
      if (rawSrc.isEmpty ||
          rawSrc.startsWith('http://') ||
          rawSrc.startsWith('https://') ||
          rawSrc.startsWith('data:')) {
        return '';
      }
      final base = p.posix.basename(rawSrc.replaceAll(r'\', '/'));
      if (base.isEmpty ||
          base == '.' ||
          base == '..' ||
          base.contains('..') ||
          base.contains(':')) {
        return '';
      }
      return '![](media://$base)';
    });

    // 3. Convert line break tags to newline
    text = text.replaceAll(_brRegex, '\n');

    // 4. Convert block endings to newline
    text = text.replaceAll(_blockCloseRegex, '\n');
    text = text.replaceAll(_blockOpenRegex, '');

    // 5. Convert bold and italic tags to markdown
    text = text.replaceAll(_boldOpenRegex, '**');
    text = text.replaceAll(_boldCloseRegex, '**');
    text = text.replaceAll(_italicOpenRegex, '*');
    text = text.replaceAll(_italicCloseRegex, '*');

    // 6. Strip all remaining HTML tags iteratively (prevents nested-tag bypasses)
    text = _stripAllTagsIteratively(text);

    // 7. Decode numeric and named HTML entities (&amp; decoded LAST to prevent double-decoding)
    text = text.replaceAllMapped(_decimalEntityRegex, (match) {
      final code = int.tryParse(match.group(1)!);
      if (code != null && _isSafeCodePoint(code)) {
        return String.fromCharCode(code);
      }
      return match.group(0)!;
    });

    text = text.replaceAllMapped(_hexEntityRegex, (match) {
      final code = int.tryParse(match.group(1)!, radix: 16);
      if (code != null && _isSafeCodePoint(code)) {
        return String.fromCharCode(code);
      }
      return match.group(0)!;
    });

    text = text
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&');

    // Prevent tag resurrection via entity decoding (e.g. &lt;img src=...&gt;)
    text = text.replaceAll(_dangerousTagRegex, '');

    // Replace non-breaking space characters
    text = text.replaceAll('\u00A0', ' ');

    // 8. Normalize multi-newlines and trim whitespace per line
    text = text
        .split('\n')
        .map((line) => line.trim())
        .join('\n')
        .replaceAll(_multiNewlineRegex, '\n\n')
        .trim();

    return text;
  }
}
