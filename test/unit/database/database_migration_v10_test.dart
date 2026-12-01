import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:repetita/src/core/database/app_database.dart';
import 'package:repetita/src/core/sync/hlc.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  group('Database Schema v10 & Migration', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('fresh schema v10 has sync tables and columns ready', () async {
      final deviceId = await db.getOrCreateDeviceId();
      expect(deviceId.isNotEmpty, isTrue);

      final secondDeviceId = await db.getOrCreateDeviceId();
      expect(secondDeviceId, equals(deviceId));

      // Test insertion into SyncTombstones
      final hlc = Hlc.initial(deviceId).pack();
      await db
          .into(db.syncTombstones)
          .insert(
            SyncTombstonesCompanion.insert(
              globalId: 'card_xyz',
              deletedHlc: hlc,
              entityType: 0,
            ),
          );

      final tombstones = await db.select(db.syncTombstones).get();
      expect(tombstones, hasLength(1));
      expect(tombstones.first.globalId, 'card_xyz');
      expect(tombstones.first.deletedHlc, hlc);

      // Test insertion into SyncPeerCursors
      await db
          .into(db.syncPeerCursors)
          .insert(
            SyncPeerCursorsCompanion.insert(
              peerId: 'peer_node_1',
              gen: const Value(1),
              byteOffset: const Value(1024),
              lastSyncedAt: DateTime.now().toUtc(),
            ),
          );

      final cursors = await db.select(db.syncPeerCursors).get();
      expect(cursors, hasLength(1));
      expect(cursors.first.peerId, 'peer_node_1');
      expect(cursors.first.gen, 1);
      expect(cursors.first.byteOffset, 1024);
    });

    test('creates deck and card with globalId and HLC fields', () async {
      final deviceId = await db.getOrCreateDeviceId();
      final now = DateTime.now().toUtc();
      final hlc = Hlc.initial(deviceId, now).pack();

      final deckId = await db
          .into(db.decks)
          .insert(
            DecksCompanion.insert(
              name: 'Anatomy',
              globalId: const Value('deck_uuid_1'),
              updatedHlc: Value(hlc),
            ),
          );

      final cardId = await db
          .into(db.cards)
          .insert(
            CardsCompanion.insert(
              deckId: deckId,
              front: 'What is the femur?',
              back: 'Thigh bone',
              due: now,
              globalId: const Value('card_uuid_1'),
              deckGlobalId: const Value('deck_uuid_1'),
              contentHlc: Value(hlc),
              scheduleHlc: Value(hlc),
            ),
          );

      final fetchedCard = await (db.select(
        db.cards,
      )..where((t) => t.id.equals(cardId))).getSingle();
      expect(fetchedCard.globalId, 'card_uuid_1');
      expect(fetchedCard.deckGlobalId, 'deck_uuid_1');
      expect(fetchedCard.contentHlc, hlc);
      expect(fetchedCard.scheduleHlc, hlc);
    });

    test('v9 -> v10 migration backfills globalIds and HLCs in batch', () async {
      final tempDir = Directory.systemTemp.createTempSync('v10_backfill_');
      try {
        final dbFile = File(p.join(tempDir.path, 'v9.sqlite'));
        final raw = sqlite.sqlite3.open(dbFile.path);
        raw.execute('''
          CREATE TABLE decks (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, description TEXT, created_at INTEGER NOT NULL DEFAULT 1700000000, updated_at INTEGER NOT NULL DEFAULT 1700000000, exam_date INTEGER, target_retention REAL);
          CREATE TABLE cards (id INTEGER PRIMARY KEY AUTOINCREMENT, deck_id INTEGER NOT NULL REFERENCES decks(id) ON DELETE CASCADE, front TEXT NOT NULL, back TEXT NOT NULL, state INTEGER NOT NULL DEFAULT 0, stability REAL NOT NULL DEFAULT 0.0, difficulty REAL NOT NULL DEFAULT 0.0, due INTEGER NOT NULL, last_review INTEGER, reps INTEGER NOT NULL DEFAULT 0, lapses INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL DEFAULT 1700000000, is_suspended INTEGER NOT NULL DEFAULT 0, buried_until INTEGER, cloze_index INTEGER, easiness_factor REAL NOT NULL DEFAULT 2.5, flag INTEGER NOT NULL DEFAULT 0, note_id INTEGER);
          CREATE TABLE review_logs (id INTEGER PRIMARY KEY AUTOINCREMENT, card_id INTEGER NOT NULL REFERENCES cards(id) ON DELETE CASCADE, rating INTEGER NOT NULL, state INTEGER NOT NULL, due INTEGER NOT NULL, stability REAL NOT NULL, difficulty REAL NOT NULL, elapsed_days INTEGER NOT NULL, last_elapsed_days INTEGER NOT NULL, scheduled_days INTEGER NOT NULL, reviewed_at INTEGER NOT NULL, easiness_factor REAL NOT NULL DEFAULT 2.5);
          CREATE TABLE tags (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, color INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL DEFAULT 1700000000);
          CREATE TABLE card_tags (card_id INTEGER NOT NULL REFERENCES cards(id) ON DELETE CASCADE, tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE, PRIMARY KEY (card_id, tag_id));
          CREATE TABLE app_settings (key TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL);
          CREATE TABLE media (id INTEGER PRIMARY KEY AUTOINCREMENT, file_name TEXT NOT NULL, checksum TEXT NOT NULL, size_bytes INTEGER NOT NULL, created_at INTEGER NOT NULL DEFAULT 1700000000);
          INSERT INTO decks (id, name) VALUES (1, 'Biology');
          INSERT INTO cards (id, deck_id, front, back, due) VALUES (1, 1, 'Q', 'A', 1700000000);
          INSERT INTO review_logs (id, card_id, rating, state, due, stability, difficulty, elapsed_days, last_elapsed_days, scheduled_days, reviewed_at) VALUES (1, 1, 3, 0, 1700000000, 1.0, 5.0, 0, 0, 1, 1700000000);
          INSERT INTO tags (id, name) VALUES (1, 'core');
          INSERT INTO card_tags (card_id, tag_id) VALUES (1, 1);
          PRAGMA user_version = 9;
        ''');
        raw.close();

        final migrated = AppDatabase.forTesting(NativeDatabase(dbFile));
        try {
          final deck = (await migrated.select(migrated.decks).get()).single;
          final card = (await migrated.select(migrated.cards).get()).single;
          final log = (await migrated.select(migrated.reviewLogs).get()).single;
          final tag = (await migrated.select(migrated.tags).get()).single;
          final ct = (await migrated.select(migrated.cardTags).get()).single;

          expect(deck.globalId, isNotEmpty);
          expect(deck.updatedHlc, isNotEmpty);
          expect(card.globalId, isNotEmpty);
          expect(card.deckGlobalId, deck.globalId);
          expect(card.contentHlc, isNotEmpty);
          expect(card.scheduleHlc, isNotEmpty);
          expect(log.globalId, isNotEmpty);
          expect(log.cardGlobalId, card.globalId);
          expect(tag.globalId, isNotEmpty);
          expect(ct.cardGlobalId, card.globalId);
          expect(ct.tagGlobalId, tag.globalId);
          expect(ct.updatedHlc, tag.updatedHlc);
        } finally {
          await migrated.close();
        }
      } finally {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      }
    });
  });
}
