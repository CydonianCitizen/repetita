import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/tables.dart';
import '../../../core/sync/sync_ids.dart';

part 'decks_dao.g.dart';

class DeckWithCounts {
  const DeckWithCounts({
    required this.deck,
    required this.totalCards,
    required this.dueCards,
  });

  final Deck deck;
  final int totalCards;
  final int dueCards;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeckWithCounts &&
          runtimeType == other.runtimeType &&
          deck == other.deck &&
          totalCards == other.totalCards &&
          dueCards == other.dueCards;

  @override
  int get hashCode => Object.hash(deck, totalCards, dueCards);
}

@DriftAccessor(tables: [Decks, Cards])
class DecksDao extends DatabaseAccessor<AppDatabase> with _$DecksDaoMixin {
  DecksDao(super.db);

  Stream<List<DeckWithCounts>> watchAllDecksWithCounts() {
    final totalCards = cards.id.count();
    final isDue =
        cards.id.isNotNull() &
        cards.isSuspended.equals(false) &
        (cards.buriedUntil.isNull() |
            cards.buriedUntil.isSmallerOrEqual(currentDateAndTime)) &
        (cards.due.isSmallerOrEqual(currentDateAndTime) |
            cards.state.equals(0));
    final dueCards = isDue
        .caseMatch<int>(
          when: {const Constant(true): const Constant(1)},
          orElse: const Constant(0),
        )
        .sum();

    final query =
        select(decks)
            .join([leftOuterJoin(cards, cards.deckId.equalsExp(decks.id))])
          ..addColumns([totalCards, dueCards])
          ..groupBy([decks.id])
          ..orderBy([OrderingTerm.desc(decks.createdAt)]);

    return query.watch().map((rows) {
      return rows.map((row) {
        return DeckWithCounts(
          deck: row.readTable(decks),
          totalCards: row.read(totalCards) ?? 0,
          dueCards: row.read(dueCards) ?? 0,
        );
      }).toList();
    });
  }

  Future<int> createDeck({
    required String name,
    String? description,
    DateTime? now,
  }) async {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    final globalId = SyncIds.uuidV7(effectiveNow);
    final hlc = (await attachedDatabase.nextHlc(effectiveNow)).pack();
    return into(decks).insert(
      DecksCompanion.insert(
        name: name.trim(),
        description: Value(description?.trim()),
        createdAt: Value(effectiveNow),
        updatedAt: Value(effectiveNow),
        globalId: Value(globalId),
        updatedHlc: Value(hlc),
      ),
    );
  }

  Future<bool> updateDeck({
    required int id,
    required String name,
    String? description,
    DateTime? now,
  }) async {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    final hlc = (await attachedDatabase.nextHlc(effectiveNow)).pack();
    return (update(decks)..where((t) => t.id.equals(id)))
        .write(
          DecksCompanion(
            name: Value(name.trim()),
            description: Value(description?.trim()),
            updatedAt: Value(effectiveNow),
            updatedHlc: Value(hlc),
          ),
        )
        .then((rows) => rows > 0);
  }

  Future<Deck?> getDeckById(int id) {
    return (select(decks)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Stream<Deck?> watchDeckById(int id) {
    return (select(decks)..where((t) => t.id.equals(id))).watchSingleOrNull();
  }

  Future<bool> setDeckExamDate({
    required int deckId,
    DateTime? examDate,
    double? targetRetention,
  }) async {
    final hlc = (await attachedDatabase.nextHlc()).pack();
    final normalizedExamDate = examDate != null
        ? DateTime.utc(examDate.year, examDate.month, examDate.day)
        : null;
    final clampedRetention = targetRetention != null && targetRetention.isFinite
        ? targetRetention.clamp(0.70, 0.97)
        : null;
    return (update(decks)..where((t) => t.id.equals(deckId)))
        .write(
          DecksCompanion(
            examDate: Value(normalizedExamDate),
            targetRetention: Value(clampedRetention),
            updatedAt: Value(DateTime.now().toUtc()),
            updatedHlc: Value(hlc),
          ),
        )
        .then((rows) => rows > 0);
  }

  Future<int> deleteDeck(int id) {
    return transaction(() async {
      final deck = await getDeckById(id);
      if (deck != null && deck.globalId.isNotEmpty) {
        final hlc = (await attachedDatabase.nextHlc()).pack();
        final deckCards = await (select(
          cards,
        )..where((t) => t.deckId.equals(id))).get();
        await batch((b) {
          b.insert(
            attachedDatabase.syncTombstones,
            SyncTombstonesCompanion(
              globalId: Value(deck.globalId),
              deletedHlc: Value(hlc),
              entityType: const Value(1),
            ),
            mode: InsertMode.insertOrReplace,
          );
          for (final card in deckCards) {
            if (card.globalId.isNotEmpty) {
              b.insert(
                attachedDatabase.syncTombstones,
                SyncTombstonesCompanion(
                  globalId: Value(card.globalId),
                  deletedHlc: Value(hlc),
                  entityType: const Value(0),
                ),
                mode: InsertMode.insertOrReplace,
              );
            }
          }
        });
      }
      return (delete(decks)..where((t) => t.id.equals(id))).go();
    });
  }
}
