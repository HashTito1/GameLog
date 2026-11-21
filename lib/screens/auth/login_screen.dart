import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/firebase_auth_service.dart';
import '../../theme/gamelog_colors.dart';
import '../../theme/gamelog_type.dart';
import 'auth_widgets.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;

    final auth = FirebaseAuthService();
    final success = await auth.login(
      email: _emailController.text.trim(),
      password: _passwordController.text,
    );
    if (!mounted) return;

    if (success) {
      // Lets the password manager offer to save the login.
      TextInput.finishAutofillContext();
      // AuthWrapper switches to the main screen on its own.
    } else {
      HapticFeedback.mediumImpact();
      setState(() => _error = auth.error ??
          'Couldn\'t log in. Check your connection and try again.');
    }
  }

  void _clearError(String _) {
    if (_error != null) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return AuthScaffold(
      children: [
        const SizedBox(height: GameLogSpace.l),
        const GameLogBrand(),
        const SizedBox(height: GameLogSpace.xxl),
        const ShelfStrip(),
        const SizedBox(height: GameLogSpace.xl),
        Text('Log in to your shelf', style: text.displaySmall),
        const SizedBox(height: GameLogSpace.s),
        Text(
          'Pick up where you left off: your games, ratings and friends.',
          style: text.bodyMedium?.copyWith(color: c.muted),
        ),
        const SizedBox(height: GameLogSpace.xl),
        AutofillGroup(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  onChanged: _clearError,
                  onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                  validator: validateEmailShape,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    prefixIcon: Icon(Icons.mail_outline),
                  ),
                ),
                const SizedBox(height: GameLogSpace.l),
                PasswordField(
                  controller: _passwordController,
                  focusNode: _passwordFocus,
                  label: 'Password',
                  autofillHint: AutofillHints.password,
                  onChanged: _clearError,
                  onSubmitted: (_) => _login(),
                  validator: (v) =>
                      (v == null || v.isEmpty) ? 'Enter your password' : null,
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ForgotPasswordScreen()),
            ),
            child: const Text('Forgot password?'),
          ),
        ),
        const SizedBox(height: GameLogSpace.s),
        if (_error != null) ...[
          AuthErrorBanner(message: _error!),
          const SizedBox(height: GameLogSpace.l),
        ],
        ListenableBuilder(
          listenable: FirebaseAuthService(),
          builder: (context, _) => AuthPrimaryButton(
            label: 'Log in',
            loadingLabel: 'Logging in',
            loading: FirebaseAuthService().isLoading,
            onPressed: _login,
          ),
        ),
        const SizedBox(height: GameLogSpace.xxl),
        Row(
          children: [
            Expanded(child: Divider(color: c.ledge)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: GameLogSpace.m),
              child: Text('New to GameLog?', style: text.bodySmall),
            ),
            Expanded(child: Divider(color: c.ledge)),
          ],
        ),
        const SizedBox(height: GameLogSpace.l),
        SizedBox(
          height: 52,
          child: OutlinedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const RegisterScreen()),
            ),
            child: const Text(
              'Create an account',
              style: TextStyle(
                  fontSize: GameLogType.body, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }
}
