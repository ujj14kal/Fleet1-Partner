import 'package:flutter/foundation.dart';

import '../models/package.dart';
import '../models/shipment.dart';

/// Shipments opened since sign-in. Screens show these when the network is weak,
/// and lists listen for changes instead of loading themselves again.
class ShipmentCache extends ChangeNotifier {
  final Map<String, Shipment> _details = {};
  final Map<String, List<Package>> _packages = {};

  /// The shipment that was just changed by a write.
  Shipment? lastChanged;

  Shipment? operator [](String id) => _details[id];
  List<Package>? packagesOf(String id) => _packages[id];

  void remember(Shipment s) => _details[s.id] = s;
  void rememberPackages(String id, List<Package> p) => _packages[id] = p;

  void changed(Shipment s) {
    remember(s);
    lastChanged = s;
    notifyListeners();
  }

  void clear() {
    _details.clear();
    _packages.clear();
    lastChanged = null;
  }
}
