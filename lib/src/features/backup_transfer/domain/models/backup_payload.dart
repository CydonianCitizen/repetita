import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';

/// Custom Drift serializer for backup JSON: ensures DateTimes are formatted as ISO 8601 strings
/// and supports parsing both ISO strings and millisecond epochs.
class BackupDateTimeSerializer extends ValueSerializer {
  const BackupDateTimeSerializer();

  static Type _typeOf<X>() => X;

  @override
  T fromJson<T>(dynamic json) {
    if (json == null) {
      if (T == double) return 0.0 as T;
      if (T == int) return 0 as T;
      if (T == bool) return false as T;
      if (T == String) return '' as T;
      return null as T;
    }
    if (json is num && (T == double || T == _typeOf<double?>())) {
      return json.toDouble() as T;
    }
    if (json is num && (T == int || T == _typeOf<int?>())) {
      return json.toInt() as T;
    }
    if (T == DateTime || T == _typeOf<DateTime?>()) {
      if (json is String) return DateTime.parse(json).toUtc() as T;
      if (json is int) {
        return DateTime.fromMillisecondsSinceEpoch(json, isUtc: true) as T;
      }
    }
    return driftRuntimeOptions.defaultSerializer.fromJson<T>(json);
  }

  @override
  dynamic toJson<T>(T value) {
    if (value is DateTime) {
      return value.toUtc().toIso8601String();
    }
    return driftRuntimeOptions.defaultSerializer.toJson<T>(value);
  }
}

class BackupPayload {
  const BackupPayload({
    required this.version,
    required this.exportedAt,
    required this.decks,
    required this.cards,
    required this.reviewLogs,
    this.tags = const [],
    this.cardTags = const [],
  });

  static const serializer = BackupDateTimeSerializer();

  final int version;
  final DateTime exportedAt;
  final List<Deck> decks;
  final List<Card> cards;
  final List<ReviewLog> reviewLogs;
  final List<Tag> tags;
  final List<CardTag> cardTags;

  Map<String, dynamic> toJson() => {
    'version': version,
    'exportedAt': exportedAt.toUtc().toIso8601String(),
    'decks': decks.map((d) => d.toJson(serializer: serializer)).toList(),
    'cards': cards.map((c) => c.toJson(serializer: serializer)).toList(),
    'reviewLogs': reviewLogs
        .map((r) => r.toJson(serializer: serializer))
        .toList(),
    'tags': tags.map((t) => t.toJson(serializer: serializer)).toList(),
    'cardTags': cardTags
        .map((ct) => ct.toJson(serializer: serializer))
        .toList(),
  };

  factory BackupPayload.fromJson(Map<String, dynamic> json) {
    if (!json.containsKey('version')) {
      throw const FormatException('Missing version field in backup JSON');
    }
    if (!json.containsKey('decks') || json['decks'] is! List) {
      throw const FormatException(
        'Missing or invalid decks array in backup JSON',
      );
    }
    if (!json.containsKey('cards') || json['cards'] is! List) {
      throw const FormatException(
        'Missing or invalid cards array in backup JSON',
      );
    }
    if (!json.containsKey('reviewLogs') || json['reviewLogs'] is! List) {
      throw const FormatException(
        'Missing or invalid reviewLogs array in backup JSON',
      );
    }

    final rawVersion = json['version'];
    if (rawVersion is! int || rawVersion < 1) {
      throw const FormatException('Invalid or missing version in backup JSON');
    }
    final version = rawVersion;

    final rawExportedAt = json['exportedAt'];
    if (rawExportedAt is! String) {
      throw const FormatException('Missing or invalid exportedAt in backup JSON');
    }
    final exportedAt = DateTime.tryParse(rawExportedAt)?.toUtc();
    if (exportedAt == null) {
      throw const FormatException('Invalid exportedAt timestamp in backup JSON');
    }

    Map<String, dynamic> asMap(dynamic item, String label) {
      if (item is! Map<String, dynamic>) {
        throw FormatException('Invalid $label entry in backup JSON');
      }
      return item;
    }

    final decksList = (json['decks'] as List)
        .map(
          (d) => Deck.fromJson(asMap(d, 'deck'), serializer: serializer),
        )
        .toList();
    final cardsList = (json['cards'] as List).map((c) {
      final map = Map<String, dynamic>.of(asMap(c, 'card'));
      map.putIfAbsent('easinessFactor', () => 2.5);
      return Card.fromJson(map, serializer: serializer);
    }).toList();
    final reviewLogsList = (json['reviewLogs'] as List).map((r) {
      final map = Map<String, dynamic>.of(asMap(r, 'reviewLog'));
      map.putIfAbsent('easinessFactor', () => 2.5);
      return ReviewLog.fromJson(map, serializer: serializer);
    }).toList();
    final rawTags = json['tags'];
    if (rawTags != null && rawTags is! List) {
      throw const FormatException('Invalid tags array in backup JSON');
    }
    final tagsList =
        (rawTags as List?)
            ?.map(
              (t) => Tag.fromJson(asMap(t, 'tag'), serializer: serializer),
            )
            .toList() ??
        const [];
    final rawCardTags = json['cardTags'];
    if (rawCardTags != null && rawCardTags is! List) {
      throw const FormatException('Invalid cardTags array in backup JSON');
    }
    final cardTagsList =
        (rawCardTags as List?)
            ?.map(
              (ct) => CardTag.fromJson(
                asMap(ct, 'cardTag'),
                serializer: serializer,
              ),
            )
            .toList() ??
        const [];

    return BackupPayload(
      version: version,
      exportedAt: exportedAt,
      decks: decksList,
      cards: cardsList,
      reviewLogs: reviewLogsList,
      tags: tagsList,
      cardTags: cardTagsList,
    );
  }
}

class CsvImportResult {
  const CsvImportResult({
    required this.importedCount,
    required this.skippedCount,
  });

  final int importedCount;
  final int skippedCount;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CsvImportResult &&
          runtimeType == other.runtimeType &&
          importedCount == other.importedCount &&
          skippedCount == other.skippedCount;

  @override
  int get hashCode => Object.hash(importedCount, skippedCount);
}
