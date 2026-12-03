import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart' show Tag;
import '../../../../core/database/database_provider.dart';

final tagsControllerProvider =
    StreamNotifierProvider.autoDispose<TagsController, List<Tag>>(
      TagsController.new,
    );

class TagsController extends StreamNotifier<List<Tag>> {
  @override
  Stream<List<Tag>> build() {
    final dao = ref.watch(tagsDaoProvider);
    return dao.watchAllTags();
  }

  Future<int> createTag(String name, {int color = 0}) async {
    final dao = ref.read(tagsDaoProvider);
    return dao.getOrCreateTag(name, color: color);
  }

  Future<void> deleteTag(int tagId) async {
    final dao = ref.read(tagsDaoProvider);
    await dao.deleteTag(tagId);
  }
}

final deckTagsProvider = StreamProvider.autoDispose
    .family<Map<int, List<Tag>>, int>((ref, deckId) {
      final dao = ref.watch(tagsDaoProvider);
      return dao.watchTagsForDeck(deckId);
    });

final deckTagFilterProvider =
    NotifierProvider.autoDispose.family<DeckTagFilter, int?, int>(
      DeckTagFilter.new,
    );

class DeckTagFilter extends Notifier<int?> {
  DeckTagFilter(this.deckId);

  final int deckId;

  @override
  int? build() => null;

  void selectTag(int? tagId) {
    state = tagId;
  }
}

/// Memoized list of unique, sorted tags across all cards in [deckId].
final distinctDeckTagsProvider = Provider.autoDispose.family<List<Tag>, int>((
  ref,
  deckId,
) {
  final tagsMap = ref.watch(deckTagsProvider(deckId)).value;
  if (tagsMap == null || tagsMap.isEmpty) return const [];
  final unique = <int, Tag>{};
  for (final tagList in tagsMap.values) {
    for (final tag in tagList) {
      unique[tag.id] = tag;
    }
  }
  return unique.values.toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
});
