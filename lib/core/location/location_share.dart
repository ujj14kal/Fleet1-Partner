import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/shipment.dart';
import '../errors/error_report.dart';

/// The trip this phone shares its location for. Saved, so it goes on after the
/// app was closed. The background service reads the same record.
class LocationShare {
  final String userId, token;
  final String? truckId;

  /// Shipment id and code of everything on the truck.
  final Map<String, String> shipments;

  /// Shared for everything this truck carries, after a pickup of many. Only the
  /// server knows when the last one is delivered, and ends it then.
  final bool wholeTruck;

  const LocationShare({
    required this.userId,
    required this.token,
    required this.shipments,
    this.truckId,
    this.wholeTruck = false,
  });

  LocationShare.of(
    Shipment s, {
    required this.userId,
    required this.token,
    this.wholeTruck = false,
  }) : truckId = s.truckId,
       shipments = {s.id: s.code};

  LocationShare copyWith({
    String? token,
    Map<String, String>? shipments,
    bool? wholeTruck,
  }) => LocationShare(
    userId: userId,
    truckId: truckId,
    token: token ?? this.token,
    shipments: shipments ?? this.shipments,
    wholeTruck: wholeTruck ?? this.wholeTruck,
  );

  /// The title of the notification that stays while sharing.
  String get title => wholeTruck
      ? 'Sharing your location for the shipments on your truck'
      : shipments.length == 1
      ? 'Sharing your location for ${shipments.values.first}'
      : 'Sharing your location for ${shipments.length} shipments';

  // Also read by TripReminder.kt.
  static const _key = 'location_share_v1';

  static Future<LocationShare?> load() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // the other side may have changed it
    final saved = prefs.getString(_key);
    if (saved == null) return null;
    try {
      final j = jsonDecode(saved) as Map<String, dynamic>;
      return LocationShare(
        userId: j['user_id'] as String,
        token: j['token'] as String,
        truckId: j['truck_id'] as String?,
        shipments: Map<String, String>.from(j['shipments'] as Map),
        wholeTruck: j['whole_truck'] as bool? ?? false,
      );
    } catch (e, s) {
      noteError(e, stack: s, what: 'read_location_share');
      return null;
    }
  }

  Future<void> save() async =>
      (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode({
          'user_id': userId,
          'token': token,
          'truck_id': truckId,
          'shipments': shipments,
          'whole_truck': wholeTruck,
        }),
      );

  static Future<void> forget() async =>
      (await SharedPreferences.getInstance()).remove(_key);
}
