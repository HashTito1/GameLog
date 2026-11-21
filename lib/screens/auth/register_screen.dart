import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/firebase_auth_service.dart';
import '../../services/email_validation_service.dart';
import '../../theme/gamelog_colors.dart';
import '../../theme/gamelog_type.dart';
import 'auth_widgets.dart';
import 'firebase_verification_screen.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  String? _error;

  static const _minPassword = 6;
  static const _maxUsername = 24;

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;

    final auth = FirebaseAuthService();
    final email = _emailController.text.trim();
    final success = await auth.register(
      email: email,
      password: _passwordController.text,
      displayName: _usernameController.text.trim(),
    );
    if (!mounted) return;

    if (success) {
      TextInput.finishAutofillContext();
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
            builder: (_) => FirebaseVerificationScreen(email: email)),
      );
    } else {
      HapticFeedback.mediumImpact();
      setState(() => _error = auth.error ??
          'Couldn\'t create your account. Check your connection and try again.');
    }
  }

  void _clearError(String _) {
    if (_error != null) setState(() => _error = null);
  }

  String? _validateUsername(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Choose a username';
    if (v.length < 2) return 'Use at least 2 characters';
    if (v.length > _maxUsername) return 'Use $_maxUsername characters or fewer';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return AuthScaffold(
      showBack: true,
      children: [
        Text('Start your shelf', style: text.displaySmall),
        const SizedBox(height: GameLogSpace.s),
        Text(
          'Log the games you play, rate them, and see what your friends are playing. It\'s free.',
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
                  controller: _usernameController,
                  autofillHints: const [AutofillHints.newUsername],
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  maxLength: _maxUsername,
                  onChanged: _clearError,
                  onFieldSubmitted: (_) => _emailFocus.requestFocus(),
                  validator: _validateUsername,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    helperText: 'Friends find you by this name.',
                    prefixIcon: Icon(Icons.person_outline),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: GameLogSpace.l),
                TextFormField(
                  controller: _emailController,
                  focusNode: _emailFocus,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  onChanged: _clearError,
                  onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                  validator: (v) =>
                      validateEmailShape(v) ??
                      EmailValidationService.validateEmail(v?.trim()),
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    helperText: 'We\'ll send a link to confirm it.',
                    prefixIcon: Icon(Icons.mail_outline),
                  ),
                ),
                const SizedBox(height: GameLogSpace.l),
                PasswordField(
                  controller: _passwordController,
                  focusNode: _passwordFocus,
                  label: 'Password',
                  autofillHint: AutofillHints.newPassword,
                  helperText: 'At least $_minPassword characters.',
                  onChanged: _clearError,
                  onSubmitted: (_) => _register(),
                  validator: (v) {
                    if (v == null || v.isEmpty) return 'Choose a password';
                    if (v.length < _minPassword)
                      return 'Use at least $_minPassword characters';
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: GameLogSpace.xl),
        if (_error != null) ...[
          AuthErrorBanner(message: _error!),
          const SizedBox(height: GameLogSpace.l),
        ],
        ListenableBuilder(
          listenable: FirebaseAuthService(),
          builder: (context, _) => AuthPrimaryButton(
            label: 'Create account',
            loadingLabel: 'Creating account',
            loading: FirebaseAuthService().isLoading,
            onPressed: _register,
          ),
        ),
        const SizedBox(height: GameLogSpace.l),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Already have an account?',
                style: text.bodyMedium?.copyWith(color: c.muted)),
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text(
                'Log in',
                style: TextStyle(
                    fontSize: GameLogType.body, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
