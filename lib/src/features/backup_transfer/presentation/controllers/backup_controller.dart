import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/file_picker_service.dart';
import '../../data/services/anki_export_service.dart';
import '../../data/services/anki_package_service.dart';
import '../../data/services/backup_service.dart';
import '../../domain/models/anki_models.dart';
import '../../domain/models/backup_payload.dart';

part 'backup_controller.g.dart';

@riverpod
class BackupController extends _$BackupController {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<String> exportJson() async {
    state = const AsyncLoading();
    try {
      final service = ref.read(backupServiceProvider);
      final result = await service.exportJsonPayload();
      state = const AsyncData(null);
      return result;
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<void> importJson(
    String jsonString, {
    bool replaceExisting = true,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final service = ref.read(backupServiceProvider);
      await service.importJsonPayload(
        jsonString,
        replaceExisting: replaceExisting,
      );
    });
    if (state.hasError) {
      Error.throwWithStackTrace(
        state.error!,
        state.stackTrace ?? StackTrace.current,
      );
    }
  }

  Future<String> exportCsv({int? deckId}) async {
    state = const AsyncLoading();
    try {
      final service = ref.read(backupServiceProvider);
      final result = await service.exportCardsToCsv(deckId: deckId);
      state = const AsyncData(null);
      return result;
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<CsvImportResult> importCsv(
    String csvString, {
    required int targetDeckId,
  }) async {
    state = const AsyncLoading();
    try {
      final service = ref.read(backupServiceProvider);
      final result = await service.importCardsFromCsv(
        csvString,
        targetDeckId: targetDeckId,
      );
      state = const AsyncData(null);
      return result;
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<AnkiImportResult> importAnkiPackage(
    List<int> bytes, {
    int? targetDeckId,
  }) async {
    state = const AsyncLoading();
    try {
      final service = ref.read(ankiPackageServiceProvider);
      final result = await service.importApkgBytes(
        bytes,
        targetDeckId: targetDeckId,
      );
      state = const AsyncData(null);
      return result;
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<AnkiImportResult?> pickAndImportAnkiPackage({
    int? targetDeckId,
  }) async {
    final picker = ref.read(filePickerServiceProvider);
    final file = await picker.pickFile(allowedExtensions: ['apkg']);
    if (file == null) return null;
    state = const AsyncLoading();
    try {
      final bytes = await file.readBytes();
      return await importAnkiPackage(bytes, targetDeckId: targetDeckId);
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<List<int>> exportAnki({
    int? deckId,
    bool includeRevlog = false,
  }) async {
    state = const AsyncLoading();
    try {
      final service = ref.read(ankiExportServiceProvider);
      final result = deckId != null
          ? await service.exportDeckToApkg(deckId, includeRevlog: includeRevlog)
          : await service.exportAllToApkg(includeRevlog: includeRevlog);
      state = const AsyncData(null);
      return result;
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<String?> exportAnkiToFile({
    int? deckId,
    String? deckName,
    bool includeRevlog = false,
  }) async {
    final bytes = await exportAnki(
      deckId: deckId,
      includeRevlog: includeRevlog,
    );
    final picker = ref.read(filePickerServiceProvider);
    final dateStr = DateTime.now().toIso8601String().split('T').first;
    final cleanName = deckName != null
        ? 'repetita_${deckName.replaceAll(RegExp(r'[^\w]+'), '_')}'
        : 'repetita_collection';
    return picker.saveFile(
      dialogTitle: 'Save Anki Package (.apkg)',
      fileName: '${cleanName}_$dateStr.apkg',
      bytes: Uint8List.fromList(bytes),
    );
  }
}
