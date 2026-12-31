import 'fleet.dart';

/// Road ministry advisory RT11028/11/2017-MVL of 7 August 2018 (Annexure B),
/// on a government website. The backend keeps the same table and has the last
/// word.
final weightRuleSource = Uri.parse(
  'https://transport.mizoram.gov.in/uploads/attachments/2025/09/547b1dd6a668a385905e7b613d1bb88a/posts-275-advisory-regarding-revision-of-safe-axle.pdf',
);

/// Most a vehicle may weigh in total, with its goods, by number of axles.
const _truckLimitKg = {2: 18500, 3: 28000, 4: 35000, 5: 46500, 6: 49000};
const _trailerLimitKg = {3: 30000, 4: 39500, 5: 49000, 6: 55000};

bool _isTrailer(String type) => type.startsWith('trailer');

/// Axles to choose from for this type, with the total weight each allows.
Map<int, int> axleLimits(String type) =>
    _isTrailer(type) ? _trailerLimitKg : _truckLimitKg;

/// Why the RC total is not possible for these axles, or null when it is.
String? grossWeightProblem(String type, int axles, int grossKg) {
  final limit = axleLimits(type)[axles];
  if (limit == null || grossKg <= limit) return null;
  return 'By government rule a $axles-axle '
      '${_isTrailer(type) ? 'trailer' : 'truck'} may weigh at most '
      '${kg(limit)} in total, with its goods. You entered ${kg(grossKg)}. '
      'Check the RC, or contact FLEET1 if the RC really says this.';
}

/// Why [truck] cannot take [weightKg], or null when it can. [what] starts the
/// sentence about the load.
String? overweightReason(
  Truck truck,
  double weightKg, {
  String what = 'This shipment is',
}) {
  final capacity = truck.capacityKg;
  if (!truck.hasRcWeights || capacity == null || weightKg <= capacity) {
    return null;
  }
  return 'Truck ${truck.number} can legally carry ${kg(capacity)} '
      '(RC: ${kg(truck.grossKg!)} total, ${kg(truck.unladenKg!)} empty). '
      '$what ${kg(weightKg)}, which is ${kg(weightKg - capacity)} over.';
}

String missingRcText(Truck truck) =>
    'Add the axles, total weight and empty weight from the RC of truck '
    '${truck.number} first.';

/// The same words as the backend.
String rcWaitingText(Truck truck) =>
    'FLEET1 has not checked the RC of truck ${truck.number} yet. It can take '
    'loads after that. For help write to support@fleet1.in.';

/// Why [truck] cannot take any load yet, or null when it can.
String? rcProblem(Truck truck) => !truck.hasRcWeights
    ? missingRcText(truck)
    : truck.rcChecked
    ? null
    : rcWaitingText(truck);

/// 18500 reads as "18,500 kg". Rounded up, so half a kilogram over still shows.
String kg(num value) =>
    '${'${value.ceil()}'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',')} kg';
