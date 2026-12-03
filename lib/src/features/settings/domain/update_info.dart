class UpdateInfo {
  const UpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.hasUpdate,
    required this.releaseUrl,
    this.releaseNotes,
    this.publishedAt,
  });

  final String currentVersion;
  final String latestVersion;
  final bool hasUpdate;
  final String releaseUrl;
  final String? releaseNotes;
  final DateTime? publishedAt;

  static bool isRemoteNewer(String current, String remote) {
    try {
      final curr = _parseSemVer(current);
      final rem = _parseSemVer(remote);

      for (int i = 0; i < 3; i++) {
        if (rem.core[i] != curr.core[i]) {
          return rem.core[i] > curr.core[i];
        }
      }

      // SemVer 2.0.0 §11: a normal version has higher precedence than a pre-release
      if (curr.preRelease.isEmpty && rem.preRelease.isEmpty) return false;
      if (curr.preRelease.isNotEmpty && rem.preRelease.isEmpty) return true;
      if (curr.preRelease.isEmpty && rem.preRelease.isNotEmpty) return false;

      final minLen = curr.preRelease.length < rem.preRelease.length
          ? curr.preRelease.length
          : rem.preRelease.length;
      for (int i = 0; i < minLen; i++) {
        final cPart = curr.preRelease[i];
        final rPart = rem.preRelease[i];
        if (cPart == rPart) continue;
        final cInt = int.tryParse(cPart);
        final rInt = int.tryParse(rPart);
        if (cInt != null && rInt != null) return rInt > cInt;
        if (cInt != null) return true; // numeric < non-numeric
        if (rInt != null) return false;
        return rPart.compareTo(cPart) > 0;
      }
      return rem.preRelease.length > curr.preRelease.length;
    } catch (_) {
      return false;
    }
  }

  static ({List<int> core, List<String> preRelease}) _parseSemVer(
    String raw,
  ) {
    var s = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final buildIdx = s.indexOf('+');
    if (buildIdx != -1) s = s.substring(0, buildIdx);

    List<String> preRelease = const [];
    final preIdx = s.indexOf('-');
    if (preIdx != -1) {
      final preStr = s.substring(preIdx + 1);
      preRelease = preStr.isEmpty ? const [] : preStr.split('.');
      s = s.substring(0, preIdx);
    }

    final core = s.split('.').map(int.parse).toList();
    while (core.length < 3) {
      core.add(0);
    }
    return (core: core, preRelease: preRelease);
  }
}
