import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database_provider.dart';

/// Loads a setting from `appSettings`, applies [decode] and [apply] while mounted,
/// and logs failures instead of crashing UI startup.
Future<void> loadDbSetting<T>(
  Ref ref,
  String key,
  T? Function(String raw) decode,
  void Function(T value) apply,
) async {
  try {
    final saved = await ref.read(databaseProvider).getSetting(key);
    if (saved == null || !ref.mounted) return;
    final parsed = decode(saved);
    if (parsed != null) apply(parsed);
  } catch (e) {
    debugPrint('Failed to load setting "$key": $e');
  }
}

/// Persists [value] under [key] in `appSettings`, logging failures safely.
Future<void> saveDbSetting(Ref ref, String key, String value) async {
  try {
    await ref.read(databaseProvider).setSetting(key, value);
  } catch (e) {
    debugPrint('Failed to save setting "$key": $e');
  }
}

/// Matches an enum value by `.name`, returning `null` if unknown.
T? decodeEnumByName<T extends Enum>(List<T> values, String raw) {
  for (final v in values) {
    if (v.name == raw) return v;
  }
  return null;
}
