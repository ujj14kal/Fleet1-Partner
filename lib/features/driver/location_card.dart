import 'package:flutter/material.dart';

import '../../core/data/partner_exception.dart';
import '../../core/location/location_access.dart';
import '../../core/location/location_sharing.dart';
import '../../core/models/shipment.dart';
import '../../core/state/app_scope.dart';
import '../../shared/widgets/partner_widgets.dart';

/// Why, what and until when, in plain words. Google Play also wants this shown
/// before the phone's own question.
const _why =
    'Fleet1 Network uses your location to show the customer where the truck is '
    'on the map.\n\n'
    'It starts now and stops by itself after delivery. It also works when the '
    'app is closed or the screen is off. A notification stays on while your '
    'location is shared.';

/// Starts sharing for [s], asking for whatever is missing. A refusal never
/// stops the trip: the shipment then shows a card to turn it on later.
/// False when the phone's settings were opened instead.
/// [wholeTruck]: for everything on the truck, after a step for many shipments.
Future<bool> shareLocation(
  BuildContext context,
  Shipment s, {
  bool wholeTruck = false,
}) async {
  final location = AppScope.of(context).location;
  if (!location.available || !s.isFollowed) return true;
  if (!wholeTruck &&
      location.isOnFor(s.id, s.truckId) &&
      location.problem == null) {
    return true;
  }
  try {
    var problem = await location.access.check();
    if (problem == AccessProblem.notAllowed) {
      if (!context.mounted || !await _explain(context, problem!)) return true;
      problem = await location.access.request();
      // The person just said no. The red card stays for a change of mind.
      if (problem == AccessProblem.notAllowed) return true;
    }
    if (problem == null) {
      await location.start(s, wholeTruck: wholeTruck);
      return true;
    }
    // Only the settings can solve it. Sharing starts on the way back.
    if (!context.mounted || !await _explain(context, problem)) return true;
    location.startAfterSettings(s, wholeTruck: wholeTruck);
    await location.access.openSettings(problem);
    return false;
  } on PartnerException catch (e) {
    if (context.mounted) {
      showMessage(context, 'Location is not shared yet. ${e.message}');
    }
    return true;
  }
}

Future<bool> _explain(BuildContext context, AccessProblem problem) => confirm(
  context,
  title: switch (problem) {
    AccessProblem.notAllowed => 'Share your location on this trip?',
    AccessProblem.blocked => 'Location is not allowed',
    AccessProblem.roughOnly => 'Exact location is needed',
    AccessProblem.off => 'Location is switched off',
  },
  text: switch (problem) {
    AccessProblem.notAllowed => _why,
    AccessProblem.blocked =>
      '$_why\n\nOpen settings, then Permissions, then Location, and choose '
          '"Allow only while using the app".',
    AccessProblem.roughOnly =>
      'The phone gives only a rough area, so the truck would be in the wrong '
          'place on the map. Switch on "Use precise location".',
    AccessProblem.off =>
      'Switch on Location on this phone, so the customer can see the truck.',
  },
  action: problem == AccessProblem.notAllowed ? 'Continue' : 'Open settings',
);

/// How the sharing for one shipment is going. Shown while the truck is at work for it.
class LocationCard extends StatelessWidget {
  final Shipment shipment;
  final bool wholeTruck;
  const LocationCard({
    super.key,
    required this.shipment,
    this.wholeTruck = false,
  });

  @override
  Widget build(BuildContext context) {
    final location = AppScope.of(context).location;
    return ListenableBuilder(
      listenable: location,
      builder: (context, _) {
        final on = location.isOnFor(shipment.id, shipment.truckId);
        if (!on || location.problem != null) {
          return Notice(
            on
                ? _problemText(location.problem!)
                : 'The customer cannot see the truck. Your location is not '
                      'shared.',
            kind: NoticeKind.error,
            actionLabel: 'Turn on',
            onAction: () =>
                shareLocation(context, shipment, wholeTruck: wholeTruck),
          );
        }
        final waiting = location.status.waiting;
        return Column(
          children: [
            waiting > 1
                ? const Notice(
                    'No network. Your location is saved on the phone and will '
                    'be sent when the network is back.',
                    kind: NoticeKind.warning,
                  )
                : const Notice(
                    'Your location is shared with the customer. It stops by '
                    'itself after delivery.',
                    kind: NoticeKind.success,
                  ),
            if (location.wasStopped) ...[
              const SizedBox(height: 10),
              Notice(
                'The phone had stopped the sharing. To prevent this, open '
                'Battery on the next page and choose "Unrestricted".',
                kind: NoticeKind.warning,
                actionLabel: 'Battery settings',
                onAction: location.access.openBatterySettings,
              ),
            ],
          ],
        );
      },
    );
  }
}

String _problemText(AccessProblem p) => switch (p) {
  AccessProblem.off =>
    'Location is switched off on this phone. The customer cannot see the truck.',
  AccessProblem.roughOnly =>
    'Exact location is not allowed. The customer cannot see the truck.',
  _ => 'Location is not allowed. The customer cannot see the truck.',
};

/// On the list of jobs: only when a running trip is not being shared.
class LocationProblemNotice extends StatelessWidget {
  const LocationProblemNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final LocationSharing location = AppScope.of(context).location;
    return ListenableBuilder(
      listenable: location,
      builder: (context, _) {
        final problem = location.problem;
        if (problem == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Notice(
            _problemText(problem),
            kind: NoticeKind.error,
            actionLabel: 'Settings',
            onAction: () => location.access.openSettings(problem),
          ),
        );
      },
    );
  }
}
