import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/generated/app_localizations.dart';
import '../../../core/services/file_picker_service.dart';
import '../../../core/sync/sync_provider.dart';
import '../../settings/presentation/widgets/section_header.dart';
import '../../settings/presentation/widgets/settings_card.dart';

class SyncSettingsScreen extends ConsumerWidget {
  const SyncSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final dirPathAsync = ref.watch(syncDirectoryPathProvider);
    final syncState = ref.watch(syncStateProvider);

    final dirPath = dirPathAsync.asData?.value;
    final isConfigured = dirPath != null && dirPath.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: Text(l10n?.syncTitle ?? 'Zero-Cloud Sync')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          children: [
            SectionHeader(title: l10n?.syncFolderSection ?? 'SYNC FOLDER'),
            SettingsCard(
              children: [
                ListTile(
                  leading: Icon(
                    Icons.folder_outlined,
                    color: colorScheme.primary,
                  ),
                  title: Text(
                    isConfigured
                        ? dirPath
                        : (l10n?.syncNoFolder ?? 'No folder configured'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: isConfigured
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                  subtitle: Text(
                    dirPathAsync.hasError
                        ? 'Error: ${dirPathAsync.error}'
                        : isConfigured
                        ? (l10n?.syncFolderActive ??
                              'Shared folder active for data exchange')
                        : (l10n?.syncFolderSubtitle ??
                              'Select a Syncthing, USB, or shared folder'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: dirPathAsync.hasError
                          ? colorScheme.error
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      FilledButton.icon(
                        key: const Key('sync_select_folder_button'),
                        icon: const Icon(Icons.folder_open_rounded, size: 18),
                        label: Text(
                          isConfigured
                              ? (l10n?.syncChangeFolder ?? 'Change folder')
                              : (l10n?.syncSelectFolder ?? 'Choose folder'),
                        ),
                        onPressed: () async {
                          final picker = ref.read(filePickerServiceProvider);
                          final path = await picker.pickDirectory(
                            dialogTitle:
                                l10n?.syncSelectFolderTitle ??
                                'Select folder for Zero-Cloud Sync',
                          );
                          if (!context.mounted) return;
                          if (path != null) {
                            await ref
                                .read(syncDirectoryPathProvider.notifier)
                                .setDirectory(path);
                          }
                        },
                      ),
                      if (isConfigured) ...[
                        const SizedBox(width: 8),
                        OutlinedButton(
                          key: const Key('sync_remove_folder_button'),
                          child: Text(l10n?.syncRemoveFolder ?? 'Remove'),
                          onPressed: () async {
                            await ref
                                .read(syncDirectoryPathProvider.notifier)
                                .setDirectory(null);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                l10n?.syncInfoText ??
                    'Works with Syncthing, USB drives, Nextcloud, WebDAV, or network folders (SMB). '
                        'Each device writes exclusively to its own mailbox; zero servers and zero database locks.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 24),
            if (isConfigured) ...[
              SectionHeader(title: l10n?.syncStatusSection ?? 'SYNC STATUS'),
              SettingsCard(
                children: [
                  ListTile(
                    leading: Icon(
                      syncState.isSyncing
                          ? Icons.sync
                          : (syncState.lastError != null
                                ? Icons.error_outline_rounded
                                : Icons.check_circle_outline_rounded),
                      color: syncState.lastError != null
                          ? colorScheme.error
                          : colorScheme.primary,
                    ),
                    title: Text(
                      syncState.isSyncing
                          ? (l10n?.syncInProgress ?? 'Syncing...')
                          : (syncState.lastSyncAt != null
                                ? (l10n?.syncLastSync(
                                        _formatDate(syncState.lastSyncAt!),
                                      ) ??
                                      'Last sync: ${_formatDate(syncState.lastSyncAt!)}')
                                : (l10n?.syncNeverSynced ?? 'Never synced')),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      syncState.lastError ??
                          (l10n?.syncEventsPulled(syncState.lastPulledCount) ??
                              'Events pulled: ${syncState.lastPulledCount}'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: syncState.lastError != null
                            ? colorScheme.error
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        key: const Key('sync_now_button'),
                        icon: syncState.isSyncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.sync_rounded),
                        label: Text(
                          syncState.isSyncing
                              ? (l10n?.syncInProgress ?? 'Syncing...')
                              : (l10n?.syncNowButton ?? 'Sync now'),
                        ),
                        onPressed: syncState.isSyncing
                            ? null
                            : () async {
                                final summary = await ref
                                    .read(syncStateProvider.notifier)
                                    .triggerSync();
                                if (context.mounted && summary != null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        summary.success
                                            ? (l10n?.syncCompleteSnackbar(
                                                    summary.eventsPulled,
                                                  ) ??
                                                  'Sync complete: ${summary.eventsPulled} events incorporated.')
                                            : (l10n?.syncErrorSnackbar(
                                                    summary.errorMessage ?? '',
                                                  ) ??
                                                  'Sync error: ${summary.errorMessage}'),
                                      ),
                                    ),
                                  );
                                }
                              },
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _padTwo(int n) => n.toString().padLeft(2, '0');

  static String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    return '${_padTwo(local.day)}/${_padTwo(local.month)}/${local.year} ${_padTwo(local.hour)}:${_padTwo(local.minute)}:${_padTwo(local.second)}';
  }
}
