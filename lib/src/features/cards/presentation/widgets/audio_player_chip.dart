import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/data/services/audio_playback_service.dart';
import '../../../media/data/services/media_service.dart';

class AudioPlayerChip extends ConsumerStatefulWidget {
  const AudioPlayerChip({super.key, required this.audioReference, this.label});

  final String audioReference;
  final String? label;

  @override
  ConsumerState<AudioPlayerChip> createState() => _AudioPlayerChipState();
}

class _AudioPlayerChipState extends ConsumerState<AudioPlayerChip> {
  @override
  void initState() {
    super.initState();
    final mediaService = ref.read(mediaServiceProvider);
    if (!mediaService.isDirectoryResolved) {
      mediaService
          .getMediaFileAsync(widget.audioReference)
          .then((_) {
            if (mounted) setState(() {});
          })
          .catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final mediaService = ref.watch(mediaServiceProvider);
    final audioFile = mediaService.getMediaFile(widget.audioReference);
    final playbackService = ref.watch(audioPlaybackServiceProvider);

    final cleanName = widget.audioReference.startsWith('media://')
        ? widget.audioReference.substring('media://'.length)
        : widget.audioReference;

    final displayName = widget.label ?? cleanName;

    return StreamBuilder<PlayerState>(
      stream: playbackService.onPlayerStateChanged,
      builder: (context, snapshot) {
        final isPlaying =
            snapshot.data == PlayerState.playing &&
            playbackService.currentSource == audioFile.path;

        final theme = Theme.of(context);
        final colorScheme = theme.colorScheme;

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: ActionChip(
            avatar: Icon(
              isPlaying ? Icons.stop_rounded : Icons.volume_up_rounded,
              size: 18,
              color: isPlaying ? colorScheme.error : colorScheme.primary,
            ),
            label: Text(
              displayName,
              style: TextStyle(
                fontWeight: isPlaying ? FontWeight.bold : FontWeight.normal,
                color: isPlaying
                    ? colorScheme.error
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            backgroundColor: isPlaying
                ? colorScheme.errorContainer.withValues(alpha: 0.3)
                : colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            side: BorderSide(
              color: isPlaying
                  ? colorScheme.error
                  : colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
            onPressed: () async {
              try {
                if (isPlaying) {
                  await playbackService.stop();
                } else {
                  final resolvedFile = mediaService.isDirectoryResolved
                      ? audioFile
                      : await mediaService
                            .getMediaFileAsync(widget.audioReference)
                            .timeout(
                              const Duration(milliseconds: 50),
                              onTimeout: () => audioFile,
                            );
                  if (resolvedFile.existsSync()) {
                    await playbackService.playFile(resolvedFile);
                  } else if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Audio file not found: $cleanName'),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                }
              } catch (e) {
                debugPrint('Audio playback error: $e');
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Audio playback failed: $cleanName'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              }
            },
          ),
        );
      },
    );
  }
}
