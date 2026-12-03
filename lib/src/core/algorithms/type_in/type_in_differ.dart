import 'dart:typed_data';

enum TypeInCharStatus { correct, wrong, missing }

class TypeInDiffSegment {
  const TypeInDiffSegment(this.text, this.status);

  final String text;
  final TypeInCharStatus status;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TypeInDiffSegment &&
          runtimeType == other.runtimeType &&
          text == other.text &&
          status == other.status;

  @override
  int get hashCode => Object.hash(text, status);

  @override
  String toString() => 'TypeInDiffSegment("$text", $status)';
}

class TypeInDiffResult {
  const TypeInDiffResult({
    required this.segments,
    required this.isExactMatch,
    required this.expected,
    required this.actual,
  });

  final List<TypeInDiffSegment> segments;
  final bool isExactMatch;
  final String expected;
  final String actual;
}

class TypeInDiffer {
  const TypeInDiffer._();

  static TypeInDiffResult diff({
    required String expected,
    required String actual,
    bool ignoreCase = true,
  }) {
    final expTrimmed = expected.trim();
    final actTrimmed = actual.trim();

    final isExact = ignoreCase
        ? expTrimmed.toLowerCase() == actTrimmed.toLowerCase()
        : expTrimmed == actTrimmed;

    if (expTrimmed.isEmpty && actTrimmed.isEmpty) {
      return TypeInDiffResult(
        segments: const [],
        isExactMatch: true,
        expected: expected,
        actual: actual,
      );
    }

    if (expTrimmed.isEmpty) {
      return TypeInDiffResult(
        segments: [TypeInDiffSegment(actTrimmed, TypeInCharStatus.wrong)],
        isExactMatch: false,
        expected: expected,
        actual: actual,
      );
    }

    if (actTrimmed.isEmpty) {
      return TypeInDiffResult(
        segments: [TypeInDiffSegment(expTrimmed, TypeInCharStatus.missing)],
        isExactMatch: false,
        expected: expected,
        actual: actual,
      );
    }

    final actRunes = actTrimmed.runes.toList(growable: false);
    final expRunes = expTrimmed.runes.toList(growable: false);
    final actCmpRunes = ignoreCase
        ? actTrimmed.toLowerCase().runes.toList(growable: false)
        : actRunes;
    final expCmpRunes = ignoreCase
        ? expTrimmed.toLowerCase().runes.toList(growable: false)
        : expRunes;

    // If case folding changes rune count (rare Unicode edge cases), align cleanly
    final actCmp = actCmpRunes.length == actRunes.length
        ? actCmpRunes
        : actRunes;
    final expCmp = expCmpRunes.length == expRunes.length
        ? expCmpRunes
        : expRunes;

    final n = actRunes.length;
    final m = expRunes.length;

    // Guard against O(N*M) memory/CPU exhaustion on very long inputs
    const maxLcsCells = 250000;
    if (n * m > maxLcsCells) {
      return _linearPrefixSuffixDiff(
        expected: expected,
        actual: actual,
        expRunes: expRunes,
        actRunes: actRunes,
        expCmp: expCmp,
        actCmp: actCmp,
        isExact: isExact,
      );
    }

    // Flat Int32List LCS Table
    final cols = m + 1;
    final dp = Int32List((n + 1) * cols);

    for (int i = 1; i <= n; i++) {
      final actCode = actCmp[i - 1];
      final rowOffset = i * cols;
      final prevRowOffset = (i - 1) * cols;
      for (int j = 1; j <= m; j++) {
        if (actCode == expCmp[j - 1]) {
          dp[rowOffset + j] = dp[prevRowOffset + j - 1] + 1;
        } else {
          final up = dp[prevRowOffset + j];
          final left = dp[rowOffset + j - 1];
          dp[rowOffset + j] = up >= left ? up : left;
        }
      }
    }

    // Backtrack to extract diff tokens in reverse
    final rawTokens = <TypeInDiffSegment>[];
    int i = n;
    int j = m;

    while (i > 0 || j > 0) {
      if (i > 0 && j > 0 && actCmp[i - 1] == expCmp[j - 1]) {
        rawTokens.add(
          TypeInDiffSegment(
            String.fromCharCode(expRunes[j - 1]),
            TypeInCharStatus.correct,
          ),
        );
        i--;
        j--;
        continue;
      }

      if (j > 0 && (i == 0 || dp[i * cols + j - 1] >= dp[(i - 1) * cols + j])) {
        rawTokens.add(
          TypeInDiffSegment(
            String.fromCharCode(expRunes[j - 1]),
            TypeInCharStatus.missing,
          ),
        );
        j--;
      } else if (i > 0 &&
          (j == 0 || dp[i * cols + j - 1] < dp[(i - 1) * cols + j])) {
        rawTokens.add(
          TypeInDiffSegment(
            String.fromCharCode(actRunes[i - 1]),
            TypeInCharStatus.wrong,
          ),
        );
        i--;
      }
    }

    final reversed = rawTokens.reversed.toList();

    // Merge adjacent segments with identical status
    final merged = <TypeInDiffSegment>[];
    for (final token in reversed) {
      if (merged.isNotEmpty && merged.last.status == token.status) {
        final previous = merged.removeLast();
        merged.add(
          TypeInDiffSegment(previous.text + token.text, previous.status),
        );
      } else {
        merged.add(token);
      }
    }

    return TypeInDiffResult(
      segments: merged,
      isExactMatch: isExact,
      expected: expected,
      actual: actual,
    );
  }

  static TypeInDiffResult _linearPrefixSuffixDiff({
    required String expected,
    required String actual,
    required List<int> expRunes,
    required List<int> actRunes,
    required List<int> expCmp,
    required List<int> actCmp,
    required bool isExact,
  }) {
    final minLen = expRunes.length < actRunes.length
        ? expRunes.length
        : actRunes.length;
    int prefix = 0;
    while (prefix < minLen && expCmp[prefix] == actCmp[prefix]) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < minLen - prefix &&
        expCmp[expRunes.length - 1 - suffix] ==
            actCmp[actRunes.length - 1 - suffix]) {
      suffix++;
    }

    final segments = <TypeInDiffSegment>[];
    if (prefix > 0) {
      segments.add(
        TypeInDiffSegment(
          String.fromCharCodes(expRunes.sublist(0, prefix)),
          TypeInCharStatus.correct,
        ),
      );
    }
    if (actRunes.length - suffix > prefix) {
      segments.add(
        TypeInDiffSegment(
          String.fromCharCodes(
            actRunes.sublist(prefix, actRunes.length - suffix),
          ),
          TypeInCharStatus.wrong,
        ),
      );
    }
    if (expRunes.length - suffix > prefix) {
      segments.add(
        TypeInDiffSegment(
          String.fromCharCodes(
            expRunes.sublist(prefix, expRunes.length - suffix),
          ),
          TypeInCharStatus.missing,
        ),
      );
    }
    if (suffix > 0) {
      segments.add(
        TypeInDiffSegment(
          String.fromCharCodes(expRunes.sublist(expRunes.length - suffix)),
          TypeInCharStatus.correct,
        ),
      );
    }

    return TypeInDiffResult(
      segments: segments,
      isExactMatch: isExact,
      expected: expected,
      actual: actual,
    );
  }
}
