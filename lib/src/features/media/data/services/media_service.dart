import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_provider.dart';
import '../media_dao.dart';

final mediaServiceProvider = Provider<MediaService>(
  (ref) => MediaService(mediaDao: ref.watch(mediaDaoProvider)),
);

class MediaService {
  MediaService({required this.mediaDao, this.mediaDirectory});

  static final RegExp _windowsReservedNames = RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$',
    caseSensitive: false,
  );
  static final RegExp _illegalFileNameChars = RegExp(r'[<>:"/\\|?*\x00-\x1F]');

  final MediaDao mediaDao;
  Directory? mediaDirectory;
  bool _directoryPluginUnavailable = false;

  bool get isDirectoryResolved =>
      mediaDirectory != null || _directoryPluginUnavailable;

  /// Validates and returns a safe single-segment filename from [mediaReference].
  /// Throws [ArgumentError] on path traversal, absolute paths, or illegal characters.
  static String sanitizeMediaReference(String mediaReference) {
    final cleanName = mediaReference.startsWith('media://')
        ? mediaReference.substring('media://'.length)
        : mediaReference;

    if (cleanName.isEmpty ||
        cleanName == '.' ||
        cleanName == '..' ||
        cleanName.contains('/') ||
        cleanName.contains(r'\') ||
        cleanName.contains('..') ||
        _illegalFileNameChars.hasMatch(cleanName) ||
        _windowsReservedNames.hasMatch(cleanName) ||
        p.basename(cleanName) != cleanName) {
      throw ArgumentError.value(
        mediaReference,
        'mediaReference',
        'Invalid or unsafe media filename',
      );
    }
    return cleanName;
  }

  Future<Directory> getMediaDirectory() async {
    if (mediaDirectory != null) {
      if (!mediaDirectory!.existsSync()) {
        await mediaDirectory!.create(recursive: true);
      }
      return mediaDirectory!;
    }
    final appDocDir = await getApplicationDocumentsDirectory();
    final mediaDir = Directory(p.join(appDocDir.path, 'media'));
    if (!mediaDir.existsSync()) {
      await mediaDir.create(recursive: true);
    }
    mediaDirectory = mediaDir;
    return mediaDir;
  }

  /// Calculates SHA-256 checksum string for given [bytes].
  String computeChecksum(List<int> bytes) {
    return sha256.convert(bytes).toString();
  }

  /// Saves image bytes to disk with SHA-256 deduplication.
  ///
  /// Returns the saved [MediaData] entity.
  Future<MediaData> saveImageBytes(
    Uint8List bytes, {
    required String originalFileName,
  }) => _saveMediaBytes(
    bytes,
    originalFileName: originalFileName,
    defaultExtension: '.png',
  );

  /// Saves audio bytes to disk with SHA-256 deduplication.
  ///
  /// Returns the saved [MediaData] entity.
  Future<MediaData> saveAudioBytes(
    Uint8List bytes, {
    required String originalFileName,
  }) => _saveMediaBytes(
    bytes,
    originalFileName: originalFileName,
    defaultExtension: '.m4a',
  );

  static const Set<String> _allowedExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.bmp',
    '.m4a',
    '.mp3',
    '.wav',
    '.ogg',
    '.aac',
    '.opus',
    '.flac',
  };

  Future<MediaData> _saveMediaBytes(
    Uint8List bytes, {
    required String originalFileName,
    required String defaultExtension,
  }) async {
    final checksum = computeChecksum(bytes);

    final existing = await mediaDao.getMediaByChecksum(checksum);
    if (existing != null) {
      final existingFile = getMediaFile(existing.fileName);
      if (existingFile.existsSync()) {
        return existing;
      }
    }

    final ext = p.extension(originalFileName).toLowerCase();
    final sanitizedExt = _allowedExtensions.contains(ext)
        ? ext
        : defaultExtension;
    final fileName = '${checksum.substring(0, 16)}$sanitizedExt';

    await getMediaDirectory();
    final targetFile = getMediaFile(fileName);
    await targetFile.writeAsBytes(bytes);

    final mediaId = await mediaDao.insertMedia(
      MediaCompanion.insert(
        fileName: fileName,
        checksum: checksum,
        sizeBytes: bytes.length,
      ),
    );

    return (await mediaDao.getMediaById(mediaId))!;
  }

  /// Resolves a file reference (e.g. "image.png" or "media://image.png") to a local File
  /// strictly confined within [mediaDirectory]. Throws [ArgumentError] on path traversal.
  File getMediaFile(String mediaReference) {
    final cleanName = sanitizeMediaReference(mediaReference);

    if (mediaDirectory != null) {
      final baseCanonical = p.canonicalize(mediaDirectory!.path);
      final targetCanonical = p.canonicalize(p.join(baseCanonical, cleanName));
      if (!p.isWithin(baseCanonical, targetCanonical)) {
        throw ArgumentError.value(
          mediaReference,
          'mediaReference',
          'Media path escapes media directory',
        );
      }
      return File(targetCanonical);
    }
    // Never resolve against CWD or arbitrary paths when mediaDirectory is uninitialized.
    return File(
      p.join(Directory.systemTemp.path, 'repetita_media_uninit', cleanName),
    );
  }

  /// Ensures [mediaDirectory] is initialized before resolving [mediaReference].
  Future<File> getMediaFileAsync(String mediaReference) async {
    if (mediaDirectory == null && !_directoryPluginUnavailable) {
      try {
        final appDocDir = await getApplicationDocumentsDirectory();
        mediaDirectory = Directory(p.join(appDocDir.path, 'media'));
      } catch (_) {
        _directoryPluginUnavailable = true;
      }
    }
    return getMediaFile(mediaReference);
  }

  /// Deletes a media file and database entry.
  Future<void> deleteMedia(int id) async {
    final media = await mediaDao.getMediaById(id);
    if (media != null) {
      final file = await getMediaFileAsync(media.fileName);
      if (await file.exists()) {
        await file.delete();
      }
      await mediaDao.deleteMedia(id);
    }
  }
}
