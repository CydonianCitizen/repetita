import 'dart:convert';
import 'dart:developer' as developer;

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'column_group_merger.dart';
import 'directory_sync_storage_adapter.dart';
import 'sync_event.dart';

class SyncSummary {
  const SyncSummary({
    required this.peersSynced,
    required this.eventsPulled,
    required this.success,
    this.errorMessage,
  });

  final int peersSynced;
  final int eventsPulled;
  final bool success;
  final String? errorMessage;
}

/// Orchestrates Single-Writer Multi-Reader (SWMR) Zero-Cloud File Sync.
class FileBasedSyncService {
  FileBasedSyncService({
    required this.db,
    required this.storage,
    required this.localDeviceId,
  }) : merger = ColumnGroupMerger(db);

  final AppDatabase db;
  final DirectorySyncStorageAdapter storage;
  final String localDeviceId;
  final ColumnGroupMerger merger;

  /// Compaction threshold in bytes (5 MB).
  static const int maxMailboxSizeBytes = 5 * 1024 * 1024;

  static const _lastPushedHlcKey = 'sync_last_pushed_hlc';
  static const _lastPushedRevlogIdKey = 'sync_last_pushed_revlog_id';
  static const _lastCompactedBytesKey = 'sync_last_compacted_bytes';

  /// Executes a full synchronization cycle:
  /// 1. Ensures local mailbox exists / compacts or pushes local delta events.
  /// 2. Ingests incremental events from all discovered peer mailboxes.
  Future<SyncSummary> sync() async {
    try {
      // 1. Push local changes or compact own mailbox before ingesting peers
      await _pushLocalChangesOrCompact();

      int peersCount = 0;
      int totalEventsPulled = 0;
      final pulledPeerRevlogGlobalIds = <String>{};

      // 2. Ingest peer mailboxes
      final peerIds = await storage.listPeerNodeIds();
      for (final peerId in peerIds) {
        if (peerId == localDeviceId) continue;

        final pulled = await _ingestPeer(
          peerId,
          pulledRevlogGlobalIds: pulledPeerRevlogGlobalIds,
        );
        totalEventsPulled += pulled;
        peersCount++;
      }

      // Advance revlog watermark ONLY past contiguous peer-inserted reviewLogs so
      // concurrent local reviews created during peer ingestion are never skipped.
      if (pulledPeerRevlogGlobalIds.isNotEmpty) {
        final lastRevlogId =
            int.tryParse(await db.getSetting(_lastPushedRevlogIdKey) ?? '0') ??
            0;
        final candidates =
            await (db.select(db.reviewLogs)
                  ..where((t) => t.id.isBiggerThanValue(lastRevlogId))
                  ..orderBy([(t) => OrderingTerm.asc(t.id)]))
                .get();
        var newWatermark = lastRevlogId;
        for (final row in candidates) {
          if (pulledPeerRevlogGlobalIds.contains(row.globalId)) {
            newWatermark = row.id;
          } else {
            break;
          }
        }
        if (newWatermark > lastRevlogId) {
          await db.setSetting(_lastPushedRevlogIdKey, newWatermark.toString());
        }
      }

      final currentHlc = db.currentHlc;
      if (currentHlc != null) {
        await db.setSetting('sync_last_hlc', currentHlc.pack());
      }

      return SyncSummary(
        peersSynced: peersCount,
        eventsPulled: totalEventsPulled,
        success: true,
      );
    } catch (e) {
      return SyncSummary(
        peersSynced: 0,
        eventsPulled: 0,
        success: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<int> _ingestPeer(
    String peerId, {
    required Set<String> pulledRevlogGlobalIds,
  }) async {
    final cursor = await (db.select(
      db.syncPeerCursors,
    )..where((t) => t.peerId.equals(peerId))).getSingleOrNull();

    final fileSize = await storage.getPeerFileSize(peerId);
    if (fileSize == 0) return 0;

    int fromOffset = cursor?.byteOffset ?? 0;
    // Restart from 0 when remote compacted (shorter file or epoch generation changed).
    if (cursor != null && fromOffset > 0) {
      final peerGen = await storage.readPeerEpochGen(peerId);
      if (fileSize < fromOffset || (peerGen != null && peerGen != cursor.gen)) {
        fromOffset = 0;
      }
    }

    int newGen = cursor?.gen ?? 0;
    int totalApplied = 0;

    // Loop in bounded chunks until caught up with fileSize
    while (fromOffset < fileSize) {
      final readResult = await storage.readPeerEvents(
        peerId,
        fromByteOffset: fromOffset,
      );

      if (readResult.lines.isEmpty || readResult.newByteOffset <= fromOffset) {
        break;
      }

      final eventsToApply = <SyncEvent>[];

      for (int i = 0; i < readResult.lines.length; i++) {
        final line = readResult.lines[i];
        try {
          final json = jsonDecode(line) as Map<String, dynamic>;
          final event = SyncEvent.fromJson(json);

          if (event is EpochHeaderSyncEvent) {
            newGen = event.gen;
            for (final r in event.reviewLogs) {
              pulledRevlogGlobalIds.add(r.globalId);
            }
            eventsToApply.add(event);
          } else {
            if (event is ReviewLogSyncEvent) {
              pulledRevlogGlobalIds.add(event.globalId);
            }
            eventsToApply.add(event);
          }
        } catch (e) {
          developer.log(
            'Skipping malformed sync event line from $peerId: $e',
            name: 'FileBasedSyncService',
          );
        }
      }

      if (eventsToApply.isNotEmpty) {
        await merger.mergeEvents(eventsToApply);
        totalApplied += eventsToApply.length;
      }

      fromOffset = readResult.newByteOffset;

      // Update cursor after each chunk
      await db
          .into(db.syncPeerCursors)
          .insertOnConflictUpdate(
            SyncPeerCursorsCompanion(
              peerId: Value(peerId),
              gen: Value(newGen),
              byteOffset: Value(fromOffset),
              lastSyncedAt: Value(DateTime.now().toUtc()),
            ),
          );
    }

    return totalApplied;
  }

  /// Appends a locally generated event to own mailbox.
  Future<void> emitLocalEvent(SyncEvent event) async {
    await storage.appendOwnEvent(jsonEncode(event.toJson()));
  }

  Future<
    ({
      List<Deck> decks,
      List<Card> cards,
      List<Tag> tags,
      List<CardTag> cardTags,
      List<ReviewLog> reviewLogs,
      List<SyncTombstone> tombstones,
    })
  >
  _loadSyncableTables({int? minReviewLogId}) async {
    final decks = await (db.select(
      db.decks,
    )..where((t) => t.globalId.equals('').not())).get();
    final cards = await (db.select(
      db.cards,
    )..where((t) => t.globalId.equals('').not())).get();
    final tags = await (db.select(
      db.tags,
    )..where((t) => t.globalId.equals('').not())).get();
    final cardTags =
        await (db.select(db.cardTags)..where(
              (t) =>
                  t.cardGlobalId.equals('').not() &
                  t.tagGlobalId.equals('').not(),
            ))
            .get();
    final reviewLogs =
        await (db.select(db.reviewLogs)..where((t) {
              final base =
                  t.globalId.equals('').not() & t.cardGlobalId.equals('').not();
              return minReviewLogId != null
                  ? base & t.id.isBiggerThanValue(minReviewLogId)
                  : base;
            }))
            .get();
    final tombstones = await db.select(db.syncTombstones).get();
    return (
      decks: decks,
      cards: cards,
      tags: tags,
      cardTags: cardTags,
      reviewLogs: reviewLogs,
      tombstones: tombstones,
    );
  }

  Future<void> _pushLocalChangesOrCompact() async {
    final ownSize = await storage.getOwnFileSize();
    final lastCompactedBytes =
        int.tryParse(await db.getSetting(_lastCompactedBytesKey) ?? '0') ?? 0;
    final dynamicThreshold = lastCompactedBytes * 2 > maxMailboxSizeBytes
        ? lastCompactedBytes * 2
        : maxMailboxSizeBytes;

    if (ownSize == 0 || ownSize > dynamicThreshold) {
      await compactOwnMailbox();
      return;
    }

    final lastHlc = await db.getSetting(_lastPushedHlcKey) ?? '';
    final lastRevlogId =
        int.tryParse(await db.getSetting(_lastPushedRevlogIdKey) ?? '0') ?? 0;
    final dbDeviceId = await db.getSetting('sync_device_id');

    bool isOwnOrNewerHlc(String hlc) {
      if (hlc.isEmpty || hlc.compareTo(lastHlc) <= 0) return false;
      if (hlc.endsWith(':$localDeviceId')) return true;
      if (dbDeviceId != null &&
          dbDeviceId.isNotEmpty &&
          hlc.endsWith(':$dbDeviceId')) {
        return true;
      }
      return false;
    }

    var maxHlc = lastHlc;
    void trackHlc(String hlc) {
      if (hlc.compareTo(maxHlc) > 0) maxHlc = hlc;
    }

    final data = await _loadSyncableTables(minReviewLogId: lastRevlogId);
    final pendingLines = <String>[];

    for (final d in data.decks) {
      if (isOwnOrNewerHlc(d.updatedHlc)) {
        pendingLines.add(jsonEncode(_toDeckEvent(d).toJson()));
        trackHlc(d.updatedHlc);
      }
    }

    for (final t in data.tags) {
      if (isOwnOrNewerHlc(t.updatedHlc)) {
        pendingLines.add(jsonEncode(_toTagEvent(t).toJson()));
        trackHlc(t.updatedHlc);
      }
    }

    for (final c in data.cards) {
      final contentNewer = isOwnOrNewerHlc(c.contentHlc);
      final scheduleNewer = isOwnOrNewerHlc(c.scheduleHlc);
      if (contentNewer || scheduleNewer) {
        pendingLines.add(jsonEncode(_toCardEvent(c).toJson()));
        if (contentNewer) trackHlc(c.contentHlc);
        if (scheduleNewer) trackHlc(c.scheduleHlc);
      }
    }

    for (final ct in data.cardTags) {
      if (isOwnOrNewerHlc(ct.updatedHlc)) {
        pendingLines.add(jsonEncode(_toCardTagEvent(ct).toJson()));
        trackHlc(ct.updatedHlc);
      }
    }

    var maxRevlogId = lastRevlogId;
    for (final r in data.reviewLogs) {
      pendingLines.add(jsonEncode(_toReviewLogEvent(r).toJson()));
      if (r.id > maxRevlogId) maxRevlogId = r.id;
    }

    for (final tb in data.tombstones) {
      if (isOwnOrNewerHlc(tb.deletedHlc)) {
        pendingLines.add(jsonEncode(_toTombstoneEvent(tb).toJson()));
        trackHlc(tb.deletedHlc);
      }
    }

    if (pendingLines.isNotEmpty) {
      await storage.appendOwnEvents(pendingLines);
    }

    if (maxHlc != lastHlc) {
      await db.setSetting(_lastPushedHlcKey, maxHlc);
    }
    if (maxRevlogId != lastRevlogId) {
      await db.setSetting(_lastPushedRevlogIdKey, maxRevlogId.toString());
    }
  }

  /// Rewrites own `events.jsonl` with an Epoch header containing a full
  /// snapshot of all local active entities and tombstones.
  Future<void> compactOwnMailbox() async {
    final currentGenStr = await db.getSetting('sync_own_gen');
    final currentGen = int.tryParse(currentGenStr ?? '0') ?? 0;
    final nextGen = currentGen + 1;

    var maxHlc = '';
    void trackHlc(String hlc) {
      if (hlc.compareTo(maxHlc) > 0) maxHlc = hlc;
    }

    final data = await _loadSyncableTables();

    final deckEvents = data.decks.map((d) {
      trackHlc(d.updatedHlc);
      return _toDeckEvent(d);
    }).toList();

    final cardEvents = data.cards.map((c) {
      trackHlc(c.contentHlc);
      trackHlc(c.scheduleHlc);
      return _toCardEvent(c);
    }).toList();

    final tagEvents = data.tags.map((t) {
      trackHlc(t.updatedHlc);
      return _toTagEvent(t);
    }).toList();

    final cardTagEvents = data.cardTags.map((ct) {
      trackHlc(ct.updatedHlc);
      return _toCardTagEvent(ct);
    }).toList();

    var maxRevlogId = 0;
    final reviewLogEvents = data.reviewLogs.map((r) {
      if (r.id > maxRevlogId) maxRevlogId = r.id;
      return _toReviewLogEvent(r);
    }).toList();

    final tombstoneEvents = data.tombstones.map((t) {
      trackHlc(t.deletedHlc);
      return _toTombstoneEvent(t);
    }).toList();

    final epoch = EpochHeaderSyncEvent(
      gen: nextGen,
      deviceId: localDeviceId,
      createdAt: DateTime.now().toUtc(),
      decks: deckEvents,
      cards: cardEvents,
      tags: tagEvents,
      cardTags: cardTagEvents,
      reviewLogs: reviewLogEvents,
      tombstones: tombstoneEvents,
    );

    await storage.rewriteOwnFile(jsonEncode(epoch.toJson()));
    final compactedSize = await storage.getOwnFileSize();
    await db.setSetting(_lastCompactedBytesKey, compactedSize.toString());
    await db.setSetting('sync_own_gen', nextGen.toString());
    if (maxHlc.isNotEmpty) {
      await db.setSetting(_lastPushedHlcKey, maxHlc);
    }
    if (maxRevlogId > 0) {
      await db.setSetting(_lastPushedRevlogIdKey, maxRevlogId.toString());
    }
  }

  DeckSyncEvent _toDeckEvent(Deck d) => DeckSyncEvent(
    globalId: d.globalId,
    name: d.name,
    description: d.description,
    examDate: d.examDate,
    targetRetention: d.targetRetention,
    updatedHlc: d.updatedHlc,
  );

  CardSyncEvent _toCardEvent(Card c) => CardSyncEvent(
    globalId: c.globalId,
    deckGlobalId: c.deckGlobalId,
    front: c.front,
    back: c.back,
    contentHlc: c.contentHlc,
    scheduleHlc: c.scheduleHlc,
    state: c.state,
    stability: c.stability,
    difficulty: c.difficulty,
    due: c.due,
    lastReview: c.lastReview,
    reps: c.reps,
    lapses: c.lapses,
    isSuspended: c.isSuspended,
    buriedUntil: c.buriedUntil,
    clozeIndex: c.clozeIndex,
    easinessFactor: c.easinessFactor,
    flag: c.flag,
    noteId: c.noteId,
  );

  TagSyncEvent _toTagEvent(Tag t) => TagSyncEvent(
    globalId: t.globalId,
    name: t.name,
    color: t.color,
    updatedHlc: t.updatedHlc,
  );

  CardTagSyncEvent _toCardTagEvent(CardTag ct) => CardTagSyncEvent(
    cardGlobalId: ct.cardGlobalId,
    tagGlobalId: ct.tagGlobalId,
    updatedHlc: ct.updatedHlc,
  );

  ReviewLogSyncEvent _toReviewLogEvent(ReviewLog r) => ReviewLogSyncEvent(
    globalId: r.globalId,
    cardGlobalId: r.cardGlobalId,
    rating: r.rating,
    state: r.state,
    due: r.due,
    stability: r.stability,
    difficulty: r.difficulty,
    elapsedDays: r.elapsedDays,
    lastElapsedDays: r.lastElapsedDays,
    scheduledDays: r.scheduledDays,
    reviewedAt: r.reviewedAt,
    easinessFactor: r.easinessFactor,
  );

  TombstoneSyncEvent _toTombstoneEvent(SyncTombstone t) => TombstoneSyncEvent(
    globalId: t.globalId,
    deletedHlc: t.deletedHlc,
    entityType: t.entityType,
  );
}
