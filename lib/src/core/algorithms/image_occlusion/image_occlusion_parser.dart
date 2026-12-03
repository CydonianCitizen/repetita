import 'dart:convert';

import 'image_occlusion_box.dart';

/// Parsed data structure from an Image Occlusion card front.
class ImageOcclusionData {
  const ImageOcclusionData({
    required this.mediaReference,
    required this.activeBoxId,
    required this.boxes,
  });

  /// The media reference (e.g. `media://image.png` or `image.png`).
  final String mediaReference;

  /// The id of the box being tested on this particular card.
  final String activeBoxId;

  /// All occlusion boxes defined for the image.
  final List<ImageOcclusionBox> boxes;

  /// Resolves the currently active box, if found.
  ImageOcclusionBox? get activeBox =>
      boxes.where((b) => b.id == activeBoxId).firstOrNull;
}

/// Parser and serializer for Image Occlusion card definitions.
///
/// Syntax format: `{{io::<mediaRef>::<activeBoxId>::<base64OrJsonBoxes>}}`
class ImageOcclusionParser {
  const ImageOcclusionParser._();

  static ({String mediaRef, String activeBoxId, String rawPayload})? _extractRawParts(
    String text,
  ) {
    final start = text.indexOf('{{io::');
    if (start == -1) return null;
    final bodyStart = start + 6;
    final end = text.indexOf('}}', bodyStart);
    if (end == -1) return null;

    final firstSep = text.indexOf('::', bodyStart);
    if (firstSep == -1 || firstSep >= end) return null;
    final secondSep = text.indexOf('::', firstSep + 2);
    if (secondSep == -1 || secondSep >= end) return null;

    final mediaRef = text.substring(bodyStart, firstSep);
    final activeBoxId = text.substring(firstSep + 2, secondSep);
    final rawPayload = text.substring(secondSep + 2, end).trim();
    if (mediaRef.isEmpty || activeBoxId.isEmpty || rawPayload.isEmpty) {
      return null;
    }
    return (
      mediaRef: mediaRef,
      activeBoxId: activeBoxId,
      rawPayload: rawPayload,
    );
  }

  /// Checks if [text] conforms to an Image Occlusion card syntax in O(N) time.
  static bool isImageOcclusion(String text) {
    return _extractRawParts(text) != null;
  }

  /// Parses Image Occlusion data from [text], returning `null` if invalid.
  static ImageOcclusionData? parse(String text) {
    final parts = _extractRawParts(text);
    if (parts == null) return null;

    final mediaRef = parts.mediaRef;
    final activeBoxId = parts.activeBoxId;
    final rawPayload = parts.rawPayload;

    try {
      List<dynamic> list;
      if (rawPayload.startsWith('[')) {
        list = jsonDecode(rawPayload) as List<dynamic>;
      } else {
        final decoded = utf8.decode(base64Decode(rawPayload));
        list = jsonDecode(decoded) as List<dynamic>;
      }

      final boxes = list
          .whereType<Map<String, dynamic>>()
          .map((m) => ImageOcclusionBox.fromMap(m))
          .toList();

      return ImageOcclusionData(
        mediaReference: mediaRef,
        activeBoxId: activeBoxId,
        boxes: boxes,
      );
    } catch (_) {
      return null;
    }
  }

  /// Serializes Image Occlusion configuration into a card prompt string.
  static String encode({
    required String mediaReference,
    required String activeBoxId,
    required List<ImageOcclusionBox> boxes,
  }) {
    final jsonStr = jsonEncode(boxes.map((b) => b.toMap()).toList());
    final encoded = base64Encode(utf8.encode(jsonStr));
    return '{{io::$mediaReference::$activeBoxId::$encoded}}';
  }
}
