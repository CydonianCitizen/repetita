import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'sync_event.dart';

class _MergeCache {
  _MergeCache({
    required this.tombstones,
    required this.decks,
    required this.cards,
    required this.tags,
    required this.reviewLogGlobalIds,
  });

  final Map<String, String> tombstones;
  final Map<String, ({int id, String updatedHlc})> decks;
  final Map<
    String,
    ({
      int id,
      int deckId,
      String deckGlobalId,
      String contentHlc,
      String scheduleHlc,
    })
  >
  cards;
  final Map<String, ({int id, String updatedHlc})> tags;
  final Set<String> reviewLogGlobalIds;
}

/// Implements Column-Group Last-Write-Wins (LWW) conflict resolution
/// using dual Hybrid Logical Clocks (contentHlc vs scheduleHlc).
///
/// Ensures that concurrent content modifications (e.g. PC edits typo)
/// and FSRS review events (e.g. mobile completes study session)
/// merge seamlessly without clobbering each other.
class ColumnGroupMerger {
  const ColumnGroupMerger(this.db);

  final AppDatabase db;

  /// Applies a batch of sync events in a single atomic database transaction.
  Future<void> mergeEvents(List<SyncEvent> events) async {
    if (events.isEmpty) return;
    await db.transaction(() async {
      final cache = await _preloadCache();
      for (final event in events) {
        await _applyEvent(event, cache: cache);
      }
    });
  }

  /// Merges a tombstone record. If the entity exists locally, it is deleted.
  Future<void> applyTombstone(TombstoneSyncEvent event) =>
      _applyTombstone(event);

  /// Merges a Card using dual HLC Column-Group LWW.
  Future<void> applyCard(CardSyncEvent event) => _applyCard(event);

  /// Merges an immutable ReviewLog event (pure set union).
  Future<void> applyReviewLog(ReviewLogSyncEvent event) =>
      _applyReviewLog(event);

  Future<_MergeCache> _preloadCache() async {
    final tombstones = await db.select(db.syncTombstones).get();
    final decks = await db.select(db.decks).get();
    final cards = await db.select(db.cards).get();
    final tags = await db.select(db.tags).get();
    final revlogRows = await (db.selectOnly(
      db.reviewLogs,
    )..addColumns([db.reviewLogs.globalId])).get();

    return _MergeCache(
      tombstones: {for (final t in tombstones) t.globalId: t.deletedHlc},
      decks: {
        for (final d in decks)
          if (d.globalId.isNotEmpty)
            d.globalId: (id: d.id, updatedHlc: d.updatedHlc),
      },
      cards: {
        for (final c in cards)
          if (c.globalId.isNotEmpty)
            c.globalId: (
              id: c.id,
              deckId: c.deckId,
              deckGlobalId: c.deckGlobalId,
              contentHlc: c.contentHlc,
              scheduleHlc: c.scheduleHlc,
            ),
      },
      tags: {
        for (final t in tags)
          if (t.globalId.isNotEmpty)
            t.globalId: (id: t.id, updatedHlc: t.updatedHlc),
      },
      reviewLogGlobalIds: {
        for (final r in revlogRows)
          if ((r.read(db.reviewLogs.globalId) ?? '').isNotEmpty)
            r.read(db.reviewLogs.globalId)!,
      },
    );
  }

  Future<void> _applyEvent(SyncEvent event, {_MergeCache? cache}) async {
    switch (event) {
      case EpochHeaderSyncEvent e:
        for (final t in e.tombstones) {
          await _applyTombstone(t, cache: cache);
        }
        for (final d in e.decks) {
          await _applyDeck(d, cache: cache);
        }
        for (final tag in e.tags) {
          await _applyTag(tag, cache: cache);
        }
        for (final c in e.cards) {
          await _applyCard(c, cache: cache);
        }
        for (final ct in e.cardTags) {
          await _applyCardTag(ct, cache: cache);
        }
        for (final r in e.reviewLogs) {
          await _applyReviewLog(r, cache: cache);
        }
      case CardSyncEvent c:
        await _applyCard(c, cache: cache);
      case DeckSyncEvent d:
        await _applyDeck(d, cache: cache);
      case TagSyncEvent t:
        await _applyTag(t, cache: cache);
      case CardTagSyncEvent ct:
        await _applyCardTag(ct, cache: cache);
      case ReviewLogSyncEvent r:
        await _applyReviewLog(r, cache: cache);
      case TombstoneSyncEvent t:
        await _applyTombstone(t, cache: cache);
    }
  }

  Future<void> _applyTombstone(
    TombstoneSyncEvent event, {
    _MergeCache? cache,
  }) async {
    await db.advanceHlcFromRemote(event.deletedHlc);
    final existingDeletedHlc = cache != null
        ? cache.tombstones[event.globalId]
        : (await (db.select(db.syncTombstones)
                    ..where((t) => t.globalId.equals(event.globalId)))
                  .getSingleOrNull())
              ?.deletedHlc;

    if (existingDeletedHlc != null &&
        existingDeletedHlc.compareTo(event.deletedHlc) >= 0) {
      return; // Local tombstone is newer or equal
    }

    await db
        .into(db.syncTombstones)
        .insertOnConflictUpdate(
          SyncTombstonesCompanion(
            globalId: Value(event.globalId),
            deletedHlc: Value(event.deletedHlc),
            entityType: Value(event.entityType),
          ),
        );
    cache?.tombstones[event.globalId] = event.deletedHlc;

    // Physical purge of tombstoned entity locally ONLY if tombstone HLC >= local entity HLC
    // (preserves CRDT commutativity when a newer edit arrives before an older tombstone).
    switch (event.entityType) {
      case 0: // Card
        final localCard = cache != null
            ? cache.cards[event.globalId]
            : await (db.select(db.cards)
                    ..where((t) => t.globalId.equals(event.globalId)))
                  .getSingleOrNull()
                  .then(
                    (c) => c == null
                        ? null
                        : (
                            id: c.id,
                            deckId: c.deckId,
                            deckGlobalId: c.deckGlobalId,
                            contentHlc: c.contentHlc,
                            scheduleHlc: c.scheduleHlc,
                          ),
                  );
        if (localCard != null) {
          final localMaxHlc =
              localCard.contentHlc.compareTo(localCard.scheduleHlc) >= 0
              ? localCard.contentHlc
              : localCard.scheduleHlc;
          if (event.deletedHlc.compareTo(localMaxHlc) >= 0) {
            await (db.delete(
              db.cards,
            )..where((t) => t.globalId.equals(event.globalId))).go();
            cache?.cards.remove(event.globalId);
          }
        }
      case 1: // Deck
        final localDeck = cache != null
            ? cache.decks[event.globalId]
            : await (db.select(db.decks)
                    ..where((t) => t.globalId.equals(event.globalId)))
                  .getSingleOrNull()
                  .then(
                    (d) =>
                        d == null ? null : (id: d.id, updatedHlc: d.updatedHlc),
                  );
        if (localDeck != null &&
            event.deletedHlc.compareTo(localDeck.updatedHlc) >= 0) {
          await (db.delete(
            db.decks,
          )..where((t) => t.globalId.equals(event.globalId))).go();
          cache?.decks.remove(event.globalId);
          cache?.cards.removeWhere((_, c) => c.deckGlobalId == event.globalId);
        }
      case 2: // Tag
        final localTag = cache != null
            ? cache.tags[event.globalId]
            : await (db.select(db.tags)
                    ..where((t) => t.globalId.equals(event.globalId)))
                  .getSingleOrNull()
                  .then(
                    (t) =>
                        t == null ? null : (id: t.id, updatedHlc: t.updatedHlc),
                  );
        if (localTag != null &&
            event.deletedHlc.compareTo(localTag.updatedHlc) >= 0) {
          await (db.delete(
            db.tags,
          )..where((t) => t.globalId.equals(event.globalId))).go();
          cache?.tags.remove(event.globalId);
        }
      case 3: // CardTag (globalId = '<cardGlobalId>:<tagGlobalId>')
        final sep = event.globalId.indexOf(':');
        if (sep > 0 && sep < event.globalId.length - 1) {
          final cardGid = event.globalId.substring(0, sep);
          final tagGid = event.globalId.substring(sep + 1);
          final existingCt = await (db.select(db.cardTags)
                ..where(
                  (t) =>
                      t.cardGlobalId.equals(cardGid) &
                      t.tagGlobalId.equals(tagGid),
                ))
              .getSingleOrNull();
          if (existingCt != null &&
              event.deletedHlc.compareTo(existingCt.updatedHlc) >= 0) {
            await (db.delete(db.cardTags)
                  ..where(
                    (t) =>
                        t.cardId.equals(existingCt.cardId) &
                        t.tagId.equals(existingCt.tagId),
                  ))
                .go();
          }
        }
    }
  }

  static String _clampName(String name, int maxLen) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Untitled';
    return trimmed.length > maxLen ? trimmed.substring(0, maxLen) : trimmed;
  }

  Future<void> _applyDeck(DeckSyncEvent event, {_MergeCache? cache}) async {
    await db.advanceHlcFromRemote(event.updatedHlc);
    final tombstoneHlc = cache != null
        ? cache.tombstones[event.globalId]
        : (await (db.select(db.syncTombstones)
                    ..where((t) => t.globalId.equals(event.globalId)))
                  .getSingleOrNull())
              ?.deletedHlc;
    if (tombstoneHlc != null && tombstoneHlc.compareTo(event.updatedHlc) >= 0) {
      return; // Deck was deleted
    }

    final existing = cache != null
        ? cache.decks[event.globalId]
        : await (db.select(db.decks)
                ..where((t) => t.globalId.equals(event.globalId)))
              .getSingleOrNull()
              .then(
                (d) => d == null ? null : (id: d.id, updatedHlc: d.updatedHlc),
              );

    final safeName = _clampName(event.name, 100);
    if (existing == null) {
      final id = await db
          .into(db.decks)
          .insert(
            DecksCompanion.insert(
              name: safeName,
              description: Value(event.description),
              examDate: Value(event.examDate),
              targetRetention: Value(event.targetRetention),
              globalId: Value(event.globalId),
              updatedHlc: Value(event.updatedHlc),
            ),
          );
      cache?.decks[event.globalId] = (id: id, updatedHlc: event.updatedHlc);
    } else if (event.updatedHlc.compareTo(existing.updatedHlc) > 0) {
      await (db.update(db.decks)..where((t) => t.id.equals(existing.id))).write(
        DecksCompanion(
          name: Value(safeName),
          description: Value(event.description),
          examDate: Value(event.examDate),
          targetRetention: Value(event.targetRetention),
          updatedHlc: Value(event.updatedHlc),
        ),
      );
      cache?.decks[event.globalId] = (
        id: existing.id,
        updatedHlc: event.updatedHlc,
      );
    }
  }

  Future<void> _applyCard(CardSyncEvent event, {_MergeCache? cache}) async {
    await db.advanceHlcFromRemote(event.contentHlc);
    await db.advanceHlcFromRemote(event.scheduleHlc);
    final tombstoneHlc = cache != null
        ? cache.tombstones[event.globalId]
        : (await (db.select(db.syncTombstones)
                    ..where((t) => t.globalId.equals(event.globalId)))
                  .getSingleOrNull())
              ?.deletedHlc;
    if (tombstoneHlc != null && tombstoneHlc.compareTo(event.contentHlc) >= 0) {
      return; // Card was deleted
    }

    final existing = cache != null
        ? cache.cards[event.globalId]
        : await (db.select(db.cards)
                ..where((t) => t.globalId.equals(event.globalId)))
              .getSingleOrNull()
              .then(
                (c) => c == null
                    ? null
                    : (
                        id: c.id,
                        deckId: c.deckId,
                        deckGlobalId: c.deckGlobalId,
                        contentHlc: c.contentHlc,
                        scheduleHlc: c.scheduleHlc,
                      ),
              );

    if (existing == null) {
      // Resolve deck foreign key
      int? localDeckId = cache != null
          ? cache.decks[event.deckGlobalId]?.id
          : (await (db.select(db.decks)
                      ..where((t) => t.globalId.equals(event.deckGlobalId)))
                    .getSingleOrNull())
                ?.id;

      if (localDeckId == null) {
        // Create a placeholder deck with empty updatedHlc so the real
        // DeckSyncEvent always overwrites it when it arrives, rather than
        // mis-assigning the card to an unrelated existing deck.
        localDeckId = await db
            .into(db.decks)
            .insert(
              DecksCompanion.insert(
                name: 'Default',
                globalId: Value(event.deckGlobalId),
                updatedHlc: const Value(''),
              ),
            );
        cache?.decks[event.deckGlobalId] = (
          id: localDeckId,
          updatedHlc: '',
        );
      }

      final cardId = await db
          .into(db.cards)
          .insert(
            CardsCompanion.insert(
              deckId: localDeckId,
              deckGlobalId: Value(event.deckGlobalId),
              front: event.front,
              back: event.back,
              state: Value(event.state),
              stability: Value(event.stability),
              difficulty: Value(event.difficulty),
              due: event.due,
              lastReview: Value(event.lastReview),
              reps: Value(event.reps),
              lapses: Value(event.lapses),
              isSuspended: Value(event.isSuspended),
              buriedUntil: Value(event.buriedUntil),
              clozeIndex: Value(event.clozeIndex),
              easinessFactor: Value(event.easinessFactor),
              flag: Value(event.flag),
              noteId: Value(event.noteId),
              globalId: Value(event.globalId),
              contentHlc: Value(event.contentHlc),
              scheduleHlc: Value(event.scheduleHlc),
            ),
          );
      cache?.cards[event.globalId] = (
        id: cardId,
        deckId: localDeckId,
        deckGlobalId: event.deckGlobalId,
        contentHlc: event.contentHlc,
        scheduleHlc: event.scheduleHlc,
      );
      return;
    }

    // Existing card: resolve column groups independently
    final shouldUpdateContent =
        event.contentHlc.compareTo(existing.contentHlc) > 0;
    final shouldUpdateSchedule =
        event.scheduleHlc.compareTo(existing.scheduleHlc) > 0;

    if (!shouldUpdateContent && !shouldUpdateSchedule) {
      return; // Local state is strictly newer on both dimensions
    }

    CardsCompanion companion = const CardsCompanion();
    var newDeckId = existing.deckId;
    var newDeckGlobalId = existing.deckGlobalId;
    var newContentHlc = existing.contentHlc;
    var newScheduleHlc = existing.scheduleHlc;

    if (shouldUpdateContent) {
      if (event.deckGlobalId != existing.deckGlobalId &&
          event.deckGlobalId.isNotEmpty) {
        final targetDeckId = cache != null
            ? cache.decks[event.deckGlobalId]?.id
            : (await (db.select(db.decks)
                        ..where((t) => t.globalId.equals(event.deckGlobalId)))
                      .getSingleOrNull())
                  ?.id;
        if (targetDeckId != null) {
          newDeckId = targetDeckId;
        }
      }
      newDeckGlobalId = event.deckGlobalId;
      newContentHlc = event.contentHlc;

      companion = companion.copyWith(
        deckId: Value(newDeckId),
        deckGlobalId: Value(event.deckGlobalId),
        front: Value(event.front),
        back: Value(event.back),
        clozeIndex: Value(event.clozeIndex),
        noteId: Value(event.noteId),
        contentHlc: Value(event.contentHlc),
      );
    }

    if (shouldUpdateSchedule) {
      newScheduleHlc = event.scheduleHlc;
      companion = companion.copyWith(
        state: Value(event.state),
        stability: Value(event.stability),
        difficulty: Value(event.difficulty),
        due: Value(event.due),
        lastReview: Value(event.lastReview),
        reps: Value(event.reps),
        lapses: Value(event.lapses),
        isSuspended: Value(event.isSuspended),
        buriedUntil: Value(event.buriedUntil),
        easinessFactor: Value(event.easinessFactor),
        flag: Value(event.flag),
        scheduleHlc: Value(event.scheduleHlc),
      );
    }

    await (db.update(
      db.cards,
    )..where((t) => t.id.equals(existing.id))).write(companion);
    cache?.cards[event.globalId] = (
      id: existing.id,
      deckId: newDeckId,
      deckGlobalId: newDeckGlobalId,
      contentHlc: newContentHlc,
      scheduleHlc: newScheduleHlc,
    );
  }

  Future<void> _applyTag(TagSyncEvent event, {_MergeCache? cache}) async {
    await db.advanceHlcFromRemote(event.updatedHlc);
    final tombstoneHlc = cache != null
        ? cache.tombstones[event.globalId]
        : (await (db.select(db.syncTombstones)
                    ..where((t) => t.globalId.equals(event.globalId)))
                  .getSingleOrNull())
              ?.deletedHlc;
    if (tombstoneHlc != null && tombstoneHlc.compareTo(event.updatedHlc) >= 0) {
      return;
    }

    final existing = cache != null
        ? cache.tags[event.globalId]
        : await (db.select(db.tags)
                ..where((t) => t.globalId.equals(event.globalId)))
              .getSingleOrNull()
              .then(
                (t) => t == null ? null : (id: t.id, updatedHlc: t.updatedHlc),
              );

    final safeName = _clampName(event.name, 50);
    if (existing == null) {
      final id = await db
          .into(db.tags)
          .insert(
            TagsCompanion.insert(
              name: safeName,
              color: Value(event.color),
              globalId: Value(event.globalId),
              updatedHlc: Value(event.updatedHlc),
            ),
          );
      cache?.tags[event.globalId] = (id: id, updatedHlc: event.updatedHlc);
    } else if (event.updatedHlc.compareTo(existing.updatedHlc) > 0) {
      await (db.update(db.tags)..where((t) => t.id.equals(existing.id))).write(
        TagsCompanion(
          name: Value(safeName),
          color: Value(event.color),
          updatedHlc: Value(event.updatedHlc),
        ),
      );
      cache?.tags[event.globalId] = (
        id: existing.id,
        updatedHlc: event.updatedHlc,
      );
    }
  }

  Future<void> _applyCardTag(
    CardTagSyncEvent event, {
    _MergeCache? cache,
  }) async {
    await db.advanceHlcFromRemote(event.updatedHlc);
    final ctKey = '${event.cardGlobalId}:${event.tagGlobalId}';
    final tombstoneHlc = cache != null
        ? cache.tombstones[ctKey]
        : (await (db.select(db.syncTombstones)
                    ..where((t) => t.globalId.equals(ctKey)))
                  .getSingleOrNull())
              ?.deletedHlc;
    if (tombstoneHlc != null && tombstoneHlc.compareTo(event.updatedHlc) >= 0) {
      return; // CardTag association was removed
    }
    final cardId = cache != null
        ? cache.cards[event.cardGlobalId]?.id
        : (await (db.select(db.cards)
                    ..where((t) => t.globalId.equals(event.cardGlobalId)))
                  .getSingleOrNull())
              ?.id;
    final tagId = cache != null
        ? cache.tags[event.tagGlobalId]?.id
        : (await (db.select(db.tags)
                    ..where((t) => t.globalId.equals(event.tagGlobalId)))
                  .getSingleOrNull())
              ?.id;

    if (cardId != null && tagId != null) {
      await db
          .into(db.cardTags)
          .insert(
            CardTagsCompanion.insert(
              cardId: cardId,
              tagId: tagId,
              cardGlobalId: Value(event.cardGlobalId),
              tagGlobalId: Value(event.tagGlobalId),
              updatedHlc: Value(event.updatedHlc),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }

  Future<void> _applyReviewLog(
    ReviewLogSyncEvent event, {
    _MergeCache? cache,
  }) async {
    final alreadyExists = cache != null
        ? cache.reviewLogGlobalIds.contains(event.globalId)
        : (await (db.select(db.reviewLogs)
                    ..where((t) => t.globalId.equals(event.globalId)))
                  .getSingleOrNull()) !=
              null;
    if (alreadyExists) return;

    final cardId = cache != null
        ? cache.cards[event.cardGlobalId]?.id
        : (await (db.select(db.cards)
                    ..where((t) => t.globalId.equals(event.cardGlobalId)))
                  .getSingleOrNull())
              ?.id;
    if (cardId == null) return; // Cannot attach to missing card

    await db
        .into(db.reviewLogs)
        .insert(
          ReviewLogsCompanion.insert(
            cardId: cardId,
            rating: event.rating,
            state: event.state,
            due: event.due,
            stability: event.stability,
            difficulty: event.difficulty,
            elapsedDays: event.elapsedDays,
            lastElapsedDays: event.lastElapsedDays,
            scheduledDays: event.scheduledDays,
            reviewedAt: event.reviewedAt,
            easinessFactor: Value(event.easinessFactor),
            globalId: Value(event.globalId),
            cardGlobalId: Value(event.cardGlobalId),
          ),
        );
    cache?.reviewLogGlobalIds.add(event.globalId);
  }
}
