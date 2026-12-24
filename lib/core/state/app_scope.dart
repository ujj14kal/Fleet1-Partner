import 'package:flutter/widgets.dart';

import '../data/partner_repository.dart';
import '../data/sample_partner_repository.dart';
import '../location/location_access.dart';
import '../location/location_host.dart';
import '../location/location_sharing.dart';
import '../push/phone_messages.dart';
import '../push/push_notices.dart';
import 'scan_queue.dart';
import 'session.dart';
import 'shipment_cache.dart';

/// Everything screens share, built once around a repository.
class AppServices {
  final PartnerRepository repository;
  final ShipmentCache shipments = ShipmentCache();
  late final ScanQueue scans = ScanQueue(repository);
  late final Session session = Session(
    repository,
    scans,
    shipments,
    location,
    leaving: () => push.stop(),
  );

  final PhoneMessages? _messages;
  late final PushNotices push = PushNotices(
    _messages,
    save: repository.savePushPhone,
    forget: repository.forgetPushPhone,
    open: (news) => onNews?.call(news, true),
    arrived: (news) => onNews?.call(news, false),
  );

  /// Set by the app: shows news, or opens its page when it was tapped.
  void Function(PhoneNews news, bool tapped)? onNews;

  /// The driver's phone tells where the truck is, from pickup to delivery.
  final LocationSharing location;

  /// Goes up when trucks, drivers or their trips changed on this phone.
  final ValueNotifier<int> fleetVersion = ValueNotifier(0);

  /// Goes up when the person comes back to the app. New jobs and changes made
  /// by others are looked for then.
  final ValueNotifier<int> resumed = ValueNotifier(0);

  /// Without [locationHost] the phone's location is never used, and without
  /// [messages] there are no notifications.
  AppServices(
    this.repository, {
    LocationHost? locationHost,
    PhoneMessages? messages,
    LocationAccess locationAccess = const PhoneLocationAccess(),
  }) : _messages = messages,
       location = LocationSharing(
         repository,
         access: locationAccess,
         host: locationHost,
       ) {
    shipments.addListener(() => location.saw(shipments.lastChanged!));
  }

  /// Non-null only in sample mode; used for the labelled sample tools.
  SamplePartnerRepository? get sample => repository is SamplePartnerRepository
      ? repository as SamplePartnerRepository
      : null;
}

class AppScope extends InheritedWidget {
  final AppServices services;
  const AppScope({super.key, required this.services, required super.child});

  static AppServices of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.services;

  @override
  bool updateShouldNotify(AppScope oldWidget) => false;
}
