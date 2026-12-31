/// Truck types FLEET1 knows. The same codes as the backend.
const truckTypes = [
  'tata_ace_7ft',
  'bolero_8ft',
  'open_10ft',
  'open_14ft',
  'open_17ft',
  'open_19ft',
  'open_20ft',
  'open_22ft',
  'half_daala_32ft',
  'container_10ft',
  'container_14ft',
  'container_17ft',
  'container_19ft',
  'container_20ft',
  'container_22ft',
  'container_32ft',
  'trailer_20ft',
  'trailer_22ft',
  'trailer_24ft',
  'trailer_28ft',
  'trailer_32ft',
];

/// `open_22ft` reads as "Open 22ft".
String truckTypeLabel(String type) {
  final text = (type.isEmpty ? 'truck' : type).replaceAll('_', ' ');
  return text[0].toUpperCase() + text.substring(1);
}

class Truck {
  final String id, number, type;

  /// From the RC. Null for a truck saved before these were asked for.
  final int? axles, grossKg, unladenKg;

  /// What it may legally carry: total weight minus empty weight.
  final int? capacityKg;
  final bool hasGps, isActive;

  /// FLEET1 compared the figures above with the RC. Before that it takes no load.
  final bool rcChecked;

  /// Unfinished shipments this truck is assigned to.
  final int activeTrips;

  const Truck({
    required this.id,
    required this.number,
    this.type = '',
    this.axles,
    this.grossKg,
    this.unladenKg,
    this.capacityKg,
    this.hasGps = false,
    this.rcChecked = true,
    this.isActive = true,
    this.activeTrips = 0,
  });

  bool get hasRcWeights =>
      axles != null && grossKg != null && unladenKg != null;

  factory Truck.fromJson(Map<String, dynamic> j) => Truck(
    id: j['id'] as String,
    number: j['truck_number'] as String? ?? 'No number',
    type: j['truck_type'] as String? ?? '',
    axles: (j['axle_count'] as num?)?.toInt(),
    grossKg: (j['gross_weight_kg'] as num?)?.toInt(),
    unladenKg: (j['unladen_weight_kg'] as num?)?.toInt(),
    capacityKg: (j['capacity_kg'] as num?)?.toInt(),
    hasGps: j['gps_device_id'] != null,
    // A server without the check sends nothing about it.
    rcChecked: !j.containsKey('rc_checked_at') || j['rc_checked_at'] != null,
    isActive: j['is_active'] as bool? ?? true,
    activeTrips: (j['active_trips'] as num?)?.toInt() ?? 0,
  );
}

class Driver {
  final String id, name;
  final String? phone;
  final bool isActive;

  /// Unfinished shipments this driver is assigned to.
  final int activeTrips;

  const Driver({
    required this.id,
    required this.name,
    this.phone,
    this.isActive = true,
    this.activeTrips = 0,
  });

  factory Driver.fromJson(Map<String, dynamic> j) => Driver(
    id: j['id'] as String,
    name: j['full_name'] as String? ?? 'Driver',
    phone: j['phone'] as String?,
    isActive: j['is_active'] as bool? ?? true,
    activeTrips: (j['active_trips'] as num?)?.toInt() ?? 0,
  );
}

/// How a driver signs in.
class DriverLogin {
  /// Empty when they have only a number.
  final String email;

  /// Ten digits.
  final String? phone;

  /// Nobody used [phone] for 90 days: it opens nothing until saved again.
  final bool phoneRests;
  const DriverLogin({this.email = '', this.phone, this.phoneRests = false});

  factory DriverLogin.fromJson(Map<String, dynamic> j) => DriverLogin(
    email: j['email'] as String? ?? '',
    phone: (j['login_phone'] as String?)?.replaceFirst('+91', ''),
    phoneRests: j['login_phone_rests'] == true,
  );
}

/// The filters over the trucks and the drivers.
enum FleetUse {
  all('All'),
  free('Free'),
  busy('On a trip'),
  unused('Not in use');

  final String label;
  const FleetUse(this.label);
}

/// How many trucks or drivers each filter shows, counted by the server.
class FleetCounts {
  final Map<FleetUse, int> _of;
  const FleetCounts(this._of);

  FleetCounts.fromJson(Map<String, dynamic> j)
    : _of = {
        for (final use in FleetUse.values)
          use: (j[use.name] as num?)?.toInt() ?? 0,
      };

  int operator [](FleetUse use) => _of[use] ?? 0;
}

/// One page of trucks or drivers. The first page also brings the totals.
class FleetPage<T> {
  final List<T> rows;
  final FleetCounts? counts;
  const FleetPage(this.rows, [this.counts]);
}

/// Counts for the manager's home screen, calculated by the server.
class DashboardSummary {
  final int needsTruck, active, inTransit, delivered;
  const DashboardSummary({
    required this.needsTruck,
    required this.active,
    required this.inTransit,
    required this.delivered,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> j) {
    int n(String key) => (j[key] as num?)?.toInt() ?? 0;
    return DashboardSummary(
      needsTruck: n('needs_truck'),
      active: n('active'),
      inTransit: n('in_transit'),
      delivered: n('delivered'),
    );
  }
}

/// Last report from the truck's GPS device, or from the driver's phone.
class TruckPosition {
  final DateTime recordedAt;
  final double? speedKmh;
  const TruckPosition({required this.recordedAt, this.speedKmh});

  factory TruckPosition.fromJson(Map<String, dynamic> j) => TruckPosition(
    recordedAt: DateTime.parse(j['recorded_at'] as String),
    speedKmh: (j['speed_kmh'] as num?)?.toDouble(),
  );
}
