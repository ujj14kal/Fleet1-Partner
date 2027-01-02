import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';

import '../../core/data/partner_exception.dart';
import '../../core/models/account.dart';
import '../../core/state/app_scope.dart';
import '../../core/state/send_action.dart';
import '../../design/design.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/fresh_when_seen.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../driver/waiting_scans.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with FreshWhenSeen<ProfileScreen> {
  @override
  void refresh() => _refresh();

  late final _app = AppScope.of(context);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    await _app.session.refresh();
    if (mounted) setState(() {});
  }

  Future<void> _rename(Account account) async {
    final saved = await showF1Sheet<bool>(
      Navigator.of(context, rootNavigator: true).context,
      title: 'Company name',
      builder: (_) => _RenameSheet(account.organisationName),
    );
    if (saved != true || !mounted) return;
    await _refresh();
    if (mounted) showMessage(context, 'Company name saved.');
  }

  Future<void> _signOut() async {
    final app = AppScope.of(context);
    final waiting = app.scans.waitingCount;
    if (waiting > 0) {
      final leave = await confirm(
        context,
        title: 'Scans still waiting',
        text:
            '$waiting not sent yet. They stay on this phone and are sent the '
            'next time you sign in here.',
        stay: 'Stay',
        action: 'Sign out',
        danger: true,
      );
      if (!leave) return;
    }
    await app.session.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final account = app.session.account;
    final sample = app.sample;
    if (account == null) return const Scaffold();
    return Scaffold(
      backgroundColor: F1Colors.background,
      body: Column(
        children: [
          _header(account),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              children: [
                if (account.isDriver) WaitingScans(queue: app.scans),
                Facts([
                  ('Company', account.organisationName),
                  ('Phone', account.phone ?? 'Not added'),
                ]),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    account.isDriver
                        ? 'To change these details, contact your transporter.'
                        : 'To change your phone number, contact FLEET1 '
                              'operations.',
                    style: F1Text.sub,
                  ),
                ),
                const SizedBox(height: 18),
                F1Panel(
                  padding: EdgeInsets.zero,
                  zones: [
                    if (!account.isDriver)
                      F1Row(
                        title: 'Change company name',
                        sub: 'FLEET1 and your customers see it too',
                        onTap: () => _rename(account),
                      ),
                    F1Row(
                      leading: const F1Icon(
                        F1Icons.alert,
                        size: 18,
                        color: F1Colors.ink2,
                      ),
                      title: 'Report an issue',
                      sub: 'Tell FLEET1 what is wrong',
                      onTap: () => context.push(
                        account.isDriver ? '/d/support/new' : '/t/support/new',
                      ),
                    ),
                    F1Row(
                      leading: const F1Icon(
                        F1Icons.settings,
                        size: 18,
                        color: F1Colors.ink2,
                      ),
                      title: 'Help and support',
                      sub: 'Your issues, and the answers from FLEET1',
                      onTap: () => context.push(
                        account.isDriver ? '/d/support' : '/t/support',
                      ),
                    ),
                    F1Row(
                      title: 'Terms of service',
                      sub: 'Who is responsible for what',
                      onTap: () => openTerms(context),
                    ),
                    F1Row(
                      title: 'Privacy policy',
                      sub: 'What is stored, and why',
                      onTap: () => openPrivacyPolicy(context),
                    ),
                    if (sample != null)
                      F1Row(
                        title: 'Pretend there is no network',
                        sub:
                            'Sample mode: shows how lists, scans and buttons '
                            'behave offline',
                        trailing: F1Switch(
                          value: sample.offline,
                          onChanged: (value) {
                            setState(() => sample.offline = value);
                            if (!value) app.scans.flush();
                          },
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                F1Button(
                  'Sign out',
                  kind: F1ButtonKind.danger,
                  onPressed: _signOut,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(Account account) => F1Header(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: F1Space.gutter),
      child: Row(
        spacing: 16,
        children: [
          F1Avatar(account.name, size: 56, round: false),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    account.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: F1Text.title.copyWith(color: F1Colors.onNavy),
                  ),
                ),
                Text(
                  account.roleLabel,
                  style: F1Text.sub.copyWith(color: F1Colors.onNavy),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _RenameSheet extends StatefulWidget {
  final String name;
  const _RenameSheet(this.name);

  @override
  State<_RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends State<_RenameSheet> {
  final _send = SendAction();
  late final _name = TextEditingController(text: widget.name);
  String? _error;

  @override
  void dispose() {
    _send.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      return setState(() => _error = 'Enter the name of your company.');
    }
    if (name == widget.name) return Navigator.pop(context);
    setState(() => _error = null);
    final repository = AppScope.of(context).repository;
    try {
      final done = await _send.run(name, (key) async {
        await repository.renameCompany(name: name, key: key);
        return true;
      });
      if (done == true && mounted) Navigator.pop(context, true);
    } on PartnerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      F1Field(
        label: 'Company name',
        controller: _name,
        maxLength: 200,
        textCapitalization: TextCapitalization.words,
      ),
      if (_error != null) Notice(_error!, kind: NoticeKind.error),
      ListenableBuilder(
        listenable: _send,
        builder: (_, _) =>
            F1Button('Save', loading: _send.sending, onPressed: _save),
      ),
    ],
  );
}
