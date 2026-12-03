import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/database_provider.dart';
import '../../domain/stats_models.dart';

part 'stats_controller.g.dart';

@riverpod
class StatsController extends _$StatsController {
  @override
  FutureOr<StatsData> build({int? deckId}) async {
    final dao = ref.watch(statsDaoProvider);
    final now = DateTime.now().toUtc();

    final (
      stateCounts,
      forecast,
      dailyReviewCounts,
      currentStreak,
    ) = await (
      dao.getCardStateCounts(deckId: deckId),
      dao.getDueForecast(deckId: deckId, days: 7, fromDate: now),
      dao.getDailyReviewCounts(deckId: deckId, days: 105, toDate: now),
      dao.getCurrentStreak(deckId: deckId, today: now),
    ).wait;

    final (
      leechCardsCount,
      trueRetention,
      intervalDistribution,
      ratingBreakdown,
    ) = await (
      dao.getLeechCardsCount(deckId: deckId),
      dao.getTrueRetention(deckId: deckId),
      dao.getIntervalDistribution(deckId: deckId),
      dao.getRatingBreakdown(deckId: deckId),
    ).wait;

    final totalReviews = ratingBreakdown.total;
    final retentionRate = totalReviews == 0
        ? 0.0
        : (ratingBreakdown.hardCount +
                  ratingBreakdown.goodCount +
                  ratingBreakdown.easyCount) /
              totalReviews;

    return StatsData(
      stateCounts: stateCounts,
      retentionRate: retentionRate,
      totalReviews: totalReviews,
      forecast: forecast,
      dailyReviewCounts: dailyReviewCounts,
      currentStreak: currentStreak,
      leechCardsCount: leechCardsCount,
      trueRetention: trueRetention,
      intervalDistribution: intervalDistribution,
      ratingBreakdown: ratingBreakdown,
    );
  }
}
