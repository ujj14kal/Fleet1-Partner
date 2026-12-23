import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../shared/widgets/partner_widgets.dart';

/// Invites a driver to the manager's company by email.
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
  String? _error;

  @override
  void dispose() {
    _invite.dispose();
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim(), email = _email.text.trim().toLowerCase();
    if (name.isEmpty) {
      return setState(() => _error = "Enter the driver's name.");
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return setState(() => _error = 'Enter a valid email address.');
    }
    setState(() => _error = null);
    try {
      final sent = await _invite.run('$email|$name', (key) async {
        await _app.repository.inviteDriver(
          email: email,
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
        _app.sample != null
            ? 'Sample mode: no email was sent to $email'
            : 'Invitation sent to $email',
      );
      Navigator.pop(context);
    } on PartnerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Invite driver')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SampleNotice(text: 'Sample mode: no email will be sent.'),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: "Driver's full name"),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Email address'),
        ),
        const SizedBox(height: 14),
        const Notice(
          'The driver gets an email to set up a login. After that, only your '
          'company can give them shipments.',
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          Notice(_error!, kind: NoticeKind.error),
        ],
        const SizedBox(height: 20),
        ListenableBuilder(
          listenable: _invite,
          builder: (_, _) => PrimaryButton(
            label: 'Send invitation',
            loading: _invite.sending,
            onPressed: _submit,
          ),
        ),
      ],
    ),
  );
}
