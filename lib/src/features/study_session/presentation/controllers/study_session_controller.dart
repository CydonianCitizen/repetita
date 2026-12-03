import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/utils/clock_provider.dart';

import '../../../../core/algorithms/fsrs/models/fsrs_models.dart';
import '../../../../core/database/app_database.dart' show Card;
import '../../../../core/database/database_provider.dart';
import '../../../cards/domain/card_extensions.dart';
import '../../../settings/presentation/controllers/app_settings_providers.dart';
import '../../../settings/presentation/controllers/fsrs_parameters_controller.dart';
import '../../../stats/presentation/controllers/stats_controller.dart';
import '../../domain/models/custom_study_config.dart';
import 'srs_scheduler_provider.dart';

part 'study_session_controller.g.dart';

class StudySessionHistoryEntry {
  const StudySessionHistoryEntry({
    required this.card,
    required this.index,
    this.rating,
    this.reviewLogId,
    this.requeued = false,
    this.buriedSiblings = const [],
    this.wasSuspendedAsLeech = false,
  });

  final Card card;
  final int index;
  final Rating? rating;
  final int? reviewLogId;
  final bool requeued;
  final List<Card> buriedSiblings;
  final bool wasSuspendedAsLeech;
}

class StudySessionState {
  const StudySessionState({
    required this.deckId,
    this.queue = const [],
    this.currentIndex = 0,
    this.isAnswerRevealed = false,
    this.isCompleted = false,
    this.undoStack = const [],
    this.reviewedCount = 0,
    this.isCram = false,
    this.recordReviews = true,
    this.customStudyConfig,
    this.intervalPreviews = const {},
    this.lastLeechDetected = false,
    this.leechDetectionCount = 0,
  });

  final int deckId;
  final List<Card> queue;
  final int currentIndex;
  final bool isAnswerRevealed;
  final bool isCompleted;
  final List<StudySessionHistoryEntry> undoStack;
  final int reviewedCount;
  final bool isCram;
  final bool recordReviews;
  final CustomStudyConfig? customStudyConfig;
  final Map<Rating, String> intervalPreviews;
  final bool lastLeechDetected;
  final int leechDetectionCount;

  bool get canUndo => undoStack.isNotEmpty;

  Card? get currentCard {
    if (isCompleted || currentIndex >= queue.length) return null;
    return queue[currentIndex];
  }

  int get totalCards => queue.length;
  int get remainingCards => isCompleted ? 0 : queue.length - currentIndex;

  StudySessionState copyWith({
    int? deckId,
    List<Card>? queue,
    int? currentIndex,
    bool? isAnswerRevealed,
    bool? isCompleted,
    List<StudySessionHistoryEntry>? undoStack,
    int? reviewedCount,
    bool? isCram,
    bool? recordReviews,
    CustomStudyConfig? customStudyConfig,
    Map<Rating, String>? intervalPreviews,
    bool? lastLeechDetected,
    int? leechDetectionCount,
  }) {
    return StudySessionState(
      deckId: deckId ?? this.deckId,
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isAnswerRevealed: isAnswerRevealed ?? this.isAnswerRevealed,
      isCompleted: isCompleted ?? this.isCompleted,
      undoStack: undoStack ?? this.undoStack,
      reviewedCount: reviewedCount ?? this.reviewedCount,
      isCram: isCram ?? this.isCram,
      recordReviews: recordReviews ?? this.recordReviews,
      customStudyConfig: customStudyConfig ?? this.customStudyConfig,
      intervalPreviews: intervalPreviews ?? this.intervalPreviews,
      lastLeechDetected: lastLeechDetected ?? this.lastLeechDetected,
      leechDetectionCount: leechDetectionCount ?? this.leechDetectionCount,
    );
  }
}

@riverpod
class StudySessionController extends _$StudySessionController {
  @override
  FutureOr<StudySessionState> build(
    int deckId, [
    CustomStudyConfig? customStudyConfig,
  ]) async {
    await ref.read(fsrsParametersControllerProvider.notifier).ensureLoaded();
    final dao = ref.watch(studySessionDaoProvider);
    final now = ref.read(clockProvider)();
    final List<Card> cards;

    if (customStudyConfig != null) {
      cards = await dao.fetchCustomStudyCards(
        deckId: deckId,
        now: now,
        scope: customStudyConfig.scope,
        tagId: customStudyConfig.tagId,
        daysAhead: customStudyConfig.daysAhead,
      );
    } else {
      cards = await dao.fetchDueCards(deckId, cutoff: now);
    }

    final isCram = customStudyConfig?.isCram ?? false;
    final recordReviews = customStudyConfig?.recordReviews ?? true;
    final firstCard = cards.isNotEmpty ? cards.first : null;

    return StudySessionState(
      deckId: deckId,
      queue: cards,
      currentIndex: 0,
      isAnswerRevealed: false,
      isCompleted: cards.isEmpty,
      isCram: isCram,
      recordReviews: recordReviews,
      customStudyConfig: customStudyConfig,
      intervalPreviews: _calculateIntervalPreviews(firstCard, !recordReviews),
    );
  }

  void revealAnswer() {
    final current = state.value;
    if (current == null || current.isCompleted) return;
    state = AsyncData(current.copyWith(isAnswerRevealed: true));
  }

  bool _isMutating = false;

  Future<void> submitRating(Rating rating) async {
    if (_isMutating) return;
    final current = state.value;
    if (current == null || current.currentCard == null) return;
    _isMutating = true;

    final currentCard = current.currentCard!;
    final now = ref.read(clockProvider)();

    try {
      if (!current.recordReviews) {
        final updatedQueue = List<Card>.from(current.queue);
        final isRequeued = rating == Rating.again;
        if (isRequeued) {
          updatedQueue.add(currentCard);
        }
        final nextIndex = current.currentIndex + 1;
        final isCompleted = nextIndex >= updatedQueue.length;
        final nextCard = !isCompleted && nextIndex < updatedQueue.length
            ? updatedQueue[nextIndex]
            : null;

        final undoEntry = StudySessionHistoryEntry(
          card: currentCard,
          index: current.currentIndex,
          rating: rating,
          requeued: isRequeued,
        );

        state = AsyncData(
          current.copyWith(
            queue: updatedQueue,
            currentIndex: nextIndex,
            isAnswerRevealed: false,
            isCompleted: isCompleted,
            undoStack: [...current.undoStack, undoEntry],
            reviewedCount: current.reviewedCount + 1,
            intervalPreviews: _calculateIntervalPreviews(nextCard, true),
          ),
        );
        return;
      }

      final fsrsCard = currentCard.toFsrsCard();
      final scheduler = ref.read(srsSchedulerProvider);
      final recordLog = scheduler.schedule(fsrsCard, rating, now);

      final db = ref.read(databaseProvider);
      final dao = ref.read(studySessionDaoProvider);
      final tagsDao = ref.read(tagsDaoProvider);
      final cardsDao = ref.read(cardsDaoProvider);
      final shouldBury =
          currentCard.noteId != null &&
          ref.read(autoBurySiblingsControllerProvider);

      late int reviewLogId;
      bool isLeech = false;
      bool wasSuspendedAsLeech = false;

      // Execute review, leech handling, and sibling burying atomically so
      // partial failures roll back cleanly without leaving duplicate reviews.
      await db.transaction(() async {
        reviewLogId = await dao.recordReview(
          cardId: currentCard.id,
          updatedCard: recordLog.card,
          logSnapshot: recordLog.log,
        );

        if (rating == Rating.again) {
          final thresholdStr = await db.getSetting('leech_threshold');
          final threshold = int.tryParse(thresholdStr ?? '') ?? 8;
          if (recordLog.card.lapses >= threshold) {
            isLeech = true;
            final tagId = await tagsDao.getOrCreateTag('leech');
            await tagsDao.addTagToCard(currentCard.id, tagId);

            final action = await db.getSetting('leech_action') ?? 'tag';
            if (action == 'tag_and_suspend') {
              await cardsDao.setCardSuspended(currentCard.id, true);
              wasSuspendedAsLeech = !currentCard.isSuspended;
            }
          }
        }

        if (shouldBury) {
          await cardsDao.burySiblingCards(
            noteId: currentCard.noteId!,
            excludeCardId: currentCard.id,
            now: now,
          );
        }
      });

      var queue = current.queue;
      var buriedSiblings = const <Card>[];
      if (shouldBury) {
        final prefix = queue.sublist(0, current.currentIndex + 1);
        final tail = queue.sublist(current.currentIndex + 1);
        buriedSiblings = tail
            .where((c) => c.noteId == currentCard.noteId)
            .toList();
        final remaining = tail
            .where((c) => c.noteId != currentCard.noteId)
            .toList();
        queue = [...prefix, ...remaining];
      }

      var nextIndex = current.currentIndex + 1;
      var isCompleted = nextIndex >= queue.length;

      // Batch reload: when a standard due session reaches the end of a full 200-card batch,
      // check for additional due cards so sessions > 200 cards don't terminate prematurely.
      if (isCompleted &&
          !current.isCram &&
          current.customStudyConfig == null &&
          queue.length >= 200) {
        final moreDue = await dao.fetchDueCards(
          current.deckId,
          cutoff: now,
          limit: 200,
        );
        final seenIds = queue.map((c) => c.id).toSet();
        final fresh = moreDue.where((c) => !seenIds.contains(c.id)).toList();
        if (fresh.isNotEmpty) {
          queue = [...queue, ...fresh];
          isCompleted = false;
        }
      }

      final nextCard = !isCompleted && nextIndex < queue.length
          ? queue[nextIndex]
          : null;

      final undoEntry = StudySessionHistoryEntry(
        card: currentCard,
        index: current.currentIndex,
        rating: rating,
        reviewLogId: reviewLogId,
        buriedSiblings: buriedSiblings,
        wasSuspendedAsLeech: wasSuspendedAsLeech,
      );

      state = AsyncData(
        current.copyWith(
          queue: queue,
          currentIndex: nextIndex,
          isAnswerRevealed: false,
          isCompleted: isCompleted,
          undoStack: [...current.undoStack, undoEntry],
          reviewedCount: current.reviewedCount + 1,
          intervalPreviews: _calculateIntervalPreviews(nextCard, false),
          lastLeechDetected: isLeech,
          leechDetectionCount: isLeech
              ? current.leechDetectionCount + 1
              : current.leechDetectionCount,
        ),
      );
      ref.invalidate(statsControllerProvider);
    } catch (e) {
      state = AsyncData(current);
      rethrow;
    } finally {
      _isMutating = false;
    }
  }

  Future<void> undoReview() async {
    if (_isMutating) return;
    final current = state.value;
    if (current == null || !current.canUndo) return;
    _isMutating = true;

    try {
      final lastEntry = current.undoStack.last;
      final newUndoStack = List<StudySessionHistoryEntry>.from(
        current.undoStack,
      )..removeLast();

      if (current.recordReviews && lastEntry.reviewLogId != null) {
        final db = ref.read(databaseProvider);
        final dao = ref.read(studySessionDaoProvider);
        final cardsDao = ref.read(cardsDaoProvider);
        await db.transaction(() async {
          await dao.undoReview(
            cardId: lastEntry.card.id,
            previousCard: lastEntry.card.toFsrsCard(),
            reviewLogId: lastEntry.reviewLogId!,
          );
          if (lastEntry.wasSuspendedAsLeech) {
            await cardsDao.setCardSuspended(lastEntry.card.id, false);
          }
          for (final sibling in lastEntry.buriedSiblings) {
            await cardsDao.unburyCard(sibling.id);
          }
        });
      }

      final updatedQueue = List<Card>.from(current.queue);
      if (lastEntry.requeued && updatedQueue.isNotEmpty) {
        updatedQueue.removeLast();
      }
      final safeIndex = lastEntry.index.clamp(0, updatedQueue.length);
      if (safeIndex < updatedQueue.length) {
        updatedQueue[safeIndex] = lastEntry.card;
      } else {
        updatedQueue.add(lastEntry.card);
      }
      if (lastEntry.buriedSiblings.isNotEmpty) {
        updatedQueue.insertAll(safeIndex + 1, lastEntry.buriedSiblings);
      }

      final prevCard = updatedQueue[safeIndex];
      state = AsyncData(
        current.copyWith(
          queue: updatedQueue,
          currentIndex: safeIndex,
          isAnswerRevealed: false,
          isCompleted: false,
          undoStack: newUndoStack,
          reviewedCount: current.reviewedCount > 0
              ? current.reviewedCount - 1
              : 0,
          intervalPreviews: _calculateIntervalPreviews(
            prevCard,
            !current.recordReviews,
          ),
        ),
      );
      if (current.recordReviews) {
        ref.invalidate(statsControllerProvider);
      }
    } catch (e) {
      state = AsyncData(current);
      rethrow;
    } finally {
      _isMutating = false;
    }
  }

  void _advanceQueueWithoutCurrentCard(StudySessionState current) {
    final updatedQueue = List<Card>.from(current.queue)
      ..removeAt(current.currentIndex);
    final isCompleted =
        updatedQueue.isEmpty || current.currentIndex >= updatedQueue.length;
    final nextCard = !isCompleted && current.currentIndex < updatedQueue.length
        ? updatedQueue[current.currentIndex]
        : null;

    state = AsyncData(
      current.copyWith(
        queue: updatedQueue,
        isAnswerRevealed: false,
        isCompleted: isCompleted,
        undoStack: const [],
        intervalPreviews: _calculateIntervalPreviews(
          nextCard,
          !current.recordReviews,
        ),
      ),
    );
  }

  Future<void> suspendCurrentCard() async {
    if (_isMutating) return;
    final current = state.value;
    if (current == null || current.currentCard == null) return;
    _isMutating = true;
    final card = current.currentCard!;

    try {
      await ref.read(cardsDaoProvider).setCardSuspended(card.id, true);
      _advanceQueueWithoutCurrentCard(current);
    } catch (e) {
      state = AsyncData(current);
      rethrow;
    } finally {
      _isMutating = false;
    }
  }

  Future<void> buryCurrentCard() async {
    if (_isMutating) return;
    final current = state.value;
    if (current == null || current.currentCard == null) return;
    _isMutating = true;
    final card = current.currentCard!;

    try {
      await ref.read(cardsDaoProvider).buryCardUntilTomorrow(card.id);
      _advanceQueueWithoutCurrentCard(current);
    } catch (e) {
      state = AsyncData(current);
      rethrow;
    } finally {
      _isMutating = false;
    }
  }

  Future<void> setCurrentCardFlag(int flag) async {
    if (_isMutating) return;
    final current = state.value;
    if (current == null || current.currentCard == null) return;
    _isMutating = true;
    final card = current.currentCard!;

    try {
      await ref.read(cardsDaoProvider).setCardFlag(card.id, flag);
      final updatedQueue = List<Card>.from(current.queue);
      updatedQueue[current.currentIndex] = card.copyWith(flag: flag);
      state = AsyncData(current.copyWith(queue: updatedQueue));
    } finally {
      _isMutating = false;
    }
  }

  Map<Rating, String> _calculateIntervalPreviews(
    Card? card,
    bool isNonRecording,
  ) {
    if (card == null) return const {};

    if (isNonRecording) {
      return const {
        Rating.again: 'Re-queue',
        Rating.hard: 'Pass',
        Rating.good: 'Pass',
        Rating.easy: 'Pass',
      };
    }

    final now = ref.read(clockProvider)();
    final fsrsCard = card.toFsrsCard();
    final scheduler = ref.read(srsSchedulerProvider);
    final repeats = scheduler.repeat(fsrsCard, now);

    return repeats.map((rating, recordLog) {
      final days = recordLog.log.scheduledDays;
      final text = _formatInterval(rating, days, recordLog.card.due, now);
      return MapEntry(rating, text);
    });
  }

  String _formatInterval(
    Rating rating,
    int days,
    DateTime due,
    DateTime now,
  ) {
    if (rating == Rating.again) {
      return '10m';
    }
    if (days <= 0) {
      final diff = due.difference(now);
      if (diff.inMinutes < 1) return '<1m';
      if (diff.inHours < 1) return '${diff.inMinutes}m';
      if (diff.inHours < 24) return '${diff.inHours}h';
      return '1d';
    }
    if (days < 30) {
      return '${days}d';
    } else if (days < 365) {
      final months = (days / 30).round();
      return '${months}mo';
    } else {
      final years = (days / 365).round();
      return '${years}y';
    }
  }
}
