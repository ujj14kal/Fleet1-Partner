import 'shipment.dart';

/// A package as the server lists it for a driver. The label's secret code is never
/// sent, so a package cannot be "scanned" without its label.
class Package {
  final String code;
  final int number;
  final DateTime? pickedUpAt, deliveredAt;
  const Package({
    required this.code,
    required this.number,
    this.pickedUpAt,
    this.deliveredAt,
  });

  factory Package.fromJson(Map<String, dynamic> j) => Package(
    code: j['package_code'] as String,
    number: (j['number'] as num).toInt(),
    pickedUpAt: DateTime.tryParse(j['picked_up_at']?.toString() ?? ''),
    deliveredAt: DateTime.tryParse(j['delivered_at']?.toString() ?? ''),
  );

  bool isScanned(ScanStage stage) =>
      (stage == ScanStage.pickup ? pickedUpAt : deliveredAt) != null;
}

/// The text inside a package QR: `FLEET1|<package_code>|<total>|<token>`.
class PackageQr {
  final String raw, packageCode, token;
  final int total;
  const PackageQr._(this.raw, this.packageCode, this.total, this.token);

  static PackageQr? tryParse(String text) {
    final raw = text.trim();
    final parts = raw.split('|');
    if (parts.length != 4 || parts[0] != 'FLEET1' || parts[3].isEmpty) {
      return null;
    }
    final total = int.tryParse(parts[2]);
    if (total == null || total < 1 || !isPackageCode(parts[1])) return null;
    return PackageQr._(raw, parts[1], total, parts[3]);
  }

  /// The text of a damaged label, put together from what is printed on it.
  static String build(String packageCode, int total, String token) =>
      'FLEET1|$packageCode|$total|$token';

  /// The code printed under the QR as `Code XXXX-XXXX`, or null when [text]
  /// cannot be one. Case, spaces and the dash do not matter.
  static String? tokenFrom(String text) {
    final token = text.toUpperCase().replaceAll(
      RegExp(r'[\s\-\u2010-\u2015]'),
      '',
    );
    return RegExp(r'^[2-9A-HJ-NP-Z]{8}$').hasMatch(token) ? token : null;
  }

  static bool isPackageCode(String text) =>
      RegExp(r'^.+-\d{3,}$').hasMatch(text);

  /// `SHP-240101-007` belongs to shipment `SHP-240101`.
  static String shipmentCodeOf(String packageCode) =>
      packageCode.substring(0, packageCode.lastIndexOf('-'));
}

/// Result of `scan_package`.
class ScanResult {
  final String packageCode;
  final int number, scanned, total;
  final bool alreadyScanned;
  const ScanResult({
    required this.packageCode,
    required this.number,
    required this.scanned,
    required this.total,
    required this.alreadyScanned,
  });

  factory ScanResult.fromJson(Map<String, dynamic> j) => ScanResult(
    packageCode: j['package_code'] as String,
    number: (j['number'] as num).toInt(),
    scanned: (j['scanned'] as num).toInt(),
    total: (j['total'] as num).toInt(),
    alreadyScanned: j['already_scanned'] as bool? ?? false,
  );
}
