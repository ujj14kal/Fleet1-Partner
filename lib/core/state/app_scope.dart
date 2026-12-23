import 'package:flutter/widgets.dart';

import '../data/partner_repository.dart';
import '../data/sample_partner_repository.dart';
import 'scan_queue.dart';
import 'session.dart';
import 'shipment_cache.dart';

/// Everything screens share, built once around a repository.
class AppServices {
  final PartnerRepository repository;
  final ShipmentCache shipments = ShipmentCache();
  late final ScanQueue scans = ScanQueue(repository);
  late final Session session = Session(repository, scans, shipments);

  /// Goes up when trucks, drivers or their trips changed on this phone.
  final ValueNotifier<int> fleetVersion = ValueNotifier(0);

  /// Goes up when the person comes back to the app. New jobs and changes made
  /// by others are looked for then.
  final ValueNotifier<int> resumed = ValueNotifier(0);

  AppServices(this.repository);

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
