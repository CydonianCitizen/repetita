import 'package:flutter/material.dart';

import '../../../../core/algorithms/cloze/cloze_parser.dart';
import '../../../../core/database/app_database.dart' show Tag;
import '../../../../core/database/app_database.dart' as db show Card;
import '../../../../core/l10n/generated/app_localizations.dart';
import '../../../../core/theme/card_state_colors.dart';
import '../../domain/card_extensions.dart';
import '../dialogs/card_info_dialog.dart';
import 'card_flag_color.dart';

class DeckCardTile extends StatelessWidget {
  const DeckCardTile({
    super.key,
    required this.card,
    this.tags = const [],
    required this.now,
    required this.onEdit,
    required this.onDelete,
    required this.onToggleSuspend,
    required this.onToggleBury,
    required this.onSetDueDate,
    required this.onResetProgress,
    required this.onDuplicate,
    required this.onSetFlag,
  });

  final db.Card card;
  final List<Tag> tags;
  final DateTime now;
  final VoidCallback onEdit;
  final Future<void> Function() onDelete;
  final Future<void> Function() onToggleSuspend;
  final Future<void> Function() onToggleBury;
  final Future<void> Function(DateTime newDue) onSetDueDate;
  final Future<void> Function() onResetProgress;
  final Future<void> Function() onDuplicate;
  final Future<void> Function(int flag) onSetFlag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return Dismissible(
      key: ValueKey('dismiss_${card.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: scheme.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Icon(Icons.delete, color: scheme.onError),
      ),
      confirmDismiss: (direction) async {
        return await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(l10n?.delete ?? 'Delete'),
                content: Text(
                  l10n?.deleteCardConfirmation ??
                      'Are you sure you want to delete this card?',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: Text(l10n?.cancel ?? 'Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: Text(l10n?.delete ?? 'Delete'),
                  ),
                ],
              ),
            ) ??
            false;
      },
      onDismissed: (_) async => await onDelete(),
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onEdit,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        card.isCloze
                            ? ClozeParser.renderClozePrompt(
                                card.front,
                                activeIndex: card.activeClozeIndex,
                              )
                            : card.front,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (card.isCloze)
                          _BadgeChip(
                            label:
                                l10n?.clozeBadge(card.activeClozeIndex) ??
                                'Cloze c${card.activeClozeIndex}',
                            backgroundColor: scheme.primaryContainer.withValues(
                              alpha: 0.8,
                            ),
                            foregroundColor: scheme.onPrimaryContainer,
                          ),
                        if (card.isSuspended)
                          _BadgeChip(
                            label: l10n?.suspendedBadge ?? 'Suspended',
                            backgroundColor: scheme.errorContainer,
                            foregroundColor: scheme.onErrorContainer,
                          ),
                        if (card.isBuried(now))
                          _BadgeChip(
                            label: l10n?.buriedBadge ?? 'Buried',
                            backgroundColor: scheme.tertiaryContainer,
                            foregroundColor: scheme.onTertiaryContainer,
                          ),
                        if (card.flag > 0)
                          Icon(
                            Icons.flag_rounded,
                            size: 16,
                            color: getCardFlagColor(card.flag),
                          ),
                        _BadgeChip(
                          label: cardStateName(card.state, l10n),
                          backgroundColor: scheme
                              .cardStateColor(card.state)
                              .withValues(alpha: 0.15),
                          foregroundColor: scheme.cardStateColor(card.state),
                        ),
                      ],
                    ),
                    PopupMenuButton<String>(
                      icon: Icon(
                        Icons.more_vert,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                      onSelected: (value) async {
                        if (value == 'info') {
                          if (!context.mounted) return;
                          await showDialog<void>(
                            context: context,
                            builder: (ctx) => CardInfoDialog(card: card),
                          );
                          return;
                        }
                        if (value == 'edit') onEdit();
                        if (value == 'setDueDate') {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: card.due,
                            firstDate: now.subtract(const Duration(days: 365)),
                            lastDate: now.add(const Duration(days: 3650)),
                          );
                          if (picked != null) {
                            await onSetDueDate(picked);
                          }
                        }
                        if (value == 'resetProgress') {
                          if (!context.mounted) return;
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(
                                l10n?.resetProgress ?? 'Reset Progress',
                              ),
                              content: Text(
                                l10n?.resetProgressConfirmation ??
                                    'Are you sure you want to reset this card\'s SRS progress? It will become a new card, but review logs are kept.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(false),
                                  child: Text(l10n?.cancel ?? 'Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.of(ctx).pop(true),
                                  child: Text(l10n?.resetProgress ?? 'Reset'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) {
                            await onResetProgress();
                          }
                        }

                        if (value == 'duplicate') await onDuplicate();
                        if (value == 'flag') {
                          if (!context.mounted) return;
                          final chosen = await showDialog<int>(
                            context: context,
                            builder: (ctx) => SimpleDialog(
                              title: Text(l10n?.flag ?? 'Flag'),
                              children: [
                                for (final flagId in [0, ...cardFlagIds])
                                  SimpleDialogOption(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(flagId),
                                    child: Row(
                                      children: [
                                        Icon(
                                          flagId == 0
                                              ? Icons.outlined_flag
                                              : Icons.flag,
                                          size: 20,
                                          color: flagId == 0
                                              ? null
                                              : getCardFlagColor(flagId),
                                        ),
                                        const SizedBox(width: 12),
                                        Text(getCardFlagLabel(flagId, l10n)),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          );
                          if (chosen != null) {
                            await onSetFlag(chosen);
                          }
                        }
                        if (value == 'suspend') await onToggleSuspend();
                        if (value == 'bury') await onToggleBury();
                        if (value == 'delete') await onDelete();
                      },
                      itemBuilder: (context) {
                        final itemL10n = AppLocalizations.of(context);
                        final isBuried = card.isBuried(now);
                        return [
                          PopupMenuItem(
                            value: 'info',
                            child: Row(
                              children: [
                                const Icon(Icons.analytics_outlined, size: 18),
                                const SizedBox(width: 8),
                                Text(itemL10n?.cardInfoTitle ?? 'Card Info'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'edit',
                            child: Row(
                              children: [
                                const Icon(Icons.edit_outlined, size: 18),
                                const SizedBox(width: 8),
                                Text(itemL10n?.edit ?? 'Edit'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'setDueDate',
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(itemL10n?.setDueDate ?? 'Set Due Date'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'resetProgress',
                            child: Row(
                              children: [
                                const Icon(Icons.restart_alt_rounded, size: 18),
                                const SizedBox(width: 8),
                                Text(
                                  itemL10n?.resetProgress ?? 'Reset Progress',
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'duplicate',
                            child: Row(
                              children: [
                                const Icon(Icons.copy_rounded, size: 18),
                                const SizedBox(width: 8),
                                Text(
                                  itemL10n?.duplicateCard ?? 'Duplicate Card',
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'flag',
                            child: Row(
                              children: [
                                Icon(
                                  card.flag > 0
                                      ? Icons.flag
                                      : Icons.outlined_flag,
                                  size: 18,
                                  color: card.flag > 0
                                      ? getCardFlagColor(card.flag)
                                      : null,
                                ),
                                const SizedBox(width: 8),
                                Text(itemL10n?.flag ?? 'Flag'),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: 'suspend',
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.pause_circle_outline,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  card.isSuspended
                                      ? (itemL10n?.unsuspendCard ??
                                            'Unsuspend Card')
                                      : (itemL10n?.suspendCard ??
                                            'Suspend Card'),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'bury',
                            child: Row(
                              children: [
                                const Icon(Icons.alarm_off, size: 18),
                                const SizedBox(width: 8),
                                Text(
                                  isBuried
                                      ? (itemL10n?.unburyCard ?? 'Unbury Card')
                                      : (itemL10n?.buryCard ?? 'Bury Card'),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                  color: scheme.error,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  itemL10n?.delete ?? 'Delete',
                                  style: TextStyle(color: scheme.error),
                                ),
                              ],
                            ),
                          ),
                        ];
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  card.back,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: tags.map((tag) {
                      final tagColor = tag.color != 0
                          ? Color(tag.color)
                          : scheme.secondary;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tagColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: tagColor.withValues(alpha: 0.4),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          '#${tag.name}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: tagColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (card.state == 0)
                      Text(
                        l10n?.newCardUnreviewed ?? 'New card • Unreviewed',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.outline,
                        ),
                      )
                    else ...[
                      Text(
                        'S: ${card.stability.toStringAsFixed(1)}d',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'D: ${card.difficulty.toStringAsFixed(1)}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.secondary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Reps: ${card.reps}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.outline,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BadgeChip extends StatelessWidget {
  const _BadgeChip({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: foregroundColor,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
