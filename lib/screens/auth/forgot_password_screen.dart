import 'package:flutter/material.dart';
import '../../services/firebase_auth_service.dart';
import '../../theme/gamelog_colors.dart';
import '../../theme/gamelog_type.dart';
import 'auth_widgets.dart';

/// Sends a password reset link. Shows a clear confirmation in place rather
/// than closing straight away, so people know what to do next.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _sending = false;
  String? _sentTo;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    final email = _emailController.text.trim();
    setState(() => _sending = true);
    final ok = await FirebaseAuthService().sendPasswordResetEmail(email);
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (ok) {
        _sentTo = email;
      } else {
        _error = FirebaseAuthService().error ?? "Couldn't send the reset link. Check the address and try again.";
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    if (_sentTo != null) {
      return AuthScaffold(
        showBack: true,
        children: [
          Icon(Icons.mark_email_read_outlined, size: 48, color: c.label),
          const SizedBox(height: GameLogSpace.l),
          Text('Check your email', style: text.displaySmall),
          const SizedBox(height: GameLogSpace.s),
          Text(
            'If an account uses $_sentTo, a link to reset your password is on its way. '
            'It can take a few minutes, and may land in spam.',
            style: text.bodyMedium?.copyWith(color: c.muted),
          ),
          const SizedBox(height: GameLogSpace.xl),
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Back to log in'),
            ),
          ),
          const SizedBox(height: GameLogSpace.s),
          TextButton(
            onPressed: () => setState(() => _sentTo = null),
            child: const Text('Use a different email'),
          ),
        ],
      );
    }

    return AuthScaffold(
      showBack: true,
      children: [
        Text('Reset your password', style: text.displaySmall),
        const SizedBox(height: GameLogSpace.s),
        Text(
          "Enter the email you signed up with and we'll send you a link to choose a new password.",
          style: text.bodyMedium?.copyWith(color: c.muted),
        ),
        const SizedBox(height: GameLogSpace.xl),
        Form(
          key: _formKey,
          child: TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            autocorrect: false,
            textInputAction: TextInputAction.send,
            onFieldSubmitted: (_) => _send(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            validator: validateEmailShape,
            decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline)),
          ),
        ),
        const SizedBox(height: GameLogSpace.xl),
        if (_error != null) ...[
          AuthErrorBanner(message: _error!),
          const SizedBox(height: GameLogSpace.l),
        ],
        AuthPrimaryButton(
          label: 'Send reset link',
          loadingLabel: 'Sending',
          loading: _sending,
          onPressed: _send,
        ),
        const SizedBox(height: GameLogSpace.m),
        Text(
          'Remembered it?',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: GameLogType.meta),
        ),
        TextButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Back to log in')),
      ],
    );
  }
}
