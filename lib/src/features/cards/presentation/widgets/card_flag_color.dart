import 'package:flutter/material.dart';

import '../../../../core/l10n/generated/app_localizations.dart';

const List<int> cardFlagIds = [1, 2, 3, 4];

/// Maps card flag integer (0: none, 1: red, 2: orange, 3: green, 4: blue) to UI color.
Color getCardFlagColor(int flag) {
  switch (flag) {
    case 1:
      return Colors.red;
    case 2:
      return Colors.orange;
    case 3:
      return Colors.green;
    case 4:
      return Colors.blue;
    default:
      return Colors.transparent;
  }
}

/// Returns the localized label for [flag].
String getCardFlagLabel(
  int flag,
  AppLocalizations? l10n, {
  bool short = false,
}) {
  switch (flag) {
    case 1:
      return l10n?.flagRed ?? (short ? 'Red' : 'Red Flag');
    case 2:
      return l10n?.flagOrange ?? (short ? 'Orange' : 'Orange Flag');
    case 3:
      return l10n?.flagGreen ?? (short ? 'Green' : 'Green Flag');
    case 4:
      return l10n?.flagBlue ?? (short ? 'Blue' : 'Blue Flag');
    default:
      return l10n?.flagNone ?? 'No Flag';
  }
}

/// Shared menu entries for choosing or clearing a card flag inside a [MenuAnchor].
List<Widget> buildCardFlagMenuAnchorItems(
  AppLocalizations? l10n, {
  bool includeAllOption = false,
  required ValueChanged<int?> onSelected,
}) {
  return [
    MenuItemButton(
      leadingIcon: const Icon(Icons.outlined_flag, size: 18),
      onPressed: () => onSelected(includeAllOption ? null : 0),
      child: Text(
        includeAllOption
            ? (l10n?.filterAllFlags ?? 'All Flags')
            : (l10n?.flagNone ?? 'No Flag'),
      ),
    ),
    if (includeAllOption) const Divider(height: 1),
    for (final flagId in cardFlagIds)
      MenuItemButton(
        leadingIcon: Icon(
          Icons.flag,
          size: 18,
          color: getCardFlagColor(flagId),
        ),
        onPressed: () => onSelected(flagId),
        child: Text(getCardFlagLabel(flagId, l10n)),
      ),
  ];
}
