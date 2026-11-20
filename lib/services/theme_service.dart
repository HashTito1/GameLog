import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/gamelog_colors.dart';
import '../theme/gamelog_type.dart';

/// Holds the selected theme (Shelf Dark or Shelf Light) and builds ThemeData
/// from the Shelf tokens in `lib/theme/`.
///
/// New code should read colors with `context.colors` and type with
/// `Theme.of(context).textTheme`. [ThemeConfig] stays so existing screens
/// keep working while they are moved over to tokens.
class ThemeService extends ChangeNotifier {
  static final ThemeService _instance = ThemeService._internal();
  factory ThemeService() => _instance;
  ThemeService._internal();

  static const String darkKey = 'dark';
  static const String lightKey = 'light';

  String _currentTheme = darkKey;
  String get currentTheme => _currentTheme;

  static final Map<String, ThemeConfig> themes = {
    darkKey: ThemeConfig.fromTokens(
      name: 'Dark',
      description: 'Graphite shelf. The default.',
      icon: Icons.dark_mode,
      tokens: GameLogColors.dark,
    ),
    lightKey: ThemeConfig.fromTokens(
      name: 'Light',
      description: 'Bright shelf for daylight.',
      icon: Icons.light_mode,
      tokens: GameLogColors.light,
    ),
  };

  ThemeConfig get currentThemeConfig => themes[_currentTheme] ?? themes[darkKey]!;
  GameLogColors get tokens => currentThemeConfig.tokens;

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('selected_theme');
    // The seven old color themes are gone. Keep Light users on Light and
    // move everyone else to Dark.
    _currentTheme = saved == lightKey ? lightKey : darkKey;
    if (saved != null && saved != _currentTheme) {
      await prefs.setString('selected_theme', _currentTheme);
    }
    notifyListeners();
  }

  Future<void> setTheme(String themeKey) async {
    if (themes.containsKey(themeKey)) {
      _currentTheme = themeKey;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('selected_theme', themeKey);
      notifyListeners();
    }
  }

  ThemeData getThemeData() {
    final c = tokens;
    final isLight = _currentTheme == lightKey;
    final brightness = isLight ? Brightness.light : Brightness.dark;
    final mediumShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(GameLogRadius.medium),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      extensions: <ThemeExtension<dynamic>>[c],
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: c.save,
        onPrimary: c.onSave,
        secondary: c.playing,
        onSecondary: c.onSave,
        tertiary: c.finished,
        onTertiary: c.onSave,
        error: c.error,
        onError: c.onSave,
        surface: c.board,
        onSurface: c.label,
        onSurfaceVariant: c.muted,
        surfaceContainerLowest: c.shelf,
        surfaceContainerLow: c.shelf,
        surfaceContainer: c.board,
        surfaceContainerHigh: c.board,
        surfaceContainerHighest: c.ledge,
        outline: c.muted,
        outlineVariant: c.ledge,
        inverseSurface: c.label,
        onInverseSurface: c.shelf,
      ),
      scaffoldBackgroundColor: c.shelf,
      canvasColor: c.shelf,
      cardColor: c.board,
      dividerColor: c.ledge,
      textTheme: GameLogType.textTheme(c.label, c.muted),
      appBarTheme: AppBarTheme(
        backgroundColor: c.shelf,
        foregroundColor: c.label,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: GameLogType.titleStyle(c.label),
        iconTheme: IconThemeData(color: c.label),
        actionsIconTheme: IconThemeData(color: c.label),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.save,
          foregroundColor: c.onSave,
          elevation: 0,
          minimumSize: const Size(GameLogSpace.minTap, 48),
          shape: mediumShape,
          textStyle: const TextStyle(fontSize: GameLogType.body, fontWeight: FontWeight.w700),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.save,
          foregroundColor: c.onSave,
          minimumSize: const Size(GameLogSpace.minTap, 48),
          shape: mediumShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.label,
          minimumSize: const Size(GameLogSpace.minTap, GameLogSpace.minTap),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.label,
          side: BorderSide(color: c.ledge),
          minimumSize: const Size(GameLogSpace.minTap, 48),
          shape: mediumShape,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.label,
          minimumSize: const Size(GameLogSpace.minTap, GameLogSpace.minTap),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.board,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GameLogRadius.medium),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GameLogRadius.medium),
          borderSide: BorderSide(color: c.ledge),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GameLogRadius.medium),
          borderSide: BorderSide(color: c.label, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GameLogRadius.medium),
          borderSide: BorderSide(color: c.error),
        ),
        labelStyle: TextStyle(color: c.muted),
        hintStyle: TextStyle(color: c.muted),
        prefixIconColor: c.muted,
        suffixIconColor: c.muted,
      ),
      cardTheme: CardThemeData(
        color: c.board,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: mediumShape,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.board,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: GameLogType.titleStyle(c.label),
        contentTextStyle: TextStyle(color: c.muted, fontSize: GameLogType.body),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GameLogRadius.large),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.board,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: c.ledge,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(GameLogRadius.large)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.label,
        contentTextStyle: TextStyle(color: c.shelf, fontSize: GameLogType.body, fontWeight: FontWeight.w600),
        actionTextColor: c.shelf,
        shape: mediumShape,
        behavior: SnackBarBehavior.floating,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected) ? c.onSave : c.muted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected) ? c.save : c.ledge;
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.label,
        linearTrackColor: c.ledge,
        circularTrackColor: Colors.transparent,
      ),
      iconTheme: IconThemeData(color: c.label),
      primaryIconTheme: IconThemeData(color: c.label),
      dividerTheme: DividerThemeData(color: c.ledge, thickness: 1, space: 1),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.shelf,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          return IconThemeData(
            color: states.contains(WidgetState.selected) ? c.label : c.muted,
            size: 22,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          return TextStyle(
            fontSize: GameLogType.label,
            fontWeight: FontWeight.w600,
            color: states.contains(WidgetState.selected) ? c.label : c.muted,
          );
        }),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: c.shelf,
        selectedItemColor: c.label,
        unselectedItemColor: c.muted,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: c.label,
        unselectedLabelColor: c.muted,
        indicatorColor: c.label,
        dividerColor: c.ledge,
      ),
      listTileTheme: ListTileThemeData(
        textColor: c.label,
        iconColor: c.muted,
        tileColor: Colors.transparent,
        minVerticalPadding: 12,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.board,
        selectedColor: c.ledge,
        labelStyle: TextStyle(color: c.label, fontSize: GameLogType.meta, fontWeight: FontWeight.w600),
        side: BorderSide(color: c.ledge),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GameLogRadius.medium),
        ),
      ),
    );
  }

  // Semantic colors, kept for existing callers. Prefer `context.colors`.
  Color get starColor => tokens.save;
  Color get favoriteColor => tokens.save;
  Color get successColor => tokens.finished;
  Color get warningColor => tokens.warning;
  Color get errorColor => tokens.error;
}

/// Legacy view of the theme for screens not yet moved to [GameLogColors].
/// Each field maps to a Shelf token.
class ThemeConfig {
  final String name;
  final String description;
  final IconData icon;
  final GameLogColors tokens;

  /// Was the per-theme accent. Now the Save token: rating and Log only.
  final Color primaryColor;
  final Color backgroundColor;
  final Color surfaceColor;
  final Color cardColor;
  final Color textColor;
  final Color secondaryTextColor;
  final Color accentColor;

  const ThemeConfig({
    required this.name,
    required this.description,
    required this.icon,
    required this.tokens,
    required this.primaryColor,
    required this.backgroundColor,
    required this.surfaceColor,
    required this.cardColor,
    required this.textColor,
    required this.secondaryTextColor,
    required this.accentColor,
  });

  factory ThemeConfig.fromTokens({
    required String name,
    required String description,
    required IconData icon,
    required GameLogColors tokens,
  }) {
    return ThemeConfig(
      name: name,
      description: description,
      icon: icon,
      tokens: tokens,
      primaryColor: tokens.save,
      backgroundColor: tokens.shelf,
      surfaceColor: tokens.board,
      cardColor: tokens.ledge,
      textColor: tokens.label,
      secondaryTextColor: tokens.muted,
      accentColor: tokens.playing,
    );
  }
}
