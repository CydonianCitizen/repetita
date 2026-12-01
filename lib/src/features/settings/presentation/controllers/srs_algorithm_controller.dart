import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/db_setting_helper.dart';
import '../../domain/srs_algorithm.dart';

part 'srs_algorithm_controller.g.dart';

@Riverpod(keepAlive: true)
class SrsAlgorithmController extends _$SrsAlgorithmController {
  static const _key = 'app_srs_algorithm';

  @override
  SrsAlgorithm build() {
    loadDbSetting(
      ref,
      _key,
      (s) => decodeEnumByName(SrsAlgorithm.values, s),
      (v) => state = v,
    );
    return SrsAlgorithm.fsrs;
  }

  Future<void> setAlgorithm(SrsAlgorithm algorithm) async {
    state = algorithm;
    await saveDbSetting(ref, _key, algorithm.name);
  }
}
