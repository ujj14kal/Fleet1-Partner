import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/data/partner_exception.dart';
import '../core/models/weight_limits.dart';
import '../core/models/shipment.dart';
import '../design/design.dart';
import 'widgets/partner_widgets.dart';
import '../core/errors/error_report.dart';

Future<void> callPhone(BuildContext context, String phone) => _open(
  context,
  Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^0-9+]'), '')),
  'This phone cannot make calls. The number is $phone.',
);

/// Help with the app.
const supportEmail = 'support@fleet1.in';

Future<void> writeToSupport(BuildContext context) => _open(
  context,
  Uri(scheme: 'mailto', path: supportEmail),
  'No email app was found. Write to $supportEmail.',
);

/// Google Play wants it inside the app too.
Future<void> openPrivacyPolicy(BuildContext context) => _open(
  context,
  Uri.https('www.fleet1.in', '/privacy.html'),
  'Could not open a browser on this phone.',
);

Future<void> openTerms(BuildContext context) => _open(
  context,
  Uri.https('www.fleet1.in', '/terms.html'),
  'Could not open a browser on this phone.',
);

/// Starts Google Maps from where the phone is now. It follows the road that is
/// really taken, and finds a new way after a wrong turn.
Future<void> navigateTo(BuildContext context, Place place) =>
    _open(context, directionsTo(place), 'Could not open a maps app.');

/// Google goes to the exact place when its ID is known, else to the address.
Uri directionsTo(Place place) => Uri.https('www.google.com', '/maps/dir/', {
  'api': '1',
  'destination': place.fullAddress,
  'destination_place_id': ?place.placeId,
  'travelmode': 'driving',
  'dir_action': 'navigate',
});

/// Opens the government document the weight limits come from.
Future<void> openWeightRule(BuildContext context) =>
    _open(context, weightRuleSource, 'Could not open a browser on this phone.');

const weightRuleLabel = 'See the official government rule';

/// Says why a truck is refused, with the link to the rule.
Future<void> showOverweight(BuildContext context, String reason) =>
    showF1Sheet<void>(
      Navigator.of(context, rootNavigator: true).context,
      title: 'Too heavy for this truck',
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Notice(
            reason,
            kind: NoticeKind.error,
            actionLabel: weightRuleLabel,
            onAction: () => openWeightRule(context),
          ),
          F1Button('OK', onPressed: () => Navigator.pop(sheet)),
        ],
      ),
    );

Future<void> _open(BuildContext context, Uri uri, String failure) async {
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (e, s) {
    noteError(e, stack: s, what: 'open_other_app');
    // Falls through to the message below.
  }
  if (!opened && context.mounted) showMessage(context, failure);
}

/// Runs a write and shows why it failed. Returns null on failure, or when the
/// same action is already being sent.
Future<T?> attempt<T>(
  BuildContext context,
  Future<T?> Function() action, {
  Future<void> Function()? onStale,
}) async {
  try {
    return await action();
  } on PartnerException catch (e) {
    if (context.mounted) {
      e.code == ErrorCode.overWeight
          ? await showOverweight(context, e.message)
          : showMessage(context, e.message);
    }
    // Someone else changed it first, or an earlier try did reach the server.
    if (e.code == ErrorCode.invalidStatus) await onStale?.call();
    return null;
  }
}
