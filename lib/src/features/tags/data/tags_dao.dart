import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/tables.dart';
import '../../../core/sync/sync_ids.dart';

part 'tags_dao.g.dart';

@DriftAccessor(tables: [Tags, CardTags, Cards])
class TagsDao extends DatabaseAccessor<AppDatabase> with _$TagsDaoMixin {
  TagsDao(super.db);

  Stream<List<Tag>> watchAllTags() {
    return (select(tags)..orderBy([(t) => OrderingTerm.asc(t.name)])).watch();
  }

  Future<int> getOrCreateTag(String name, {int color = 0}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Tag name cannot be empty');
    }
    final cleanName = trimmed.length > 50 ? trimmed.substring(0, 50) : trimmed;

    return transaction(() async {
      final existing =
          await (select(tags)
                ..where((t) => t.name.lower().equals(cleanName.toLowerCase()))
                ..limit(1))
              .getSingleOrNull();

      if (existing != null) {
        return existing.id;
      }

      final globalId = SyncIds.uuidV7();
      final hlc = (await attachedDatabase.nextHlc()).pack();
      return into(tags).insert(
        TagsCompanion.insert(
          name: cleanName,
          color: Value(color),
          globalId: Value(globalId),
          updatedHlc: Value(hlc),
        ),
      );
    });
  }

  Future<bool> deleteTag(int tagId) {
    return transaction(() async {
      final tag = await (select(
        tags,
      )..where((t) => t.id.equals(tagId))).getSingleOrNull();
      if (tag != null && tag.globalId.isNotEmpty) {
        final hlc = (await attachedDatabase.nextHlc()).pack();
        await attachedDatabase
            .into(attachedDatabase.syncTombstones)
            .insertOnConflictUpdate(
              SyncTombstonesCompanion(
                globalId: Value(tag.globalId),
                deletedHlc: Value(hlc),
                entityType: const Value(2),
              ),
            );
      }
      final rows = await (delete(tags)..where((t) => t.id.equals(tagId))).go();
      return rows > 0;
    });
  }

  Future<void> setCardTags(int cardId, List<int> tagIds) async {
    await transaction(() async {
      final existingRows = await (select(
        cardTags,
      )..where((t) => t.cardId.equals(cardId))).get();
      final existingIds = {for (final r in existingRows) r.tagId};
      final desiredIds = tagIds.toSet();

      final toRemove = existingIds.difference(desiredIds);
      final toAdd = desiredIds.difference(existingIds);

      if (toRemove.isNotEmpty) {
        final removeRows = existingRows
            .where((r) => toRemove.contains(r.tagId))
            .toList();
        final tombstoneHlc = (await attachedDatabase.nextHlc()).pack();
        for (final row in removeRows) {
          if (row.cardGlobalId.isNotEmpty && row.tagGlobalId.isNotEmpty) {
            await attachedDatabase
                .into(attachedDatabase.syncTombstones)
                .insertOnConflictUpdate(
                  SyncTombstonesCompanion(
                    globalId: Value('${row.cardGlobalId}:${row.tagGlobalId}'),
                    deletedHlc: Value(tombstoneHlc),
                    entityType: const Value(3),
                  ),
                );
          }
        }
        await (delete(cardTags)..where(
              (t) => t.cardId.equals(cardId) & t.tagId.isIn(toRemove.toList()),
            ))
            .go();
      }
      if (toAdd.isEmpty) return;

      final card = await (select(
        cards,
      )..where((t) => t.id.equals(cardId))).getSingleOrNull();
      final tagRows = await (select(
        tags,
      )..where((t) => t.id.isIn(toAdd.toList()))).get();
      final tagGlobalById = {for (final t in tagRows) t.id: t.globalId};
      final hlc = (await attachedDatabase.nextHlc()).pack();

      final companions = [
        for (final tagId in toAdd)
          CardTagsCompanion.insert(
            cardId: cardId,
            tagId: tagId,
            cardGlobalId: Value(card?.globalId ?? ''),
            tagGlobalId: Value(tagGlobalById[tagId] ?? ''),
            updatedHlc: Value(hlc),
          ),
      ];
      await batch((b) {
        b.insertAll(cardTags, companions, mode: InsertMode.insertOrIgnore);
      });
    });
  }

  Future<void> addTagToCard(int cardId, int tagId) async {
    final card = await (select(
      cards,
    )..where((t) => t.id.equals(cardId))).getSingleOrNull();
    final tag = await (select(
      tags,
    )..where((t) => t.id.equals(tagId))).getSingleOrNull();
    final hlc = (await attachedDatabase.nextHlc()).pack();
    await into(cardTags).insert(
      CardTagsCompanion.insert(
        cardId: cardId,
        tagId: tagId,
        cardGlobalId: Value(card?.globalId ?? ''),
        tagGlobalId: Value(tag?.globalId ?? ''),
        updatedHlc: Value(hlc),
      ),
      mode: InsertMode.insertOrIgnore,
    );
  }

  Future<List<Tag>> getTagsForCard(int cardId) {
    final query =
        select(tags)
            .join([innerJoin(cardTags, cardTags.tagId.equalsExp(tags.id))])
          ..where(cardTags.cardId.equals(cardId))
          ..orderBy([OrderingTerm.asc(tags.name)]);

    return query.get().then(
      (rows) => rows.map((r) => r.readTable(tags)).toList(),
    );
  }

  Stream<Map<int, List<Tag>>> watchTagsForDeck(int deckId) {
    final query =
        select(tags).join([
            innerJoin(cardTags, cardTags.tagId.equalsExp(tags.id)),
            innerJoin(cards, cards.id.equalsExp(cardTags.cardId)),
          ])
          ..where(cards.deckId.equals(deckId))
          ..orderBy([OrderingTerm.asc(tags.name)]);

    return query.watch().map((rows) {
      final map = <int, List<Tag>>{};
      for (final row in rows) {
        final cardTag = row.readTable(cardTags);
        final tag = row.readTable(tags);
        map.putIfAbsent(cardTag.cardId, () => []).add(tag);
      }
      return map;
    });
  }
}
