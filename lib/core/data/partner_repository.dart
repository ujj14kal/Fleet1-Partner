import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;

import '../../features/support/support.dart';
import '../models/account.dart';
import '../models/fleet.dart';
import '../models/many.dart';
import '../models/package.dart';
import '../models/shipment.dart';

/// Where a page ended. The next page starts after this row.
class Cursor {
  final DateTime createdAt;
  final String id;
  const Cursor(this.createdAt, this.id);
}

/// The only way screens reach data. There are two implementations: sample data
/// and Supabase. Every method throws only `PartnerException`.
///
/// Every write takes an idempotency `key`; pass the same key when retrying.
abstract interface class PartnerRepository {
  /// Questions to FLEET1 and the answers.
  SupportDesk get support;

  /// The signed-in person, or null.
  Future<Account?> currentAccount();
  Future<Account> signIn(String email, String password);
  Future<void> signOut();

  /// [version] is the one the person read.
  Future<void> agreeToTerms(String version);

  /// Sends this person's notifications to the phone with [token], or stops.
  Future<void> savePushPhone(String token);
  Future<void> forgetPushPhone(String token);

  /// Whether this build can also sign in with a mobile number, or with Google.
  bool get hasPhoneLogin;
  bool get hasGoogleLogin;

  /// Sends a code by SMS to ten digits.
  Future<void> sendPhoneCode(String number);

  /// The code, once the phone has read it from the SMS by itself.
  ValueListenable<String?> get readCode;
  Future<Account> signInWithPhone(String code);

  /// Null when the person closed the list of accounts.
  Future<Account?> signInWithGoogle();

  /// Emails a code to someone who has no password yet, or forgot it.
  Future<void> sendPasswordCode(String email);

  /// Checks that code, saves the new password and signs in.
  Future<Account> setPassword(String email, String code, String password);

  /// At most `AppConfig.pageSize` rows, newest first, starting after [after].
  Future<List<Shipment>> listShipments({
    required ShipmentGroup group,
    String search,
    Cursor? after,
  });
  Future<Shipment> getShipment(String id);
  Future<List<Package>> listPackages(String shipmentId);
  Future<DashboardSummary> dashboardSummary();
  Future<TruckPosition?> truckPosition(String shipmentId);

  /// Lets this phone report where the truck is while it carries the shipment.
  /// Returns the token to report with. Asking again ends the earlier token.
  Future<String> startLocationSharing(String shipmentId);
  Future<void> stopLocationSharing();

  /// A new name for the manager's company. FLEET1 and customers see it too.
  Future<void> renameCompany({required String name, required String key});

  /// The manager's own trucks, `AppConfig.pageSize` at a time, starting after
  /// the truck with the id [after]. [active] leaves out those not in use.
  Future<FleetPage<Truck>> listTrucks({
    FleetUse use,
    String search,
    bool active,
    String? after,
  });

  /// The same for the manager's own drivers.
  Future<FleetPage<Driver>> listDrivers({
    FleetUse use,
    String search,
    String? after,
  });

  /// Only the totals of the trucks.
  Future<FleetCounts> truckCounts();

  /// Adds a truck, or changes the one with [id].
  Future<Truck> saveTruck({
    required String? id,
    required String number,
    required String type,

    /// The typed name when [type] is "Other".
    String? typeOther,
    required int axles,
    required int grossKg,
    required int unladenKg,
    required String key,
  });

  /// Refused while the truck has unfinished shipments.
  Future<Truck> setTruckActive({
    required String truckId,
    required bool active,
    required String key,
  });

  /// The driver signs in with [email], with [phone] (ten digits), or with
  /// either. Empty means not given.
  Future<void> inviteDriver({
    required String email,
    String phone = '',
    required String fullName,
    required String key,
  });

  /// How a driver of the manager's company signs in.
  Future<DriverLogin> driverLogin(String driverId);

  /// The ten digits the driver signs in with. Null takes the number away.
  Future<void> setDriverPhone({
    required String driverId,
    required String? phone,
    required String key,
  });

  Future<Shipment> assignTruck({
    required String shipmentId,
    required String truckId,
    required String driverId,
    required String key,
  });

  /// Shipments that wait for a truck, counted by city.
  Future<TruckWork> truckWork();

  /// The load of the first [count] of them, and whether [truckId] may carry it.
  Future<TruckLoad> previewLoad(
    WorkFilter filter, {
    required int count,
    String? truckId,
  });

  /// The oldest [count] of them, all or none: the server checks the whole load
  /// against the truck's legal limit.
  Future<ManyAssigned> assignTruckToMany(
    WorkFilter filter, {
    required int count,
    required String truckId,
    required String driverId,
    required String key,
  });

  /// Where the driver loads, one line for each address and truck.
  Future<List<PickupRound>> pickupRounds();

  /// One step for a whole pickup. Returns for how many shipments.
  Future<int> updatePickupRound({
    required String roundId,
    required RoundStep step,
    required String key,
  });

  Future<Shipment> updateStatus({
    required String shipmentId,
    required ShipmentStatus status,
    required String city,
    required String note,
    required String key,
  });

  /// The driver sets off to the pickup, or has [reached] it.
  Future<Shipment> updatePickupTrip({
    required String shipmentId,
    required bool reached,
    required String key,
  });

  /// The driver starts the last stretch to the receiver. The customer is told.
  Future<Shipment> startFinalStretch({
    required String shipmentId,
    required String key,
  });

  /// On the road: everything on the truck of this shipment goes on with
  /// another truck, another driver, or both.
  Future<Shipment> changeLoad({
    required String shipmentId,
    required String truckId,
    required String driverId,
    required String key,
  });

  /// The driver came and got no goods. The pickup stays planned.
  Future<Shipment> reportFailedPickup({
    required String shipmentId,
    required FailedPickup reason,
    required String note,
    required String key,
  });

  /// Nobody took the goods. They stay with the driver, who can try again.
  Future<Shipment> reportFailedDelivery({
    required String shipmentId,
    required FailedDelivery reason,
    required String note,
    required String key,
  });
  Future<ScanResult> scanPackage({
    required String qr,
    required ScanStage stage,
    required String key,
  });

  /// Sends a code to the receiver and returns when it expires. The code itself
  /// never comes back to this app.
  Future<DateTime> requestDeliveryOtp({
    required String shipmentId,
    required String key,
  });

  /// Uploads the proof photo and returns its path in the private bucket.
  Future<String> uploadDeliveryPhoto({
    required String shipmentId,
    required Uint8List jpeg,
    required String key,
  });
  Future<Shipment> completeDelivery({
    required String shipmentId,
    required String otp,
    required String receivedBy,
    required String remarks,
    required String photoPath,
    required String key,
  });
}
