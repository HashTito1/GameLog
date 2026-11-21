import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/gamelog_colors.dart';
import '../theme/gamelog_type.dart';

class ShelfNavItem {
  const ShelfNavItem(
      {required this.icon, required this.activeIcon, required this.label});

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// The bottom tab bar. The current tab is marked by a short bar sitting on
/// the shelf edge above it, like a book pulled forward, plus a filled icon
/// and a bolder label. Every tab is a full-height, full-width tap target.
class ShelfNavBar extends StatelessWidget {
  const ShelfNavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelect,
  });

  final List<ShelfNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  static const double _barHeight = 60;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 220);
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: BoxDecoration(
        color: c.shelf,
        border: Border(top: BorderSide(color: c.ledge)),
      ),
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: _barHeight,
        child: LayoutBuilder(
          builder: (context, box) {
            final itemWidth = box.maxWidth / items.length;
            return Stack(
              children: [
                // The marker that slides to the current tab.
                AnimatedPositioned(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  top: 0,
                  left: itemWidth * currentIndex + (itemWidth - 28) / 2,
                  child: Container(
                    width: 28,
                    height: 3,
                    decoration: BoxDecoration(
                      color: c.label,
                      borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(3)),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: _NavButton(
                          item: items[i],
                          selected: i == currentIndex,
                          position: '${i + 1} of ${items.length}',
                          duration: duration,
                          onTap: () {
                            if (i != currentIndex)
                              HapticFeedback.selectionClick();
                            onSelect(i);
                          },
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.position,
    required this.duration,
    required this.onTap,
  });

  final ShelfNavItem item;
  final bool selected;
  final String position;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = selected ? c.label : c.muted;
    return Semantics(
      button: true,
      selected: selected,
      label: '${item.label}, tab $position',
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        containedInkWell: true,
        highlightShape: BoxShape.rectangle,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedSwitcher(
              duration: duration,
              child: Icon(
                selected ? item.activeIcon : item.icon,
                key: ValueKey(selected),
                size: 24,
                color: color,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedDefaultTextStyle(
              duration: duration,
              style: TextStyle(
                fontFamily: Theme.of(context).textTheme.labelSmall?.fontFamily,
                fontSize: GameLogType.label,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
                letterSpacing: 0.1,
              ),
              child: Text(item.label),
            ),
          ],
        ),
      ),
    );
  }
}
