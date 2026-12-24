import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/partner_exception.dart';
import '../../core/state/app_scope.dart';
import '../../design/design.dart';
import 'auth_page.dart';

/// Sets a password with a code sent by email. Also the first login of someone
/// who was invited, because an invited person has no password yet.
class SetPasswordScreen extends StatefulWidget {
  const SetPasswordScreen({super.key});

  @override
  State<SetPasswordScreen> createState() => _SetPasswordScreenState();
}

class _SetPasswordScreenState extends State<SetPasswordScreen> {
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false, _sent = false;
  String? _error;
  int _tries = 0;

  @override
  void dispose() {
    for (final c in [_email, _code, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fail(String error) => setState(() {
    _error = error;
    _tries++;
  });

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on PartnerException catch (e) {
      if (mounted) _fail(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _send() {
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(_email.text.trim())) {
      return _fail('Enter a valid email address.');
    }
    _run(() async {
      await AppScope.of(context).repository.sendPasswordCode(_email.text);
      _sent = true;
    });
  }

  void _save() {
    if (_code.text.trim().isEmpty) {
      return _fail('Enter the code from the email.');
    }
    if (_password.text.length < 8) {
      return _fail('Use at least 8 characters.');
    }
    // The router opens the right screens once the person is signed in.
    _run(
      () => AppScope.of(
        context,
      ).session.setPassword(_email.text, _code.text, _password.text),
    );
  }

  void _leave() => context.canPop() ? context.pop() : context.go('/login');

  @override
  Widget build(BuildContext context) => AuthPage(
    title: 'Set password',
    onBack: _leave,
    step: _sent,
    ask: _sent ? 'Enter the code' : 'What is your email?',
    lead: _sent
        ? 'If ${_email.text.trim()} has an account, a code is on its way. '
              'Check the spam folder too.'
        : 'First login or forgotten password: enter your email and we will '
              'send you a code.',
    error: _error,
    tries: _tries,
    children: [
      if (!_sent)
        F1Field(
          label: 'Email',
          placeholder: 'you@company.com',
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.username],
          autocorrect: false,
        )
      else ...[
        F1Field(
          label: 'Code from the email',
          controller: _code,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
        ),
        F1PasswordField(
          label: 'New password (at least 8 characters)',
          controller: _password,
          autofillHints: const [AutofillHints.newPassword],
        ),
      ],
      F1Button.go(
        _sent ? 'Save and sign in' : 'Send code',
        loading: _busy,
        onPressed: _sent ? _save : _send,
      ),
      if (_sent)
        Center(child: F1Link('Send a new code', onTap: _busy ? null : _send)),
    ],
  );
}
