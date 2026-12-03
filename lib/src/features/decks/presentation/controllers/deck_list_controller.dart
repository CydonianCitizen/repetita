import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/app_database.dart' show Deck;
import '../../data/decks_dao.dart';
import '../../domain/deck_hierarchy.dart';
import '../../../../core/database/database_provider.dart';
import '../../../../core/services/home_widget_service.dart';

part 'deck_list_controller.g.dart';

final watchDeckProvider = StreamProvider.family<Deck?, int>((ref, deckId) {
  final dao = ref.watch(decksDaoProvider);
  return dao.watchDeckById(deckId);
});

/// Memoized deck hierarchy tree derived from [deckListControllerProvider]
/// so [DeckListScreen] does not rebuild the tree on every collapse/expand setState.
final deckHierarchyTreeProvider = Provider<AsyncValue<List<DeckNode>>>((ref) {
  return ref
      .watch(deckListControllerProvider)
      .whenData(DeckHierarchyHelper.buildTree);
});

@riverpod
class DeckListController extends _$DeckListController {
  Timer? _widgetSyncDebounce;

  @override
  Stream<List<DeckWithCounts>> build() {
    final dao = ref.watch(decksDaoProvider);
    ref.onDispose(() {
      _widgetSyncDebounce?.cancel();
      _widgetSyncDebounce = null;
    });

    return dao.watchAllDecksWithCounts().map((decks) {
      _widgetSyncDebounce?.cancel();
      _widgetSyncDebounce = Timer(const Duration(milliseconds: 500), () {
        if (!ref.mounted) return;
        final db = ref.read(databaseProvider);
        unawaited(ref.read(homeWidgetServiceProvider).syncWithDatabase(db));
      });
      return decks;
    });
  }

  Future<void> createDeck({required String name, String? description}) async {
    final dao = ref.read(decksDaoProvider);
    await dao.createDeck(name: name, description: description);
  }

  Future<void> updateDeck({
    required int id,
    required String name,
    String? description,
  }) async {
    final dao = ref.read(decksDaoProvider);
    await dao.updateDeck(id: id, name: name, description: description);
  }

  Future<void> deleteDeck(int id) async {
    final dao = ref.read(decksDaoProvider);
    await dao.deleteDeck(id);
  }
}
