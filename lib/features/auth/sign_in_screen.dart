import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/data/partner_exception.dart';
import '../../core/data/sample_partner_repository.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/session.dart';
import '../../core/theme/inter.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/partner_widgets.dart';

/// Email and password with a real backend; a labelled choice of role in sample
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

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn(String email, String password) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).session.signIn(email, password);
    } on PartnerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sample = AppScope.of(context).sample != null;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset(
                        'assets/images/logo_fleet1.png',
                        height: 96,
                        semanticLabel: 'FLEET1',
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'FLEET1 Partner',
                    textAlign: TextAlign.center,
                    style: inter(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primaryNavy,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'For transporters and drivers',
                    textAlign: TextAlign.center,
                    style: inter(fontSize: 14, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 28),
                  if (_error != null) ...[
                    Notice(_error!, kind: NoticeKind.error),
                    const SizedBox(height: 16),
                  ],
                  if (sample) ..._sampleRoles() else ..._loginForm(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _sampleRoles() => [
    const Notice(
      'Sample mode. No login is needed and nothing is saved on a server. '
      'Choose which role to try.',
      kind: NoticeKind.warning,
    ),
    const SizedBox(height: 16),
    _RoleCard(
      icon: Icons.apartment_rounded,
      title: 'Try as transporter manager',
      text: 'See assignments, choose trucks and drivers',
      onTap: () => _signIn(SamplePartnerRepository.managerEmail, ''),
    ),
    const SizedBox(height: 12),
    _RoleCard(
      icon: Icons.local_shipping_rounded,
      title: 'Try as driver',
      text: 'See jobs, scan packages, complete deliveries',
      onTap: () => _signIn(SamplePartnerRepository.driverEmail, ''),
    ),
  ];

  List<Widget> _loginForm() => [
    TextField(
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.username],
      autocorrect: false,
      decoration: const InputDecoration(labelText: 'Email'),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _password,
      obscureText: true,
      autofillHints: const [AutofillHints.password],
      decoration: const InputDecoration(labelText: 'Password'),
    ),
    const SizedBox(height: 20),
    ElevatedButton(
      onPressed: _busy
          ? null
          : () => _email.text.trim().isEmpty || _password.text.isEmpty
                ? setState(() => _error = 'Enter your email and password.')
                : _signIn(_email.text, _password.text),
      child: Text(_busy ? 'Signing in…' : 'Sign in'),
    ),
    const SizedBox(height: 8),
    TextButton(
      onPressed: _busy ? null : () => context.go('/login/password'),
      child: const Text('First login or forgot password?'),
    ),
    const SizedBox(height: 8),
    Text(
      'Your transporter or FLEET1 creates your login.',
      textAlign: TextAlign.center,
      style: inter(fontSize: 13, color: AppColors.textSecondary),
    ),
    TextButton.icon(
      onPressed: () => writeToSupport(context),
      icon: const Icon(Icons.support_agent_rounded),
      label: const Text('Need help? $supportEmail'),
    ),
  ];
}

class _RoleCard extends StatelessWidget {
  final IconData icon;
  final String title, text;
  final VoidCallback onTap;
  const _RoleCard({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => AppCard(
    onTap: onTap,
    child: Row(
      children: [
        Icon(icon, size: 30, color: AppColors.primaryNavy),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: inter(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                text,
                style: inter(fontSize: 13, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
      ],
    ),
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
            ? CenterMessage(
                icon: Icons.cloud_off_rounded,
                title: 'Could not connect',
                text: 'Check your network and try again.',
                onRetry: session.restore,
              )
            : const Center(child: CircularProgressIndicator()),
      ),
    );
  }
}
