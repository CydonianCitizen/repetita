import '../../../core/algorithms/cloze/cloze_parser.dart';
import '../../../core/algorithms/fsrs/models/fsrs_card.dart';
import '../../../core/algorithms/fsrs/models/fsrs_models.dart';
import '../../../core/algorithms/image_occlusion/image_occlusion_parser.dart';
import '../../../core/database/app_database.dart';

extension CardX on Card {
  bool get isCloze => ClozeParser.isCloze(front);

  bool get isImageOcclusion => ImageOcclusionParser.isImageOcclusion(front);

  int get activeClozeIndex =>
      clozeIndex ?? (ClozeParser.extractClozeIndices(front).firstOrNull ?? 1);

  bool isBuried(DateTime now) {
    if (buriedUntil == null) return false;
    return buriedUntil!.toUtc().isAfter(now.toUtc());
  }

  bool isDue(DateTime now) {
    if (isSuspended || isBuried(now)) return false;
    return state == 0 || !due.toUtc().isAfter(now.toUtc());
  }

  FsrsCard toFsrsCard() => FsrsCard(
    state: CardState.values.firstWhere(
      (s) => s.value == state,
      orElse: () => CardState.newCard,
    ),
    stability: stability,
    difficulty: difficulty,
    due: due.toUtc(),
    lastReview: lastReview?.toUtc(),
    reps: reps,
    lapses: lapses,
    easinessFactor: easinessFactor,
  );
}
