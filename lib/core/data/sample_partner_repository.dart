import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../features/support/support.dart';
import '../config/app_config.dart';
import '../../features/terms/terms_page.dart' show Terms;
import '../models/account.dart';
import '../models/fleet.dart';
import '../models/many.dart';
import '../models/truck_types.dart';
import '../models/weight_limits.dart';
import '../models/package.dart';
import '../models/shipment.dart';
import 'partner_exception.dart';
import 'partner_repository.dart';

part 'sample_data.dart';

/// Stands in for the backend while it is not connected. Everything is invented,
/// lives in memory and resets when the app restarts. It follows the contract's
/// rules (statuses, roles, keys, codes) so screens behave as they will later.
class SamplePartnerRepository implements PartnerRepository {
  /// Shown, clearly labelled, in sample mode only.
  static const testOtp = '123456';

  static const managerEmail = 'manager@sample.fleet1';
  static const driverEmail = 'driver@sample.fleet1';

  final Duration delay;
  final DateTime Function() _now;
  final _SampleData _data;
  final Map<String, (String, Object)> _answers = {};
  Account? _account;

  @override
  late final SampleSupport support = SampleSupport(reach: _reach);

  /// Pretends the phone has no network.
  bool offline = false;

  /// Does the next write but loses the answer, as a dropped connection would.
  bool loseNextReply = false;

  /// How many requests reached this "server".
  int calls = 0;
  int _shares = 0;

  SamplePartnerRepository({
    this.delay = const Duration(milliseconds: 250),
    DateTime Function()? now,
    bool many = const bool.fromEnvironment('SAMPLE_MANY'),
  }) : _now = now ?? DateTime.now,
       _data = _SampleData((now ?? DateTime.now)(), many: many);

  // ── Plumbing ────────────────────────────────────────────

  Future<void> _reach() async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (offline) throw const PartnerException(ErrorCode.network);
    calls++;
  }

  Account get _me =>
      _account ?? (throw const PartnerException(ErrorCode.notAllowed));

  Never _fail(ErrorCode code, [String? detail]) =>
      throw PartnerException(code, detail);

  /// One write: same key and request gives the stored answer again.
  Future<T> _write<T extends Object>(
    String key,
    String request,
    T Function() work,
  ) async {
    await _reach();
    final id = '${_me.userId}:$key';
    final stored = _answers[id];
    if (stored != null) {
      if (stored.$1 != request) _fail(ErrorCode.keyReused);
      return stored.$2 as T;
    }
    final result = work();
    _answers[id] = (request, result);
    if (loseNextReply) {
      loseNextReply = false;
      _fail(ErrorCode.network);
    }
    return result;
  }

  bool _canSee(_SampleShipment s) =>
      _me.role == PartnerRole.manager || s.driverId == _me.userId;

  _SampleShipment _find(String id) => _data.shipments.firstWhere(
    (s) => s.id == id && _canSee(s),
    orElse: () => _fail(ErrorCode.notFound),
  );

  _SampleShipment _findMine(String id) {
    final s = _find(id);
    if (_me.role != PartnerRole.driver) {
      _fail(ErrorCode.notAllowed, 'Only the assigned driver can do this.');
    }
    return s;
  }

  List<T> _page<T>(
    Iterable<T> rows,
    Cursor? after,
    DateTime Function(T) at,
    String Function(T) id,
  ) {
    final sorted = rows.toList()
      ..sort((a, b) {
        final byTime = at(b).compareTo(at(a));
        return byTime != 0 ? byTime : id(b).compareTo(id(a));
      });
    return sorted
        .where(
          (r) =>
              after == null ||
              at(r).isBefore(after.createdAt) ||
              (at(r).isAtSameMomentAs(after.createdAt) &&
                  id(r).compareTo(after.id) < 0),
        )
        .take(AppConfig.pageSize)
        .toList();
  }

  // ── Account ─────────────────────────────────────────────

  @override
  Future<void> agreeToTerms(String version) async =>
      _account = _account?.withTerms(Terms(version: version));

  @override
  Future<Account?> currentAccount() async => _account;

  @override
  Future<Account> signIn(String email, String password) async {
    // Sample accounts need no network.
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return _account = switch (email) {
      managerEmail => const Account(
        userId: 'sample-manager',
        name: 'Meera Joshi',
        phone: '0000000001',
        email: managerEmail,
        organisationName: 'Sample Transport Co.',
        role: PartnerRole.manager,
      ),
      driverEmail => Account(
        userId: _data.drivers.first.id,
        name: _data.drivers.first.name,
        phone: _data.drivers.first.phone,
        organisationName: 'Sample Transport Co.',
        role: PartnerRole.driver,
      ),
      _ => _fail(
        ErrorCode.notAllowed,
        'Enter one of the sample email addresses.',
      ),
    };
  }

  @override
  Future<void> renameCompany({required String name, required String key}) =>
      _write(key, 'rename|$name', () {
        final me = _me;
        if (me.role != PartnerRole.manager) _fail(ErrorCode.notAllowed);
        if (name.trim().isEmpty) _fail(ErrorCode.invalidInput);
        _account = Account(
          userId: me.userId,
          name: me.name,
          phone: me.phone,
          email: me.email,
          organisationName: name.trim(),
          role: me.role,
          terms: me.terms,
        );
        return true;
      });

  @override
  Future<void> signOut() async => _account = null;
  @override
  Future<void> savePushPhone(String token) async {}
  @override
  Future<void> forgetPushPhone(String token) async {}

  // Sample accounts use email only.
  @override
  bool get hasPhoneLogin => true;
  @override
  bool get hasGoogleLogin => false;
  @override
  ValueListenable<String?> get readCode => ValueNotifier(null);
  @override
  Future<void> sendPhoneCode(String number) async =>
      _fail(ErrorCode.notAllowed);
  @override
  Future<Account> signInWithPhone(String code) async =>
      _fail(ErrorCode.notAllowed);
  @override
  Future<Account?> signInWithGoogle() async => _fail(ErrorCode.notAllowed);

  // Sample mode has no passwords, and its sign-in page does not offer this.
  @override
  Future<void> sendPasswordCode(String email) async =>
      _fail(ErrorCode.notAllowed);

  @override
  Future<Account> setPassword(String email, String code, String password) =>
      _fail(ErrorCode.notAllowed);

  // ── Reads ───────────────────────────────────────────────

  @override
  Future<List<Shipment>> listShipments({
    required ShipmentGroup group,
    String search = '',
    Cursor? after,
  }) async {
    await _reach();
    final text = search.toLowerCase();
    return _page(
      _data.shipments
          .where(_canSee)
          .map((s) => s.toShipment())
          .where(
            (s) =>
                s.isInGroup(group) &&
                '${s.code} ${s.pickup.city} ${s.receiver.city} '
                        '${s.truckNumber ?? ''}'
                    .toLowerCase()
                    .contains(text),
          ),
      after,
      (s) => s.createdAt,
      (s) => s.id,
    );
  }

  @override
  Future<Shipment> getShipment(String id) async {
    await _reach();
    return _find(id).toShipment(full: true);
  }

  @override
  Future<List<Package>> listPackages(String shipmentId) async {
    await _reach();
    return _find(shipmentId).packageList();
  }

  @override
  Future<DashboardSummary> dashboardSummary() async {
    await _reach();
    final all = _data.shipments.where(_canSee).map((s) => s.toShipment());
    int count(bool Function(Shipment) test) => all.where(test).length;
    return DashboardSummary(
      needsTruck: count((s) => s.needsTruck),
      active: count((s) => !s.status.isClosed),
      inTransit: count((s) => s.status.isMoving),
      delivered: count((s) => s.status == ShipmentStatus.delivered),
    );
  }

  @override
  Future<TruckPosition?> truckPosition(String shipmentId) async {
    await _reach();
    final s = _find(shipmentId);
    final age = s.gpsAge;
    if (!s.toShipment().isFollowed) _fail(ErrorCode.invalidStatus);
    if (age == null) return null;
    return TruckPosition(
      recordedAt: _now().subtract(age),
      speedKmh: age.inMinutes < 10 ? 46 : 0,
    );
  }

  @override
  Future<String> startLocationSharing(String shipmentId) async {
    await _reach();
    if (!_findMine(shipmentId).toShipment().isFollowed) {
      _fail(ErrorCode.invalidStatus);
    }
    return 'sample-trip-${++_shares}';
  }

  @override
  Future<void> stopLocationSharing() => _reach();

  int _trips(bool Function(_SampleShipment) test) =>
      _data.shipments.where((s) => !s.status.isClosed && test(s)).length;

  Truck _withTrips(Truck t) => Truck(
    id: t.id,
    number: t.number,
    type: t.type,
    typeOther: t.typeOther,
    axles: t.axles,
    grossKg: t.grossKg,
    unladenKg: t.unladenKg,
    capacityKg: t.capacityKg,
    hasGps: t.hasGps,
    isActive: t.isActive,
    activeTrips: _trips((s) => s.truck?.id == t.id),
  );

  void _managerOnly() {
    if (_me.role != PartnerRole.manager) _fail(ErrorCode.notAllowed);
  }

  /// The whole sample fleet.
  Future<({List<Truck> trucks, List<Driver> drivers})> fleet() async {
    await _reach();
    _managerOnly();
    return (
      trucks: _data.trucks.map(_withTrips).toList(),
      drivers: [
        for (final d in _data.drivers)
          Driver(
            id: d.id,
            name: d.name,
            phone: d.phone,
            activeTrips: _trips((s) => s.driverId == d.id),
          ),
      ],
    );
  }

  @override
  Future<FleetPage<Truck>> listTrucks({
    FleetUse use = FleetUse.all,
    String search = '',
    bool active = false,
    String? after,
  }) async {
    final all = (await fleet()).trucks;
    return _fleetPage(
      [
        ...all.where((t) => t.isActive),
        if (!active) ...all.where((t) => !t.isActive),
      ],
      (t) => (id: t.id, name: t.number, on: t.isActive, trips: t.activeTrips),
      use,
      search,
      after,
    );
  }

  @override
  Future<FleetPage<Driver>> listDrivers({
    FleetUse use = FleetUse.all,
    String search = '',
    String? after,
  }) async => _fleetPage(
    [...(await fleet()).drivers.where((d) => d.isActive)],
    (d) => (id: d.id, name: d.name, on: true, trips: d.activeTrips),
    use,
    search,
    after,
  );

  @override
  Future<FleetCounts> truckCounts() async =>
      (await listTrucks(active: true)).counts!;

  static FleetPage<T> _fleetPage<T>(
    List<T> all,
    ({String id, String name, bool on, int trips}) Function(T) of,
    FleetUse use,
    String search,
    String? after,
  ) {
    // "hr55ab1234" finds "HR 55 AB 1234".
    String plain(String text) =>
        text.toLowerCase().replaceAll(RegExp(r'[\s\-]'), '');
    bool fits(T row, FleetUse use) => switch (use) {
      FleetUse.all => true,
      FleetUse.free => of(row).on && of(row).trips == 0,
      FleetUse.busy => of(row).trips > 0,
      FleetUse.unused => !of(row).on,
    };
    final start = all.indexWhere((row) => of(row).id == after) + 1;
    return FleetPage(
      all
          .skip(start)
          .where(
            (row) =>
                fits(row, use) && plain(of(row).name).contains(plain(search)),
          )
          .take(AppConfig.pageSize)
          .toList(),
      after != null
          ? null
          : FleetCounts({
              for (final use in FleetUse.values)
                use: all.where((row) => fits(row, use)).length,
            }),
    );
  }

  /// What the camera would read from this package's label. Only the sample
  /// tools use it: a real driver's app never gets it from the server.
  String labelOf(String packageCode) {
    final code = PackageQr.shipmentCodeOf(packageCode);
    return _data.shipments
        .firstWhere((s) => s.code == code)
        .qrOf(int.parse(packageCode.split('-').last))!;
  }

  // ── Writes ──────────────────────────────────────────────

  @override
  Future<Truck> saveTruck({
    required String? id,
    required String number,
    required String type,
    String? typeOther,
    required int axles,
    required int grossKg,
    required int unladenKg,
    required String key,
  }) => _write(
    key,
    'truck|$id|$number|$type|$typeOther|$axles|$grossKg|$unladenKg',
    () {
      _managerOnly();
      if (number.trim().isEmpty || type.isEmpty || unladenKg <= 0) {
        _fail(ErrorCode.invalidInput);
      }
      if (isOtherType(type)
          ? otherTypeProblem(typeOther ?? '') != null
          : truckTypeOf(type) == null || typeOther != null) {
        _fail(ErrorCode.invalidInput);
      }
      if (!axleLimits(type).containsKey(axles) || grossKg <= unladenKg) {
        _fail(ErrorCode.invalidInput);
      }
      final tooMuch = grossWeightProblem(type, axles, grossKg);
      if (tooMuch != null) _fail(ErrorCode.overWeight, tooMuch);
      String plain(String n) =>
          n.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
      final trucks = _data.trucks;
      if (trucks.any((t) => t.id != id && plain(t.number) == plain(number))) {
        _fail(
          ErrorCode.invalidInput,
          'This truck number is already registered.',
        );
      }
      final index = trucks.indexWhere((t) => t.id == id);
      if (id != null && index < 0) _fail(ErrorCode.notFound);
      final old = index < 0 ? null : trucks[index];
      final truck = Truck(
        id: id ?? 'sample-truck-${_SampleData._three(trucks.length + 1)}',
        number: number.trim(),
        type: type,
        typeOther: typeOther,
        axles: axles,
        grossKg: grossKg,
        unladenKg: unladenKg,
        capacityKg: grossKg - unladenKg,
        hasGps: old?.hasGps ?? false,
        isActive: old?.isActive ?? true,
      );
      old == null ? trucks.insert(0, truck) : trucks[index] = truck;
      return _withTrips(truck);
    },
  );

  @override
  Future<Truck> setTruckActive({
    required String truckId,
    required bool active,
    required String key,
  }) => _write(key, 'active|$truckId|$active', () {
    _managerOnly();
    final index = _data.trucks.indexWhere((t) => t.id == truckId);
    if (index < 0) _fail(ErrorCode.notFound);
    final t = _withTrips(_data.trucks[index]);
    if (!active && t.activeTrips > 0) {
      _fail(ErrorCode.invalidStatus, 'This truck has unfinished shipments.');
    }
    return _data.trucks[index] = Truck(
      id: t.id,
      number: t.number,
      type: t.type,
      typeOther: t.typeOther,
      axles: t.axles,
      grossKg: t.grossKg,
      unladenKg: t.unladenKg,
      capacityKg: t.capacityKg,
      hasGps: t.hasGps,
      isActive: active,
      activeTrips: t.activeTrips,
    );
  });

  @override
  Future<void> inviteDriver({
    required String email,
    String phone = '',
    required String fullName,
    required String key,
  }) => _write(key, 'invite|$email|$phone|$fullName', () {
    _managerOnly();
    if ((phone.isEmpty && !email.contains('@')) || fullName.trim().isEmpty) {
      _fail(ErrorCode.invalidInput);
    }
    _freeNumber(phone);
    if (email.isNotEmpty && !_data.invited.add(email.trim().toLowerCase())) {
      _fail(ErrorCode.invalidInput, 'This person is already in your team.');
    }
    if (phone.isNotEmpty) _data.loginPhones[phone] = 'invited';
    return true;
  });

  void _freeNumber(String? phone, [String? driverId]) {
    final holder = _data.loginPhones[phone];
    if (holder != null && holder != driverId) {
      _fail(
        ErrorCode.invalidInput,
        'This mobile number already belongs to another login.',
      );
    }
  }

  @override
  Future<DriverLogin> driverLogin(String driverId) async {
    await _reach();
    _managerOnly();
    return DriverLogin(
      email: '$driverId@example.com',
      phone: _data.loginPhones.entries
          .where((e) => e.value == driverId)
          .firstOrNull
          ?.key,
    );
  }

  @override
  Future<void> setDriverPhone({
    required String driverId,
    required String? phone,
    required String key,
  }) => _write(key, 'phone|$driverId|$phone', () {
    _managerOnly();
    _freeNumber(phone, driverId);
    _data.loginPhones.removeWhere((_, holder) => holder == driverId);
    if (phone != null) _data.loginPhones[phone] = driverId;
    return true;
  });

  /// The same refusal as the backend's `check_truck_load`.
  void _checkLoad(Truck truck, double weightKg, String what) {
    if (!truck.hasRcWeights) {
      _fail(ErrorCode.invalidInput, missingRcText(truck));
    }
    final reason = overweightReason(truck, weightKg, what: what);
    if (reason != null) _fail(ErrorCode.overWeight, reason);
  }

  @override
  Future<Shipment> assignTruck({
    required String shipmentId,
    required String truckId,
    required String driverId,
    required String key,
  }) => _write(key, 'assign|$shipmentId|$truckId|$driverId', () {
    if (_me.role != PartnerRole.manager) _fail(ErrorCode.notAllowed);
    final s = _find(shipmentId);
    if (!s.status.canAssignTruck) _fail(ErrorCode.invalidStatus);
    final truck = _data.trucks
        .where((t) => t.id == truckId && t.isActive)
        .firstOrNull;
    final driver = _data.drivers.where((d) => d.id == driverId).firstOrNull;
    if (truck == null || driver == null) _fail(ErrorCode.notFound);
    _checkLoad(truck, s.weightKg, 'This shipment is');
    s
      ..truck = truck
      ..driver = driver
      ..pickupStartedAt = null
      ..reachedPickupAt = null
      ..log(s.status, s.pickup.city, '${truck.number}, ${driver.name}', _now());
    return s.toShipment(full: true);
  });

  // ── Hundreds at once ────────────────────────────────────

  /// Without a truck, oldest first.
  List<_SampleShipment> _work([WorkFilter filter = const WorkFilter()]) =>
      _data.shipments
          .where(
            (s) =>
                s.status.canAssignTruck &&
                s.truck == null &&
                (filter.pickupCity ?? s.pickup.city) == s.pickup.city &&
                (filter.receiverCity ?? s.receiver.city) == s.receiver.city,
          )
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  static double _weight(Iterable<_SampleShipment> all) =>
      all.fold(0, (sum, s) => sum + s.weightKg);

  /// Most shipments first.
  static List<CityWork> _byCity(
    List<_SampleShipment> all,
    String Function(_SampleShipment) city, [
    List<CityWork> Function(List<_SampleShipment>)? to,
  ]) => [
    for (final c in all.map(city).toSet())
      if (all.where((s) => city(s) == c).toList() case final part)
        CityWork(c, part.length, _weight(part), to?.call(part) ?? const []),
  ]..sort((a, b) => b.count.compareTo(a.count));

  Iterable<_SampleShipment> _ahead(String? truckId) => _data.shipments.where(
    (s) => s.status.canAssignTruck && s.truck?.id == truckId && truckId != null,
  );

  @override
  Future<TruckWork> truckWork() async {
    await _reach();
    _managerOnly();
    final all = _work();
    return TruckWork(
      all.length,
      _weight(all),
      _byCity(
        all,
        (s) => s.pickup.city,
        (part) => _byCity(part, (s) => s.receiver.city),
      ),
    );
  }

  @override
  Future<TruckLoad> previewLoad(
    WorkFilter filter, {
    required int count,
    String? truckId,
  }) async {
    await _reach();
    _managerOnly();
    final all = _work(filter);
    final truck = _data.trucks.where((t) => t.id == truckId).firstOrNull;
    final ahead = _ahead(truckId);
    final capacity = truck?.capacityKg;
    int? most;
    if (capacity != null) {
      var sum = _weight(ahead);
      most = all
          .take(500)
          .takeWhile((s) => (sum += s.weightKg) <= capacity)
          .length;
    }
    return TruckLoad(
      available: all.length,
      count: min(count, all.length),
      weightKg: _weight(all.take(count)),
      aheadCount: ahead.length,
      aheadKg: _weight(ahead),
      capacityKg: capacity,
      needsRc: truck != null && !truck.hasRcWeights,
      most: most,
    );
  }

  @override
  Future<ManyAssigned> assignTruckToMany(
    WorkFilter filter, {
    required int count,
    required String truckId,
    required String driverId,
    required String key,
  }) => _write(key, 'many|${filter.toJson()}|$count|$truckId|$driverId', () {
    _managerOnly();
    if (count < 1 || count > 500) _fail(ErrorCode.invalidInput);
    final truck = _data.trucks
        .where((t) => t.id == truckId && t.isActive)
        .firstOrNull;
    final driver = _data.drivers.where((d) => d.id == driverId).firstOrNull;
    if (truck == null || driver == null) _fail(ErrorCode.notFound);
    final chosen = _work(filter).take(count).toList();
    if (chosen.isEmpty) _fail(ErrorCode.invalidStatus);
    final ahead = _ahead(truckId).toList();
    _checkLoad(
      truck,
      _weight(chosen) + _weight(ahead),
      ahead.isEmpty
          ? 'These ${chosen.length} shipments are'
          : 'With the shipments already waiting for it, the load is',
    );
    for (final s in chosen) {
      s
        ..truck = truck
        ..driver = driver
        ..log(
          s.status,
          s.pickup.city,
          'Truck ${truck.number} assigned',
          _now(),
        );
    }
    return ManyAssigned(chosen.length, _work().length, truck.number);
  });

  /// The driver's shipments at the same address, on the same truck.
  Iterable<_SampleShipment> _round(_SampleShipment one) =>
      _data.shipments.where(
        (s) =>
            _canSee(s) &&
            s.truck?.id == one.truck?.id &&
            s.pickup.city == one.pickup.city &&
            s.pickup.address == one.pickup.address &&
            (s.status == ShipmentStatus.assigned ||
                s.status == ShipmentStatus.pickedUp),
      );

  void _driverOnly() {
    if (_me.role != PartnerRole.driver) _fail(ErrorCode.notAllowed);
  }

  @override
  Future<List<PickupRound>> pickupRounds() async {
    await _reach();
    _driverOnly();
    final rounds = <PickupRound>[];
    final seen = <String>{};
    for (final one in _data.shipments.where(
      (s) =>
          _canSee(s) &&
          (s.status == ShipmentStatus.assigned ||
              s.status == ShipmentStatus.pickedUp),
    )) {
      if (seen.contains(one.id)) continue;
      final all = _round(one).toList();
      seen.addAll(all.map((s) => s.id));
      final waiting = all
          .where((s) => s.status == ShipmentStatus.assigned)
          .toList();
      rounds.add(
        PickupRound(
          id: one.id,
          truckNumber: one.truck?.number ?? '',
          contactName: one.pickup.name,
          contactPhone: one.pickup.phone,
          address: one.pickup.address,
          city: one.pickup.city,
          weightKg: _weight(all),
          waiting: waiting.length,
          ready: waiting.where((s) => s.pickedUp.length == s.packages).length,
          loaded: all.length - waiting.length,
          packages: waiting.fold(0, (sum, s) => sum + s.packages),
          scanned: waiting.fold(0, (sum, s) => sum + s.pickedUp.length),
          started: waiting.every((s) => s.pickupStartedAt != null),
          reached: waiting.every((s) => s.reachedPickupAt != null),
          pickupDate: waiting.isEmpty
              ? null
              : waiting
                    .map((s) => s.pickupDate)
                    .reduce((a, b) => a.isBefore(b) ? a : b),
        ),
      );
    }
    return rounds;
  }

  @override
  Future<int> updatePickupRound({
    required String roundId,
    required RoundStep step,
    required String key,
  }) => _write(key, 'round|$roundId|${step.id}', () {
    final one = _findMine(roundId);
    final from = step == RoundStep.onTheWay
        ? ShipmentStatus.pickedUp
        : ShipmentStatus.assigned;
    final all = _round(one)
        .where(
          (s) =>
              s.status == from &&
              switch (step) {
                RoundStep.start => s.pickupStartedAt == null,
                RoundStep.reached => s.reachedPickupAt == null,
                RoundStep.pickedUp => s.pickedUp.length == s.packages,
                RoundStep.onTheWay => true,
              },
        )
        .toList();
    if (all.isEmpty && step == RoundStep.pickedUp) {
      _fail(
        ErrorCode.invalidStatus,
        'Scan every package of a shipment before its pickup.',
      );
    }
    for (final s in all) {
      switch (step) {
        case RoundStep.start:
          s.pickupStartedAt = _now();
        case RoundStep.reached:
          s
            ..pickupStartedAt ??= _now()
            ..reachedPickupAt = _now();
        case RoundStep.pickedUp:
          s.log(ShipmentStatus.pickedUp, s.pickup.city, '', _now());
        case RoundStep.onTheWay:
          s.log(ShipmentStatus.toReceiver, '', '', _now());
      }
    }
    return all.length;
  });

  /// Labels of a pickup that are not scanned yet. For the sample tools only.
  List<String> labelsOfRound(String roundId) => [
    for (final s in _round(_find(roundId)))
      if (s.status == ShipmentStatus.assigned)
        for (var n = 1; n <= s.packages; n++)
          if (!s.pickedUp.containsKey(n)) s.qrOf(n)!,
  ];

  @override
  Future<Shipment> updateStatus({
    required String shipmentId,
    required ShipmentStatus status,
    required String city,
    required String note,
    required String key,
  }) => _write(key, 'status|$shipmentId|${status.id}|$city|$note', () {
    final s = _find(shipmentId);
    if (status == ShipmentStatus.delivered) {
      _fail(ErrorCode.notAllowed, 'Complete the delivery with the code.');
    }
    if (!s.status.next.contains(status)) _fail(ErrorCode.invalidStatus);
    if (!s.status.nextFor(_me.role).contains(status)) {
      _fail(ErrorCode.notAllowed);
    }
    if (status == ShipmentStatus.pickedUp && s.pickedUp.length < s.packages) {
      _fail(ErrorCode.invalidStatus, 'Scan every package first.');
    }
    final truck = s.truck;
    if (truck != null && s.status.canAssignTruck) {
      // Part loads may share a truck: together they must stay in its limit.
      final onIt = _data.shipments
          .where((o) => o.truck?.id == truck.id && o.status.isOnTruck)
          .fold<double>(0, (sum, o) => sum + o.weightKg);
      _checkLoad(
        truck,
        onIt + s.weightKg,
        'With what is already on it, the load is',
      );
    }
    s.log(status, city, note, _now());
    return s.toShipment(full: true);
  });

  @override
  Future<Shipment> updatePickupTrip({
    required String shipmentId,
    required bool reached,
    required String key,
  }) => _write(key, 'pickup trip|$shipmentId|$reached', () {
    final s = _findMine(shipmentId);
    if (s.status != ShipmentStatus.assigned) _fail(ErrorCode.invalidStatus);
    if (reached ? s.reachedPickupAt == null : s.pickupStartedAt == null) {
      s
        ..pickupStartedAt ??= _now()
        ..reachedPickupAt = reached ? _now() : null
        ..log(
          s.status,
          reached ? s.pickup.city : '',
          reached
              ? 'Truck reached the pickup'
              : 'Truck is on the way to the pickup',
          _now(),
        );
    }
    return s.toShipment(full: true);
  });

  @override
  Future<Shipment> startFinalStretch({
    required String shipmentId,
    required String key,
  }) => _write(key, 'final stretch|$shipmentId', () {
    final s = _findMine(shipmentId);
    if (s.status != ShipmentStatus.toReceiver) _fail(ErrorCode.invalidStatus);
    if (s.outForDeliveryAt == null) {
      s
        ..outForDeliveryAt = _now()
        ..log(s.status, '', 'Out for delivery', _now());
    }
    return s.toShipment(full: true);
  });

  @override
  Future<Shipment> changeLoad({
    required String shipmentId,
    required String truckId,
    required String driverId,
    required String key,
  }) => _write(key, 'load|$shipmentId|$truckId|$driverId', () {
    if (_me.role != PartnerRole.manager) _fail(ErrorCode.notAllowed);
    final s = _find(shipmentId);
    if (!s.status.isOnTruck) _fail(ErrorCode.invalidStatus);
    final truck = _data.trucks
        .where((t) => t.id == truckId && t.isActive)
        .firstOrNull;
    final driver = _data.drivers.where((d) => d.id == driverId).firstOrNull;
    if (truck == null || driver == null) _fail(ErrorCode.notFound);
    if (s.truck?.id == truckId && s.driver?.id == driverId) {
      _fail(ErrorCode.invalidInput, 'Choose another truck or another driver.');
    }
    Iterable<_SampleShipment> on(String? id) =>
        _data.shipments.where((x) => x.status.isOnTruck && x.truck?.id == id);
    final load = on(s.truck?.id).toList();
    final moved = s.truck?.id != truckId;
    if (moved) {
      _checkLoad(
        truck,
        _weight(load) + _weight([...on(truckId)]),
        'With these goods the load is',
      );
    }
    for (final x in load) {
      x
        ..truck = truck
        ..driver = driver
        ..log(
          x.status,
          '',
          moved
              ? 'Goods moved to truck ${truck.number}'
              : 'Another driver took over truck ${truck.number}',
          _now(),
        );
    }
    return s.toShipment(full: true);
  });

  @override
  Future<Shipment> reportFailedPickup({
    required String shipmentId,
    required FailedPickup reason,
    required String note,
    required String key,
  }) => _write(key, 'failed pickup|$shipmentId|${reason.id}|$note', () {
    final s = _findMine(shipmentId);
    if (s.status != ShipmentStatus.assigned) _fail(ErrorCode.invalidStatus);
    if (reason == FailedPickup.other && note.trim().isEmpty) {
      _fail(ErrorCode.invalidInput, 'Write what happened.');
    }
    s.log(
      s.status,
      s.pickup.city,
      [
        'Could not pick up: ${reason.label}',
        if (note.isNotEmpty) note,
      ].join('. '),
      _now(),
    );
    return s.toShipment(full: true);
  });

  @override
  Future<Shipment> reportFailedDelivery({
    required String shipmentId,
    required FailedDelivery reason,
    required String note,
    required String key,
  }) => _write(key, 'failed delivery|$shipmentId|${reason.id}|$note', () {
    final s = _findMine(shipmentId);
    if (s.status != ShipmentStatus.toReceiver) _fail(ErrorCode.invalidStatus);
    if (reason == FailedDelivery.other && note.trim().isEmpty) {
      _fail(ErrorCode.invalidInput, 'Write what happened.');
    }
    final last = s.failedAt;
    if (last != null && _now().difference(last).inMinutes < 10) {
      _fail(
        ErrorCode.invalidStatus,
        'You reported this a few minutes ago. You can report the next attempt '
        'after 10 minutes.',
      );
    }
    s
      ..failedAt = _now()
      ..outForDeliveryAt = null
      ..log(
        s.status,
        '',
        [
          'Could not deliver: ${reason.label}',
          if (note.isNotEmpty) note,
        ].join('. '),
        _now(),
      );
    return s.toShipment(full: true);
  });

  @override
  Future<ScanResult> scanPackage({
    required String qr,
    required ScanStage stage,
    required String key,
  }) => _write(key, 'scan|$qr|${stage.id}', () {
    final parsed = PackageQr.tryParse(qr);
    final code = parsed?.packageCode;
    final s = _data.shipments
        .where(
          (s) =>
              code != null &&
              s.code == PackageQr.shipmentCodeOf(code) &&
              _canSee(s),
        )
        .firstOrNull;
    final number = code == null ? 0 : int.parse(code.split('-').last);
    final label = s?.qrOf(number);
    if (s == null || label == null) {
      _fail(ErrorCode.notFound, 'This is not a label for your shipments.');
    }
    _findMine(s.id);
    final (wrong, blockedUntil) = s.wrongTokens[number] ?? (0, null);
    if (blockedUntil != null && blockedUntil.isAfter(_now())) {
      final minutes = (blockedUntil.difference(_now()).inSeconds / 60).ceil();
      _fail(
        ErrorCode.tooManyAttempts,
        'Too many wrong codes for this package. Try again in $minutes minutes.',
      );
    }
    if (PackageQr.tryParse(label)!.token != parsed!.token) {
      if (wrong >= 4) {
        s.wrongTokens[number] = (0, _now().add(const Duration(minutes: 15)));
        _fail(
          ErrorCode.wrongCode,
          'Wrong code. This package is blocked for 15 minutes.',
        );
      }
      s.wrongTokens[number] = (wrong + 1, null);
      _fail(ErrorCode.wrongCode, 'Wrong code. ${4 - wrong} tries left.');
    }
    s.wrongTokens.remove(number);
    if (s.status != stage.requiredStatus) _fail(ErrorCode.invalidStatus);
    final done = stage == ScanStage.pickup ? s.pickedUp : s.delivered;
    final already = done.containsKey(number);
    if (!already) done[number] = _now();
    return ScanResult(
      packageCode: code!,
      number: number,
      scanned: done.length,
      total: s.packages,
      alreadyScanned: already,
    );
  });

  @override
  Future<DateTime> requestDeliveryOtp({
    required String shipmentId,
    required String key,
  }) => _write(key, 'otp|$shipmentId', () {
    final s = _findMine(shipmentId);
    if (s.status != ShipmentStatus.toReceiver) _fail(ErrorCode.invalidStatus);
    s.otpAttempts = 0;
    return s.otpExpiresAt = _now().add(const Duration(minutes: 10));
  });

  @override
  Future<String> uploadDeliveryPhoto({
    required String shipmentId,
    required Uint8List jpeg,
    required String key,
  }) async {
    await _reach();
    _findMine(shipmentId);
    return '$shipmentId/$key.jpg';
  }

  @override
  Future<Shipment> completeDelivery({
    required String shipmentId,
    required String otp,
    required String receivedBy,
    required String remarks,
    required String photoPath,
    required String key,
  }) => _write(
    key,
    'complete|$shipmentId|$otp|$receivedBy|$remarks|$photoPath',
    () {
      final s = _findMine(shipmentId);
      if (s.status != ShipmentStatus.toReceiver) {
        _fail(ErrorCode.invalidStatus);
      }
      if (s.delivered.length < s.packages) {
        _fail(ErrorCode.invalidStatus, 'Scan every package first.');
      }
      if (receivedBy.trim().isEmpty || photoPath.isEmpty) {
        _fail(ErrorCode.invalidInput);
      }
      if (s.otpAttempts >= 5) _fail(ErrorCode.tooManyAttempts);
      final expires = s.otpExpiresAt;
      if (expires == null || expires.isBefore(_now())) {
        _fail(ErrorCode.wrongCode, 'The code has expired. Send a new one.');
      }
      if (otp != testOtp) {
        s.otpAttempts++;
        _fail(ErrorCode.wrongCode);
      }
      s
        ..proof = DeliveryProof(
          receivedBy: receivedBy,
          packagesDelivered: s.packages,
          remarks: remarks,
        )
        ..log(
          ShipmentStatus.delivered,
          s.receiver.city,
          'Receiver code verified',
          _now(),
        );
      return s.toShipment(full: true);
    },
  );
}
