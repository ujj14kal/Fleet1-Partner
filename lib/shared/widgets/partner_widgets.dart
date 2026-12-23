import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/config/app_config.dart';
import '../../core/constants/app_colors.dart';
import '../../core/models/shipment.dart';
import '../../core/theme/inter.dart';

String formatDate(DateTime d) => DateFormat('d MMM yyyy').format(d.toLocal());
String formatDateTime(DateTime d) =>
    DateFormat('d MMM, hh:mm a').format(d.toLocal());
String formatTime(DateTime d) => DateFormat('hh:mm a').format(d.toLocal());

void showMessage(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

/// Asks before an action goes ahead. True only when [action] was pressed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Go back'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class AppCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: AppColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text.toUpperCase(),
      style: inter(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: AppColors.textSecondary,
        letterSpacing: 0.8,
      ),
    ),
  );
}

/// Label on the left, value on the right.
class InfoRow extends StatelessWidget {
  final String label, value;
  const InfoRow(this.label, this.value, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: LayoutBuilder(
      builder: (_, box) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The label takes what it needs, at most half; the value gets the rest.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
            child: Text(
              label,
              style: inter(fontSize: 13, color: AppColors.textSecondary),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

enum NoticeKind { info, warning, error, success }

class Notice extends StatelessWidget {
  final String text;
  final NoticeKind kind;
  final String? actionLabel;
  final VoidCallback? onAction;
  const Notice(
    this.text, {
    super.key,
    this.kind = NoticeKind.info,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, border, color, icon) = switch (kind) {
      NoticeKind.info => (
        AppColors.navyLight,
        AppColors.borderMedium,
        AppColors.primaryNavy,
        Icons.info_outline_rounded,
      ),
      NoticeKind.warning => (
        AppColors.amberLight,
        AppColors.amberBorder,
        AppColors.textPrimary,
        Icons.warning_amber_rounded,
      ),
      NoticeKind.error => (
        AppColors.redLight,
        AppColors.redBorder,
        AppColors.secondaryRed,
        Icons.error_outline_rounded,
      ),
      NoticeKind.success => (
        AppColors.greenLight,
        AppColors.greenBorder,
        AppColors.textPrimary,
        Icons.check_circle_outline_rounded,
      ),
    };
    // A long label goes under the text, a short one beside it.
    final below = onAction != null && actionLabel!.length > 12;
    final action = onAction == null
        ? null
        : TextButton(
            onPressed: onAction,
            style: below
                ? TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    alignment: Alignment.centerLeft,
                  )
                : null,
            child: Text(actionLabel!),
          );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: inter(fontSize: 13, height: 1.4, color: color),
                ),
                if (below) action!,
              ],
            ),
          ),
          if (!below) ?action,
        ],
      ),
    );
  }
}

/// Says plainly that nothing on screen is real. Empty with a real backend.
class SampleNotice extends StatelessWidget {
  final String text;
  const SampleNotice({
    super.key,
    this.text = 'Sample data. Nothing here is a real shipment.',
  });

  @override
  Widget build(BuildContext context) => AppConfig.useSampleData
      ? Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Notice(text, kind: NoticeKind.warning),
        )
      : const SizedBox.shrink();
}

/// Main button. Shows progress and ignores taps while [loading].
class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool loading;
  final VoidCallback? onPressed;
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: ElevatedButton(
      onPressed: loading ? null : onPressed,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading)
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (icon != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Icon(icon, size: 20),
            ),
          Flexible(
            child: Text(
              loading ? 'Sending…' : label,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    ),
  );
}

Color statusColor(ShipmentStatus s) => switch (s) {
  ShipmentStatus.pending => AppColors.textSecondary,
  ShipmentStatus.assigned || ShipmentStatus.atHub => const Color(0xFF1D4ED8),
  ShipmentStatus.pickedUp ||
  ShipmentStatus.handedOver => const Color(0xFF92600A),
  ShipmentStatus.toTransporter ||
  ShipmentStatus.toReceiver => const Color(0xFF6D28D9),
  ShipmentStatus.delivered => const Color(0xFF047A3F),
  ShipmentStatus.cancelled => AppColors.secondaryRed,
};

class StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  const StatusBadge({super.key, required this.label, required this.color});
  StatusBadge.of(Shipment s, {super.key})
    : label = s.needsTruck ? 'Needs a truck' : s.status.label,
      color = s.needsTruck ? const Color(0xFF92600A) : statusColor(s.status);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(100),
    ),
    child: Text(
      label,
      style: inter(fontSize: 11, fontWeight: FontWeight.w700, color: color),
    ),
  );
}

/// One shipment in a list, for both roles.
class ShipmentCard extends StatelessWidget {
  final Shipment shipment;
  final VoidCallback onTap;
  const ShipmentCard({super.key, required this.shipment, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = shipment;
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                s.code,
                style: inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              StatusBadge.of(s),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            s.route,
            style: inter(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [
              s.goods,
              '${s.packages} package${s.packages == 1 ? '' : 's'}',
              if (s.truckNumber != null) s.truckNumber!,
            ].join(' · '),
            style: inter(fontSize: 13, color: AppColors.textSecondary),
          ),
          if (s.pickupDate != null && s.status == ShipmentStatus.assigned)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Pickup ${formatDate(s.pickupDate!)}',
                style: inter(fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fills the space of a list or page that could not load, or is empty.
class CenterMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? text;
  final VoidCallback? onRetry;
  const CenterMessage({
    super.key,
    required this.icon,
    required this.title,
    this.text,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: AppColors.textMuted),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: inter(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          if (text != null) ...[
            const SizedBox(height: 6),
            Text(
              text!,
              textAlign: TextAlign.center,
              style: inter(fontSize: 13, color: AppColors.textSecondary),
            ),
          ],
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    ),
  );
}
