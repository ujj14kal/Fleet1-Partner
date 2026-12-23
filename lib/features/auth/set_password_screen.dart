import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/state/app_scope.dart';
import '../../core/theme/inter.dart';
import '../../shared/widgets/partner_widgets.dart';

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

  @override
  void dispose() {
    for (final c in [_email, _code, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on PartnerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _send() {
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(_email.text.trim())) {
      return setState(() => _error = 'Enter a valid email address.');
    }
    _run(() async {
      await AppScope.of(context).repository.sendPasswordCode(_email.text);
      _sent = true;
    });
  }

  void _save() {
    if (_code.text.trim().isEmpty) {
      return setState(() => _error = 'Enter the code from the email.');
    }
    if (_password.text.length < 8) {
      return setState(() => _error = 'Use at least 8 characters.');
    }
    // The router opens the right screens once the person is signed in.
    _run(
      () => AppScope.of(
        context,
      ).session.setPassword(_email.text, _code.text, _password.text),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Set password')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (_sent)
          Notice(
            'If ${_email.text.trim()} has an account, a code is on its way. '
            'Check the spam folder too.',
            kind: NoticeKind.success,
          )
        else
          Text(
            'First login or forgotten password: enter your email and we will '
            'send you a code.',
            style: inter(fontSize: 14),
          ),
        const SizedBox(height: 20),
        if (!_sent)
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Email'),
          )
        else ...[
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            decoration: const InputDecoration(labelText: 'Code from the email'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.newPassword],
            decoration: const InputDecoration(
              labelText: 'New password (at least 8 characters)',
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 16),
          Notice(_error!, kind: NoticeKind.error),
        ],
        const SizedBox(height: 20),
        ElevatedButton(
          onPressed: _busy ? null : (_sent ? _save : _send),
          child: Text(
            _busy
                ? 'Please wait…'
                : _sent
                ? 'Save and sign in'
                : 'Send code',
          ),
        ),
        if (_sent)
          TextButton(
            onPressed: _busy ? null : _send,
            child: const Text('Send a new code'),
          ),
      ],
    ),
  );
}
