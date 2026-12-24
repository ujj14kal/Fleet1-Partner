import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/data/partner_exception.dart';
import '../../core/data/sample_partner_repository.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/session.dart';
import '../../design/design.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/partner_widgets.dart';
import 'auth_page.dart';
import 'boot_view.dart';
import 'login_ways.dart';
import 'phone_code_screen.dart';

/// Mobile number, email or Google with a real backend; a labelled choice of role in sample
/// mode. The router opens the right screens once the role is known.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  int _tries = 0;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _fail(String error) => setState(() {
    _error = error;
    _tries++;
  });

  Future<void> _signIn(Future<void> Function(Session session) way) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await way(AppScope.of(context).session);
    } on PartnerException catch (e) {
      if (mounted) _fail(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _submit() => _email.text.trim().isEmpty || _password.text.isEmpty
      ? _fail('Enter your email and password.')
      : _signIn((s) => s.signIn(_email.text, _password.text));

  Future<void> _sendCode(String? number) async {
    if (number == null) return _fail('Enter a 10-digit mobile number.');
    final app = AppScope.of(context);
    Future<String?> tried(Future<void> Function() action) async {
      try {
        await action();
        return null;
      } on PartnerException catch (e) {
        return e.message;
      }
    }

    Future<String?> send() => tried(() => app.repository.sendPhoneCode(number));
    setState(() => _error = null);
    final error = await send();
    if (!mounted) return;
    if (error != null) return _fail(error);
    // The router closes this page once the role is known.
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PhoneCodeScreen(
          number: number,
          read: app.repository.readCode,
          onResend: send,
          onCode: (code) => tried(() => app.session.signInWithPhone(code)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sample = AppScope.of(context).sample != null;
    return Stack(
      children: [
        LoginPage(
          lead: 'Fleet1 Partner, for transporters and drivers',
          form: Shake(
            tries: _tries,
            child: AutofillGroup(
              child: sample
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _sampleRoles(),
                    )
                  : _loginForm(),
            ),
          ),
        ),
        if (_busy) const Positioned.fill(child: BootView('Signing you in…')),
      ],
    );
  }

  List<Widget> _sampleRoles() => [
    if (_error != null) ...[AuthError(_error!), const SizedBox(height: 16)],
    const Notice(
      'Sample mode. No login is needed and nothing is saved on a server. '
      'Choose which role to try.',
      kind: NoticeKind.warning,
    ),
    const SizedBox(height: 16),
    F1Panel(
      padding: EdgeInsets.zero,
      zones: [
        F1Row(
          leading: const F1Icon(F1Icons.profile),
          title: 'Try as transporter manager',
          sub: 'See assignments, choose trucks and drivers',
          onTap: () => _signIn(
            (s) => s.signIn(SamplePartnerRepository.managerEmail, ''),
          ),
        ),
        F1Row(
          leading: const F1Icon(F1Icons.fullTruck),
          title: 'Try as driver',
          sub: 'See jobs, scan packages, complete deliveries',
          onTap: () =>
              _signIn((s) => s.signIn(SamplePartnerRepository.driverEmail, '')),
        ),
      ],
    ),
  ];

  Widget _loginForm() {
    final can = AppScope.of(context).repository;
    return LoginWays(
      hasPhone: can.hasPhoneLogin,
      hasGoogle: can.hasGoogleLogin,
      emailForm: _emailForm(),
      onNumber: _sendCode,
      onGoogle: () => _signIn((s) => s.signInWithGoogle()),
      onChanged: () {
        if (_error != null) setState(() => _error = null);
      },
      phoneError: _error == null ? null : AuthError(_error!),
      foot: [
        Column(
          children: [
            Text(
              'Your transporter or FLEET1 creates your login.',
              textAlign: TextAlign.center,
              style: F1Text.sub,
            ),
            F1Link(
              'Need help? $supportEmail',
              onTap: () => writeToSupport(context),
            ),
          ],
        ),
      ],
    );
  }

  Widget _emailForm() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      F1Field(
        label: 'Email',
        placeholder: 'you@company.com',
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.username],
        autocorrect: false,
      ),
      const SizedBox(height: 16),
      F1PasswordField(
        placeholder: 'Your password',
        controller: _password,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: F1Link(
          'First login or forgot password?',
          onTap: () => context.go('/login/password'),
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 4),
        AuthError(_error!),
        const SizedBox(height: 8),
      ],
      const SizedBox(height: 8),
      Stack(
        alignment: Alignment.center,
        children: [
          F1Button('Sign in', onPressed: _submit),
          const Positioned(
            right: 20,
            child: IgnorePointer(
              child: F1Icon(F1Icons.arrow, color: F1Colors.ink),
            ),
          ),
        ],
      ),
    ],
  );
}

/// Shown while an earlier sign-in is checked, or when that check fails.
class StartScreen extends StatelessWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    return Scaffold(
      body: ListenableBuilder(
        listenable: session,
        builder: (context, _) => session.status == SessionStatus.startFailed
            ? F1LoadFailed(
                title: 'Could not connect',
                body: 'Check your network and try again.',
                onRetry: session.restore,
              )
            : const BootView('Getting things ready…'),
      ),
    );
  }
}
