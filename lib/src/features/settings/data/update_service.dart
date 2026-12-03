import 'dart:convert';
import 'dart:io';

import '../domain/update_info.dart';

class UpdateCheckException implements Exception {
  const UpdateCheckException(this.message);
  final String message;

  @override
  String toString() => message;
}

typedef ReleaseDataFetcher = Future<String> Function(Uri uri);

/// Checks GitHub releases API for available app updates.
///
/// Intentional exception to the offline-first architecture: update checking
/// is user-initiated, non-blocking, and does not affect core functionality.
/// The app operates fully offline; this service provides optional version
/// awareness only.
class UpdateService {
  UpdateService({
    this.repoOwner = 'CydonianCitizen',
    this.repoName = 'Repetita',
    ReleaseDataFetcher? fetcher,
  }) : _fetcher = fetcher ?? _defaultFetcher;

  final String repoOwner;
  final String repoName;
  final ReleaseDataFetcher _fetcher;

  static const int _maxResponseBytes = 512 * 1024; // 512 KB

  static Future<String> _defaultFetcher(Uri uri) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 6);

    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, 'Repetita-App');
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github.v3+json',
      );

      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      if (response.statusCode == HttpStatus.notFound) {
        // No releases published yet on this repository
        // Path is /repos/<owner>/<repo>/releases/latest
        final segments = uri.pathSegments;
        final repoPath = segments.length >= 3 && segments[0] == 'repos'
            ? '${segments[1]}/${segments[2]}/releases'
            : '';
        return jsonEncode(<String, dynamic>{
          'tag_name': '',
          'html_url': 'https://github.com/$repoPath',
          'body': null,
          'published_at': null,
        });
      }
      if (response.statusCode == HttpStatus.forbidden) {
        throw const UpdateCheckException(
          'GitHub API rate limit reached. Please try again later.',
        );
      }
      if (response.statusCode != HttpStatus.ok) {
        throw UpdateCheckException(
          'GitHub returned status code ${response.statusCode}',
        );
      }

      final chunks = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 6))) {
        if (chunks.length + chunk.length > _maxResponseBytes) {
          throw const UpdateCheckException(
            'Release response exceeded maximum allowed size.',
          );
        }
        chunks.addAll(chunk);
      }
      return utf8.decode(chunks);
    } on SocketException catch (_) {
      throw const UpdateCheckException('Device appears to be offline.');
    } on HandshakeException catch (_) {
      throw const UpdateCheckException(
        'Secure connection could not be established.',
      );
    } on Exception catch (e) {
      if (e is UpdateCheckException) rethrow;
      throw UpdateCheckException('Failed to check for updates: $e');
    } finally {
      client.close();
    }
  }

  String _validatedReleaseUrl(dynamic rawUrl) {
    final fallback = 'https://github.com/$repoOwner/$repoName/releases';
    if (rawUrl is! String || rawUrl.isEmpty) return fallback;
    final parsed = Uri.tryParse(rawUrl);
    if (parsed == null ||
        parsed.scheme != 'https' ||
        parsed.host != 'github.com' ||
        !parsed.path.toLowerCase().startsWith(
          '/${repoOwner.toLowerCase()}/${repoName.toLowerCase()}/',
        )) {
      return fallback;
    }
    return parsed.toString();
  }

  Future<UpdateInfo> checkForUpdates({required String currentVersion}) async {
    final uri = Uri.https(
      'api.github.com',
      '/repos/$repoOwner/$repoName/releases/latest',
    );

    final String rawJson;
    try {
      rawJson = await _fetcher(uri);
    } on UpdateCheckException {
      rethrow;
    } catch (e) {
      throw UpdateCheckException('Failed to check for updates: $e');
    }

    final Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected JSON object in release response');
      }
      data = decoded;
    } catch (e) {
      throw UpdateCheckException('Malformed release payload from server: $e');
    }

    final rawTag = data['tag_name'];
    if (rawTag != null && rawTag is! String) {
      throw const UpdateCheckException(
        'Malformed release payload: invalid tag_name type',
      );
    }
    final tagName = (rawTag as String?) ?? '';
    final releaseUrl = _validatedReleaseUrl(data['html_url']);
    final releaseNotes = data['body'] is String ? data['body'] as String : null;
    final publishedStr = data['published_at'] is String
        ? data['published_at'] as String
        : null;
    final publishedAt = publishedStr != null
        ? DateTime.tryParse(publishedStr)
        : null;

    final effectiveLatest = tagName.isEmpty ? currentVersion : tagName;
    final hasUpdate =
        tagName.isNotEmpty && UpdateInfo.isRemoteNewer(currentVersion, tagName);

    return UpdateInfo(
      currentVersion: currentVersion,
      latestVersion: effectiveLatest,
      hasUpdate: hasUpdate,
      releaseUrl: releaseUrl,
      releaseNotes: releaseNotes,
      publishedAt: publishedAt,
    );
  }
}
