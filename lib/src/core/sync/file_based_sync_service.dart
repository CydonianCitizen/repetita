import 'dart:convert';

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

  /// Executes a full synchronization cycle:
  /// 1. Ensures local mailbox exists / compacts or pushes local delta events.
  /// 2. Ingests incremental events from all discovered peer mailboxes.
  Future<SyncSummary> sync() async {
    try {
      // 1. Push local changes or compact own mailbox before ingesting peers
      await _pushLocalChangesOrCompact();

      int peersCount = 0;
      int totalEventsPulled = 0;

      // 2. Ingest peer mailboxes
      final peerIds = await storage.listPeerNodeIds();
      for (final peerId in peerIds) {
        if (peerId == localDeviceId) continue;

        final pulled = await _ingestPeer(peerId);
        totalEventsPulled += pulled;
        peersCount++;
      }

      // Advance revlog watermark past any peer reviewLogs just merged so they are not re-emitted
      if (totalEventsPulled > 0) {
        final maxRevlogId = await _getMaxReviewLogId();
        final lastRevlogId =
            int.tryParse(await db.getSetting(_lastPushedRevlogIdKey) ?? '0') ??
            0;
        if (maxRevlogId > lastRevlogId) {
          await db.setSetting(
            _lastPushedRevlogIdKey,
            maxRevlogId.toString(),
          );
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

  Future<int> _ingestPeer(String peerId) async {
    final cursor = await (db.select(
      db.syncPeerCursors,
    )..where((t) => t.peerId.equals(peerId))).getSingleOrNull();

    final fileSize = await storage.getPeerFileSize(peerId);
    if (fileSize == 0) return 0;

    int fromOffset = cursor?.byteOffset ?? 0;
    // If remote file shrunk (compaction happened), restart from offset 0
    if (cursor != null && fileSize < cursor.byteOffset) {
      fromOffset = 0;
    }

    final readResult = await storage.readPeerEvents(
      peerId,
      fromByteOffset: fromOffset,
    );

    if (readResult.lines.isEmpty) return 0;

    int newGen = cursor?.gen ?? 0;
    final eventsToApply = <SyncEvent>[];

    for (int i = 0; i < readResult.lines.length; i++) {
      final line = readResult.lines[i];
      try {
        final json = jsonDecode(line) as Map<String, dynamic>;
        final event = SyncEvent.fromJson(json);

        if (event is EpochHeaderSyncEvent) {
          newGen = event.gen;
          // If remote gen changed, we accept the full snapshot from the epoch
          eventsToApply.add(event);
        } else {
          eventsToApply.add(event);
        }
      } catch (_) {
        // Skip malformed individual event line
      }
    }

    if (eventsToApply.isNotEmpty) {
      await merger.mergeEvents(eventsToApply);
    }

    // Update cursor
    await db
        .into(db.syncPeerCursors)
        .insertOnConflictUpdate(
          SyncPeerCursorsCompanion(
            peerId: Value(peerId),
            gen: Value(newGen),
            byteOffset: Value(readResult.newByteOffset),
            lastSyncedAt: Value(DateTime.now().toUtc()),
          ),
        );

    return eventsToApply.length;
  }

  /// Appends a locally generated event to own mailbox.
  Future<void> emitLocalEvent(SyncEvent event) async {
    await storage.appendOwnEvent(jsonEncode(event.toJson()));
  }

  /// Emits a tombstone when a card, deck, or tag is deleted locally.
  Future<void> emitTombstone({
    required String globalId,
    required String deletedHlc,
    required int entityType,
  }) async {
    // Record in local tombstone table first
    await db
        .into(db.syncTombstones)
        .insertOnConflictUpdate(
          SyncTombstonesCompanion(
            globalId: Value(globalId),
            deletedHlc: Value(deletedHlc),
            entityType: Value(entityType),
          ),
        );

    final event = TombstoneSyncEvent(
      globalId: globalId,
      deletedHlc: deletedHlc,
      entityType: entityType,
    );
    await emitLocalEvent(event);
  }

  Future<void> _pushLocalChangesOrCompact() async {
    final ownSize = await storage.getOwnFileSize();
    if (ownSize == 0 || ownSize > maxMailboxSizeBytes) {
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
      return lastHlc.isEmpty;
    }

    var maxHlc = lastHlc;
    void trackHlc(String hlc) {
      if (hlc.compareTo(maxHlc) > 0) maxHlc = hlc;
    }

    final decks = await (db.select(
      db.decks,
    )..where((t) => t.globalId.equals('').not())).get();
    for (final d in decks) {
      if (isOwnOrNewerHlc(d.updatedHlc)) {
        await emitLocalEvent(_toDeckEvent(d));
        trackHlc(d.updatedHlc);
      }
    }

    final tags = await (db.select(
      db.tags,
    )..where((t) => t.globalId.equals('').not())).get();
    for (final t in tags) {
      if (isOwnOrNewerHlc(t.updatedHlc)) {
        await emitLocalEvent(_toTagEvent(t));
        trackHlc(t.updatedHlc);
      }
    }

    final cards = await (db.select(
      db.cards,
    )..where((t) => t.globalId.equals('').not())).get();
    for (final c in cards) {
      if (isOwnOrNewerHlc(c.contentHlc) || isOwnOrNewerHlc(c.scheduleHlc)) {
        await emitLocalEvent(_toCardEvent(c));
        if (isOwnOrNewerHlc(c.contentHlc)) trackHlc(c.contentHlc);
        if (isOwnOrNewerHlc(c.scheduleHlc)) trackHlc(c.scheduleHlc);
      }
    }

    final cardTags = await (db.select(db.cardTags)
          ..where(
            (t) =>
                t.cardGlobalId.equals('').not() &
                t.tagGlobalId.equals('').not(),
          ))
        .get();
    for (final ct in cardTags) {
      if (isOwnOrNewerHlc(ct.updatedHlc)) {
        await emitLocalEvent(_toCardTagEvent(ct));
        trackHlc(ct.updatedHlc);
      }
    }

    final reviewLogs = await (db.select(db.reviewLogs)
          ..where(
            (t) =>
                t.id.isBiggerThanValue(lastRevlogId) &
                t.globalId.equals('').not() &
                t.cardGlobalId.equals('').not(),
          ))
        .get();
    var maxRevlogId = lastRevlogId;
    for (final r in reviewLogs) {
      await emitLocalEvent(_toReviewLogEvent(r));
      if (r.id > maxRevlogId) maxRevlogId = r.id;
    }

    final tombstones = await db.select(db.syncTombstones).get();
    for (final tb in tombstones) {
      if (isOwnOrNewerHlc(tb.deletedHlc)) {
        await emitLocalEvent(_toTombstoneEvent(tb));
        trackHlc(tb.deletedHlc);
      }
    }

    if (maxHlc != lastHlc) {
      await db.setSetting(_lastPushedHlcKey, maxHlc);
    }
    if (maxRevlogId != lastRevlogId) {
      await db.setSetting(_lastPushedRevlogIdKey, maxRevlogId.toString());
    }
  }

  Future<int> _getMaxReviewLogId() async {
    final maxIdExp = db.reviewLogs.id.max();
    final query = db.selectOnly(db.reviewLogs)..addColumns([maxIdExp]);
    final row = await query.getSingleOrNull();
    return row?.read(maxIdExp) ?? 0;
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

    final allDecks = await (db.select(
      db.decks,
    )..where((t) => t.globalId.equals('').not())).get();
    final deckEvents = allDecks.map((d) {
      trackHlc(d.updatedHlc);
      return _toDeckEvent(d);
    }).toList();

    final allCards = await (db.select(
      db.cards,
    )..where((t) => t.globalId.equals('').not())).get();
    final cardEvents = allCards.map((c) {
      trackHlc(c.contentHlc);
      trackHlc(c.scheduleHlc);
      return _toCardEvent(c);
    }).toList();

    final allTags = await (db.select(
      db.tags,
    )..where((t) => t.globalId.equals('').not())).get();
    final tagEvents = allTags.map((t) {
      trackHlc(t.updatedHlc);
      return _toTagEvent(t);
    }).toList();

    final allCardTags = await (db.select(db.cardTags)
          ..where(
            (t) =>
                t.cardGlobalId.equals('').not() &
                t.tagGlobalId.equals('').not(),
          ))
        .get();
    final cardTagEvents = allCardTags.map((ct) {
      trackHlc(ct.updatedHlc);
      return _toCardTagEvent(ct);
    }).toList();

    final allReviewLogs = await (db.select(db.reviewLogs)
          ..where(
            (t) => t.globalId.equals('').not() & t.cardGlobalId.equals('').not(),
          ))
        .get();
    var maxRevlogId = 0;
    final reviewLogEvents = allReviewLogs.map((r) {
      if (r.id > maxRevlogId) maxRevlogId = r.id;
      return _toReviewLogEvent(r);
    }).toList();

    final allTombstones = await db.select(db.syncTombstones).get();
    final tombstoneEvents = allTombstones.map((t) {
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
