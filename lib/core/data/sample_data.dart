part of 'sample_partner_repository.dart';

/// Server-side state of one invented shipment.
class _SampleShipment {
  final String id, code, goods;
  final int packages;
  final double weightKg;
  final Place pickup, receiver;
  final DateTime pickupDate, createdAt;
  final Duration? gpsAge;
  ShipmentStatus status = ShipmentStatus.assigned;
  Truck? truck;
  Driver? driver;
  final Map<int, DateTime> pickedUp = {}, delivered = {};
  final List<StatusUpdate> history = [];
  DeliveryProof? proof;
  DateTime? pickupStartedAt, reachedPickupAt, otpExpiresAt;
  DateTime? outForDeliveryAt, failedAt;
  int otpAttempts = 0;

  /// Wrong label codes per package number, and until when it is blocked.
  final Map<int, (int, DateTime?)> wrongTokens = {};

  _SampleShipment({
    required this.id,
    required this.code,
    required this.goods,
    required this.packages,
    required this.weightKg,
    required this.pickup,
    required this.receiver,
    required this.pickupDate,
    required this.createdAt,
    this.gpsAge,
  });

  String? get driverId => driver?.id;

  void log(ShipmentStatus to, String city, String note, DateTime at) {
    status = to;
    history.add(StatusUpdate(status: to, city: city, note: note, at: at));
  }

  /// Fixed per package, so labels stay the same after a restart.
  String? qrOf(int number) {
    if (number < 1 || number > packages) return null;
    final random = Random(int.parse(code.split('-').last) * 1000 + number);
    final token = List.generate(
      8,
      (_) => 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'[random.nextInt(32)],
    ).join();
    return PackageQr.build(_packageCode(number), packages, token);
  }

  String _packageCode(int number) =>
      '$code-${number.toString().padLeft(3, '0')}';

  List<Package> packageList() => [
    for (var n = 1; n <= packages; n++)
      Package(
        code: _packageCode(n),
        number: n,
        pickedUpAt: pickedUp[n],
        deliveredAt: delivered[n],
      ),
  ];

  Shipment toShipment({bool full = false}) => Shipment(
    id: id,
    code: code,
    goods: goods,
    packaging: 'Box',
    status: status,
    packages: packages,
    weightKg: weightKg,
    pickup: pickup,
    receiver: receiver,
    pickupDate: pickupDate,
    createdAt: createdAt,
    pickupStartedAt: pickupStartedAt,
    reachedPickupAt: reachedPickupAt,
    outForDeliveryAt: outForDeliveryAt,
    truckId: truck?.id,
    truckNumber: truck?.number,
    driverId: driver?.id,
    driverName: driver?.name,
    driverPhone: driver?.phone,
    history: full ? List.of(history) : const [],
    pickedUpCount: pickedUp.length,
    deliveredCount: delivered.length,
    proof: full ? proof : null,
  );
}

class _SampleData {
  final DateTime now;
  late final List<Truck> trucks = [
    for (var i = 1; i <= 26; i++)
      Truck(
        id: 'sample-truck-${_three(i)}',
        number: 'XX 00 AA ${_three(i).padLeft(4, '0')}',
        type: const ['open_22ft', 'container_19ft', 'tata_ace_7ft'][i % 3],
        axles: 2,
        grossKg: const [18500, 15000, 1670][i % 3],
        unladenKg: const [6500, 6000, 920][i % 3],
        capacityKg: const [12000, 9000, 750][i % 3],
        hasGps: i % 4 != 0,
      ),
  ];
  late final List<Driver> drivers = [
    for (var i = 1; i <= 23; i++)
      Driver(
        id: 'sample-driver-${_three(i)}',
        name: 'Sample Driver $i',
        phone: '00000000${(10 + i)}',
      ),
  ];
  final List<_SampleShipment> shipments = [];
  final Set<String> invited = {};

  /// Who signs in with which number.
  final Map<String, String> loginPhones = {};

  static String _three(int n) => n.toString().padLeft(3, '0');

  /// [many]: 500 more shipments of one sender, 200 of them for the sample driver.
  _SampleData(this.now, {bool many = false}) {
    _add('Delhi', 'Mumbai', 'Auto components', 20, 11000);
    _add('Pune', 'Bengaluru', 'Electronic parts', 8, 640);

    // Today's work for the sample driver.
    _give(_add('Gurugram', 'Jaipur', 'Textile rolls', 3, 240), 0);
    final large = _add('Delhi', 'Lucknow', 'Packaged foods', 60, 1800);
    _give(large, 0);
    for (var n = 1; n <= 12; n++) {
      large.pickedUp[n] = now.subtract(Duration(minutes: 40 - n));
    }
    final arriving = _add(
      'Noida',
      'Chandigarh',
      'Office furniture',
      4,
      320,
      gpsAge: const Duration(minutes: 2),
    );
    _give(arriving, 0);
    _load(arriving, now.subtract(const Duration(hours: 6)));
    arriving.log(
      ShipmentStatus.toReceiver,
      'Noida',
      '',
      now.subtract(const Duration(hours: 5)),
    );
    _give(_add('Delhi', 'Agra', 'Machine parts', 12, 900, pickupInDays: 2), 0);

    // Other drivers.
    final hub = _add('Ahmedabad', 'Nagpur', 'Ceramic tiles', 30, 700);
    _give(hub, 1);
    _load(hub, now.subtract(const Duration(hours: 20)));
    hub
      ..log(
        ShipmentStatus.toTransporter,
        'Ahmedabad',
        '',
        now.subtract(const Duration(hours: 19)),
      )
      ..log(
        ShipmentStatus.atHub,
        'Indore',
        'Unloaded at hub',
        now.subtract(const Duration(hours: 4)),
      );
    final loaded = _add(
      'Mumbai',
      'Surat',
      'Garments',
      15,
      600,
      gpsAge: const Duration(hours: 3),
    );
    _give(loaded, 2);
    _load(loaded, now.subtract(const Duration(hours: 1)));

    // Handed over to this transporter at a hub by FLEET1 operations.
    final handed = _add('Jaipur', 'Hyderabad', 'Marble samples', 10, 2500);
    _load(handed, now.subtract(const Duration(hours: 30)));
    for (final (status, hours) in [
      (ShipmentStatus.toTransporter, 29),
      (ShipmentStatus.atHub, 9),
      (ShipmentStatus.handedOver, 2),
    ]) {
      handed.log(
        status,
        status == ShipmentStatus.toTransporter ? 'Jaipur' : 'Indore',
        '',
        now.subtract(Duration(hours: hours)),
      );
    }

    // Finished work, enough for several pages in both roles.
    const cities = ['Delhi', 'Jaipur', 'Agra', 'Pune', 'Indore', 'Surat'];
    for (var i = 0; i < 48; i++) {
      final s = _add(
        cities[i % 6],
        cities[(i + 2) % 6],
        'General goods',
        2 + i % 5,
        300,
        daysAgo: 3 + i,
      );
      if (i % 16 == 15) {
        s.log(ShipmentStatus.cancelled, '', 'Cancelled by customer', now);
        continue;
      }
      final done = s.createdAt.add(const Duration(days: 1));
      _give(s, i.isEven ? 0 : 1 + i % 5);
      _load(s, done.subtract(const Duration(hours: 9)));
      s.delivered.addAll(s.pickedUp);
      s
        ..log(
          ShipmentStatus.toReceiver,
          s.pickup.city,
          '',
          done.subtract(const Duration(hours: 8)),
        )
        ..proof = DeliveryProof(
          receivedBy: s.receiver.name,
          packagesDelivered: s.packages,
          remarks: 'Received in good condition',
        )
        ..log(
          ShipmentStatus.delivered,
          s.receiver.city,
          'Receiver code verified',
          done,
        );
    }

    if (!many) return;
    for (var i = 0; i < 500; i++) {
      final s = _add(
        'Surat',
        const ['Jaipur', 'Jaipur', 'Delhi', 'Indore', 'Pune'][i % 5],
        const ['Shirts', 'Shoes', 'Kurtas'][i % 3],
        i % 20 == 0 ? 2 : 1,
        3 + i % 7,
      );
      if (i < 200) {
        s
          ..truck = trucks[2]
          ..driver = drivers[0];
      }
    }
  }

  _SampleShipment _add(
    String from,
    String to,
    String goods,
    int packages,
    double weight, {
    int daysAgo = 0,
    int pickupInDays = 0,
    Duration? gpsAge,
  }) {
    final n = shipments.length + 1;
    final created = now.subtract(Duration(days: daysAgo, hours: 8, minutes: n));
    final s = _SampleShipment(
      id: 'sample-shipment-${_three(n)}',
      code: 'SHP-24${(200 + n).toString().padLeft(4, '0')}',
      goods: goods,
      packages: packages,
      weightKg: weight,
      pickup: Place(
        name: 'Sample Industries',
        phone: '0000000002',
        address: 'Plot 12, Industrial Area',
        city: from,
        state: '',
        pincode: '',
        details: 'Enter from gate 2 and report at the dispatch office.',
      ),
      receiver: Place(
        name: 'Sample Traders',
        phone: '0000000003',
        address: 'Shop 4, Main Market',
        city: to,
        state: '',
        pincode: '',
        details: 'Behind the bank. Unloading from 10 am to 6 pm.',
      ),
      pickupDate: now.add(Duration(days: pickupInDays - daysAgo)),
      createdAt: created,
      gpsAge: gpsAge,
    );
    s
      ..log(ShipmentStatus.pending, from, 'Booking confirmed', created)
      ..log(
        ShipmentStatus.assigned,
        from,
        'Sent to Sample Transport Co.',
        created.add(const Duration(minutes: 20)),
      );
    shipments.add(s);
    return s;
  }

  void _give(_SampleShipment s, int person) => s
    ..truck = trucks[person]
    ..driver = drivers[person];

  void _load(_SampleShipment s, DateTime at) {
    for (var n = 1; n <= s.packages; n++) {
      s.pickedUp[n] = at;
    }
    s.log(ShipmentStatus.pickedUp, s.pickup.city, '', at);
  }
}
