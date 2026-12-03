import 'dart:async';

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

/// Generic [Notifier] backed by a single key in `appSettings`.
class DbSettingNotifier<T> extends Notifier<T> {
  DbSettingNotifier({
    required this.key,
    required this.defaultValue,
    required this.decode,
    required this.encode,
    this.onChanged,
  });

  final String key;
  final T defaultValue;
  final T? Function(String raw) decode;
  final String Function(T value) encode;
  final FutureOr<void> Function(T value)? onChanged;

  bool _hasLocalMutation = false;

  @override
  T build() {
    _hasLocalMutation = false;
    loadDbSetting(ref, key, decode, (v) {
      if (_hasLocalMutation) return;
      state = v;
      onChanged?.call(v);
    });
    return defaultValue;
  }

  Future<void> setValue(T value) async {
    _hasLocalMutation = true;
    state = value;
    await onChanged?.call(value);
    await saveDbSetting(ref, key, encode(value));
  }
}

class BoolSettingNotifier extends DbSettingNotifier<bool> {
  BoolSettingNotifier(String key, {required super.defaultValue})
    : super(key: key, decode: (s) => s == 'true', encode: (v) => v.toString());

  Future<void> toggle() => setValue(!state);
}

class IntSettingNotifier extends DbSettingNotifier<int> {
  IntSettingNotifier(String key, {super.defaultValue = 0})
    : super(key: key, decode: int.tryParse, encode: (v) => v.toString());
}

class EnumSettingNotifier<T extends Enum> extends DbSettingNotifier<T> {
  EnumSettingNotifier(
    String key, {
    required super.defaultValue,
    required List<T> values,
    super.onChanged,
  }) : super(
         key: key,
         decode: (s) => decodeEnumByName(values, s),
         encode: (v) => v.name,
       );
}
