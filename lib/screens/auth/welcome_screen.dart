import 'package:flutter/material.dart';
import '../../theme/gamelog_colors.dart';
import '../../theme/gamelog_type.dart';
import 'auth_widgets.dart';
import 'register_screen.dart';

/// First screen on a fresh install. Says what GameLog is, then hands off to
/// sign-up or login. Both buttons sit at the bottom, within thumb reach.
class WelcomeScreen extends StatelessWidget {
  final VoidCallback? onWelcomeComplete;

  const WelcomeScreen({super.key, this.onWelcomeComplete});

  void _go(BuildContext context, Widget screen) {
    onWelcomeComplete?.call();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  GameLogSpace.xl,
                  GameLogSpace.xl,
                  GameLogSpace.xl,
                  GameLogSpace.l,
                ),
                child: ConstrainedBox(
                  // Fill the screen when there is room; scroll when there isn't.
                  constraints: BoxConstraints(
                      minHeight:
                          box.maxHeight - GameLogSpace.xl - GameLogSpace.l),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const GameLogBrand(),
                        const Spacer(flex: 2),
                        const ShelfStrip(height: 150),
                        const SizedBox(height: GameLogSpace.xl),
                        Text(
                          'Every game you play, on one shelf.',
                          style: text.displaySmall
                              ?.copyWith(fontSize: 40, height: 0.98),
                        ),
                        const SizedBox(height: GameLogSpace.m),
                        Text(
                          'Log what you\'re playing, rate what you finish, and see what your friends think of it.',
                          style: text.bodyLarge?.copyWith(color: c.muted),
                        ),
                        const Spacer(flex: 3),
                        SizedBox(
                          height: 52,
                          child: ElevatedButton(
                            onPressed: () =>
                                _go(context, const RegisterScreen()),
                            child: const Text('Create an account'),
                          ),
                        ),
                        const SizedBox(height: GameLogSpace.m),
                        SizedBox(
                          height: 52,
                          child: OutlinedButton(
                            // The app shows the login screen itself once the
                            // welcome is done, so don't push a second one.
                            onPressed: () => onWelcomeComplete?.call(),
                            child: const Text(
                              'Log in',
                              style: TextStyle(
                                  fontSize: GameLogType.body,
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
