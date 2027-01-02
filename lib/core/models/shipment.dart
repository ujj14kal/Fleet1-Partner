import 'account.dart';

/// Shipment statuses, exactly as in section 4 of the architecture contract.
enum ShipmentStatus {
  pending('pending', 'Pending'),
  assigned('assigned', 'Assigned'),
  pickedUp('picked_up', 'Picked up'),
  toTransporter('in_transit_to_transporter', 'On the way to hub'),
  atHub('at_hub', 'At hub'),
  handedOver('handed_to_transporter', 'Handed to transporter'),
  toReceiver('in_transit_to_receiver', 'On the way to receiver'),
  delivered('delivered', 'Delivered'),
  cancelled('cancelled', 'Cancelled');

  final String id, label;
  const ShipmentStatus(this.id, this.label);

  static ShipmentStatus parse(String? id) =>
      values.firstWhere((s) => s.id == id, orElse: () => pending);

  bool get isClosed => this == delivered || this == cancelled;

  /// Loaded and not yet handed to the receiver.
  bool get isMoving =>
      this == pickedUp ||
      this == toTransporter ||
      this == atHub ||
      this == handedOver ||
      this == toReceiver;

  /// The truck is carrying the goods, so its GPS may be asked for.
  bool get isOnTruck =>
      this == pickedUp || this == toTransporter || this == toReceiver;

  /// The manager may choose or change the truck and driver.
  bool get canAssignTruck => this == assigned || this == handedOver;

  /// Every step the contract allows after this one, whoever does it.
  List<ShipmentStatus> get next => switch (this) {
    pending => [assigned, cancelled],
    assigned => [pickedUp, cancelled],
    pickedUp => [toReceiver, toTransporter],
    toTransporter => [atHub],
    atHub => [handedOver],
    handedOver => [toReceiver],
    toReceiver => [delivered],
    delivered || cancelled => const [],
  };

  /// Steps [role] may record with `update_shipment_status`. `delivered` is
  /// never here: only `complete_delivery` can set it. Nor is the handover at a
  /// hub: FLEET1 operations choose the next transporter.
  List<ShipmentStatus> nextFor(PartnerRole role) => next
      .where(
        (s) => switch (s) {
          pickedUp => role == PartnerRole.driver,
          handedOver => false,
          _ => s.isMoving,
        },
      )
      .toList();
}

/// Why nobody took the goods, as `report_failed_delivery` knows it.
enum FailedDelivery {
  receiverAbsent('receiver_absent', 'Receiver is not there'),
  noAnswer('no_answer', 'Nobody answers the phone'),
  refused('refused', 'Receiver refuses the goods'),
  wrongAddress('wrong_address', 'The address is wrong'),
  other('other', 'Another reason');

  final String id, label;
  const FailedDelivery(this.id, this.label);
}

/// Why the driver got no goods, as `report_failed_pickup` knows it.
enum FailedPickup {
  notReady('not_ready', 'The goods are not ready'),
  closed('closed', 'The place is closed'),
  noAnswer('no_answer', 'Nobody answers the phone'),
  wrongAddress('wrong_address', 'The address is wrong'),
  other('other', 'Another reason');

  final String id, label;
  const FailedPickup(this.id, this.label);
}

enum ScanStage {
  pickup('pickup', 'Pickup'),
  delivery('delivery', 'Delivery');

  final String id, label;
  const ScanStage(this.id, this.label);

  static ScanStage parse(String? id) => id == 'delivery' ? delivery : pickup;

  /// The status a shipment must be in for this scan to make sense.
  ShipmentStatus get requiredStatus =>
      this == pickup ? ShipmentStatus.assigned : ShipmentStatus.toReceiver;
}

class Place {
  final String name, phone, address, city, state, pincode;

  /// Google's ID of the place. Older bookings have none.
  final String? placeId;

  /// Gate, landmark or anything else the customer wants the driver to know.
  final String? details;
  const Place({
    required this.name,
    required this.phone,
    required this.address,
    required this.city,
    required this.state,
    required this.pincode,
    this.placeId,
    this.details,
  });

  String get fullAddress => [
    address,
    city,
    [state, pincode].where((s) => s.isNotEmpty).join(' '),
  ].where((s) => s.isNotEmpty).join(', ');
}

class StatusUpdate {
  final ShipmentStatus status;
  final String? city, note;
  final DateTime at;
  const StatusUpdate({
    required this.status,
    required this.at,
    this.city,
    this.note,
  });

  factory StatusUpdate.fromJson(Map<String, dynamic> j) => StatusUpdate(
    status: ShipmentStatus.parse(j['status'] as String?),
    city: j['city'] as String?,
    note: j['note'] as String?,
    at: DateTime.parse(j['created_at'] as String),
  );
}

class DeliveryProof {
  final String receivedBy;
  final int packagesDelivered;
  final String? remarks;
  const DeliveryProof({
    required this.receivedBy,
    required this.packagesDelivered,
    this.remarks,
  });

  factory DeliveryProof.fromJson(Map<String, dynamic> j) => DeliveryProof(
    receivedBy: j['received_by'] as String? ?? '',
    packagesDelivered: (j['packages_delivered'] as num?)?.toInt() ?? 0,
    remarks: j['remarks'] as String?,
  );
}

/// A shipment as transporters and drivers see it. The customer's price is
/// deliberately not read here: it is not theirs to see.
class Shipment {
  final String id, code, goods, packaging;
  final ShipmentStatus status;
  final int packages;
  final double? weightKg;
  final Place pickup, receiver;
  final DateTime? pickupDate;
  final DateTime createdAt;

  /// When the driver set off to the pickup, and when they got there.
  final DateTime? pickupStartedAt, reachedPickupAt;

  /// The last stretch has begun. Empty again after a failed attempt.
  final DateTime? outForDeliveryAt;
  final String? truckId, truckNumber, driverId, driverName, driverPhone;

  // Only filled by get_shipment.
  final List<StatusUpdate> history;
  final int pickedUpCount, deliveredCount;
  final DeliveryProof? proof;

  const Shipment({
    required this.id,
    required this.code,
    required this.goods,
    required this.packaging,
    required this.status,
    required this.packages,
    required this.pickup,
    required this.receiver,
    required this.createdAt,
    this.weightKg,
    this.pickupDate,
    this.pickupStartedAt,
    this.reachedPickupAt,
    this.outForDeliveryAt,
    this.truckId,
    this.truckNumber,
    this.driverId,
    this.driverName,
    this.driverPhone,
    this.history = const [],
    this.pickedUpCount = 0,
    this.deliveredCount = 0,
    this.proof,
  });

  factory Shipment.fromJson(Map<String, dynamic> j) {
    String s(String key) => j[key]?.toString() ?? '';
    Map<String, dynamic>? map(String key) =>
        j[key] is Map ? Map<String, dynamic>.from(j[key] as Map) : null;
    final counts = map('package_counts') ?? const {};
    final proof = map('proof');
    return Shipment(
      id: j['id'] as String,
      code: s('shipment_code'),
      goods: s('goods_description'),
      packaging: s('packaging_type'),
      status: ShipmentStatus.parse(j['status'] as String?),
      packages:
          (counts['total'] as num? ?? j['quantity'] as num?)?.toInt() ?? 1,
      weightKg: (j['weight'] as num?)?.toDouble(),
      pickup: Place(
        name: s('pickup_contact_name'),
        phone: s('pickup_contact_phone'),
        address: s('pickup_address'),
        city: s('pickup_city'),
        state: s('pickup_state'),
        pincode: s('pickup_pincode'),
        placeId: j['pickup_place_id'] as String?,
        details: j['pickup_instructions'] as String?,
      ),
      receiver: Place(
        name: s('receiver_name'),
        phone: s('receiver_phone'),
        address: s('receiver_address'),
        city: s('receiver_city'),
        state: s('receiver_state'),
        pincode: s('receiver_pincode'),
        placeId: j['receiver_place_id'] as String?,
        details: j['receiver_instructions'] as String?,
      ),
      pickupDate: DateTime.tryParse(s('pickup_date')),
      createdAt: DateTime.parse(j['created_at'] as String),
      pickupStartedAt: DateTime.tryParse(s('pickup_started_at')),
      reachedPickupAt: DateTime.tryParse(s('reached_pickup_at')),
      outForDeliveryAt: DateTime.tryParse(s('out_for_delivery_at')),
      truckId: j['truck_id'] as String?,
      truckNumber: j['truck_number'] as String?,
      driverId: j['driver_id'] as String?,
      driverName: j['driver_name'] as String?,
      driverPhone: j['driver_phone'] as String?,
      history: [
        for (final h in j['history'] as List? ?? const [])
          StatusUpdate.fromJson(Map<String, dynamic>.from(h as Map)),
      ],
      pickedUpCount: (counts['picked_up'] as num?)?.toInt() ?? 0,
      deliveredCount: (counts['delivered'] as num?)?.toInt() ?? 0,
      proof: proof == null ? null : DeliveryProof.fromJson(proof),
    );
  }

  bool get needsTruck =>
      status.canAssignTruck && (truckId == null || driverId == null);

  /// Driving to the pickup, or waiting there with an empty truck.
  bool get isGoingToPickup =>
      status == ShipmentStatus.assigned && pickupStartedAt != null;

  /// The truck is at work for this shipment, so its place may be shared.
  bool get isFollowed => status.isOnTruck || isGoingToPickup;

  /// Scanning proves it too: older versions of the app had no such step.
  bool get isAtPickup => reachedPickupAt != null || pickedUpCount > 0;

  String get route => '${pickup.city} → ${receiver.city}';

  int scannedCount(ScanStage stage) =>
      stage == ScanStage.pickup ? pickedUpCount : deliveredCount;

  /// Work for today: already loaded, late, or due for pickup today.
  bool isDueBy(DateTime now) {
    final due = pickupDate?.toLocal();
    if (status.isMoving || due == null) return true;
    return due.isBefore(DateTime(now.year, now.month, now.day + 1));
  }

  /// Which `list_shipments` group this shipment belongs to.
  bool isInGroup(ShipmentGroup group) => switch (group) {
    ShipmentGroup.all => true,
    ShipmentGroup.active => !status.isClosed,
    ShipmentGroup.delivered => status == ShipmentStatus.delivered,
    ShipmentGroup.cancelled => status == ShipmentStatus.cancelled,
  };
}

/// `p_group` of `list_shipments`.
enum ShipmentGroup {
  all('All'),
  active('Active'),
  delivered('Delivered'),
  cancelled('Cancelled');

  final String label;
  const ShipmentGroup(this.label);
}
