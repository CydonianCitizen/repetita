import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/tables.dart';
import '../../../core/sync/sync_ids.dart';

part 'cards_dao.g.dart';

@DriftAccessor(tables: [Cards])
class CardsDao extends DatabaseAccessor<AppDatabase> with _$CardsDaoMixin {
  CardsDao(super.db);

  Stream<List<Card>> watchCardsByDeck(int deckId, {int? limit, int? offset}) {
    final query = select(cards)
      ..where((t) => t.deckId.equals(deckId))
      ..orderBy([
        (t) => OrderingTerm.desc(t.createdAt),
        (t) => OrderingTerm.desc(t.id),
      ]);
    if (limit != null) {
      query.limit(limit, offset: offset);
    }
    return query.watch();
  }

  Future<List<Card>> getCardsByDeck(int deckId, {int? limit, int? offset}) {
    final query = select(cards)
      ..where((t) => t.deckId.equals(deckId))
      ..orderBy([
        (t) => OrderingTerm.desc(t.createdAt),
        (t) => OrderingTerm.desc(t.id),
      ]);
    if (limit != null) {
      query.limit(limit, offset: offset);
    }
    return query.get();
  }

  static DateTime computeTomorrowMidnight([DateTime? now]) {
    final effective = now ?? DateTime.now();
    if (effective.isUtc) {
      final base = effective.add(const Duration(days: 1));
      return DateTime.utc(base.year, base.month, base.day);
    }
    final local = effective.toLocal();
    final tomorrowLocal = DateTime(local.year, local.month, local.day + 1);
    return tomorrowLocal.toUtc();
  }

  Future<int> createCard({
    required int deckId,
    required String front,
    required String back,
    int? clozeIndex,
    int? noteId,
    double easinessFactor = 2.5,
    DateTime? now,
  }) async {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    final deck = await (select(
      attachedDatabase.decks,
    )..where((t) => t.id.equals(deckId))).getSingleOrNull();
    final globalId = SyncIds.uuidV7(effectiveNow);
    final hlc = (await attachedDatabase.nextHlc(effectiveNow)).pack();
    return into(cards).insert(
      CardsCompanion.insert(
        deckId: deckId,
        deckGlobalId: Value(deck?.globalId ?? ''),
        front: front.trim(),
        back: back.trim(),
        state: const Value(0),
        stability: const Value(0.0),
        difficulty: const Value(0.0),
        due: effectiveNow,
        reps: const Value(0),
        lapses: const Value(0),
        createdAt: Value(effectiveNow),
        isSuspended: const Value(false),
        clozeIndex: Value(clozeIndex),
        easinessFactor: Value(easinessFactor),
        noteId: Value(noteId),
        globalId: Value(globalId),
        contentHlc: Value(hlc),
        scheduleHlc: Value(hlc),
      ),
    );
  }

  Future<List<int>> createReversedCards({
    required int deckId,
    required String front,
    required String back,
    DateTime? now,
  }) {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    return transaction(() async {
      final noteId = effectiveNow.microsecondsSinceEpoch;
      final card1 = await createCard(
        deckId: deckId,
        front: front,
        back: back,
        noteId: noteId,
        now: effectiveNow,
      );
      final card2 = await createCard(
        deckId: deckId,
        front: back,
        back: front,
        noteId: noteId,
        now: effectiveNow,
      );
      return [card1, card2];
    });
  }

  Future<int> unburyDeckCards(int deckId) async {
    final hlc = (await attachedDatabase.nextHlc()).pack();
    return (update(
      cards,
    )..where((t) => t.deckId.equals(deckId) & t.buriedUntil.isNotNull())).write(
      CardsCompanion(buriedUntil: const Value(null), scheduleHlc: Value(hlc)),
    );
  }

  Future<int> burySiblingCards({
    required int noteId,
    required int excludeCardId,
    DateTime? now,
  }) async {
    final tomorrow = computeTomorrowMidnight(now);
    final hlc = (await attachedDatabase.nextHlc(now)).pack();
    return (update(cards)..where(
          (t) =>
              t.noteId.equals(noteId) &
              t.id.equals(excludeCardId).not() &
              t.isSuspended.equals(false),
        ))
        .write(
          CardsCompanion(buriedUntil: Value(tomorrow), scheduleHlc: Value(hlc)),
        );
  }

  Future<bool> updateCardContent({
    required int id,
    required String front,
    required String back,
  }) async {
    final hlc = (await attachedDatabase.nextHlc()).pack();
    return (update(cards)..where((t) => t.id.equals(id)))
        .write(
          CardsCompanion(
            front: Value(front.trim()),
            back: Value(back.trim()),
            contentHlc: Value(hlc),
          ),
        )
        .then((rows) => rows > 0);
  }

  Future<bool> setCardSuspended(int id, bool isSuspended) async {
    final hlc = (await attachedDatabase.nextHlc()).pack();
    return (update(cards)..where((t) => t.id.equals(id)))
        .write(
          CardsCompanion(
            isSuspended: Value(isSuspended),
            scheduleHlc: Value(hlc),
          ),
        )
        .then((rows) => rows > 0);
  }

  Future<bool> _buryCard(int id, DateTime until) async {
    final hlc = (await attachedDatabase.nextHlc()).pack();
    return (update(cards)..where((t) => t.id.equals(id)))
        .write(
          CardsCompanion(
            buriedUntil: Value(until.toUtc()),
            scheduleHlc: Value(hlc),
          ),
        )
        .then((rows) => rows > 0);
  }

  Future<bool> buryCardUntilTomorrow(int id, [DateTime? now]) {
    return _buryCard(id, computeTomorrowMidnight(now));
  }

  Future<bool> unburyCard(int id) async {
    final hlc = (await attachedDatabase.nextHlc()).pack();
    return (update(cards)..where((t) => t.id.equals(id)))
        .write(
          CardsCompanion(
            buriedUntil: const Value(null),
            scheduleHlc: Value(hlc),
          ),
        )
        .then((rows) => rows > 0);
  }

  Future<Card?> getCardById(int id) {
    return (select(cards)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<bool> setCardFlag(int id, int flag) async {
    final hlc = (await attachedDatabase.nextHlc()).pack();
    return (update(cards)..where((t) => t.id.equals(id)))
        .write(CardsCompanion(flag: Value(flag), scheduleHlc: Value(hlc)))
        .then((rows) => rows > 0);
  }

  Future<bool> setCardDueDate(int id, DateTime due) async {
    final hlc = (await attachedDatabase.nextHlc()).pack();
    return (update(cards)..where((t) => t.id.equals(id)))
        .write(CardsCompanion(due: Value(due.toUtc()), scheduleHlc: Value(hlc)))
        .then((rows) => rows > 0);
  }

  Future<bool> resetCardProgress(int id) async {
    final now = DateTime.now().toUtc();
    final hlc = (await attachedDatabase.nextHlc(now)).pack();
    return (update(cards)..where((t) => t.id.equals(id)))
        .write(
          CardsCompanion(
            state: const Value(0),
            reps: const Value(0),
            lapses: const Value(0),
            stability: const Value(0.0),
            difficulty: const Value(0.0),
            easinessFactor: const Value(2.5),
            due: Value(now),
            lastReview: const Value(null),
            scheduleHlc: Value(hlc),
          ),
        )
        .then((rows) => rows > 0);
  }

  Future<int> duplicateCard(int id) async {
    final card = await getCardById(id);
    if (card == null) {
      throw ArgumentError('Card $id not found');
    }
    return createCard(
      deckId: card.deckId,
      front: card.front,
      back: card.back,
      clozeIndex: card.clozeIndex,
    );
  }

  Future<int> shiftDueDatesForVacation(int days) async {
    if (days <= 0) return 0;
    final seconds = days * 86400;
    final hlc = (await attachedDatabase.nextHlc()).pack();
    return customUpdate(
      'UPDATE cards SET due = due + ?, schedule_hlc = ? WHERE state IN (1, 2, 3) AND is_suspended = 0',
      variables: [Variable.withInt(seconds), Variable.withString(hlc)],
      updates: {cards},
    );
  }

  Future<int> deleteCard(int id) {
    return transaction(() async {
      final card = await getCardById(id);
      if (card != null && card.globalId.isNotEmpty) {
        final hlc = (await attachedDatabase.nextHlc()).pack();
        await attachedDatabase
            .into(attachedDatabase.syncTombstones)
            .insertOnConflictUpdate(
              SyncTombstonesCompanion(
                globalId: Value(card.globalId),
                deletedHlc: Value(hlc),
                entityType: const Value(0),
              ),
            );
      }
      return (delete(cards)..where((t) => t.id.equals(id))).go();
    });
  }

  SimpleSelectStatement<$CardsTable, Card> _buildGlobalSearchQuery({
    String? query,
    int? deckId,
    int? flag,
    bool? isSuspended,
    bool? isDueOnly,
    DateTime? dueCutoff,
    int? limit,
    int? offset,
  }) {
    final q = select(cards);
    q.where((t) {
      Expression<bool> predicate = const Constant(true);
      if (query != null && query.trim().isNotEmpty) {
        final escaped = query
            .trim()
            .replaceAll(r'\', r'\\')
            .replaceAll('%', r'\%')
            .replaceAll('_', r'\_');
        final pattern = '%$escaped%';
        final tagQuery = attachedDatabase.selectOnly(attachedDatabase.cardTags)
          ..addColumns([const Constant(1)])
          ..join([
            innerJoin(
              attachedDatabase.tags,
              attachedDatabase.tags.id.equalsExp(
                attachedDatabase.cardTags.tagId,
              ),
            ),
          ])
          ..where(
            attachedDatabase.cardTags.cardId.equalsExp(t.id) &
                attachedDatabase.tags.name.like(pattern, escapeChar: r'\'),
          );
        predicate =
            predicate &
            (t.front.like(pattern, escapeChar: r'\') |
                t.back.like(pattern, escapeChar: r'\') |
                existsQuery(tagQuery));
      }
      if (deckId != null) {
        predicate = predicate & t.deckId.equals(deckId);
      }
      if (flag != null) {
        predicate = predicate & t.flag.equals(flag);
      }
      if (isSuspended != null) {
        predicate = predicate & t.isSuspended.equals(isSuspended);
      }
      if (isDueOnly == true) {
        final cutoffUtc = (dueCutoff ?? DateTime.now()).toUtc();
        predicate =
            predicate &
            (t.state.equals(0) | t.due.isSmallerOrEqualValue(cutoffUtc)) &
            t.isSuspended.equals(false) &
            (t.buriedUntil.isNull() |
                t.buriedUntil.isSmallerOrEqualValue(cutoffUtc));
      }
      return predicate;
    });

    q.orderBy([
      (t) => OrderingTerm.desc(t.createdAt),
      (t) => OrderingTerm.desc(t.id),
    ]);

    if (limit != null) {
      q.limit(limit, offset: offset);
    }
    return q;
  }

  Future<List<Card>> searchCardsGlobal({
    String? query,
    int? deckId,
    int? flag,
    bool? isSuspended,
    bool? isDueOnly,
    DateTime? dueCutoff,
    int? limit,
    int? offset,
  }) => _buildGlobalSearchQuery(
    query: query,
    deckId: deckId,
    flag: flag,
    isSuspended: isSuspended,
    isDueOnly: isDueOnly,
    dueCutoff: dueCutoff,
    limit: limit,
    offset: offset,
  ).get();

  Stream<List<Card>> watchSearchCardsGlobal({
    String? query,
    int? deckId,
    int? flag,
    bool? isSuspended,
    bool? isDueOnly,
    DateTime? dueCutoff,
    int? limit,
    int? offset,
  }) => _buildGlobalSearchQuery(
    query: query,
    deckId: deckId,
    flag: flag,
    isSuspended: isSuspended,
    isDueOnly: isDueOnly,
    dueCutoff: dueCutoff,
    limit: limit,
    offset: offset,
  ).watch();
}
