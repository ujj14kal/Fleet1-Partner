import 'package:flutter/material.dart';

import '../../core/phone/phone_settings.dart';
import '../../core/state/app_scope.dart';
import 'partner_widgets.dart';

/// Only while the phone keeps this app's notifications back. Goes away by
/// itself when the person has turned them on.
class NotificationsOffNotice extends StatelessWidget {
  const NotificationsOffNotice({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: AppScope.of(context).push.off,
    builder: (_, off, _) => off
        ? Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Notice(
              'Notifications are off. You will not hear about new trips.',
              kind: NoticeKind.warning,
              actionLabel: 'Turn on',
              onAction: () => PhoneSettings.turnOn(PhoneSetting.notifications),
            ),
          )
        : const SizedBox.shrink(),
  );
}
