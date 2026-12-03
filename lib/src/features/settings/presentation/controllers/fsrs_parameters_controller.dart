import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/algorithms/fsrs/models/fsrs_parameters.dart';
import '../../../../core/database/database_provider.dart';

part 'fsrs_parameters_controller.g.dart';

@Riverpod(keepAlive: true)
class FsrsParametersController extends _$FsrsParametersController {
  static const _retentionKey = 'fsrs_request_retention';
  static const _maxIntervalKey = 'fsrs_maximum_interval';
  static const _customWeightsKey = 'fsrs_custom_weights';

  Future<void>? _loadFuture;
  bool _hasLocalMutation = false;

  Future<void> ensureLoaded() => _loadFuture ??= _loadFromDb();

  @override
  FsrsParameters build() {
    _hasLocalMutation = false;
    ensureLoaded();
    return const FsrsParameters();
  }

  Future<void> _loadFromDb() async {
    try {
      final db = ref.read(databaseProvider);
      final retentionStr = await db.getSetting(_retentionKey);
      final maxIntervalStr = await db.getSetting(_maxIntervalKey);
      final customWeightsStr = await db.getSetting(_customWeightsKey);

      if (!ref.mounted || _hasLocalMutation) return;

      final retention = retentionStr != null
          ? double.tryParse(retentionStr) ?? 0.9
          : 0.9;
      final maxInterval = maxIntervalStr != null
          ? int.tryParse(maxIntervalStr) ?? 36500
          : 36500;
      final customWeights = FsrsParameters.decodeWeights(customWeightsStr);

      if (retention != 0.9 || maxInterval != 36500 || customWeights != null) {
        state = FsrsParameters(
          requestRetention: retention,
          maximumInterval: maxInterval,
          w: customWeights ?? FsrsParameters.defaultWeights,
        );
      }
    } catch (e) {
      debugPrint('Failed to load FSRS parameters: $e');
    }
  }

  Future<void> setRequestRetention(double retention) async {
    _hasLocalMutation = true;
    state = state.copyWith(requestRetention: retention);
    try {
      await ref
          .read(databaseProvider)
          .setSetting(_retentionKey, retention.toString());
    } catch (e) {
      debugPrint('Failed to save FSRS retention: $e');
    }
  }

  Future<void> setMaximumInterval(int maxInterval) async {
    _hasLocalMutation = true;
    state = state.copyWith(maximumInterval: maxInterval);
    try {
      await ref
          .read(databaseProvider)
          .setSetting(_maxIntervalKey, maxInterval.toString());
    } catch (e) {
      debugPrint('Failed to save FSRS max interval: $e');
    }
  }

  Future<void> setCustomWeights(List<double> weights) async {
    _hasLocalMutation = true;
    state = state.copyWith(w: weights);
    try {
      await ref
          .read(databaseProvider)
          .setSetting(_customWeightsKey, FsrsParameters.encodeWeights(weights));
    } catch (e) {
      debugPrint('Failed to save FSRS custom weights: $e');
    }
  }

  Future<void> resetWeightsToDefault() async {
    _hasLocalMutation = true;
    state = state.copyWith(w: FsrsParameters.defaultWeights);
    try {
      await ref.read(databaseProvider).setSetting(_customWeightsKey, '');
    } catch (e) {
      debugPrint('Failed to reset FSRS weights: $e');
    }
  }

  Future<void> resetToDefaults() async {
    _hasLocalMutation = true;
    state = const FsrsParameters();
    final db = ref.read(databaseProvider);
    try {
      await db.setSetting(_retentionKey, '0.9');
      await db.setSetting(_maxIntervalKey, '36500');
      await db.setSetting(_customWeightsKey, '');
    } catch (e) {
      debugPrint('Failed to reset FSRS defaults: $e');
    }
  }
}
