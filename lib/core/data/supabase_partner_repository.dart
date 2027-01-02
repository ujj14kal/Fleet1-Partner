import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/support/support.dart';
import '../auth/google_login.dart';
import '../auth/number_proof.dart';
import '../auth/phone_login.dart';
import '../config/app_config.dart';
import '../config/login_config.dart';
import '../errors/error_report.dart';
import '../../features/terms/terms_page.dart' show Terms;
import '../models/account.dart';
import '../models/fleet.dart';
import '../models/many.dart';
import '../models/package.dart';
import '../models/shipment.dart';
import 'partner_exception.dart';
import 'partner_repository.dart';
import 'with_retries.dart';

/// Calls the RPCs of Fleet-1/docs/ARCHITECTURE.md and nothing else. Switched off
/// until `USE_SAMPLE_DATA=false`.
class SupabasePartnerRepository implements PartnerRepository {
  final SupabaseClient _client;
  final Duration timeout;
  SupabasePartnerRepository(
    this._client, {
    this.timeout = AppConfig.networkTimeout,
    NumberProof? proof,
  }) : hasPhoneLogin = proof != null || LoginConfig.hasPhone,
       _proof = proof ?? FirebaseNumberProof();

  final NumberProof _proof;

  @override
  late final SupportDesk support = ServerSupport(_rpc);

  static const _photoBucket = 'delivery-proofs';

  /// Runs [call] with the 15 s limit (or [limit]) and turns every failure into a
  /// [PartnerException]. Only a [repeatable] call is tried again. [what] names
  /// the call for FLEET1 when it fails.
  Future<T> _guard<T>(
    String what,
    Future<T> Function() call, {
    bool repeatable = false,
    Duration? limit,
    Object? booking,
  }) async {
    Future<T> once() => call().timeout(limit ?? timeout);
    try {
      return await noted(
        what,
        () => repeatable ? withRetries(once) : once(),
        booking: booking as String?,
      );
    } on PartnerException {
      rethrow;
    } on LoginProblem catch (e) {
      throw PartnerException(ErrorCode.notAllowed, e.message);
    } on TimeoutException {
      throw const PartnerException(ErrorCode.network);
    } on SocketException {
      throw const PartnerException(ErrorCode.network);
    } on ClientException {
      throw const PartnerException(ErrorCode.network);
    } on AuthRetryableFetchException {
      throw const PartnerException(ErrorCode.network);
    } on AuthException catch (e) {
      throw PartnerException(ErrorCode.notAllowed, switch (e.code) {
        'invalid_credentials' => 'Incorrect email or password.',
        'otp_expired' =>
          'This code is wrong or has expired. Ask for a new one.',
        'signup_disabled' => noGoogleLogin,
        'same_password' => 'Choose a password you have not used before.',
        'over_email_send_rate_limit' || 'over_request_rate_limit' =>
          'Too many tries. Please wait a few minutes.',
        'user_banned' => 'This login is switched off. Please contact FLEET1.',
        _ when loginEnded.contains(e.code) =>
          'Your login has expired. Please sign in again.',
        // Nothing the person can put right, so not the server's own words.
        _ => 'Signing in did not work. Please try again.',
      });
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST301' || e.code == 'PGRST303') {
        // Still "unknown", so that waiting scans are kept and tried again.
        throw const PartnerException(
          ErrorCode.unknown,
          'Your login has expired. Please sign in again.',
        );
      }
      throw _refusal(e.message, e.details);
    } on FunctionException catch (e) {
      final body = e.details;
      throw body is Map
          ? _refusal(body['message']?.toString(), body['details'])
          : const PartnerException(ErrorCode.unknown);
    } catch (_) {
      throw const PartnerException(ErrorCode.unknown);
    }
  }

  static PartnerException _refusal(String? message, Object? details) {
    final code = ErrorCode.parse(message);
    return PartnerException(
      code,
      code == ErrorCode.unknown ? null : details?.toString(),
    );
  }

  Future<dynamic> _rpc(String name, [Map<String, dynamic>? params]) => _guard(
    name,
    () async => await _client.rpc(name, params: params),
    // Reading, and actions with a request key, which the server does only once.
    // Scans are repeated by the scan queue.
    repeatable:
        name != 'scan_package' &&
        (name.startsWith(RegExp('list_|get_|dashboard_')) ||
            (params?.containsKey('p_key') ?? false)),
    booking:
        params?['p_shipment_id'] ??
        (name == 'get_shipment' ? params!['p_id'] : null),
  );

  static Map<String, dynamic> _map(dynamic data) =>
      Map<String, dynamic>.from((data is List ? data.first : data) as Map);

  static List<T> _list<T>(
    dynamic data,
    T Function(Map<String, dynamic>) read,
  ) => [
    for (final row in data as List? ?? const [])
      read(Map<String, dynamic>.from(row as Map)),
  ];

  @override
  Future<Account?> currentAccount() async {
    final user = _client.auth.currentUser;
    return user == null ? null : _loadAccount(user);
  }

  @override
  Future<Account> signIn(String email, String password) =>
      _guard('sign_in', () async {
        final res = await _client.auth.signInWithPassword(
          email: email.trim().toLowerCase(),
          password: password,
        );
        return _enter(res.user!);
      });

  // Google may ask the person something in between, so these may take longer.
  static const _askingTime = Duration(minutes: 5);

  @override
  final bool hasPhoneLogin;
  @override
  bool get hasGoogleLogin => LoginConfig.hasGoogle;

  late final _phone = PhoneLogin(
    (body) => _guard(
      'phone_login',
      () async => _map(
        (await _client.functions.invoke('phone_login', body: body)).data,
      ),
    ),
    _proof,
  );

  @override
  ValueListenable<String?> get readCode => _phone.read;

  @override
  Future<void> sendPhoneCode(String number) =>
      _guard('send_phone_code', () => _phone.send(number), limit: _askingTime);

  @override
  Future<Account> signInWithPhone(String code) =>
      _guard('sign_in_phone', () async {
        final hash = await _phone.open(code);
        final res = await _client.auth.verifyOTP(
          type: OtpType.magiclink,
          tokenHash: hash,
        );
        await _phone.done();
        return _enter(res.user!);
      }, limit: timeout * 3);

  @override
  Future<Account?> signInWithGoogle() => _guard('sign_in_google', () async {
    final google = await chooseGoogleAccount();
    if (google == null) return null;
    final res = await _client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: google.idToken,
      nonce: google.nonce,
    );
    return _enter(res.user!);
  }, limit: _askingTime);

  /// A login that is not a transporter's or driver's is signed out again.
  Future<Account> _enter(User user) async {
    try {
      return await _loadAccount(user);
    } on PartnerException catch (e) {
      if (e.code == ErrorCode.notAllowed) await _forgetLogin();
      rethrow;
    }
  }

  /// The role comes from the server's membership table, never from the phone.
  Future<Account> _loadAccount(User user) => _guard('my_company', () async {
    final memberships = _list(
      await _client
          .from('organisation_members')
          .select('role, organisations(name, kind)')
          .eq('user_id', user.id),
      (m) => m,
    ).where((m) => (m['organisations'] as Map?)?['kind'] == 'transporter');
    final membership =
        memberships.where((m) => m['role'] == 'manager').firstOrNull ??
        memberships.where((m) => m['role'] == 'driver').firstOrNull;
    if (membership == null) {
      throw const PartnerException(
        ErrorCode.notAllowed,
        'This login does not belong to a transporter or driver.',
      );
    }
    final terms = await _client.rpc<dynamic>('my_terms');
    final profile = await _client
        .from('profiles')
        .select('full_name, phone')
        .eq('id', user.id)
        .maybeSingle();
    return Account(
      userId: user.id,
      name: profile?['full_name'] as String? ?? user.email ?? 'Partner',
      phone: profile?['phone'] as String?,
      email: user.email?.endsWith('.invalid') ?? true ? null : user.email,
      organisationName: membership['organisations']['name'] as String? ?? '',
      role: membership['role'] == 'manager'
          ? PartnerRole.manager
          : PartnerRole.driver,
      terms: Terms.fromJson(_map(terms)),
    );
  });

  @override
  Future<void> agreeToTerms(String version) =>
      _rpc('agree_to_terms', {'p_version': version});

  @override
  Future<void> signOut() => _guard('sign_out', _forgetLogin);

  @override
  Future<void> renameCompany({required String name, required String key}) =>
      _rpc('rename_company', {'p_name': name, 'p_key': key});

  @override
  Future<void> savePushPhone(String token) =>
      _rpc('save_push_phone', {'p_token': token});
  @override
  Future<void> forgetPushPhone(String token) =>
      _rpc('forget_push_phone', {'p_token': token});

  /// This phone only: the person may be signed in on another one too.
  Future<void> _forgetLogin() =>
      _client.auth.signOut(scope: SignOutScope.local);

  @override
  Future<void> sendPasswordCode(String email) => _guard(
    'send_password_code',
    () => _client.auth.resetPasswordForEmail(email.trim().toLowerCase()),
  );

  @override
  Future<Account> setPassword(
    String email,
    String code,
    String password,
  ) => _guard('set_password', () async {
    final address = email.trim().toLowerCase();
    // A code works once. If only the password was refused, do not ask again.
    if (_client.auth.currentUser?.email != address) {
      await _client.auth.verifyOTP(
        type: OtpType.recovery,
        email: address,
        token: code.trim(),
      );
    }
    final res = await _client.auth.updateUser(
      UserAttributes(password: password),
    );
    return _enter(res.user!);
  });

  @override
  Future<List<Shipment>> listShipments({
    required ShipmentGroup group,
    String search = '',
    Cursor? after,
  }) async => _list(
    await _rpc('list_shipments', {
      'p_group': group.name,
      'p_search': search.isEmpty ? null : search,
      'p_before': after?.createdAt.toUtc().toIso8601String(),
      'p_before_id': after?.id,
      'p_limit': AppConfig.pageSize,
    }),
    Shipment.fromJson,
  );

  @override
  Future<Shipment> getShipment(String id) async =>
      Shipment.fromJson(_map(await _rpc('get_shipment', {'p_id': id})));

  @override
  Future<List<Package>> listPackages(String shipmentId) async => _list(
    await _rpc('list_packages', {'p_shipment_id': shipmentId}),
    Package.fromJson,
  );

  @override
  Future<DashboardSummary> dashboardSummary() async =>
      DashboardSummary.fromJson(_map(await _rpc('dashboard_summary')));

  @override
  Future<TruckPosition?> truckPosition(String shipmentId) async {
    final data = await _rpc('get_truck_position', {
      'p_shipment_id': shipmentId,
    });
    if (data == null || (data is List && data.isEmpty)) return null;
    final row = _map(data);
    return row['recorded_at'] == null ? null : TruckPosition.fromJson(row);
  }

  @override
  Future<String> startLocationSharing(String shipmentId) async =>
      _map(
            await _rpc('start_location_sharing', {'p_shipment_id': shipmentId}),
          )['token']
          as String;

  @override
  Future<void> stopLocationSharing() => _rpc('stop_location_sharing');

  @override
  Future<FleetPage<Truck>> listTrucks({
    FleetUse use = FleetUse.all,
    String search = '',
    bool active = false,
    String? after,
  }) => _fleetPage('trucks', Truck.fromJson, use, search, active, after);

  @override
  Future<FleetPage<Driver>> listDrivers({
    FleetUse use = FleetUse.all,
    String search = '',
    String? after,
  }) => _fleetPage('drivers', Driver.fromJson, use, search, true, after);

  @override
  Future<FleetCounts> truckCounts() async => (await _fleetPage(
    'trucks',
    Truck.fromJson,
    FleetUse.all,
    '',
    true,
    null,
    limit: 0,
  )).counts!;

  Future<FleetPage<T>> _fleetPage<T>(
    String what,
    T Function(Map<String, dynamic>) fromJson,
    FleetUse use,
    String search,
    bool active,
    String? after, {
    int limit = AppConfig.pageSize,
  }) async {
    final data = _map(
      await _rpc('list_fleet_page', {
        'p_what': what,
        'p_use': use.name,
        'p_search': search.isEmpty ? null : search,
        'p_active': active,
        'p_after': after,
        'p_limit': limit,
      }),
    );
    final counts = data['counts'];
    return FleetPage(
      _list(data['rows'], fromJson),
      counts == null ? null : FleetCounts.fromJson(_map(counts)),
    );
  }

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
  }) async => Truck.fromJson(
    _map(
      await _rpc('save_truck', {
        'p_id': id,
        'p_truck': {
          'truck_number': number,
          'truck_type': type,
          'type_other': ?typeOther,
          'axle_count': axles,
          'gross_weight_kg': grossKg,
          'unladen_weight_kg': unladenKg,
        },
        'p_key': key,
      }),
    ),
  );

  @override
  Future<Truck> setTruckActive({
    required String truckId,
    required bool active,
    required String key,
  }) async => Truck.fromJson(
    _map(
      await _rpc('set_truck_active', {
        'p_id': truckId,
        'p_active': active,
        'p_key': key,
      }),
    ),
  );

  @override
  Future<void> inviteDriver({
    required String email,
    String phone = '',
    required String fullName,
    required String key,
  }) => _guard(
    'invite_member',
    () => _client.functions.invoke(
      'invite_member',
      body: {
        'email': email,
        if (phone.isNotEmpty) 'phone': phone,
        'full_name': fullName,
        'role': 'driver',
        'key': key,
      },
    ),
  );

  @override
  Future<DriverLogin> driverLogin(String driverId) async {
    for (final m in _list(await _rpc('list_members'), (m) => m)) {
      if (m['user_id'] == driverId) return DriverLogin.fromJson(m);
    }
    throw const PartnerException(ErrorCode.notFound);
  }

  @override
  Future<void> setDriverPhone({
    required String driverId,
    required String? phone,
    required String key,
  }) => _rpc('set_member_phone', {
    'p_user_id': driverId,
    'p_phone': phone,
    'p_key': key,
  });

  @override
  Future<Shipment> assignTruck({
    required String shipmentId,
    required String truckId,
    required String driverId,
    required String key,
  }) async => Shipment.fromJson(
    _map(
      await _rpc('assign_truck', {
        'p_shipment_id': shipmentId,
        'p_truck_id': truckId,
        'p_driver_id': driverId,
        'p_key': key,
      }),
    ),
  );

  @override
  Future<TruckWork> truckWork() async =>
      TruckWork.fromJson(_map(await _rpc('list_truck_work')));

  @override
  Future<TruckLoad> previewLoad(
    WorkFilter filter, {
    required int count,
    String? truckId,
  }) async => TruckLoad.fromJson(
    _map(
      await _rpc('preview_truck_load', {
        'p_filter': filter.toJson(),
        'p_count': count,
        'p_truck_id': truckId,
      }),
    ),
  );

  @override
  Future<ManyAssigned> assignTruckToMany(
    WorkFilter filter, {
    required int count,
    required String truckId,
    required String driverId,
    required String key,
  }) async => ManyAssigned.fromJson(
    _map(
      await _rpc('assign_truck_to_many', {
        'p_filter': filter.toJson(),
        'p_count': count,
        'p_truck_id': truckId,
        'p_driver_id': driverId,
        'p_key': key,
      }),
    ),
  );

  @override
  Future<List<PickupRound>> pickupRounds() async =>
      _list(await _rpc('list_pickup_rounds'), PickupRound.fromJson);

  @override
  Future<int> updatePickupRound({
    required String roundId,
    required RoundStep step,
    required String key,
  }) async =>
      (_map(
                await _rpc('update_pickup_round', {
                  'p_shipment_id': roundId,
                  'p_step': step.id,
                  'p_key': key,
                }),
              )['done']
              as num)
          .toInt();

  @override
  Future<Shipment> updateStatus({
    required String shipmentId,
    required ShipmentStatus status,
    required String city,
    required String note,
    required String key,
  }) async => Shipment.fromJson(
    _map(
      await _rpc('update_shipment_status', {
        'p_shipment_id': shipmentId,
        'p_status': status.id,
        'p_note': note.isEmpty ? null : note,
        'p_city': city.isEmpty ? null : city,
        'p_key': key,
      }),
    ),
  );

  @override
  Future<Shipment> updatePickupTrip({
    required String shipmentId,
    required bool reached,
    required String key,
  }) async => Shipment.fromJson(
    _map(
      await _rpc('update_pickup_trip', {
        'p_shipment_id': shipmentId,
        'p_step': reached ? 'reached' : 'start',
        'p_key': key,
      }),
    ),
  );

  @override
  Future<Shipment> startFinalStretch({
    required String shipmentId,
    required String key,
  }) async => Shipment.fromJson(
    _map(
      await _rpc('start_final_stretch', {
        'p_shipment_id': shipmentId,
        'p_key': key,
      }),
    ),
  );

  @override
  Future<Shipment> changeLoad({
    required String shipmentId,
    required String truckId,
    required String driverId,
    required String key,
  }) async => Shipment.fromJson(
    _map(
      await _rpc('change_load', {
        'p_shipment_id': shipmentId,
        'p_truck_id': truckId,
        'p_driver_id': driverId,
        'p_key': key,
      }),
    ),
  );

  @override
  Future<Shipment> reportFailedPickup({
    required String shipmentId,
    required FailedPickup reason,
    required String note,
    required String key,
  }) async => Shipment.fromJson(
    _map(
      await _rpc('report_failed_pickup', {
        'p_shipment_id': shipmentId,
        'p_reason': reason.id,
        'p_note': note.isEmpty ? null : note,
        'p_key': key,
      }),
    ),
  );

  @override
  Future<Shipment> reportFailedDelivery({
    required String shipmentId,
    required FailedDelivery reason,
    required String note,
    required String key,
  }) async => Shipment.fromJson(
    _map(
      await _rpc('report_failed_delivery', {
        'p_shipment_id': shipmentId,
        'p_reason': reason.id,
        'p_note': note.isEmpty ? null : note,
        'p_key': key,
      }),
    ),
  );

  @override
  Future<ScanResult> scanPackage({
    required String qr,
    required ScanStage stage,
    required String key,
  }) async => ScanResult.fromJson(
    _map(
      await _rpc('scan_package', {
        'p_qr': qr,
        'p_stage': stage.id,
        'p_key': key,
      }),
    ),
  );

  @override
  Future<DateTime> requestDeliveryOtp({
    required String shipmentId,
    required String key,
  }) async => DateTime.parse(
    _map(
          await _rpc('request_delivery_otp', {
            'p_shipment_id': shipmentId,
            'p_key': key,
          }),
        )['expires_at']
        as String,
  );

  @override
  Future<String> uploadDeliveryPhoto({
    required String shipmentId,
    required Uint8List jpeg,
    required String key,
  }) => _guard('upload_proof_photo', booking: shipmentId, () async {
    // The key names the file, so a retry finds the first upload.
    final path = '$shipmentId/$key.jpg';
    try {
      await _client.storage
          .from(_photoBucket)
          .uploadBinary(
            path,
            jpeg,
            fileOptions: const FileOptions(contentType: 'image/jpeg'),
          );
    } on StorageException catch (e) {
      if (e.statusCode != '409' && e.error != 'Duplicate') rethrow;
    }
    return path;
  });

  @override
  Future<Shipment> completeDelivery({
    required String shipmentId,
    required String otp,
    required String receivedBy,
    required String remarks,
    required String photoPath,
    required String key,
  }) async => Shipment.fromJson(
    _map(
      await _rpc('complete_delivery', {
        'p_shipment_id': shipmentId,
        'p_otp': otp,
        'p_received_by': receivedBy,
        'p_remarks': remarks.isEmpty ? null : remarks,
        'p_photo_path': photoPath,
        'p_key': key,
      }),
    ),
  );
}
