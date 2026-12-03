import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Filesystem directory storage for Zero-Cloud Sync across desktop,
/// USB drives, SMB mounts, and Syncthing folders.
class DirectorySyncStorageAdapter {
  DirectorySyncStorageAdapter({
    required this.rootDir,
    required this.ownDeviceId,
  }) {
    _validateNodeId(ownDeviceId, 'ownDeviceId');
  }

  static final RegExp _nodeIdPattern = RegExp(r'^[a-zA-Z0-9_-]{1,64}$');

  /// Maximum bytes read per peer sync batch to prevent OOM on corrupted/huge files.
  static const int maxReadBatchBytes = 8 * 1024 * 1024;

  final Directory rootDir;
  final String ownDeviceId;

  static void _validateNodeId(String nodeId, String paramName) {
    if (!_nodeIdPattern.hasMatch(nodeId)) {
      throw ArgumentError.value(
        nodeId,
        paramName,
        'Node ID must match ^[a-zA-Z0-9_-]{1,64}\$',
      );
    }
  }

  Directory get _nodesDir => Directory(p.join(rootDir.path, 'nodes'));

  Directory _safeNodeDir(String nodeId) {
    _validateNodeId(nodeId, 'nodeId');
    final targetPath = p.join(_nodesDir.path, nodeId);
    final nodesCanonical = p.canonicalize(_nodesDir.path);
    final candidateCanonical = p.canonicalize(targetPath);
    if (!p.isWithin(nodesCanonical, candidateCanonical)) {
      throw ArgumentError.value(nodeId, 'nodeId', 'Path traversal rejected');
    }
    return Directory(targetPath);
  }

  Directory get _ownDir => _safeNodeDir(ownDeviceId);
  File get _ownFile => File(p.join(_ownDir.path, 'events.jsonl'));

  File _peerFile(String peerNodeId) =>
      File(p.join(_safeNodeDir(peerNodeId).path, 'events.jsonl'));

  Future<List<String>> listPeerNodeIds() async {
    if (!await _nodesDir.exists()) return [];

    final entities = await _nodesDir.list(followLinks: false).toList();
    final peerIds = <String>[];
    for (final entity in entities) {
      if (entity is Directory) {
        final nodeName = p.basename(entity.path);
        if (nodeName != ownDeviceId && _nodeIdPattern.hasMatch(nodeName)) {
          final file = _peerFile(nodeName);
          if (await file.exists()) {
            peerIds.add(nodeName);
          }
        }
      }
    }
    return peerIds;
  }

  Future<int> getPeerFileSize(String peerNodeId) async {
    final file = _peerFile(peerNodeId);
    if (!await file.exists()) return 0;
    return file.length();
  }

  Future<int?> readPeerEpochGen(String peerNodeId) async {
    final file = _peerFile(peerNodeId);
    if (!await file.exists()) return null;
    final raf = await file.open(mode: FileMode.read);
    try {
      final bytes = await raf.read(4096);
      final head = utf8.decode(bytes, allowMalformed: true);
      final newlineIdx = head.indexOf('\n');
      final firstLine = newlineIdx == -1 ? head : head.substring(0, newlineIdx);
      if (!RegExp(r'"type"\s*:\s*"epoch"').hasMatch(firstLine)) {
        return null;
      }
      final match = RegExp(r'"gen"\s*:\s*(\d+)').firstMatch(firstLine);
      return match != null ? int.tryParse(match.group(1)!) : null;
    } finally {
      await raf.close();
    }
  }

  Future<({List<String> lines, int newByteOffset})> readPeerEvents(
    String peerNodeId, {
    required int fromByteOffset,
  }) async {
    final file = _peerFile(peerNodeId);
    if (!await file.exists()) {
      return (lines: <String>[], newByteOffset: fromByteOffset);
    }

    final raf = await file.open(mode: FileMode.read);
    try {
      final totalLength = await raf.length();
      if (fromByteOffset >= totalLength) {
        return (lines: <String>[], newByteOffset: totalLength);
      }

      await raf.setPosition(fromByteOffset);
      final remainingBytes = totalLength - fromByteOffset;
      final bytesToRead = remainingBytes > maxReadBatchBytes
          ? maxReadBatchBytes
          : remainingBytes;
      final buffer = await raf.read(bytesToRead);

      // Find the last newline '\n' (0x0A) to prevent processing truncated tail lines
      int lastNewlineIdx = -1;
      for (int i = buffer.length - 1; i >= 0; i--) {
        if (buffer[i] == 10) {
          lastNewlineIdx = i;
          break;
        }
      }

      if (lastNewlineIdx == -1) {
        if (bytesToRead == maxReadBatchBytes &&
            remainingBytes > maxReadBatchBytes) {
          throw const FormatException(
            'Single sync event line exceeds maximum allowed batch size ($maxReadBatchBytes bytes)',
          );
        }
        // No complete line found yet; wait for future sync
        return (lines: <String>[], newByteOffset: fromByteOffset);
      }

      final validBytes = buffer.sublist(0, lastNewlineIdx);
      final text = utf8.decode(validBytes, allowMalformed: true);
      final rawLines = text.split('\n');

      final lines = rawLines
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();

      final newByteOffset = fromByteOffset + lastNewlineIdx + 1;
      return (lines: lines, newByteOffset: newByteOffset);
    } finally {
      await raf.close();
    }
  }

  Future<int> getOwnFileSize() async {
    if (!await _ownFile.exists()) return 0;
    return _ownFile.length();
  }

  Future<void> appendOwnEvent(String eventLine) =>
      appendOwnEvents(<String>[eventLine]);

  Future<void> appendOwnEvents(List<String> eventLines) async {
    if (eventLines.isEmpty) return;
    if (!await _ownDir.exists()) {
      await _ownDir.create(recursive: true);
    }

    final buffer = StringBuffer();
    for (final eventLine in eventLines) {
      buffer.write(eventLine);
      if (!eventLine.endsWith('\n')) {
        buffer.write('\n');
      }
    }
    final bytes = utf8.encode(buffer.toString());

    // Append in a single open/write/flush/close with short retry for file-lock contention on Windows
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        final raf = await _ownFile.open(mode: FileMode.append);
        try {
          await raf.writeFrom(bytes);
          await raf.flush();
        } finally {
          await raf.close();
        }
        return;
      } on FileSystemException {
        if (attempt == 2) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  Future<void> rewriteOwnFile(
    String epochHeaderLine, [
    List<String> eventLines = const [],
  ]) async {
    if (!await _ownDir.exists()) {
      await _ownDir.create(recursive: true);
    }

    final uniqueSuffix = DateTime.now().microsecondsSinceEpoch;
    final tmpFile = File(
      p.join(_ownDir.path, 'events.jsonl.$uniqueSuffix.tmp'),
    );
    final sink = tmpFile.openWrite();
    try {
      sink.writeln(epochHeaderLine.trim());
      for (final line in eventLines) {
        sink.writeln(line.trim());
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    // Crash-safe replacement: try atomic rename first (POSIX); on Windows where
    // renaming over an existing file can fail, swap via .bak without leaving a
    // zero-file window.
    final bakFile = File(
      p.join(_ownDir.path, 'events.jsonl.$uniqueSuffix.bak'),
    );
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        try {
          await tmpFile.rename(_ownFile.path);
          return;
        } on FileSystemException {
          final hadOwn = await _ownFile.exists();
          if (hadOwn) {
            await _ownFile.rename(bakFile.path);
          }
          try {
            await tmpFile.rename(_ownFile.path);
          } catch (_) {
            if (hadOwn && await bakFile.exists() && !await _ownFile.exists()) {
              await bakFile.rename(_ownFile.path);
            }
            rethrow;
          }
          if (await bakFile.exists()) {
            try {
              await bakFile.delete();
            } catch (_) {
              // Best-effort cleanup of backup file
            }
          }
          return;
        }
      } on FileSystemException {
        if (attempt == 2) {
          await tmpFile.copy(_ownFile.path);
          if (await tmpFile.exists()) await tmpFile.delete();
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }
}
