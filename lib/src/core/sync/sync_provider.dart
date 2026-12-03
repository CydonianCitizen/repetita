import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database_provider.dart';
import 'directory_sync_storage_adapter.dart';
import 'file_based_sync_service.dart';

class SyncUIState {
  const SyncUIState({
    this.isSyncing = false,
    this.lastSyncAt,
    this.lastError,
    this.lastPulledCount = 0,
  });

  final bool isSyncing;
  final DateTime? lastSyncAt;
  final String? lastError;
  final int lastPulledCount;

  SyncUIState copyWith({
    bool? isSyncing,
    DateTime? lastSyncAt,
    String? lastError,
    int? lastPulledCount,
  }) {
    return SyncUIState(
      isSyncing: isSyncing ?? this.isSyncing,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastError: lastError,
      lastPulledCount: lastPulledCount ?? this.lastPulledCount,
    );
  }
}

final syncDirectoryPathProvider =
    NotifierProvider<SyncDirectoryNotifier, AsyncValue<String?>>(
      SyncDirectoryNotifier.new,
    );

class SyncDirectoryNotifier extends Notifier<AsyncValue<String?>> {
  bool _hasLocalMutation = false;

  @override
  AsyncValue<String?> build() {
    _hasLocalMutation = false;
    _load();
    return const AsyncValue.loading();
  }

  Future<void> _load() async {
    try {
      final db = ref.read(databaseProvider);
      final path = await db.getSetting('sync_directory_path');
      if (!ref.mounted || _hasLocalMutation) return;
      state = AsyncValue.data((path == null || path.isEmpty) ? null : path);
    } catch (e, st) {
      if (ref.mounted && !_hasLocalMutation) {
        state = AsyncValue.error(e, st);
      }
    }
  }

  Future<void> setDirectory(String? path) async {
    _hasLocalMutation = true;
    final db = ref.read(databaseProvider);
    if (path == null || path.isEmpty) {
      await db.setSetting('sync_directory_path', '');
      if (!ref.mounted) return;
      state = const AsyncValue.data(null);
    } else {
      await db.setSetting('sync_directory_path', path);
      if (!ref.mounted) return;
      state = AsyncValue.data(path);
    }
  }
}

final syncServiceProvider = FutureProvider<FileBasedSyncService?>((ref) async {
  final dirPathAsync = ref.watch(syncDirectoryPathProvider);
  final dirPath = dirPathAsync.asData?.value;
  if (dirPath == null || dirPath.isEmpty) return null;

  final db = ref.watch(databaseProvider);
  final deviceId = await db.getOrCreateDeviceId();

  final adapter = DirectorySyncStorageAdapter(
    rootDir: Directory(dirPath),
    ownDeviceId: deviceId,
  );

  return FileBasedSyncService(
    db: db,
    storage: adapter,
    localDeviceId: deviceId,
  );
});

final syncStateProvider = NotifierProvider<SyncStateNotifier, SyncUIState>(
  SyncStateNotifier.new,
);

class SyncStateNotifier extends Notifier<SyncUIState> {
  @override
  SyncUIState build() => const SyncUIState();

  Future<SyncSummary?> triggerSync() async {
    if (state.isSyncing) return null;
    state = state.copyWith(isSyncing: true, lastError: null);

    try {
      final service = await ref.read(syncServiceProvider.future);
      if (!ref.mounted) return null;
      if (service == null) {
        state = state.copyWith(isSyncing: false);
        return null;
      }

      final summary = await service.sync();
      if (!ref.mounted) return summary;
      if (summary.success) {
        state = state.copyWith(
          isSyncing: false,
          lastSyncAt: DateTime.now().toUtc(),
          lastPulledCount: summary.eventsPulled,
          lastError: null,
        );
      } else {
        state = state.copyWith(
          isSyncing: false,
          lastError: summary.errorMessage,
        );
      }
      return summary;
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(isSyncing: false, lastError: e.toString());
      }
      return null;
    }
  }
}
