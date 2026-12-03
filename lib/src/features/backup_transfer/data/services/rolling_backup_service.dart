import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_provider.dart';
import 'backup_service.dart';

final rollingBackupServiceProvider = Provider<RollingBackupService>(
  (ref) => RollingBackupService(
    backupService: ref.watch(backupServiceProvider),
    db: ref.watch(databaseProvider),
  ),
);

class RollingBackupService {
  RollingBackupService({
    required this.backupService,
    required this.db,
    this.backupDir,
  });

  final BackupService backupService;
  final AppDatabase db;
  final Directory? backupDir;

  Future<File?>? _inFlight;

  static const String keyLastAutoBackup = 'last_auto_backup_timestamp';

  static String _fixedTimestamp(DateTime utc) {
    final y = utc.year.toString().padLeft(4, '0');
    final mo = utc.month.toString().padLeft(2, '0');
    final d = utc.day.toString().padLeft(2, '0');
    final h = utc.hour.toString().padLeft(2, '0');
    final mi = utc.minute.toString().padLeft(2, '0');
    final s = utc.second.toString().padLeft(2, '0');
    final ms = utc.millisecond.toString().padLeft(3, '0');
    return '$y-$mo-${d}T$h-$mi-$s.${ms}Z';
  }

  Future<Directory> _resolveDirectory() async {
    if (backupDir != null) {
      if (!await backupDir!.exists()) {
        await backupDir!.create(recursive: true);
      }
      return backupDir!;
    }
    final appDocDir = await getApplicationDocumentsDirectory();
    final autoBackupDir = Directory(p.join(appDocDir.path, 'backups', 'auto'));
    if (!await autoBackupDir.exists()) {
      await autoBackupDir.create(recursive: true);
    }
    return autoBackupDir;
  }

  Future<File?> checkAndPerformAutoBackup({
    int intervalHours = 5,
    int retentionCount = 8,
    DateTime? now,
  }) {
    final existing = _inFlight;
    if (existing != null) return existing;

    final future = _performAutoBackup(
      intervalHours: intervalHours,
      retentionCount: retentionCount,
      now: now,
    );
    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
    return future;
  }

  Future<File?> _performAutoBackup({
    required int intervalHours,
    required int retentionCount,
    DateTime? now,
  }) async {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    final lastBackupStr = await db.getSetting(keyLastAutoBackup);

    if (lastBackupStr != null && lastBackupStr.isNotEmpty) {
      final lastDate = DateTime.tryParse(lastBackupStr)?.toUtc();
      if (lastDate != null) {
        final diff = effectiveNow.difference(lastDate);
        if (!diff.isNegative && diff.inHours < intervalHours) {
          return null;
        }
      }
    }

    final dir = await _resolveDirectory();
    final dateStr = _fixedTimestamp(effectiveNow);
    final backupPath = p.join(dir.path, 'backup_$dateStr.json');
    final tmpFile = File('$backupPath.tmp');

    final payloadJson = await backupService.exportJsonPayload(
      now: effectiveNow,
    );
    await tmpFile.writeAsString(payloadJson, flush: true);
    final backupFile = await tmpFile.rename(backupPath);

    await db.setSetting(keyLastAutoBackup, effectiveNow.toIso8601String());

    await _enforceRetention(dir, retentionCount);

    return backupFile;
  }

  Future<void> _enforceRetention(Directory dir, int maxCount) async {
    final safeMaxCount = maxCount < 0 ? 0 : maxCount;
    final backups = await getAutoBackups(backupDir: dir);
    if (backups.length <= safeMaxCount) return;

    // backups is sorted newest to oldest. Oldest are at the end.
    final filesToDelete = backups.sublist(safeMaxCount);
    for (final file in filesToDelete) {
      try {
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
  }

  static Future<List<File>> getAutoBackups({Directory? backupDir}) async {
    Directory dir;
    if (backupDir != null) {
      dir = backupDir;
    } else {
      final appDocDir = await getApplicationDocumentsDirectory();
      dir = Directory(p.join(appDocDir.path, 'backups', 'auto'));
    }
    if (!await dir.exists()) return [];

    final files = await dir
        .list(followLinks: false)
        .where(
          (entity) =>
              entity is File &&
              p.basename(entity.path).startsWith('backup_') &&
              entity.path.endsWith('.json'),
        )
        .cast<File>()
        .toList();

    files.sort((a, b) => b.path.compareTo(a.path)); // Newest first
    return files;
  }

  Future<List<File>> listAutoBackups() async {
    final dir = await _resolveDirectory();
    return getAutoBackups(backupDir: dir);
  }
}
