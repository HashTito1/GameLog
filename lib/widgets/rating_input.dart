import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/gamelog_colors.dart';
import '../theme/gamelog_type.dart';

/// Words that go with a rating, so a number has a meaning attached.
String ratingWord(double r) {
  if (r <= 0) return 'Not rated';
  if (r <= 1) return 'Not for me';
  if (r <= 2) return 'Rough';
  if (r <= 2.5) return 'Mixed';
  if (r <= 3) return 'It was fine';
  if (r <= 3.5) return 'Good';
  if (r <= 4) return 'Really good';
  if (r <= 4.5) return 'Loved it';
  return 'All-time favourite';
}

/// Picks a rating from 0.5 to 5 in half steps.
///
/// Three ways in, so a half star is never fiddly:
/// - tap the left half of a star for .5, the right half for a whole star;
/// - slide a finger along the stars and stop where you like;
/// - use the − and + buttons to step by half a star.
/// Every change gives a light haptic tick, and the number and its meaning
/// are shown large underneath.
class RatingInput extends StatelessWidget {
  const RatingInput({super.key, required this.value, required this.onChanged});

  /// 0 means not rated yet.
  final double value;
  final ValueChanged<double> onChanged;

  void _set(double v) {
    final next = (v * 2).round().clamp(1, 10) / 2;
    if (next != value) {
      HapticFeedback.selectionClick();
      onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      slider: true,
      label: 'Your rating',
      value: value > 0 ? '${_fmt(value)} out of 5, ${ratingWord(value)}' : 'Not rated',
      increasedValue: '${_fmt((value + 0.5).clamp(0.5, 5))} out of 5',
      decreasedValue: '${_fmt((value - 0.5).clamp(0.5, 5))} out of 5',
      onIncrease: () => _set(value + 0.5),
      onDecrease: () => _set(value <= 0 ? 0.5 : value - 0.5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth.clamp(0.0, 320.0);
              final starSize = width / 5;
              double fromX(double x) => (x / width * 10).ceil() / 2;
              return Center(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => _set(fromX(d.localPosition.dx)),
                  onHorizontalDragStart: (d) => _set(fromX(d.localPosition.dx)),
                  onHorizontalDragUpdate: (d) => _set(fromX(d.localPosition.dx)),
                  child: SizedBox(
                    width: width,
                    height: starSize,
                    child: Row(
                      children: [
                        for (var i = 0; i < 5; i++)
                          _Star(
                            size: starSize,
                            fill: (value - i).clamp(0.0, 1.0),
                            on: c.save,
                            off: c.ledge,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: GameLogSpace.m),
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _StepButton(
                  icon: Icons.remove,
                  tooltip: 'Half a star less',
                  onPressed: value > 0.5 ? () => _set(value - 0.5) : null,
                ),
                SizedBox(
                  width: 150,
                  child: Column(
                    children: [
                      Text(
                        value > 0 ? _fmt(value) : '–',
                        style: GameLogType.displayStyle(c.label).copyWith(
                          fontSize: 40,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value > 0 ? ratingWord(value) : 'Tap or slide across the stars',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.muted, fontSize: GameLogType.meta),
                      ),
                    ],
                  ),
                ),
                _StepButton(
                  icon: Icons.add,
                  tooltip: 'Half a star more',
                  onPressed: value < 5 ? () => _set(value <= 0 ? 0.5 : value + 0.5) : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(1) : v.toString();
}

class _Star extends StatelessWidget {
  const _Star({required this.size, required this.fill, required this.on, required this.off});

  final double size;
  final double fill; // 0, 0.5 or 1
  final Color on;
  final Color off;

  @override
  Widget build(BuildContext context) {
    final icon = size * 0.86;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.star_rounded, size: icon, color: off),
          if (fill > 0)
            ClipRect(
              clipper: _FractionClipper(fill),
              child: Icon(Icons.star_rounded, size: icon, color: on),
            ),
        ],
      ),
    );
  }
}

class _FractionClipper extends CustomClipper<Rect> {
  _FractionClipper(this.fraction);
  final double fraction;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_FractionClipper old) => old.fraction != fraction;
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return IconButton.outlined(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        side: BorderSide(color: c.ledge),
        foregroundColor: c.label,
      ),
    );
  }
}
