import 'package:flutter/material.dart';

import '../../core/models/account.dart';
import '../../core/state/app_scope.dart';
import '../../design/design.dart';
import '../../shared/actions.dart';
import '../../shared/widgets/partner_widgets.dart';
import '../driver/waiting_scans.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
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
                    'To change these details, contact '
                    '${account.isDriver ? 'your transporter' : 'FLEET1 operations'}.',
                    style: F1Text.sub,
                  ),
                ),
                const SizedBox(height: 18),
                F1Panel(
                  padding: EdgeInsets.zero,
                  zones: [
                    F1Row(
                      leading: const F1Icon(
                        F1Icons.settings,
                        size: 18,
                        color: F1Colors.ink2,
                      ),
                      title: 'Help and support',
                      sub: supportEmail,
                      onTap: () => writeToSupport(context),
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
