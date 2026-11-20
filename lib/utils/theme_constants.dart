import 'package:flutter/material.dart';
import '../services/theme_service.dart';
import '../theme/gamelog_colors.dart';
import '../theme/gamelog_type.dart';

/// Older theme helpers, now backed by the Shelf tokens in lib/theme/.
/// Prefer `context.colors` and `Theme.of(context).textTheme` in new code.
class ThemeConstants {
  // Prevent instantiation
  ThemeConstants._();

  /// Get the current theme service instance
  static ThemeService get _themeService => ThemeService();

  /// Fixed colors, from the dark Shelf tokens. Prefer `context.colors`,
  /// which also follows Light mode.
  static const Color starColor = Color(0xFFF5C842); // Save: ratings
  static const Color favoriteColor = Color(0xFFF5C842); // Save
  static const Color warningColor = Color(0xFFE5A445);
  static const Color errorColor = Color(0xFFE3735E);
  static const Color successColor = Color(0xFF62C98B); // Finished

  /// All Shelf tokens for the current theme.
  static GameLogColors get tokens => _themeService.tokens;

  /// Get theme-aware colors
  static Color get primaryColor => _themeService.currentThemeConfig.primaryColor;
  static Color get backgroundColor => _themeService.currentThemeConfig.backgroundColor;
  static Color get surfaceColor => _themeService.currentThemeConfig.surfaceColor;
  static Color get cardColor => _themeService.currentThemeConfig.cardColor;
  static Color get textColor => _themeService.currentThemeConfig.textColor;
  static Color get secondaryTextColor => _themeService.currentThemeConfig.secondaryTextColor;
  static Color get accentColor => _themeService.currentThemeConfig.accentColor;

  /// Common widget styles
  static BoxDecoration get cardDecoration => BoxDecoration(
    color: surfaceColor,
    borderRadius: BorderRadius.circular(12),
    border: Border.all(
      color: cardColor.withValues(alpha: 0.3),
    ),
  );

  static BoxDecoration get primaryButtonDecoration => BoxDecoration(
    color: primaryColor,
    borderRadius: BorderRadius.circular(12),
  );

  static TextStyle get headingStyle => TextStyle(
    color: textColor,
    fontSize: GameLogType.title,
    fontWeight: FontWeight.bold,
  );

  static TextStyle get bodyStyle => TextStyle(
    color: textColor,
    fontSize: GameLogType.body,
  );

  static TextStyle get captionStyle => TextStyle(
    color: secondaryTextColor,
    fontSize: GameLogType.meta,
  );

  /// Common padding and margins
  static const EdgeInsets screenPadding = EdgeInsets.all(GameLogSpace.gutter);
  static const EdgeInsets cardPadding = EdgeInsets.all(16);
  static const EdgeInsets smallPadding = EdgeInsets.all(8);

  /// Common border radius
  static const double borderRadius = GameLogRadius.medium;
  static const double smallBorderRadius = GameLogRadius.small;
  static const double largeBorderRadius = GameLogRadius.large;

  /// Helper method to get a themed CircularProgressIndicator
  static Widget getProgressIndicator({double? strokeWidth}) {
    return CircularProgressIndicator(
      valueColor: AlwaysStoppedAnimation<Color>(textColor),
      strokeWidth: strokeWidth ?? 4.0,
    );
  }

  /// Helper method to get a themed SnackBar
  static SnackBar getSnackBar(String message, {Color? backgroundColor}) {
    return SnackBar(
      content: Text(message),
      backgroundColor: backgroundColor,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );
  }

  /// Helper method to get themed dialog decoration
  static BoxDecoration get dialogDecoration => BoxDecoration(
    color: surfaceColor,
    borderRadius: BorderRadius.circular(largeBorderRadius),
  );
}