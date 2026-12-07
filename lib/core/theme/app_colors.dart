import 'package:flutter/material.dart';

/// Design tokens from the documentation (section 4), in a light and a dark
/// version. Every colour is read at build time from the current mode
/// ([isDark], set from Settings > Dark mode), so these are getters, not
/// consts: don't use them inside `const` widgets.
class AppColors {
  /// Current mode. Set by the app before it rebuilds (see app.dart).
  static bool isDark = false;

  static Color _pick(int light, int dark) => Color(isDark ? dark : light);

  /// Brand navy; white in dark mode. Text / icons drawn ON a navy
  /// background must use [onNavy], not Colors.white.
  static Color get navy => _pick(0xFF16213E, 0xFFFFFFFF);
  static Color get onNavy => _pick(0xFFFFFFFF, 0xFF0F1419);

  /// Snackbar background (always dark, so its white text stays readable).
  static Color get snackBar => _pick(0xFF16213E, 0xFF2E3640);
  static Color get teal => _pick(0xFF1F6F66, 0xFF2EA597);

  /// Page / scaffold background: white in light mode.
  static Color get background => _pick(0xFFFFFFFF, 0xFF0F1419);

  /// Inset areas inside cards (chat bubbles, upload boxes, info rows,
  /// table headers) so they stay visible on the card colour.
  static Color get surfaceMuted => _pick(0xFFF6F8FA, 0xFF232A33);

  /// Cards, sheets, dialogs, app bars, inputs.
  static Color get card => _pick(0xFFFFFFFF, 0xFF1A2027);
  static Color get textPrimary => _pick(0xFF17202A, 0xFFE6E9ED);
  static Color get textSecondary => _pick(0xFF667085, 0xFF9AA4B2);
  static Color get border => _pick(0xFFE4E7EC, 0xFF2E3640);

  /// Neutral grey for "nothing yet" states, switch tracks and skeletons.
  static Color get muted => _pick(0xFFD0D5DD, 0xFF475467);

  // Semantic status colours (lighter in dark mode so they read on dark).
  static Color get success => _pick(0xFF12805C, 0xFF32B57A);
  static Color get warning => _pick(0xFFB54708, 0xFFE8913A);
  static Color get danger => _pick(0xFFB42318, 0xFFF0645A);
  static Color get info => _pick(0xFF175CD3, 0xFF4E9BF0);
  static Color get purple => _pick(0xFF6941C6, 0xFF9E84F5);
  static Color get orange => _pick(0xFFC4320A, 0xFFF0773D);

  static const List<Color> avatarPalette = [
    Color(0xFF1F6F66),
    Color(0xFF175CD3),
    Color(0xFF6941C6),
    Color(0xFFB54708),
    Color(0xFF16213E),
    Color(0xFF0E7090),
    Color(0xFFC11574),
    Color(0xFF3E4784),
  ];
}
