import 'dart:async';
import 'package:flutter/material.dart';
import '../../services/firebase_auth_service.dart';
import '../../theme/gamelog_colors.dart';
import '../../theme/gamelog_type.dart';
import 'auth_widgets.dart';

/// After sign-up: asks people to confirm their email. Checks every few
/// seconds; once confirmed, the app's login handling takes them to Home.
class FirebaseVerificationScreen extends StatefulWidget {
  final String email;

  const FirebaseVerificationScreen({super.key, required this.email});

  @override
  State<FirebaseVerificationScreen> createState() => _FirebaseVerificationScreenState();
}

class _FirebaseVerificationScreenState extends State<FirebaseVerificationScreen> {
  Timer? _poll;
  Timer? _cooldownTimer;
  bool _checking = false;
  int _cooldown = 0;
  String? _note;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _check(quiet: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  Future<void> _check({bool quiet = false}) async {
    if (_checking) return;
    if (!quiet) setState(() => _checking = true);
    final verified = await FirebaseAuthService().checkEmailVerification();
    if (!mounted) return;
    setState(() {
      _checking = false;
      if (!verified && !quiet) {
        _note = "Not confirmed yet. Open the link in the email, then try again.";
      }
    });
    if (verified) {
      _poll?.cancel();
      // Logged in now: the app replaces the login screens with Home.
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _resend() async {
    if (_cooldown > 0) return;
    final ok = await FirebaseAuthService().sendEmailVerification();
    if (!mounted) return;
    if (ok) {
      setState(() {
        _cooldown = 60;
        _note = 'Sent a new link to ${widget.email}.';
      });
      _cooldownTimer?.cancel();
      _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return t.cancel();
        setState(() => _cooldown--);
        if (_cooldown <= 0) t.cancel();
      });
    } else {
      setState(() => _note = "Couldn't send the email. Wait a minute and try again.");
    }
  }

  Future<void> _useDifferentEmail() async {
    _poll?.cancel();
    await FirebaseAuthService().logout();
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return AuthScaffold(
      children: [
        const SizedBox(height: GameLogSpace.xl),
        Icon(Icons.mark_email_unread_outlined, size: 48, color: c.label),
        const SizedBox(height: GameLogSpace.l),
        Text('Confirm your email', style: text.displaySmall),
        const SizedBox(height: GameLogSpace.s),
        Text.rich(
          TextSpan(
            style: text.bodyMedium?.copyWith(color: c.muted),
            children: [
              const TextSpan(text: 'We sent a link to '),
              TextSpan(text: widget.email, style: TextStyle(color: c.label, fontWeight: FontWeight.w700)),
              const TextSpan(text: '. Open it to finish setting up your account. This page moves on by itself once you have.'),
            ],
          ),
        ),
        const SizedBox(height: GameLogSpace.xl),
        if (_note != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(_note!, style: TextStyle(color: c.label, fontSize: GameLogType.meta)),
          ),
          const SizedBox(height: GameLogSpace.l),
        ],
        AuthPrimaryButton(
          label: "I've confirmed it",
          loadingLabel: 'Checking',
          loading: _checking,
          onPressed: () => _check(),
        ),
        const SizedBox(height: GameLogSpace.m),
        SizedBox(
          height: 52,
          child: OutlinedButton(
            onPressed: _cooldown > 0 ? null : _resend,
            child: Text(_cooldown > 0 ? 'Send again in ${_cooldown}s' : 'Send the email again'),
          ),
        ),
        const SizedBox(height: GameLogSpace.s),
        TextButton(onPressed: _useDifferentEmail, child: const Text('Use a different email')),
        const SizedBox(height: GameLogSpace.s),
        Text(
          "Can't find it? Check your spam folder.",
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: GameLogType.meta),
        ),
      ],
    );
  }
}
