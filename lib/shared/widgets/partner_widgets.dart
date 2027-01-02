import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/config/app_config.dart';
import '../../core/data/partner_exception.dart';
import '../../core/models/shipment.dart';
import '../../core/models/weight_limits.dart';
import '../../design/design.dart';

String formatDate(DateTime d) => DateFormat('d MMM yyyy').format(d.toLocal());
String formatDay(DateTime d) => DateFormat('d MMM').format(d.toLocal());
String formatTime(DateTime d) =>
    DateFormat('h:mm a').format(d.toLocal()).toLowerCase();

void showMessage(BuildContext context, String text) =>
    showF1Toast(context, text);

/// Asks before an action goes ahead. True only when [action] was pressed.
/// [danger] turns that button red. The question goes away by itself once
/// [solved] is true; [until] says when to look.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
  String stay = 'Go back',
  bool danger = false,
  Listenable? until,
  bool Function()? solved,
}) async =>
    await showF1Sheet<bool>(
      // Above the tab bar as well.
      Navigator.of(context, rootNavigator: true).context,
      title: title,
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (until != null && solved != null) _CloseWhen(until, solved),
          Text(text, style: F1Text.body.copyWith(color: F1Colors.ink2)),
          const SizedBox(height: 20),
          ButtonPair(
            first: F1Button(
              stay,
              kind: F1ButtonKind.ghost,
              onPressed: () => Navigator.pop(sheet, false),
            ),
            second: F1Button(
              action,
              kind: danger ? F1ButtonKind.dangerSolid : F1ButtonKind.main,
              onPressed: () => Navigator.pop(sheet, true),
            ),
          ),
        ],
      ),
    ) ??
    false;

/// Takes its own sheet away, and never a page above it.
class _CloseWhen extends StatefulWidget {
  final Listenable until;
  final bool Function() solved;
  const _CloseWhen(this.until, this.solved);

  @override
  State<_CloseWhen> createState() => _CloseWhenState();
}

class _CloseWhenState extends State<_CloseWhen> {
  bool _closed = false;

  void _look() {
    final route = ModalRoute.of(context);
    if (_closed || !widget.solved() || route == null || !route.isActive) return;
    _closed = true;
    route.isCurrent
        ? Navigator.pop(context, false)
        : Navigator.of(context).removeRoute(route, false);
  }

  @override
  void initState() {
    super.initState();
    widget.until.addListener(_look);
  }

  @override
  void dispose() {
    widget.until.removeListener(_look);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Two buttons side by side. With very large letters they stand on top of each
/// other, so that no word is cut.
class ButtonPair extends StatelessWidget {
  final Widget first, second;
  const ButtonPair({super.key, required this.first, required this.second});

  @override
  Widget build(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) > 21
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [second, first],
        )
      : Row(
          spacing: 12,
          children: [
            Expanded(child: first),
            Expanded(child: second),
          ],
        );
}

/// A navy title bar with the page under it. The back button shows by itself
/// when there is a page to go back to.
class PartnerPage extends StatelessWidget {
  final String title;
  final String? subtitle;

  /// Under the title, in the navy bar.
  final Widget? header;
  final Widget body;
  final Widget? bottom;
  const PartnerPage({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.header,
    this.bottom,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: F1Colors.background,
    bottomNavigationBar: bottom,
    body: Column(
      children: [
        F1Header.bar(
          title: title,
          subtitle: subtitle,
          onBack: ModalRoute.canPopOf(context) ?? false
              ? () => Navigator.maybePop(context)
              : null,
          child: header,
        ),
        Expanded(child: body),
      ],
    ),
  );
}

/// One white card, which may be tapped.
class AppCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  /// Navy, thicker edge: this one is chosen.
  final bool selected;
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: F1Colors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: F1Radius.card,
      side: BorderSide(
        color: selected ? F1Colors.navy : F1Colors.line,
        width: selected ? 2 : 1,
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Labels at the left and their values at the right, in one card.
class Facts extends StatelessWidget {
  final List<(String, String)> rows;
  const Facts(this.rows, {super.key});

  @override
  Widget build(BuildContext context) => F1Panel(
    padding: EdgeInsets.zero,
    zones: [for (final (label, value) in rows) F1Fact(label, value)],
  );
}

enum NoticeKind {
  info(F1Colors.surface, F1Colors.line, F1Colors.navy),
  warning(F1Colors.amberTint, F1Colors.amber, F1Colors.amberInk),
  error(F1Colors.redTint, F1Colors.red, F1Colors.red),
  success(F1Colors.greenTint, F1Colors.green, F1Colors.greenInk);

  final Color fill, edge, mark;
  const NoticeKind(this.fill, this.edge, this.mark);
}

/// One or two sentences and at most one action, in the look of [F1Notice].
/// Before a truck is assigned, and before goods are loaded.
const carrierRisk =
    'From loading until delivery, your company is responsible if these goods '
    'are lost or damaged during the trip, not FLEET1. Make sure they are '
    'insured.';
const loadingRisk =
    'First count the packages and look for damage. If goods are already '
    'damaged, take photos and tell the sender and your company before you '
    'leave. From now until delivery, your transport company is responsible if '
    'they are lost or damaged during the trip.';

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
    final action = onAction == null
        ? null
        : F1Link(actionLabel!, onTap: onAction);
    // A long label goes under the text, a short one beside it.
    final below = action != null && actionLabel!.length > 12;
    return Semantics(
      liveRegion: kind == NoticeKind.error,
      child: Container(
        padding: EdgeInsets.fromLTRB(16, 12, 12, below ? 0 : 12),
        decoration: BoxDecoration(
          color: kind.fill,
          borderRadius: F1Radius.md,
          border: Border.all(color: kind.edge),
        ),
        child: Row(
          crossAxisAlignment: below || action == null
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            F1Icon(
              kind == NoticeKind.success ? F1Icons.check : F1Icons.alert,
              size: 20,
              color: kind.mark,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    text,
                    style: F1Text.body.copyWith(
                      fontSize: 14,
                      height: 20 / 14,
                      fontWeight: FontWeight.w500,
                      color: kind == NoticeKind.error ? F1Colors.red : null,
                    ),
                  ),
                  if (below)
                    Transform.translate(
                      offset: const Offset(-4, 0),
                      child: action,
                    ),
                ],
              ),
            ),
            if (!below && action != null) F1AtMost(share: .3, child: action),
          ],
        ),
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

/// Where [s] is on the five-step road, and the word for it.
(F1Status, String) badgeOf(Shipment s) => s.needsTruck
    ? (F1Status.booked, 'Needs a truck')
    : switch (s.status) {
        // Still at the hub, now with this transporter.
        ShipmentStatus.handedOver => (F1Status.atHub, 'Handed over'),
        ShipmentStatus.assigned when s.isAtPickup => (
          F1Status.assigned,
          'At pickup',
        ),
        ShipmentStatus.assigned when s.isGoingToPickup => (
          F1Status.assigned,
          'Going to pickup',
        ),
        _ => (F1Status.of(s.status.id), F1Status.of(s.status.id).label),
      };

class ShipmentBadge extends StatelessWidget {
  final Shipment shipment;
  const ShipmentBadge(this.shipment, {super.key});

  @override
  Widget build(BuildContext context) {
    final (status, label) = badgeOf(shipment);
    return F1Badge(status, label: label);
  }
}

/// The number plate and the driver's name, on one line when they fit.
class TruckAndDriver extends StatelessWidget {
  final Shipment shipment;
  const TruckAndDriver(this.shipment, {super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      if (shipment.truckNumber != null) F1Plate(shipment.truckNumber!),
      if (shipment.driverName != null)
        Text(shipment.driverName!, style: F1Text.sub),
    ],
  );
}

/// One shipment in a list, for both roles.
class ShipmentCard extends StatelessWidget {
  final Shipment shipment;
  final VoidCallback onTap;

  /// Between the words and the number plate.
  final Widget? middle;

  /// Under everything else: a button.
  final Widget? foot;
  const ShipmentCard({
    super.key,
    required this.shipment,
    required this.onTap,
    this.middle,
    this.foot,
  });

  @override
  Widget build(BuildContext context) {
    final s = shipment;
    final facts = [
      s.code,
      s.goods,
      '${s.packages} package${s.packages == 1 ? '' : 's'}',
      if (s.weightKg != null) kg(s.weightKg!).replaceAll(' ', '\u00A0'),
    ].join(' · ');
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(
                child: F1Route(
                  s.pickup.city,
                  s.receiver.city,
                  style: F1Text.name,
                ),
              ),
              F1AtMost(share: .4, child: ShipmentBadge(s)),
            ],
          ),
          const SizedBox(height: 2),
          Text(facts, style: F1Text.sub),
          if (s.pickupDate != null && s.status == ShipmentStatus.assigned)
            Text('Pickup ${formatDate(s.pickupDate!)}', style: F1Text.sub),
          ?middle,
          if (s.truckNumber != null || s.driverName != null) ...[
            const SizedBox(height: 8),
            TruckAndDriver(s),
          ],
          if (foot != null) ...[const SizedBox(height: 12), foot!],
        ],
      ),
    );
  }
}

/// A page or list that could not load, with the reason.
class LoadFailed extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const LoadFailed(this.error, {super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) => F1LoadFailed(
    title: 'Could not load',
    body: messageOf(error),
    onRetry: onRetry,
  );
}

/// Grey cards that stand where a list or page will be.
class LoadingCards extends StatelessWidget {
  final List<double> heights;
  const LoadingCards({super.key, this.heights = const [108, 108, 108]});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: Column(
      spacing: 12,
      children: [
        for (final h in heights) F1Skeleton(height: h, radius: F1Radius.card),
      ],
    ),
  );
}
