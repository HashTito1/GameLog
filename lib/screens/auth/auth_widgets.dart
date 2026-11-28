import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../theme/gamelog_colors.dart';
import '../../theme/gamelog_type.dart';

/// Shared building blocks for the login and sign-up screens.

/// Lays out an auth screen: scrollable, centred, at most 420 wide so it reads
/// well on tablets, with the keyboard pushing content up instead of over it.
class AuthScaffold extends StatelessWidget {
  const AuthScaffold(
      {super.key, required this.children, this.showBack = false});

  final List<Widget> children;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: showBack
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            )
          : null,
      body: SafeArea(
        child: GestureDetector(
          // Tapping outside a field closes the keyboard.
          onTap: () => FocusScope.of(context).unfocus(),
          behavior: HitTestBehavior.translucent,
          child: Align(
            alignment: Alignment.topCenter,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(
                GameLogSpace.xl,
                GameLogSpace.l,
                GameLogSpace.xl,
                GameLogSpace.xxl,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The cartridge mark on its own.
class GameLogMark extends StatelessWidget {
  const GameLogMark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: size * 52 / 58,
        height: size,
        child: CustomPaint(painter: _CartridgeMarkPainter(context.colors)),
      ),
    );
  }
}

/// The cartridge mark and wordmark.
class GameLogBrand extends StatelessWidget {
  const GameLogBrand({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: 'GameLog',
      excludeSemantics: true,
      child: Row(
        children: [
          SizedBox(
            width: 26,
            height: 29,
            child: CustomPaint(painter: _CartridgeMarkPainter(c)),
          ),
          const SizedBox(width: 10),
          Text('GameLog',
              style: GameLogType.titleStyle(c.label).copyWith(fontSize: 24)),
        ],
      ),
    );
  }
}

/// The cartridge mark: a game cartridge with a half-filled rating star on
/// its label. Drawn on a 52 x 58 grid, the same shape as the app icon.
class _CartridgeMarkPainter extends CustomPainter {
  _CartridgeMarkPainter(this.c);
  final GameLogColors c;

  static const double _w = 52, _h = 58;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _w, size.height / _h);

    final body = Path()
      ..moveTo(6, 0)
      ..lineTo(40, 0)
      ..lineTo(52, 12)
      ..lineTo(52, 54)
      ..arcToPoint(const Offset(48, 58), radius: const Radius.circular(4))
      ..lineTo(6, 58)
      ..arcToPoint(const Offset(0, 52), radius: const Radius.circular(6))
      ..lineTo(0, 6)
      ..arcToPoint(const Offset(6, 0), radius: const Radius.circular(6))
      ..close();
    // The label is a window onto whatever the mark sits on.
    final label = Path()
      ..addRRect(RRect.fromLTRBR(7, 19, 45, 52, const Radius.circular(3)));
    canvas.drawPath(Path.combine(PathOperation.difference, body, label),
        Paint()..color = c.save);

    final grip = Paint()..color = c.onSave.withValues(alpha: 0.3);
    for (final y in [5.0, 11.0]) {
      canvas.drawRRect(
          RRect.fromLTRBR(7, y, 29, y + 3, const Radius.circular(1.5)), grip);
    }

    // Star, centred on the label.
    const pts = [
      54.0, 24.0, 62.9, 42.1, 82.9, 45.0, 68.4, 59.1, 71.8, 79.0,
      54.0, 69.6, 36.2, 79.0, 39.6, 59.1, 25.1, 45.0, 45.1, 42.1,
    ];
    final star = Path();
    for (var i = 0; i < pts.length; i += 2) {
      final x = 26 + (pts[i] - 54) * 0.48;
      final y = 35.5 + (pts[i + 1] - 51.5) * 0.48;
      i == 0 ? star.moveTo(x, y) : star.lineTo(x, y);
    }
    star.close();
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.9
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(star, stroke..color = c.label);
    canvas.save();
    canvas.clipRect(const Rect.fromLTRB(0, 0, 26, _h));
    canvas.drawPath(star, Paint()..color = c.save);
    canvas.drawPath(star, stroke..color = c.save);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CartridgeMarkPainter old) => old.c != c;
}

/// A short row of game spines on a ledge. Decoration that says what the app
/// is for: a shelf of the games you play.
class ShelfStrip extends StatelessWidget {
  const ShelfStrip({super.key, this.height = 92});

  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final spines = <(Color, double, double)>[
      (const Color(0xFF2F5D8A), 26, .86),
      (const Color(0xFFE9E3D6), 20, .72),
      (const Color(0xFF3B2363), 24, 1.0),
      (const Color(0xFFB5532B), 18, .78),
      (const Color(0xFF3B5E2C), 28, .66),
      (const Color(0xFF0E1A2B), 22, .92),
      (const Color(0xFF1F7A7A), 20, .74),
      (const Color(0xFF5A5F6B), 26, .88),
      (const Color(0xFFE8B04A), 16, .62),
      (const Color(0xFFD2557C), 24, .96),
      (const Color(0xFF6C8FA3), 20, .8),
      (const Color(0xFF7A2E25), 22, .7),
    ];
    return ExcludeSemantics(
      child: SizedBox(
        height: height + 8,
        child: Column(
          children: [
            Expanded(
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.bottomLeft,
                  maxWidth: double.infinity,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final s in spines)
                        Container(
                          width: s.$2,
                          height: height * s.$3,
                          margin: const EdgeInsets.only(right: 3),
                          decoration: BoxDecoration(
                            color: s.$1,
                            borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(3)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Container(
              height: 6,
              decoration: BoxDecoration(
                color: c.ledge,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An error message shown in place, above the main button, instead of a
/// dialog. Screen readers announce it when it appears.
class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: GameLogSpace.m, vertical: GameLogSpace.m),
        decoration: BoxDecoration(
          color: c.error.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(GameLogRadius.medium),
          border: Border.all(color: c.error.withValues(alpha: 0.5)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: c.error, size: 20),
            const SizedBox(width: GameLogSpace.s),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                    color: c.label, fontSize: GameLogType.meta, height: 1.35),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The yellow main action with a built-in loading state.
class AuthPrimaryButton extends StatelessWidget {
  const AuthPrimaryButton({
    super.key,
    required this.label,
    required this.loadingLabel,
    required this.loading,
    required this.onPressed,
  });

  final String label;
  final String loadingLabel;
  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox(
      height: 52,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          disabledBackgroundColor: c.save.withValues(alpha: 0.7),
          disabledForegroundColor: c.onSave,
        ),
        child: loading
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: c.onSave),
                  ),
                  const SizedBox(width: GameLogSpace.m),
                  Text(loadingLabel),
                ],
              )
            : Text(label),
      ),
    );
  }
}

/// A password field with a show/hide button.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    required this.autofillHint,
    this.focusNode,
    this.helperText,
    this.textInputAction = TextInputAction.done,
    this.onSubmitted,
    this.onChanged,
    this.validator,
  });

  final TextEditingController controller;
  final String label;
  final String autofillHint;
  final FocusNode? focusNode;
  final String? helperText;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      obscureText: _hidden,
      enableSuggestions: false,
      autocorrect: false,
      autofillHints: [widget.autofillHint],
      textInputAction: widget.textInputAction,
      onFieldSubmitted: widget.onSubmitted,
      onChanged: widget.onChanged,
      validator: widget.validator,
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.helperText,
        prefixIcon: const Icon(Icons.lock_outline),
        suffixIcon: IconButton(
          icon: Icon(_hidden
              ? Icons.visibility_outlined
              : Icons.visibility_off_outlined),
          tooltip: _hidden ? 'Show password' : 'Hide password',
          onPressed: () {
            HapticFeedback.selectionClick();
            setState(() => _hidden = !_hidden);
          },
        ),
      ),
    );
  }
}

/// Basic email shape check shared by both screens.
String? validateEmailShape(String? value) {
  final v = value?.trim() ?? '';
  if (v.isEmpty) return 'Enter your email address';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(v)) {
    return 'Enter an email address like name@example.com';
  }
  return null;
}
