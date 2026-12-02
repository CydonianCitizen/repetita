import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';

extension CardStateColors on ColorScheme {
  Color cardStateColor(int state) {
    switch (state) {
      case 0:
        return primary;
      case 1:
        return tertiary;
      case 2:
        return secondary;
      case 3:
        return error;
      default:
        return outline;
    }
  }
}

String cardStateName(int state, AppLocalizations? l10n) {
  switch (state) {
    case 0:
      return l10n?.stateNew ?? 'New';
    case 1:
      return l10n?.stateLearning ?? 'Learning';
    case 2:
      return l10n?.stateReview ?? 'Review';
    case 3:
      return l10n?.stateRelearning ?? 'Relearning';
    default:
      return 'Unknown';
  }
}

/// Compact pill badge shared across card tiles and the global card browser.
class CardBadgeChip extends StatelessWidget {
  const CardBadgeChip({
    super.key,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    this.horizontalPadding = 6,
    this.fontWeight = FontWeight.bold,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final double horizontalPadding;
  final FontWeight fontWeight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: foregroundColor, fontWeight: fontWeight),
      ),
    );
  }
}
