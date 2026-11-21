import 'package:flutter/material.dart';
import '../theme/gamelog_colors.dart';
import '../theme/gamelog_type.dart';

/// An icon button in a [TabTitleBar].
class TitleBarAction {
  const TitleBarAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.dot = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Drawn filled, e.g. a filter that is on.
  final bool active;

  /// A small dot in the corner, e.g. unread notifications.
  final bool dot;
}

/// The title bar every main tab shares: a large narrow title on the left,
/// up to three icon actions on the right, the same height and spacing on
/// every tab.
class TabTitleBar extends StatelessWidget {
  const TabTitleBar({
    super.key,
    required this.title,
    this.leading,
    this.status,
    this.actions = const [],
  });

  final String title;

  /// Shown before the title (Home uses the GameLog mark).
  final Widget? leading;

  /// A short note after the title, such as "Filtered".
  final String? status;

  final List<TitleBarAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.only(
            left: GameLogSpace.gutter, right: GameLogSpace.xs),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 10)],
            Flexible(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      GameLogType.displayStyle(c.label).copyWith(fontSize: 30),
                ),
              ),
            ),
            if (status != null) ...[
              const SizedBox(width: GameLogSpace.s),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: c.board,
                  borderRadius: BorderRadius.circular(GameLogRadius.medium),
                  border: Border.all(color: c.ledge),
                ),
                child: Text(
                  status!,
                  style: TextStyle(
                      fontSize: GameLogType.label,
                      fontWeight: FontWeight.w600,
                      color: c.label),
                ),
              ),
            ],
            const Spacer(),
            for (final a in actions) _ActionButton(action: a),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.action});

  final TitleBarAction action;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final enabled = action.onPressed != null;
    return Stack(
      alignment: Alignment.center,
      children: [
        IconButton(
          onPressed: action.onPressed,
          tooltip: action.tooltip,
          style: IconButton.styleFrom(
            minimumSize:
                const Size(GameLogSpace.minTap + 4, GameLogSpace.minTap + 4),
            backgroundColor: action.active ? c.ledge : Colors.transparent,
          ),
          icon: Icon(
            action.icon,
            size: 24,
            color: !enabled
                ? c.muted.withValues(alpha: 0.5)
                : (action.active ? c.label : c.label.withValues(alpha: 0.85)),
          ),
        ),
        if (action.dot)
          Positioned(
            top: 12,
            right: 12,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: c.save,
                shape: BoxShape.circle,
                border: Border.all(color: c.shelf, width: 1.5),
              ),
            ),
          ),
      ],
    );
  }
}
