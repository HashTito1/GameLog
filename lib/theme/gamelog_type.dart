import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Type, radius and spacing tokens for the Shelf design.
///
/// Two families from one design: Archivo Narrow for titles, spines and
/// numbers, Archivo for everything people read. Five sizes only:
/// 34, 22, 15, 13, 11. Nothing in the app should be smaller than 11.
class GameLogType {
  GameLogType._();

  static const double display = 34;
  static const double title = 22;
  static const double body = 15;
  static const double meta = 13;
  static const double label = 11;

  /// Screen titles and big numbers (ratings, stats, dates).
  static TextStyle displayStyle(Color color) => GoogleFonts.archivoNarrow(
        fontSize: display,
        fontWeight: FontWeight.w700,
        height: 1.0,
        color: color,
      );

  /// Section and game titles.
  static TextStyle titleStyle(Color color) => GoogleFonts.archivoNarrow(
        fontSize: title,
        fontWeight: FontWeight.w700,
        height: 1.1,
        color: color,
      );

  /// Builds the app's TextTheme so plain `Text` widgets pick up the scale.
  static TextTheme textTheme(Color text, Color muted) {
    final base = GoogleFonts.archivoTextTheme();
    final narrow = GoogleFonts.archivoNarrowTextTheme();
    return base.copyWith(
      displayLarge: narrow.displayLarge?.copyWith(fontSize: display, fontWeight: FontWeight.w700, height: 1.0, color: text),
      displayMedium: narrow.displayMedium?.copyWith(fontSize: display, fontWeight: FontWeight.w700, height: 1.0, color: text),
      displaySmall: narrow.displaySmall?.copyWith(fontSize: display, fontWeight: FontWeight.w700, height: 1.0, color: text),
      headlineLarge: narrow.headlineLarge?.copyWith(fontSize: display, fontWeight: FontWeight.w700, height: 1.0, color: text),
      headlineMedium: narrow.headlineMedium?.copyWith(fontSize: title, fontWeight: FontWeight.w700, height: 1.1, color: text),
      headlineSmall: narrow.headlineSmall?.copyWith(fontSize: title, fontWeight: FontWeight.w700, height: 1.1, color: text),
      titleLarge: narrow.titleLarge?.copyWith(fontSize: title, fontWeight: FontWeight.w700, height: 1.1, color: text),
      titleMedium: base.titleMedium?.copyWith(fontSize: body, fontWeight: FontWeight.w600, color: text),
      titleSmall: base.titleSmall?.copyWith(fontSize: meta, fontWeight: FontWeight.w600, color: text),
      bodyLarge: base.bodyLarge?.copyWith(fontSize: body, height: 1.4, color: text),
      bodyMedium: base.bodyMedium?.copyWith(fontSize: body, height: 1.4, color: text),
      bodySmall: base.bodySmall?.copyWith(fontSize: meta, height: 1.35, color: muted),
      labelLarge: base.labelLarge?.copyWith(fontSize: body, fontWeight: FontWeight.w700, color: text),
      labelMedium: base.labelMedium?.copyWith(fontSize: meta, fontWeight: FontWeight.w600, color: muted),
      labelSmall: base.labelSmall?.copyWith(fontSize: label, fontWeight: FontWeight.w600, color: muted),
    );
  }
}

/// Three corner radii. Small for covers and pips, medium for buttons, inputs
/// and cards, large for sheets.
class GameLogRadius {
  GameLogRadius._();

  static const double small = 6;
  static const double medium = 12;
  static const double large = 22;
}

/// Spacing steps. Screens use [gutter] as their side padding.
class GameLogSpace {
  GameLogSpace._();

  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double gutter = 18;
  static const double xl = 24;
  static const double xxl = 32;

  /// Minimum size for anything tappable.
  static const double minTap = 44;
}
