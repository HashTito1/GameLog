import 'package:flutter/material.dart';
import '../../services/theme_service.dart';
import '../../theme/gamelog_colors.dart';
import '../../theme/gamelog_type.dart';

/// Lets people pick Dark or Light. Built only from Shelf tokens.
class ThemeSettingsScreen extends StatelessWidget {
  const ThemeSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final themeService = ThemeService();
    return AnimatedBuilder(
      animation: themeService,
      builder: (context, _) {
        final c = context.colors;
        return Scaffold(
          appBar: AppBar(title: const Text('Appearance')),
          body: ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: GameLogSpace.gutter,
              vertical: GameLogSpace.l,
            ),
            children: [
              Text(
                'Game pages also take their color from each game\'s cover.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: GameLogSpace.l),
              for (final entry in ThemeService.themes.entries) ...[
                _ThemeOption(
                  themeKey: entry.key,
                  config: entry.value,
                  selected: themeService.currentTheme == entry.key,
                  onSelect: () => themeService.setTheme(entry.key),
                ),
                const SizedBox(height: GameLogSpace.m),
              ],
              const SizedBox(height: GameLogSpace.s),
              Text(
                'The old color themes were replaced by Dark and Light.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.muted),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.themeKey,
    required this.config,
    required this.selected,
    required this.onSelect,
  });

  final String themeKey;
  final ThemeConfig config;
  final bool selected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final preview = config.tokens;
    return Semantics(
      selected: selected,
      button: true,
      label: '${config.name} theme',
      child: Material(
        color: c.board,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GameLogRadius.medium),
          side: BorderSide(color: selected ? c.label : c.ledge, width: selected ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onSelect,
          child: Padding(
            padding: const EdgeInsets.all(GameLogSpace.m),
            child: Row(
              children: [
                _MiniShelf(tokens: preview),
                const SizedBox(width: GameLogSpace.l),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(config.name, style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(config.description, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: selected ? c.label : c.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A tiny shelf of spines drawn in a theme's own colors, as a preview.
class _MiniShelf extends StatelessWidget {
  const _MiniShelf({required this.tokens});

  final GameLogColors tokens;

  @override
  Widget build(BuildContext context) {
    final spines = [
      (tokens.playing, 34.0),
      (tokens.save, 42.0),
      (tokens.finished, 30.0),
      (tokens.dropped, 38.0),
    ];
    return Container(
      width: 72,
      height: 64,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      decoration: BoxDecoration(
        color: tokens.shelf,
        borderRadius: BorderRadius.circular(GameLogRadius.small),
        border: Border.all(color: tokens.ledge),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final s in spines) ...[
                Container(
                  width: 11,
                  height: s.$2,
                  decoration: BoxDecoration(
                    color: s.$1,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                  ),
                ),
                const SizedBox(width: 3),
              ],
            ],
          ),
          Container(height: 4, color: tokens.ledge),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}
