import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_provider.dart';
import '../../../../core/sync/sync_ids.dart';
import '../../domain/models/anki_models.dart';
import '../../domain/services/anki_html_sanitizer.dart';
import '../../../media/data/services/media_service.dart';

final ankiPackageServiceProvider = Provider<AnkiPackageService>(
  (ref) => AnkiPackageService(
    ref.watch(databaseProvider),
    mediaService: ref.watch(mediaServiceProvider),
  ),
);

/// Service responsible for importing Anki packages (.apkg) into Repetita.
class AnkiPackageService {
  const AnkiPackageService(this.db, {this.mediaService});

  static const int maxArchiveEntries = 10000;
  static const int maxSqliteBytes = 100 * 1024 * 1024; // 100 MB
  static const int maxMediaFileBytes = 25 * 1024 * 1024; // 25 MB
  static const int maxTotalExtractedBytes = 500 * 1024 * 1024; // 500 MB

  final AppDatabase db;
  final MediaService? mediaService;

  /// Imports an Anki package (.apkg) from raw bytes.
  /// If [targetDeckId] is provided, all imported cards are assigned to that deck.
  /// Otherwise, decks are automatically resolved or created from the Anki collection.
  Future<AnkiImportResult> importApkgBytes(
    List<int> bytes, {
    int? targetDeckId,
    DateTime? now,
  }) async {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (e) {
      throw FormatException('Failed to decompress .apkg archive: $e');
    }

    if (archive.length > maxArchiveEntries) {
      throw const FormatException(
        'Anki package exceeds maximum allowed file count.',
      );
    }

    ArchiveFile? anki21Entry;
    ArchiveFile? anki2Entry;
    ArchiveFile? mediaEntry;
    final mediaNumberedFiles = <String, ArchiveFile>{};
    int declaredTotalBytes = 0;
    for (final file in archive) {
      if (file.size < 0 || file.size > maxTotalExtractedBytes) {
        throw const FormatException(
          'Anki package contains an entry exceeding safe size limits.',
        );
      }
      declaredTotalBytes += file.size;
      if (declaredTotalBytes > maxTotalExtractedBytes) {
        throw const FormatException(
          'Anki package exceeds maximum allowed decompressed size.',
        );
      }
      if (file.name == 'collection.anki21') {
        anki21Entry = file;
      } else if (file.name == 'collection.anki2') {
        anki2Entry = file;
      } else if (file.name == 'media') {
        mediaEntry = file;
      } else {
        mediaNumberedFiles[file.name] = file;
      }
    }

    // Prefer Anki 2.1 database over Anki 2.0 stub when both exist
    final sqliteEntry = anki21Entry ?? anki2Entry;
    if (sqliteEntry == null) {
      throw const FormatException(
        'Invalid Anki package: collection.anki2 SQLite database not found.',
      );
    }

    final tempDir = Directory.systemTemp.createTempSync('repetita_anki_');
    final tempDbFile = File(p.join(tempDir.path, 'collection.anki2'));
    final writtenMediaFiles = <File>[];

    try {
      final content = sqliteEntry.content as List<int>;
      if (content.length > maxSqliteBytes) {
        throw const FormatException(
          'Anki collection database exceeds maximum allowed size.',
        );
      }
      await tempDbFile.writeAsBytes(content);

      // Parse and validate Anki DB FIRST before writing any media files or DB rows
      final result = await _processAnkiDatabase(
        tempDbFile.path,
        targetDeckId: targetDeckId,
        now: now,
      );

      // Extract media only after collection DB succeeded
      if (mediaService != null && mediaEntry != null) {
        await _extractAnkiMedia(
          mediaEntry: mediaEntry,
          mediaNumberedFiles: mediaNumberedFiles,
          alreadyExtractedBytes: content.length,
          writtenMediaFiles: writtenMediaFiles,
        );
      }

      return result;
    } catch (_) {
      for (final file in writtenMediaFiles) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  Future<void> _extractAnkiMedia({
    required ArchiveFile mediaEntry,
    required Map<String, ArchiveFile> mediaNumberedFiles,
    required int alreadyExtractedBytes,
    required List<File> writtenMediaFiles,
  }) async {
    await mediaService!.getMediaDirectory();
    try {
      final mediaJson = mediaEntry.content is String
          ? mediaEntry.content as String
          : utf8.decode(mediaEntry.content as List<int>);
      final decoded = jsonDecode(mediaJson);
      if (decoded is! Map<String, dynamic>) return;

      final existingMediaRows = await db.select(db.media).get();
      final existingChecksums = {for (final m in existingMediaRows) m.checksum};
      final newMediaCompanions = <MediaCompanion>[];
      int totalBytes = alreadyExtractedBytes;

      for (final entry in decoded.entries) {
        final numberedName = entry.key;
        final rawTarget = entry.value;
        if (rawTarget is! String) continue;
        final rawBase = p.posix.basename(rawTarget.replaceAll(r'\', '/'));
        final String targetName;
        try {
          targetName = MediaService.sanitizeMediaReference(rawBase);
        } on ArgumentError {
          continue;
        }
        final fileEntry = mediaNumberedFiles[numberedName];
        if (fileEntry == null) continue;

        final rawBytes = fileEntry.content as List<int>;
        if (rawBytes.length > maxMediaFileBytes) {
          throw const FormatException(
            'Anki media entry exceeds maximum allowed file size.',
          );
        }
        totalBytes += rawBytes.length;
        if (totalBytes > maxTotalExtractedBytes) {
          throw const FormatException(
            'Anki package exceeds maximum allowed total extracted size.',
          );
        }

        final fileBytes = Uint8List.fromList(rawBytes);
        final checksum = mediaService!.computeChecksum(fileBytes);
        final targetFile = mediaService!.getMediaFile(targetName);
        if (!await targetFile.exists()) {
          await targetFile.writeAsBytes(fileBytes);
          writtenMediaFiles.add(targetFile);
        }

        if (existingChecksums.add(checksum)) {
          newMediaCompanions.add(
            MediaCompanion.insert(
              fileName: targetName,
              checksum: checksum,
              sizeBytes: fileBytes.length,
            ),
          );
        }
      }

      if (newMediaCompanions.isNotEmpty) {
        await db.batch((batch) {
          batch.insertAll(db.media, newMediaCompanions);
        });
      }
    } on FormatException catch (e) {
      if (e.message.contains('exceeds maximum')) rethrow;
      debugPrint('Malformed Anki media map skipped: $e');
    }
  }

  Future<AnkiImportResult> _processAnkiDatabase(
    String dbPath, {
    int? targetDeckId,
    DateTime? now,
  }) async {
    final sqlite.Database ankiDb;
    try {
      ankiDb = sqlite.sqlite3.open(dbPath);
    } catch (e) {
      throw FormatException('Failed to open Anki collection database: $e');
    }

    try {
      // 1. Read 'col' table
      final colRows = ankiDb.select('SELECT models, decks FROM col LIMIT 1');
      if (colRows.isEmpty) {
        throw const FormatException('Anki database col table is empty.');
      }

      final colRow = colRows.first;
      final modelsJsonStr = colRow['models'] as String? ?? '{}';
      final decksJsonStr = colRow['decks'] as String? ?? '{}';

      final Map<int, String> ankiDecks = _parseDecks(decksJsonStr);
      final Map<int, AnkiRawModel> ankiModels = _parseModels(modelsJsonStr);

      // 2. Read 'notes' table
      final noteRows = ankiDb.select('SELECT id, mid, tags, flds FROM notes');
      final notesMap = <int, AnkiRawNote>{};
      for (final row in noteRows) {
        final id = (row['id'] as num?)?.toInt();
        final mid = (row['mid'] as num?)?.toInt();
        if (id == null || mid == null) continue;
        final tagsStr = row['tags'] as String? ?? '';
        final fldsStr = row['flds'] as String? ?? '';

        final fields = fldsStr.split('\x1f');
        final tags = tagsStr
            .trim()
            .split(RegExp(r'\s+'))
            .where((t) => t.isNotEmpty)
            .toList();

        notesMap[id] = AnkiRawNote(
          id: id,
          modelId: mid,
          fields: fields,
          tags: tags,
        );
      }

      // 3. Read 'cards' table
      final cardRows = ankiDb.select(
        'SELECT id, nid, did, ord, factor FROM cards',
      );
      final parsedCards = <AnkiParsedCard>[];
      int skipped = 0;

      if (cardRows.isNotEmpty) {
        for (final row in cardRows) {
          final nid = (row['nid'] as num?)?.toInt();
          final did = (row['did'] as num?)?.toInt() ?? 1;
          final ord = (row['ord'] as num?)?.toInt() ?? 0;
          if (nid == null) {
            skipped++;
            continue;
          }
          final factor = (row['factor'] as num?)?.toInt() ?? 2500;
          final ef = factor > 0 ? (factor / 1000.0) : 2.5;

          final note = notesMap[nid];
          if (note == null) {
            skipped++;
            continue;
          }

          final model = ankiModels[note.modelId];
          final synthesized = _synthesizeCard(
            note: note,
            model: model,
            ord: ord,
            did: did,
            decks: ankiDecks,
            easinessFactor: ef,
          );

          if (synthesized != null) {
            parsedCards.add(synthesized);
          } else {
            skipped++;
          }
        }
      } else {
        // Fallback for collections with notes only
        for (final note in notesMap.values) {
          final model = ankiModels[note.modelId];
          final synthesized = _synthesizeCard(
            note: note,
            model: model,
            ord: 0,
            did: 1,
            decks: ankiDecks,
          );
          if (synthesized != null) {
            parsedCards.add(synthesized);
          } else {
            skipped++;
          }
        }
      }

      if (parsedCards.isEmpty) {
        return AnkiImportResult(
          decksCreated: 0,
          cardsImported: 0,
          tagsCreated: 0,
          skippedCount: skipped,
          deckNames: const [],
        );
      }

      // 4. Save into Drift DB in an atomic transaction
      return await _persistParsedCards(
        parsedCards,
        targetDeckId: targetDeckId,
        skippedCount: skipped,
        now: now,
      );
    } on sqlite.SqliteException catch (e) {
      throw FormatException('Corrupted Anki collection database: ${e.message}');
    } finally {
      ankiDb.close();
    }
  }

  Map<int, String> _parseDecks(String decksJsonStr) {
    final decks = <int, String>{};
    try {
      final decoded = jsonDecode(decksJsonStr) as Map<String, dynamic>;
      for (final entry in decoded.entries) {
        final val = entry.value as Map<String, dynamic>;
        final id = (val['id'] as num?)?.toInt() ?? int.tryParse(entry.key) ?? 1;
        final name = (val['name'] as String?)?.trim() ?? 'Anki Deck';
        decks[id] = name;
      }
    } catch (_) {}
    return decks;
  }

  Map<int, AnkiRawModel> _parseModels(String modelsJsonStr) {
    final models = <int, AnkiRawModel>{};
    try {
      final decoded = jsonDecode(modelsJsonStr) as Map<String, dynamic>;
      for (final entry in decoded.entries) {
        final val = entry.value as Map<String, dynamic>;
        final id = (val['id'] as num?)?.toInt() ?? int.tryParse(entry.key) ?? 0;
        final name = (val['name'] as String?) ?? 'Basic';
        final type = (val['type'] as num?)?.toInt() ?? 0;

        final rawFlds = val['flds'] as List<dynamic>? ?? [];
        final fieldNames = rawFlds
            .map((f) => (f['name'] as String?) ?? '')
            .toList();

        final rawTmpls = val['tmpls'] as List<dynamic>? ?? [];
        final templates = rawTmpls
            .map(
              (t) => AnkiRawTemplate(
                name: (t['name'] as String?) ?? '',
                ord: (t['ord'] as num?)?.toInt() ?? 0,
                qfmt: (t['qfmt'] as String?) ?? '',
                afmt: (t['afmt'] as String?) ?? '',
              ),
            )
            .toList();

        models[id] = AnkiRawModel(
          id: id,
          name: name,
          type: type,
          fieldNames: fieldNames,
          templates: templates,
        );
      }
    } catch (_) {}
    return models;
  }

  AnkiParsedCard? _synthesizeCard({
    required AnkiRawNote note,
    required AnkiRawModel? model,
    required int ord,
    required int did,
    required Map<int, String> decks,
    double easinessFactor = 2.5,
  }) {
    String rawFront = '';
    String rawBack = '';
    int? clozeIndex;

    if (model != null && model.isCloze) {
      rawFront = note.fields.isNotEmpty ? note.fields[0] : '';
      rawBack = note.fields.length > 1 ? note.fields[1] : '';
      clozeIndex = ord + 1;
    } else {
      AnkiRawTemplate? tmpl;
      if (model != null && model.templates.isNotEmpty) {
        tmpl = model.templates.firstWhere(
          (t) => t.ord == ord,
          orElse: () => model.templates.first,
        );
      }

      final isReversed =
          tmpl != null &&
          (tmpl.name.toLowerCase().contains('reverse') ||
              tmpl.qfmt.toLowerCase().contains('{{back}}'));

      if (isReversed && note.fields.length > 1) {
        rawFront = note.fields[1];
        rawBack = note.fields[0];
      } else {
        rawFront = note.fields.isNotEmpty ? note.fields[0] : '';
        rawBack = note.fields.length > 1 ? note.fields[1] : '';
      }
    }

    final cleanFront = AnkiHtmlSanitizer.sanitize(rawFront);
    final cleanBack = AnkiHtmlSanitizer.sanitize(rawBack);

    if (cleanFront.isEmpty && cleanBack.isEmpty) {
      return null;
    }

    // Resolve clean deck name (clamped to Decks.name max length 100)
    String deckName = decks[did] ?? 'Anki Deck';
    // Replace Anki's hierarchy separator :: with -
    deckName = deckName.replaceAll('::', ' - ').trim();
    if (deckName.isEmpty) deckName = 'Anki Deck';
    if (deckName.length > 100) {
      deckName = deckName.substring(0, 100).trimRight();
      if (deckName.isEmpty) deckName = 'Anki Deck';
    }

    return AnkiParsedCard(
      front: cleanFront.isNotEmpty ? cleanFront : cleanBack,
      back: cleanBack,
      clozeIndex: clozeIndex,
      tags: note.tags,
      deckName: deckName,
      easinessFactor: easinessFactor,
      noteId: note.id,
    );
  }

  Future<AnkiImportResult> _persistParsedCards(
    List<AnkiParsedCard> cards, {
    int? targetDeckId,
    required int skippedCount,
    DateTime? now,
  }) async {
    final effectiveNow = (now ?? DateTime.now()).toUtc();

    return await db.transaction(() async {
      final deckIdMap = <String, int>{};
      int decksCreated = 0;
      final usedDeckNames = <String>{};

      if (targetDeckId != null) {
        final targetDeck = await (db.select(
          db.decks,
        )..where((d) => d.id.equals(targetDeckId))).getSingleOrNull();

        if (targetDeck == null) {
          throw ArgumentError('Target deck with ID $targetDeckId not found.');
        }

        for (final card in cards) {
          deckIdMap[card.deckName] = targetDeckId;
        }
        usedDeckNames.add(targetDeck.name);
      } else {
        final existingDecks = await db.select(db.decks).get();
        final deckNameMap = {for (final d in existingDecks) d.name: d.id};

        final uniqueNames = cards.map((c) => c.deckName).toSet();
        for (final name in uniqueNames) {
          if (deckNameMap.containsKey(name)) {
            deckIdMap[name] = deckNameMap[name]!;
          } else {
            final newId = await db.decksDao.createDeck(
              name: name,
              description: 'Imported from Anki',
            );
            deckIdMap[name] = newId;
            deckNameMap[name] = newId;
            decksCreated++;
          }
          usedDeckNames.add(name);
        }
      }

      // 2. Resolve / create Tags
      final distinctTags = cards.expand((c) => c.tags).toSet();
      final tagIdMap = <String, int>{};
      int tagsCreated = 0;

      final existingDbTags = await db.select(db.tags).get();
      final tagNameToId = {for (final t in existingDbTags) t.name: t.id};

      for (final rawTag in distinctTags) {
        final cleanTag = rawTag.trim();
        if (cleanTag.isEmpty) continue;
        final cappedTag = cleanTag.length > 50
            ? cleanTag.substring(0, 50)
            : cleanTag;

        if (tagNameToId.containsKey(cappedTag)) {
          tagIdMap[rawTag] = tagNameToId[cappedTag]!;
        } else {
          final tagId = await db.tagsDao.getOrCreateTag(cappedTag);
          tagIdMap[rawTag] = tagId;
          tagNameToId[cappedTag] = tagId;
          tagsCreated++;
        }
      }

      // 3. Batch insert cards and link tags (eliminates N+1 queries)
      final hlcStr = (await db.nextHlc(effectiveNow)).pack();
      final deckGlobalIds = <int, String>{};
      final allDecksNow = await db.select(db.decks).get();
      for (final d in allDecksNow) {
        deckGlobalIds[d.id] = d.globalId;
      }
      final tagGlobalIds = <int, String>{};
      final allTagsNow = await db.select(db.tags).get();
      for (final t in allTagsNow) {
        tagGlobalIds[t.id] = t.globalId;
      }

      final cardGlobalIds = <String>[];
      final cardCompanions = <CardsCompanion>[];
      for (final card in cards) {
        final deckId = deckIdMap[card.deckName]!;
        final globalId = SyncIds.uuidV7();
        cardGlobalIds.add(globalId);
        cardCompanions.add(
          CardsCompanion.insert(
            deckId: deckId,
            deckGlobalId: Value(deckGlobalIds[deckId] ?? ''),
            front: card.front,
            back: card.back,
            clozeIndex: Value(card.clozeIndex),
            noteId: Value(card.noteId),
            easinessFactor: Value(card.easinessFactor),
            due: effectiveNow,
            createdAt: Value(effectiveNow),
            globalId: Value(globalId),
            contentHlc: Value(hlcStr),
            scheduleHlc: Value(hlcStr),
          ),
        );
      }

      if (cardCompanions.isNotEmpty) {
        await db.batch((batch) {
          batch.insertAll(db.cards, cardCompanions);
        });
      }

      // Resolve inserted card IDs by globalId in chunks and batch-insert CardTags
      final hasAnyTags = cards.any((c) => c.tags.isNotEmpty);
      if (hasAnyTags && cardGlobalIds.isNotEmpty) {
        final globalIdToCardId = <String, int>{};
        const chunkSize = 500;
        for (var i = 0; i < cardGlobalIds.length; i += chunkSize) {
          final end = (i + chunkSize > cardGlobalIds.length)
              ? cardGlobalIds.length
              : i + chunkSize;
          final chunk = cardGlobalIds.sublist(i, end);
          final rows =
              await (db.selectOnly(db.cards)
                    ..addColumns([db.cards.id, db.cards.globalId])
                    ..where(db.cards.globalId.isIn(chunk)))
                  .get();
          for (final row in rows) {
            final cid = row.read(db.cards.id);
            final gid = row.read(db.cards.globalId);
            if (cid != null && gid != null) {
              globalIdToCardId[gid] = cid;
            }
          }
        }

        final cardTagCompanions = <CardTagsCompanion>[];
        for (var i = 0; i < cards.length; i++) {
          final card = cards[i];
          if (card.tags.isEmpty) continue;
          final cGlobalId = cardGlobalIds[i];
          final cardId = globalIdToCardId[cGlobalId];
          if (cardId == null) continue;
          for (final tag in card.tags) {
            final tagId = tagIdMap[tag];
            if (tagId != null) {
              cardTagCompanions.add(
                CardTagsCompanion.insert(
                  cardId: cardId,
                  tagId: tagId,
                  cardGlobalId: Value(cGlobalId),
                  tagGlobalId: Value(tagGlobalIds[tagId] ?? ''),
                  updatedHlc: Value(hlcStr),
                ),
              );
            }
          }
        }

        if (cardTagCompanions.isNotEmpty) {
          await db.batch((batch) {
            batch.insertAll(
              db.cardTags,
              cardTagCompanions,
              mode: InsertMode.insertOrIgnore,
            );
          });
        }
      }

      return AnkiImportResult(
        decksCreated: decksCreated,
        cardsImported: cardCompanions.length,
        tagsCreated: tagsCreated,
        skippedCount: skippedCount,
        deckNames: usedDeckNames.toList()..sort(),
      );
    });
  }
}
