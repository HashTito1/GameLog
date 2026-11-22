import 'package:flutter/material.dart';

/// Color tokens for the Shelf design.
///
/// Read them with `context.colors` (see [GameLogColorsContext]) instead of
/// writing hex values or `Colors.white` in widgets. Every token has a dark and
/// a light value, so screens that use tokens work in both themes.
///
/// Roles:
/// - [shelf]   app background
/// - [board]   raised surfaces: sheets, cards, inputs, app bars
/// - [ledge]   lines, dividers, shelf edges, empty rating pips
/// - [label]   primary text and icons
/// - [muted]   secondary text and inactive icons
/// - [save]    the one accent: your rating and the Log action. Nothing else.
/// - [onSave]  text and icons drawn on [save]
/// - [playing], [finished], [backlog], [dropped]  library status only
/// - [warning], [error]  messages only (error matches [dropped])
/// - [onImage] text and icons drawn over cover art or tinted headers
@immutable
class GameLogColors extends ThemeExtension<GameLogColors> {
  const GameLogColors({
    required this.shelf,
    required this.board,
    required this.ledge,
    required this.label,
    required this.muted,
    required this.save,
    required this.onSave,
    required this.playing,
    required this.finished,
    required this.backlog,
    required this.dropped,
    required this.warning,
    required this.error,
    required this.onImage,
  });

  final Color shelf;
  final Color board;
  final Color ledge;
  final Color label;
  final Color muted;
  final Color save;
  final Color onSave;
  final Color playing;
  final Color finished;
  final Color backlog;
  final Color dropped;
  final Color warning;
  final Color error;
  final Color onImage;

  static const dark = GameLogColors(
    shelf: Color(0xFF1D2026),
    board: Color(0xFF262A31),
    ledge: Color(0xFF383D47),
    label: Color(0xFFEEEAE2),
    muted: Color(0xFF9B978F),
    save: Color(0xFFF5C842),
    onSave: Color(0xFF1D2026),
    playing: Color(0xFF5AA9FF),
    finished: Color(0xFF62C98B),
    backlog: Color(0xFF9B978F),
    dropped: Color(0xFFE3735E),
    warning: Color(0xFFE5A445),
    error: Color(0xFFE3735E),
    onImage: Color(0xFFEEEAE2),
  );

  // Light values are darker than dark-mode ones so that text and icons in
  // these colours reach 4.5:1 contrast on the light backgrounds.
  static const light = GameLogColors(
    shelf: Color(0xFFEEF0F3),
    board: Color(0xFFFFFFFF),
    ledge: Color(0xFFD5D9E0),
    label: Color(0xFF1D2026),
    muted: Color(0xFF5F6570),
    save: Color(0xFF8C6200),
    onSave: Color(0xFFFFFFFF),
    playing: Color(0xFF1A5FB4),
    finished: Color(0xFF17703F),
    backlog: Color(0xFF5F6570),
    dropped: Color(0xFFA93A26),
    warning: Color(0xFF8A5800),
    error: Color(0xFFA93A26),
    onImage: Color(0xFFEEEAE2),
  );

  /// Color for a library status string such as 'playing' or 'completed'.
  Color forStatus(String status) {
    switch (status.toLowerCase()) {
      case 'playing':
        return playing;
      case 'finished':
      case 'completed':
        return finished;
      case 'dropped':
        return dropped;
      default:
        return backlog;
    }
  }

  @override
  GameLogColors copyWith({
    Color? shelf,
    Color? board,
    Color? ledge,
    Color? label,
    Color? muted,
    Color? save,
    Color? onSave,
    Color? playing,
    Color? finished,
    Color? backlog,
    Color? dropped,
    Color? warning,
    Color? error,
    Color? onImage,
  }) {
    return GameLogColors(
      shelf: shelf ?? this.shelf,
      board: board ?? this.board,
      ledge: ledge ?? this.ledge,
      label: label ?? this.label,
      muted: muted ?? this.muted,
      save: save ?? this.save,
      onSave: onSave ?? this.onSave,
      playing: playing ?? this.playing,
      finished: finished ?? this.finished,
      backlog: backlog ?? this.backlog,
      dropped: dropped ?? this.dropped,
      warning: warning ?? this.warning,
      error: error ?? this.error,
      onImage: onImage ?? this.onImage,
    );
  }

  @override
  GameLogColors lerp(ThemeExtension<GameLogColors>? other, double t) {
    if (other is! GameLogColors) return this;
    return GameLogColors(
      shelf: Color.lerp(shelf, other.shelf, t)!,
      board: Color.lerp(board, other.board, t)!,
      ledge: Color.lerp(ledge, other.ledge, t)!,
      label: Color.lerp(label, other.label, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      save: Color.lerp(save, other.save, t)!,
      onSave: Color.lerp(onSave, other.onSave, t)!,
      playing: Color.lerp(playing, other.playing, t)!,
      finished: Color.lerp(finished, other.finished, t)!,
      backlog: Color.lerp(backlog, other.backlog, t)!,
      dropped: Color.lerp(dropped, other.dropped, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      error: Color.lerp(error, other.error, t)!,
      onImage: Color.lerp(onImage, other.onImage, t)!,
    );
  }
}

extension GameLogColorsContext on BuildContext {
  /// The Shelf color tokens for the current theme.
  GameLogColors get colors =>
      Theme.of(this).extension<GameLogColors>() ?? GameLogColors.dark;
}
