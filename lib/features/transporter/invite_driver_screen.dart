import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../design/design.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../auth/login_number.dart';

/// Adds a driver to the manager's company. The mobile number is needed: it is
/// how the driver signs in and how people reach them on the road.
class InviteDriverScreen extends StatefulWidget {
  const InviteDriverScreen({super.key});

  @override
  State<InviteDriverScreen> createState() => _InviteDriverScreenState();
}

class _InviteDriverScreenState extends State<InviteDriverScreen> {
  late final _app = AppScope.of(context);
  final _invite = SendAction();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _invite.dispose();
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim(), email = _email.text.trim().toLowerCase();
    final phone = _phone.text;
    if (name.isEmpty) {
      return setState(() => _error = "Enter the driver's name.");
    }
    if (phone.isEmpty) {
      return setState(() => _error = "Enter the driver's mobile number.");
    }
    final problem = _app.repository.hasPhoneLogin || email.isNotEmpty
        ? loginDetailsProblem(phone, email)
        : 'Enter an email address. The driver signs in with it.';
    if (problem != null) return setState(() => _error = problem);
    setState(() => _error = null);
    try {
      final sent = await _invite.run('$email|$phone|$name', (key) async {
        await _app.repository.inviteDriver(
          email: email,
          phone: phone,
          fullName: name,
          key: key,
        );
        return true;
      });
      if (sent == null) return;
      _app.fleetVersion.value++;
      if (!mounted) return;
      showMessage(
        context,
        // Nobody writes to someone without an email.
        email.isEmpty
            ? 'Added. Tell $name to sign in with +91 ${spacedNumber(phone)}.'
            : _app.sample != null
            ? 'Sample mode: no email was sent to $email'
            : 'Invitation sent to $email',
      );
      Navigator.pop(context);
    } on PartnerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => PartnerPage(
    title: 'Add driver',
    body: ListView(
      padding: const EdgeInsets.all(F1Space.gutter),
      children: [
        const SampleNotice(text: 'Sample mode: no email will be sent.'),
        F1Field(
          label: "Driver's full name",
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 16),
        LoginNumberField(controller: _phone),
        const SizedBox(height: 16),
        F1Field(
          label: _app.repository.hasPhoneLogin
              ? 'Email address (if they use one)'
              : 'Email address',
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
        ),
        const SizedBox(height: 16),
        Notice(
          _app.repository.hasPhoneLogin
              ? 'With a mobile number the driver signs in to Fleet1 Partner '
                    'with a code by SMS. With an email they set a password.'
              : 'The driver gets an email to set up a login. After that, only '
                    'your company can give them shipments.',
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Notice(_error!, kind: NoticeKind.error),
        ],
        const SizedBox(height: 20),
        ListenableBuilder(
          listenable: _invite,
          builder: (_, _) => F1Button.go(
            'Add driver',
            loading: _invite.sending,
            onPressed: _submit,
          ),
        ),
      ],
    ),
  );
}
