import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart' show Deck, Tag;
import '../../../core/database/app_database.dart' as db show Card;
import '../../../core/database/database_provider.dart';
import '../../../core/l10n/generated/app_localizations.dart';
import '../../../core/utils/clock_provider.dart';
import '../../../core/widgets/error_view.dart';
import '../../backup_transfer/presentation/controllers/backup_controller.dart';
import '../../decks/presentation/controllers/deck_list_controller.dart';
import '../../decks/presentation/widgets/exam_plan_card.dart';
import '../../study_session/presentation/study_screen.dart';
import '../../study_session/presentation/widgets/custom_study_dialog.dart';
import '../../tags/presentation/controllers/tags_controller.dart';
import '../domain/card_extensions.dart';
import 'card_editor_screen.dart';
import 'controllers/card_list_controller.dart';
import 'widgets/card_flag_color.dart';
import 'widgets/deck_card_tile.dart';

class DeckDetailScreen extends ConsumerStatefulWidget {
  const DeckDetailScreen({super.key, required this.deck});

  final Deck deck;

  @override
  ConsumerState<DeckDetailScreen> createState() => _DeckDetailScreenState();
}

class _DeckDetailScreenState extends ConsumerState<DeckDetailScreen> {
  late final TextEditingController _searchController;
  late final FocusNode _searchFocusNode;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _searchFocusNode = FocusNode();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cardsAsync = ref.watch(cardListControllerProvider(widget.deck.id));
    final deckTagsAsync = ref.watch(deckTagsProvider(widget.deck.id));

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.deck.name),
        actions: [
          IconButton(
            key: const Key('export_deck_anki_button'),
            icon: const Icon(Icons.file_upload_outlined),
            tooltip: l10n?.exportDeckAnki ?? 'Export Deck (.apkg)',
            onPressed: () async {
              try {
                final savedPath = await ref
                    .read(backupControllerProvider.notifier)
                    .exportAnkiToFile(
                      deckId: widget.deck.id,
                      deckName: widget.deck.name,
                    );
                if (savedPath != null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        l10n?.ankiExportSuccess(
                              cardsAsync.value?.length ?? 0,
                            ) ??
                            'Exported to $savedPath',
                      ),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '${l10n?.exportFailed ?? "Export failed"}: $e',
                      ),
                      backgroundColor: Theme.of(context).colorScheme.error,
                    ),
                  );
                }
              }
            },
          ),
          IconButton(
            key: const Key('unbury_deck_cards_button'),
            icon: const Icon(Icons.wb_sunny_outlined),
            tooltip: l10n?.unburyAllCards ?? 'Unbury all cards',
            onPressed: () async {
              final count = await ref
                  .read(cardListControllerProvider(widget.deck.id).notifier)
                  .unburyDeckCards();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      l10n?.unburiedCardsCount(count) ??
                          'Unburied $count cards',
                    ),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: cardsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => ErrorView(
            title: l10n?.errorLoadingCards ?? 'Error loading cards',
            error: error,
            onRetry: () =>
                ref.invalidate(cardListControllerProvider(widget.deck.id)),
          ),
          data: (cards) {
            final cardTagsMap = deckTagsAsync.value ?? <int, List<Tag>>{};
            final allDeckTags = ref.watch(
              distinctDeckTagsProvider(widget.deck.id),
            );

            final now = ref.watch(clockProvider)();
            final dueCount = cards.where((c) => c.isDue(now)).length;

            final currentDeck =
                ref.watch(watchDeckProvider(widget.deck.id)).value ??
                widget.deck;

            return Column(
              children: [
                _DeckStudyHeader(
                  deck: currentDeck,
                  cards: cards,
                  dueCount: dueCount,
                  allDeckTags: allDeckTags,
                ),
                ExamPlanCard(
                  deck: currentDeck,
                  cards: cards,
                  now: now,
                  onSetExamDate: () async {
                    final firstDate = now;
                    final lastDate = now.add(const Duration(days: 3650));
                    final rawInitial =
                        currentDeck.examDate ??
                        now.add(const Duration(days: 30));
                    final initialDate = rawInitial.isBefore(firstDate)
                        ? firstDate
                        : (rawInitial.isAfter(lastDate)
                              ? lastDate
                              : rawInitial);
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: initialDate,
                      firstDate: firstDate,
                      lastDate: lastDate,
                    );
                    if (picked != null && mounted) {
                      await ref
                          .read(decksDaoProvider)
                          .setDeckExamDate(
                            deckId: currentDeck.id,
                            examDate: picked,
                          );
                    }
                  },
                  onClearExamDate: () async {
                    await ref
                        .read(decksDaoProvider)
                        .setDeckExamDate(
                          deckId: currentDeck.id,
                          examDate: null,
                          targetRetention: null,
                        );
                  },
                ),
                Expanded(
                  child: _DeckCardsSection(
                    deck: currentDeck,
                    cards: cards,
                    allDeckTags: allDeckTags,
                    cardTagsMap: cardTagsMap,
                    searchController: _searchController,
                    searchFocusNode: _searchFocusNode,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('add_card_fab'),
        tooltip: l10n?.addCard ?? 'Add Card',
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CardEditorScreen(deckId: widget.deck.id),
            ),
          );
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _DeckStudyHeader extends StatelessWidget {
  const _DeckStudyHeader({
    required this.deck,
    required this.cards,
    required this.dueCount,
    required this.allDeckTags,
  });

  final Deck deck;
  final List<db.Card> cards;
  final int dueCount;
  final List<Tag> allDeckTags;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.school_outlined,
                color: colorScheme.onPrimaryContainer,
              ),
              const SizedBox(width: 8),
              Text(
                l10n?.cardsDueForReview(dueCount) ??
                    '$dueCount cards due for review',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const Key('start_study_button'),
                onPressed: dueCount > 0
                    ? () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => StudyScreen(deckId: deck.id),
                          ),
                        );
                      }
                    : null,
                icon: const Icon(Icons.play_arrow),
                label: Text(l10n?.startStudySession ?? 'Start Study Session'),
              ),
              OutlinedButton.icon(
                key: const Key('custom_study_button'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.onPrimaryContainer,
                  side: BorderSide(
                    color: colorScheme.onPrimaryContainer.withValues(
                      alpha: 0.5,
                    ),
                  ),
                ),
                onPressed: cards.isEmpty
                    ? null
                    : () async {
                        final config = await CustomStudyDialog.show(
                          context,
                          deckId: deck.id,
                          initialTags: allDeckTags,
                        );
                        if (config != null && context.mounted) {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => StudyScreen(
                                deckId: deck.id,
                                customStudyConfig: config,
                              ),
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.tune_rounded),
                label: Text(l10n?.customStudy ?? 'Custom Study'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DeckCardsSection extends ConsumerWidget {
  const _DeckCardsSection({
    required this.deck,
    required this.cards,
    required this.allDeckTags,
    required this.cardTagsMap,
    required this.searchController,
    required this.searchFocusNode,
  });

  final Deck deck;
  final List<db.Card> cards;
  final List<Tag> allDeckTags;
  final Map<int, List<Tag>> cardTagsMap;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final selectedTagId = ref.watch(deckTagFilterProvider(deck.id));
    final selectedFlag = ref.watch(deckCardFlagFilterProvider);
    final displayedCards = ref.watch(filteredDeckCardsProvider(deck.id));
    final searchQuery = ref.watch(deckCardSearchQueryProvider);
    final now = ref.watch(clockProvider)();

    Map<int, int>? cardIndexMap;

    Future<void> runCardAction(
      Future<void> Function() action,
      String errorMessage,
    ) async {
      try {
        await action();
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$errorMessage: $e'),
              backgroundColor: colorScheme.error,
            ),
          );
        }
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
          child: TextField(
            key: const Key('deck_search_field'),
            controller: searchController,
            focusNode: searchFocusNode,
            decoration: InputDecoration(
              hintText: l10n?.searchCards ?? 'Search cards...',
              prefixIcon: IconButton(
                key: const Key('search_cards_button'),
                icon: const Icon(Icons.search, size: 20),
                tooltip: l10n?.search ?? 'Search',
                onPressed: () => searchFocusNode.requestFocus(),
              ),
              suffixIcon: searchQuery.isNotEmpty
                  ? IconButton(
                      key: const Key('clear_search_button'),
                      icon: const Icon(Icons.clear, size: 20),
                      tooltip: l10n?.clearSearch ?? 'Clear search',
                      onPressed: () {
                        searchController.clear();
                        ref.read(deckCardSearchQueryProvider.notifier).clear();
                      },
                    )
                  : null,
              filled: true,
              isDense: true,
              fillColor: colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.5,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
              ),
            ),
            onChanged: (val) =>
                ref.read(deckCardSearchQueryProvider.notifier).setQuery(val),
          ),
        ),
        if (allDeckTags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: SizedBox(
              height: 38,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: allDeckTags.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        key: const Key('filter_tag_all'),
                        label: Text(l10n?.filterAll ?? 'All'),
                        selected: selectedTagId == null,
                        onSelected: (_) => ref
                            .read(deckTagFilterProvider(deck.id).notifier)
                            .selectTag(null),
                      ),
                    );
                  }
                  final tag = allDeckTags[index - 1];
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InputChip(
                      key: Key('filter_tag_${tag.id}'),
                      label: Text('#${tag.name}'),
                      selected: selectedTagId == tag.id,
                      onSelected: (selected) => ref
                          .read(deckTagFilterProvider(deck.id).notifier)
                          .selectTag(selected ? tag.id : null),
                      onDeleted: () => _showDeleteTagDialog(context, ref, tag),
                      deleteIcon: const Icon(Icons.close, size: 16),
                      deleteButtonTooltipMessage: 'Delete tag',
                    ),
                  );
                },
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          child: SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    key: const Key('filter_flag_all'),
                    label: Text(l10n?.filterFlag ?? 'Flag'),
                    selected: selectedFlag == null,
                    onSelected: (_) =>
                        ref.read(deckCardFlagFilterProvider.notifier).clear(),
                  ),
                ),

                for (final flagId in cardFlagIds)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      avatar: Icon(
                        Icons.flag,
                        size: 16,
                        color: getCardFlagColor(flagId),
                      ),
                      label: Text(getCardFlagLabel(flagId, l10n, short: true)),
                      selected: selectedFlag == flagId,
                      onSelected: (selected) {
                        ref
                            .read(deckCardFlagFilterProvider.notifier)
                            .setFilter(selected ? flagId : null);
                      },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    avatar: Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: colorScheme.error,
                    ),
                    label: Text(l10n?.filterLeech ?? 'Leech'),
                    selected: selectedFlag == -1,
                    onSelected: (selected) {
                      ref
                          .read(deckCardFlagFilterProvider.notifier)
                          .setFilter(selected ? -1 : null);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Text(
                'Cards (${displayedCards.length}${displayedCards.length != cards.length ? ' / ${cards.length}' : ''})',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: cards.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.post_add_rounded,
                            size: 36,
                            color: colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No cards in this deck yet.\nTap + to add one.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.tonalIcon(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    CardEditorScreen(deckId: deck.id),
                              ),
                            );
                          },
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(l10n?.addCard ?? 'Add Card'),
                        ),
                      ],
                    ),
                  ),
                )
              : displayedCards.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.search_off_outlined,
                        size: 48,
                        color: colorScheme.outline,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        l10n?.noCardsMatchingSearch ??
                            'No cards match your search.',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () {
                          ref
                              .read(deckTagFilterProvider(deck.id).notifier)
                              .selectTag(null);
                          ref
                              .read(deckCardSearchQueryProvider.notifier)
                              .clear();
                          ref
                              .read(deckCardFlagFilterProvider.notifier)
                              .clear();
                          searchController.clear();
                        },
                        child: Text(l10n?.filterAll ?? 'Show all cards'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  scrollCacheExtent: const ScrollCacheExtent.pixels(500.0),
                  padding: const EdgeInsets.only(bottom: 80),
                  findChildIndexCallback: (Key key) {
                    if (key is ValueKey<int>) {
                      cardIndexMap ??= {
                        for (int i = 0; i < displayedCards.length; i++)
                          displayedCards[i].id: i,
                      };
                      return cardIndexMap![key.value];
                    }
                    return null;
                  },
                  itemCount: displayedCards.length,
                  itemBuilder: (context, index) {
                    final card = displayedCards[index];
                    final cardTags = cardTagsMap[card.id] ?? const <Tag>[];
                    return DeckCardTile(
                      key: ValueKey(card.id),
                      card: card,
                      tags: cardTags,
                      now: now,
                      onEdit: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => CardEditorScreen(
                              deckId: deck.id,
                              cardId: card.id,
                              initialFront: card.front,
                              initialBack: card.back,
                            ),
                          ),
                        );
                      },
                      onDelete: () => runCardAction(
                        () => ref
                            .read(cardListControllerProvider(deck.id).notifier)
                            .deleteCard(card.id),
                        'Failed to delete card',
                      ),
                      onToggleSuspend: () => runCardAction(
                        () => ref
                            .read(cardListControllerProvider(deck.id).notifier)
                            .toggleSuspendCard(card.id, card.isSuspended),
                        'Failed to update card',
                      ),
                      onToggleBury: () => runCardAction(() async {
                        final now = ref.read(clockProvider)();
                        final notifier = ref.read(
                          cardListControllerProvider(deck.id).notifier,
                        );
                        if (card.isBuried(now)) {
                          await notifier.unburyCard(card.id);
                        } else {
                          await notifier.buryCard(card.id);
                        }
                      }, 'Failed to update card'),
                      onSetDueDate: (newDue) => runCardAction(
                        () => ref
                            .read(cardListControllerProvider(deck.id).notifier)
                            .setCardDueDate(card.id, newDue),
                        'Failed to set due date',
                      ),
                      onResetProgress: () => runCardAction(
                        () => ref
                            .read(cardListControllerProvider(deck.id).notifier)
                            .resetCardProgress(card.id),
                        'Failed to reset progress',
                      ),
                      onDuplicate: () => runCardAction(
                        () => ref
                            .read(cardListControllerProvider(deck.id).notifier)
                            .duplicateCard(card.id),
                        'Failed to duplicate card',
                      ),
                      onSetFlag: (flag) => runCardAction(
                        () => ref
                            .read(cardListControllerProvider(deck.id).notifier)
                            .setCardFlag(card.id, flag),
                        'Failed to set flag',
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showDeleteTagDialog(
    BuildContext context,
    WidgetRef ref,
    Tag tag,
  ) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n?.delete ?? 'Delete Tag'),
        content: Text(
          'Are you sure you want to delete "#${tag.name}"? It will be removed from all cards.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n?.cancel ?? 'Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_delete_tag_button'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n?.delete ?? 'Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      try {
        if (ref.read(deckTagFilterProvider(deck.id)) == tag.id) {
          ref.read(deckTagFilterProvider(deck.id).notifier).selectTag(null);
        }
        await ref.read(tagsControllerProvider.notifier).deleteTag(tag.id);
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Tag "#${tag.name}" deleted')));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.toString())));
        }
      }
    }
  }
}
