/// Hundreds of shipments at once: one truck and driver for many, and a whole
/// pickup for the driver.
library;

typedef Json = Map<String, dynamic>;

int _int(Object? n) => (n as num?)?.toInt() ?? 0;
double _kg(Object? n) => (n as num?)?.toDouble() ?? 0;
List<T> _each<T>(Object? rows, T Function(Json) read) => [
  for (final r in rows as List? ?? const []) read(Json.from(r as Map)),
];

/// Shipments without a truck, from one city or to one city.
class CityWork {
  final String city;
  final int count;
  final double weightKg;

  /// For a pickup city: where its shipments go.
  final List<CityWork> to;
  const CityWork(this.city, this.count, this.weightKg, [this.to = const []]);

  factory CityWork.fromJson(Json j) => CityWork(
    j['city'] as String? ?? '',
    _int(j['count']),
    _kg(j['weight']),
    _each(j['cities'], CityWork.fromJson),
  );
}

/// Every shipment that waits for a truck and driver.
class TruckWork {
  final int count;
  final double weightKg;
  final List<CityWork> pickups;
  const TruckWork(this.count, this.weightKg, this.pickups);

  factory TruckWork.fromJson(Json j) => TruckWork(
    _int(j['count']),
    _kg(j['weight']),
    _each(j['pickups'], CityWork.fromJson),
  );
}

/// Which of them. Null means every city.
class WorkFilter {
  final String? pickupCity, receiverCity;
  const WorkFilter({this.pickupCity, this.receiverCity});

  Map<String, String> toJson() => {
    'pickup_city': ?pickupCity,
    'receiver_city': ?receiverCity,
  };
}

/// What the first [count] shipments weigh, and what the truck may carry.
class TruckLoad {
  final int available, count, aheadCount;

  /// [aheadKg] already waits for the same truck.
  final double weightKg, aheadKg;
  final int? capacityKg;
  final bool needsRc;

  /// How many shipments, from the oldest, the truck may carry. Null without a
  /// truck.
  final int? most;
  const TruckLoad({
    required this.available,
    required this.count,
    required this.weightKg,
    this.aheadCount = 0,
    this.aheadKg = 0,
    this.capacityKg,
    this.needsRc = false,
    this.most,
  });

  bool get isTooHeavy =>
      capacityKg != null && !needsRc && weightKg + aheadKg > capacityKg!;

  factory TruckLoad.fromJson(Json j) => TruckLoad(
    available: _int(j['available']),
    count: _int(j['count']),
    weightKg: _kg(j['weight']),
    aheadCount: _int(j['ahead_count']),
    aheadKg: _kg(j['ahead_weight']),
    capacityKg: (j['capacity_kg'] as num?)?.toInt(),
    needsRc: j['needs_rc'] as bool? ?? false,
    most: (j['most'] as num?)?.toInt(),
  );
}

/// The answer: how many got the truck, and how many still wait for one.
class ManyAssigned {
  final int done, left;
  final String truckNumber;
  const ManyAssigned(this.done, this.left, this.truckNumber);

  factory ManyAssigned.fromJson(Json j) => ManyAssigned(
    _int(j['done']),
    _int(j['left']),
    j['truck_number'] as String? ?? '',
  );
}

enum RoundStep {
  start('start'),
  reached('reached'),
  pickedUp('picked_up'),
  onTheWay('on_the_way');

  final String id;
  const RoundStep(this.id);
}

/// Everything the driver loads at one address on one truck.
class PickupRound {
  /// One of its shipments. It stands for the whole pickup.
  final String id;
  final String truckNumber, contactName, address, city, pincode;
  final String? contactPhone;
  final double weightKg;

  /// Shipments: not picked up yet, of those fully scanned, and picked up.
  final int waiting, ready, loaded;

  /// Packages of the waiting ones.
  final int packages, scanned;
  final bool started, reached;

  /// The first day of the waiting ones. Null when the customer chose none.
  final DateTime? pickupDate;
  const PickupRound({
    required this.id,
    this.truckNumber = '',
    this.contactName = '',
    this.contactPhone,
    this.address = '',
    this.city = '',
    this.pincode = '',
    this.weightKg = 0,
    this.waiting = 0,
    this.ready = 0,
    this.loaded = 0,
    this.packages = 0,
    this.scanned = 0,
    this.started = false,
    this.reached = false,
    this.pickupDate,
  });

  int get shipments => waiting + loaded;

  /// Scanning proves it too, as for one shipment.
  bool get isThere => reached || scanned > 0;

  /// Some goods are on the truck, or it is on the way to them.
  bool get isFollowed => loaded > 0 || started;

  factory PickupRound.fromJson(Json j) => PickupRound(
    id: j['id'] as String,
    truckNumber: j['truck_number'] as String? ?? '',
    contactName: j['pickup_contact_name'] as String? ?? '',
    contactPhone: j['pickup_contact_phone'] as String?,
    address: j['pickup_address'] as String? ?? '',
    city: j['pickup_city'] as String? ?? '',
    pincode: j['pickup_pincode'] as String? ?? '',
    weightKg: _kg(j['weight']),
    waiting: _int(j['waiting']),
    ready: _int(j['ready']),
    loaded: _int(j['loaded']),
    packages: _int(j['packages']),
    scanned: _int(j['scanned']),
    started: j['started'] as bool? ?? false,
    reached: j['reached'] as bool? ?? false,
    pickupDate: DateTime.tryParse(j['pickup_date'] as String? ?? ''),
  );
}

/// `1 shipment`, `300 shipments`.
String shipmentsText(int n) => '$n shipment${n == 1 ? '' : 's'}';
String packagesText(int n) => '$n package${n == 1 ? '' : 's'}';
