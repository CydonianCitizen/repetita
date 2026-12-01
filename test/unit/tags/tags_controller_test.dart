import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repetita/src/core/database/app_database.dart' show Tag;
import 'package:repetita/src/features/tags/presentation/controllers/tags_controller.dart';

void main() {
  group('distinctDeckTags Unit Tests', () {
    test('returns empty list when tags map is empty or null', () {
      final container = ProviderContainer(
        overrides: [
          deckTagsProvider(1)
              .overrideWith((ref) => Stream.value(<int, List<Tag>>{})),
        ],
      );
      addTearDown(container.dispose);

      final tags = container.read(distinctDeckTagsProvider(1));
      expect(tags, isEmpty);
    });

    test('deduplicates and sorts tags alphabetically by name', () async {
      final now = DateTime(2026, 1, 1);
      final tagB = Tag(
        id: 2,
        globalId: '',
        name: 'Beta',
        color: 0xFF222222,
        createdAt: now,
        updatedHlc: '',
      );
      final tagA = Tag(
        id: 1,
        globalId: '',
        name: 'Alpha',
        color: 0xFF111111,
        createdAt: now,
        updatedHlc: '',
      );
      final tagC = Tag(
        id: 3,
        globalId: '',
        name: 'Gamma',
        color: 0xFF333333,
        createdAt: now,
        updatedHlc: '',
      );

      final controller = StreamController<Map<int, List<Tag>>>();
      addTearDown(controller.close);

      final container = ProviderContainer(
        overrides: [
          deckTagsProvider(10).overrideWith((ref) => controller.stream),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(distinctDeckTagsProvider(10), (_, _) {});
      addTearDown(sub.close);

      controller.add(<int, List<Tag>>{
        101: [tagB, tagA],
        102: [tagA, tagC],
        103: [tagB],
      });
      await pumpEventQueue();

      final tags = container.read(distinctDeckTagsProvider(10));
      expect(tags, hasLength(3));
      expect(tags.map((t) => t.name).toList(), ['Alpha', 'Beta', 'Gamma']);
    });
  });
}
