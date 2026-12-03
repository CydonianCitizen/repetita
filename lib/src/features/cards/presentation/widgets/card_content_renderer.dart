import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../../../media/data/services/audio_service.dart';
import 'audio_player_chip.dart';

/// A rich flashcard content renderer supporting:
/// - Offline LaTeX math via KaTeX (inline `$...$` or `\(...\)`, display `$$...$$` or `\[...\]`)
/// - Markdown formatting (bold `**`, italic `*`, inline code `` ` ``, strikethrough `~~`)
/// - Automatic fallback to styled plain text when no math or markdown is detected
class CardContentRenderer extends StatelessWidget {
  const CardContentRenderer({
    super.key,
    required this.content,
    this.textStyle,
    this.textAlign = TextAlign.start,
  });

  final String content;
  final TextStyle? textStyle;
  final TextAlign textAlign;

  static final _hasMathOrMarkdown = RegExp(r'(\$|\\\(|\\\[|\*\*|\*|`|~~)');
  static final _markdownInlineRegex = RegExp(
    r'(\*\*([^*]+)\*\*|\*([^*]+)\*|`([^`]+)`|~~([^~]+)~~)',
  );

  /// Linear O(N) scanner for display math blocks (`$$...$$` and `\[...\]`).
  static List<({int start, int end, String mathCode})> _scanDisplayMath(
    String text,
  ) {
    final matches = <({int start, int end, String mathCode})>[];
    var i = 0;
    final len = text.length;
    while (i < len) {
      if (i + 1 < len &&
          text.codeUnitAt(i) == 0x24 &&
          text.codeUnitAt(i + 1) == 0x24) {
        final close = text.indexOf(r'$$', i + 2);
        if (close != -1) {
          matches.add((
            start: i,
            end: close + 2,
            mathCode: text.substring(i + 2, close).trim(),
          ));
          i = close + 2;
          continue;
        }
        i += 2;
        continue;
      }
      if (i + 1 < len &&
          text.codeUnitAt(i) == 0x5C &&
          text.codeUnitAt(i + 1) == 0x5B) {
        final close = text.indexOf(r'\]', i + 2);
        if (close != -1) {
          matches.add((
            start: i,
            end: close + 2,
            mathCode: text.substring(i + 2, close).trim(),
          ));
          i = close + 2;
          continue;
        }
        i += 2;
        continue;
      }
      i++;
    }
    return matches;
  }

  /// Linear O(N) scanner for inline math (`\(...\)` and `$...$`), avoiding
  /// quadratic backtracking and false-positive currency like "$5 to $10".
  static List<({int start, int end, String mathCode})> _scanInlineMath(
    String text,
  ) {
    final matches = <({int start, int end, String mathCode})>[];
    var i = 0;
    final len = text.length;
    while (i < len) {
      final ch = text.codeUnitAt(i);
      if (ch == 0x5C && i + 1 < len && text.codeUnitAt(i + 1) == 0x28) {
        // \( ... \)
        final close = text.indexOf(r'\)', i + 2);
        if (close != -1) {
          matches.add((
            start: i,
            end: close + 2,
            mathCode: text.substring(i + 2, close).trim(),
          ));
          i = close + 2;
          continue;
        }
        i += 2;
        continue;
      }
      if (ch == 0x24) {
        // Skip escaped \$ or $$
        if ((i > 0 && text.codeUnitAt(i - 1) == 0x5C) ||
            (i + 1 < len && text.codeUnitAt(i + 1) == 0x24)) {
          i++;
          continue;
        }
        // Pandoc/TeX rule: opening $ cannot be followed by whitespace
        if (i + 1 >= len ||
            text.codeUnitAt(i + 1) == 0x20 ||
            text.codeUnitAt(i + 1) == 0x0A) {
          i++;
          continue;
        }
        final nl = text.indexOf('\n', i + 1);
        final close = text.indexOf(r'$', i + 1);
        if (close != -1 && (nl == -1 || close < nl) && close > i + 1) {
          // Closing $ cannot be preceded by whitespace or followed immediately by a digit (e.g. "$5 to $10")
          final prevChar = text.codeUnitAt(close - 1);
          final afterClose = close + 1 < len ? text.codeUnitAt(close + 1) : 0;
          final isCurrency = afterClose >= 0x30 && afterClose <= 0x39;
          if (prevChar != 0x20 && prevChar != 0x09 && !isCurrency) {
            matches.add((
              start: i,
              end: close + 1,
              mathCode: text.substring(i + 1, close).trim(),
            ));
            i = close + 1;
            continue;
          }
        }
      }
      i++;
    }
    return matches;
  }

  @override
  Widget build(BuildContext context) {
    if (content.isEmpty) {
      return const SizedBox.shrink();
    }

    final (soundTags, strippedRaw) = AudioService.parseAndStripSoundTags(
      content,
    );
    if (soundTags.isNotEmpty) {
      final strippedText = strippedRaw.trim();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: textAlign == TextAlign.center
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          if (strippedText.isNotEmpty) _renderBody(context, strippedText),
          if (strippedText.isNotEmpty) const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            alignment: textAlign == TextAlign.center
                ? WrapAlignment.center
                : WrapAlignment.start,
            children: soundTags.map((sound) {
              return AudioPlayerChip(
                key: ValueKey('audio_player_chip_$sound'),
                audioReference: sound,
              );
            }).toList(),
          ),
        ],
      );
    }

    return _renderBody(context, content);
  }

  Widget _renderBody(BuildContext context, String text) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final baseStyle =
        textStyle ?? theme.textTheme.bodyLarge ?? const TextStyle();

    // Fast path: pure plain text without math or markdown
    if (!_hasMathOrMarkdown.hasMatch(text)) {
      return Text(text, style: baseStyle, textAlign: textAlign);
    }

    // Check if content contains display math blocks
    final displayMatches = _scanDisplayMath(text);
    if (displayMatches.isNotEmpty) {
      return _buildDisplayLayout(
        context,
        text,
        baseStyle,
        colorScheme,
        displayMatches,
      );
    }

    // Only inline math / markdown
    final spans = _buildInlineSpans(text, baseStyle, colorScheme);
    return Text.rich(TextSpan(children: spans), textAlign: textAlign);
  }

  Widget _buildDisplayLayout(
    BuildContext context,
    String text,
    TextStyle baseStyle,
    ColorScheme colorScheme,
    List<({int start, int end, String mathCode})> matches,
  ) {
    final widgets = <Widget>[];
    var lastIndex = 0;

    for (final match in matches) {
      if (match.start > lastIndex) {
        final textBefore = text.substring(lastIndex, match.start).trim();
        if (textBefore.isNotEmpty) {
          final spans = _buildInlineSpans(textBefore, baseStyle, colorScheme);
          widgets.add(
            Text.rich(TextSpan(children: spans), textAlign: textAlign),
          );
        }
      }

      final mathCode = match.mathCode;
      widgets.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8.0),
          child: Center(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Math.tex(
                mathCode,
                mathStyle: MathStyle.display,
                textStyle: baseStyle,
                onErrorFallback: (err) => Text(
                  '\$\$$mathCode\$\$',
                  style: baseStyle.copyWith(color: Colors.red.shade400),
                ),
              ),
            ),
          ),
        ),
      );

      lastIndex = match.end;
    }

    if (lastIndex < text.length) {
      final textAfter = text.substring(lastIndex).trim();
      if (textAfter.isNotEmpty) {
        final spans = _buildInlineSpans(textAfter, baseStyle, colorScheme);
        widgets.add(Text.rich(TextSpan(children: spans), textAlign: textAlign));
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widgets,
    );
  }

  List<InlineSpan> _buildInlineSpans(
    String text,
    TextStyle baseStyle,
    ColorScheme colorScheme,
  ) {
    final spans = <InlineSpan>[];
    final mathMatches = _scanInlineMath(text);

    var lastIndex = 0;
    for (final match in mathMatches) {
      if (match.start > lastIndex) {
        final plainText = text.substring(lastIndex, match.start);
        spans.addAll(_buildMarkdownSpans(plainText, baseStyle, colorScheme));
      }

      final mathCode = match.mathCode;
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.0),
            child: Math.tex(
              mathCode,
              mathStyle: MathStyle.text,
              textStyle: baseStyle,
              onErrorFallback: (err) => Text(
                '\$$mathCode\$',
                style: baseStyle.copyWith(color: Colors.red.shade400),
              ),
            ),
          ),
        ),
      );

      lastIndex = match.end;
    }

    if (lastIndex < text.length) {
      final plainText = text.substring(lastIndex);
      spans.addAll(_buildMarkdownSpans(plainText, baseStyle, colorScheme));
    }

    return spans;
  }

  List<InlineSpan> _buildMarkdownSpans(
    String text,
    TextStyle baseStyle,
    ColorScheme colorScheme,
  ) {
    final spans = <InlineSpan>[];
    final matches = _markdownInlineRegex.allMatches(text).toList();

    var lastIndex = 0;
    for (final match in matches) {
      if (match.start > lastIndex) {
        spans.add(
          TextSpan(
            text: text.substring(lastIndex, match.start),
            style: baseStyle,
          ),
        );
      }

      if (match.group(2) != null) {
        // **bold**
        spans.add(
          TextSpan(
            text: match.group(2),
            style: baseStyle.copyWith(fontWeight: FontWeight.bold),
          ),
        );
      } else if (match.group(3) != null) {
        // *italic*
        spans.add(
          TextSpan(
            text: match.group(3),
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else if (match.group(4) != null) {
        // `code`
        spans.add(
          TextSpan(
            text: match.group(4),
            style: baseStyle.copyWith(
              fontFamily: 'monospace',
              backgroundColor: colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.7,
              ),
            ),
          ),
        );
      } else if (match.group(5) != null) {
        // ~~strikethrough~~
        spans.add(
          TextSpan(
            text: match.group(5),
            style: baseStyle.copyWith(decoration: TextDecoration.lineThrough),
          ),
        );
      }

      lastIndex = match.end;
    }

    if (lastIndex < text.length) {
      spans.add(TextSpan(text: text.substring(lastIndex), style: baseStyle));
    }

    return spans;
  }
}
