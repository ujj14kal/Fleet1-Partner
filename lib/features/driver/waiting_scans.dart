import 'package:flutter/material.dart';

import '../../core/state/scan_queue.dart';
import '../../shared/widgets/partner_widgets.dart';

/// "3 scans waiting to send", shown only while there are some.
class WaitingScans extends StatelessWidget {
  final ScanQueue queue;
  const WaitingScans({super.key, required this.queue});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: queue,
    builder: (_, _) {
      final n = queue.waitingCount;
      if (n == 0) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Notice(
          '$n scan${n == 1 ? '' : 's'} saved on this phone, waiting to send',
          kind: NoticeKind.warning,
          actionLabel: queue.sending ? 'Sending…' : 'Send now',
          onAction: queue.flush,
        ),
      );
    },
  );
}
