import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final audioPlaybackServiceProvider = Provider<AudioPlaybackService>((ref) {
  final service = AudioPlaybackService();
  ref.onDispose(service.dispose);
  return service;
});

class AudioPlaybackService {
  AudioPlaybackService({AudioPlayer? player})
    : _player = player ?? AudioPlayer() {
    _completeSub = _player.onPlayerComplete.listen((_) {
      _currentSource = null;
    });
  }

  final AudioPlayer _player;
  StreamSubscription<void>? _completeSub;
  String? _currentSource;
  int _playGeneration = 0;

  String? get currentSource => _currentSource;
  Stream<PlayerState> get onPlayerStateChanged => _player.onPlayerStateChanged;

  Future<void> playFile(File file) async {
    if (!await file.exists()) return;
    final gen = ++_playGeneration;
    try {
      await _player.stop();
      if (gen != _playGeneration) return;
      _currentSource = file.path;
      await _player.play(DeviceFileSource(file.path));
    } on PlatformException {
      if (gen == _playGeneration) _currentSource = null;
    } on MissingPluginException {
      if (gen == _playGeneration) _currentSource = null;
    }
  }

  Future<void> stop() async {
    _playGeneration++;
    _currentSource = null;
    try {
      await _player.stop();
    } on PlatformException {
      // Ignore platform stop errors
    } on MissingPluginException {
      // Ignore missing plugin in tests
    }
  }

  Future<void> pause() async {
    try {
      await _player.pause();
    } on PlatformException {
      // Ignore platform pause errors
    } on MissingPluginException {
      // Ignore missing plugin in tests
    }
  }

  void dispose() {
    _playGeneration++;
    _currentSource = null;
    unawaited(_completeSub?.cancel());
    unawaited(_player.dispose());
  }
}
