import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/state/app_scope.dart';
import '../../core/theme/inter.dart';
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
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Scans still waiting'),
          content: Text(
            '$waiting not sent yet. They stay on this phone and are sent the '
            'next time you sign in here.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Stay'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Sign out'),
            ),
          ],
        ),
      );
      if (leave != true) return;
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
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: AppColors.primaryAmber,
                child: Text(
                  account.initials,
                  style: inter(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: AppColors.supportDark,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.name,
                      style: inter(fontSize: 19, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      account.roleLabel,
                      style: inter(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (account.isDriver) WaitingScans(queue: app.scans),
          AppCard(
            child: Column(
              children: [
                InfoRow('Company', account.organisationName),
                InfoRow('Phone', account.phone ?? 'Not added'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'To change these details, contact '
            '${account.isDriver ? 'your transporter' : 'FLEET1 operations'}.',
            style: inter(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => writeToSupport(context),
            icon: const Icon(Icons.support_agent_rounded),
            label: const Text('Need help? $supportEmail'),
          ),
          const SizedBox(height: 16),
          if (sample != null) ...[
            const SectionLabel('Sample mode'),
            AppCard(
              padding: EdgeInsets.zero,
              child: SwitchListTile(
                title: const Text('Pretend there is no network'),
                subtitle: const Text(
                  'Shows how lists, scans and buttons behave offline',
                ),
                value: sample.offline,
                onChanged: (value) {
                  setState(() => sample.offline = value);
                  if (!value) app.scans.flush();
                },
              ),
            ),
            const SizedBox(height: 24),
          ],
          OutlinedButton.icon(
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign out'),
            onPressed: _signOut,
          ),
        ],
      ),
    );
  }
}
