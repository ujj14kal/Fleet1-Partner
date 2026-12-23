import 'dart:typed_data';

import '../models/account.dart';
import '../models/fleet.dart';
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
  /// The signed-in person, or null.
  Future<Account?> currentAccount();
  Future<Account> signIn(String email, String password);
  Future<void> signOut();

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

  /// The manager's own trucks and drivers.
  Future<Fleet> fleet();

  /// Adds a truck, or changes the one with [id].
  Future<Truck> saveTruck({
    required String? id,
    required String number,
    required String type,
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
  Future<void> inviteDriver({
    required String email,
    required String fullName,
    required String key,
  });

  Future<Shipment> assignTruck({
    required String shipmentId,
    required String truckId,
    required String driverId,
    required String key,
  });
  Future<Shipment> updateStatus({
    required String shipmentId,
    required ShipmentStatus status,
    required String city,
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
