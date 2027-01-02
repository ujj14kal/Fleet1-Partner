/// The truck types a transporter chooses from, with what is known of each.
///
/// The codes are the same as on the server: the first 21 are the ones customers
/// book (`private.truck_types`), the rest only name a transporter's own truck
/// (`private.own_truck_types`). Each has its picture in `assets/trucks`.
///
/// Every weight comes from FLEET1's own list, from the maker's page, or from
/// the government table in `weight_limits.dart`. None is a guess: where no
/// such figure was found, the row says that the RC decides.
library;

enum TruckKind {
  small('Small'),
  open('Open'),
  container('Container'),
  cold('Refrigerated'),
  trailer('Trailer'),
  tipper('Tipper'),
  tank('Tanker and bulker');

  final String label;
  const TruckKind(this.label);
}

/// Where a figure comes from. Goods and total weight are never mixed.
enum WeightFrom {
  /// The goods weight FLEET1 plans this size with.
  fleet1,

  /// The goods weight on the maker's own page.
  maker,

  /// Truck and goods together, by the government rule for its axles.
  law,

  /// No figure for this type: only the RC says it.
  rc,
}

class TruckType {
  final String id, name;
  final TruckKind kind;

  /// "22 ft". Null when it differs from truck to truck.
  final String? length;

  /// Tyres on the road, when the type is known by them, and its axles.
  final int? wheels, axles;
  final WeightFrom from;

  /// Goods or total, as [from] says. Null only for [WeightFrom.rc].
  final int? weightKg;

  /// Has a front part that pulls it, so other axle limits count.
  final bool trailer;

  /// Other words people search with.
  final String words;

  const TruckType._(
    this.id,
    this.name,
    this.kind, {
    this.length,
    this.wheels,
    this.axles,
    this.from = WeightFrom.fleet1,
    this.weightKg,
    this.trailer = false,
    this.words = '',
  });
}

const otherTruck = 'other', otherTrailer = 'other_trailer';
bool isOtherType(String? type) => type == otherTruck || type == otherTrailer;

const _law = WeightFrom.law, _maker = WeightFrom.maker, _rc = WeightFrom.rc;

/// In the order they are shown: by kind, the smallest first.
const truckTypes = [
  // Small. Makers' pages: ashokleyland.com (Dost XL 1,400 kg, body 8 ft 8 in;
  // Bada Dost i4 1,825 kg, 9 ft 8 in), smalltrucks.tatamotors.com (Intra V50
  // Gold 1,700 kg, 9 ft 8 in; Yodha 2.0 2,050 kg), mahindra.com (Bolero
  // Pik-Up 1,700 kg, 9 ft).
  TruckType._(
    'tata_ace_7ft',
    'Tata Ace',
    TruckKind.small,
    length: '7 ft',
    weightKg: 600,
    words: 'chhota chota hathi haathi elephant mini 4wheel',
  ),
  TruckType._(
    'bolero_8ft',
    'Bolero',
    TruckKind.small,
    length: '8 ft',
    weightKg: 1000,
    words: 'mahindra pickup pick up pikup closed 4wheel',
  ),
  TruckType._(
    'dost_9ft',
    'Ashok Leyland Dost XL',
    TruckKind.small,
    length: '8 ft 8 in',
    from: _maker,
    weightKg: 1400,
    words: '9ft pickup pick up 4wheel',
  ),
  TruckType._(
    'bolero_pickup_9ft',
    'Bolero Pik-Up, open',
    TruckKind.small,
    length: '9 ft',
    from: _maker,
    weightKg: 1700,
    words: 'mahindra pickup pick up pikup maxx 4wheel',
  ),
  TruckType._(
    'intra_10ft',
    'Tata Intra V50 Gold',
    TruckKind.small,
    length: '9 ft 8 in',
    from: _maker,
    weightKg: 1700,
    words: '10ft v10 v20 v30 pickup pick up 4wheel',
  ),
  TruckType._(
    'bada_dost_10ft',
    'Ashok Leyland Bada Dost i4',
    TruckKind.small,
    length: '9 ft 8 in',
    from: _maker,
    weightKg: 1825,
    words: '10ft i2 i3 pickup pick up 4wheel',
  ),
  TruckType._(
    'yodha_pickup',
    'Tata Yodha 2.0',
    TruckKind.small,
    from: _maker,
    weightKg: 2050,
    words: 'pickup pick up xenon 4wheel',
  ),

  // Open. Ten tyres and more: trucks.tatamotors.com (2821.T, 3525.T, 4225.T,
  // 4825) and Annexure B, rows 2, 3, 4 and 6, of the government table.
  TruckType._(
    'open_10ft',
    'Open truck',
    TruckKind.open,
    length: '10 ft',
    weightKg: 1250,
    words: 'tata 407 canter',
  ),
  TruckType._(
    'open_14ft',
    'Open truck',
    TruckKind.open,
    length: '14 ft',
    weightKg: 3000,
    words: 'tata 407 canter eicher 6wheel',
  ),
  TruckType._(
    'open_17ft',
    'Open truck',
    TruckKind.open,
    length: '17 ft',
    weightKg: 3500,
    words: 'canter eicher 6wheel',
  ),
  TruckType._(
    'open_19ft',
    'Open truck',
    TruckKind.open,
    length: '19 ft',
    weightKg: 7000,
    words: 'canter eicher 6wheel',
  ),
  TruckType._(
    'open_20ft',
    'Open truck',
    TruckKind.open,
    length: '20 ft',
    weightKg: 7000,
    words: 'canter eicher 6wheel',
  ),
  TruckType._(
    'open_22ft',
    'Open truck',
    TruckKind.open,
    length: '22 ft',
    weightKg: 7000,
    words: '6wheel',
  ),
  TruckType._(
    'open_24ft',
    'Open truck',
    TruckKind.open,
    length: '24 ft',
    axles: 2,
    from: _law,
    weightKg: 18500,
    words: '6wheel',
  ),
  TruckType._(
    'half_daala_32ft',
    'Half Daala',
    TruckKind.open,
    length: '32 ft',
    weightKg: 15000,
    words: 'open dala half body',
  ),
  TruckType._(
    'open_10_wheel',
    'Open truck, 10 wheeler',
    TruckKind.open,
    wheels: 10,
    axles: 3,
    from: _law,
    weightKg: 28000,
    words: 'taurus multi axle',
  ),
  TruckType._(
    'open_12_wheel',
    'Open truck, 12 wheeler',
    TruckKind.open,
    wheels: 12,
    axles: 4,
    from: _law,
    weightKg: 35000,
    words: 'taurus multi axle',
  ),
  TruckType._(
    'open_14_wheel',
    'Open truck, 14 wheeler',
    TruckKind.open,
    wheels: 14,
    axles: 5,
    from: _law,
    weightKg: 42000,
    words: 'taurus multi axle',
  ),
  TruckType._(
    'open_16_wheel',
    'Open truck, 16 wheeler',
    TruckKind.open,
    wheels: 16,
    axles: 5,
    from: _law,
    weightKg: 46500,
    words: 'taurus multi axle',
  ),

  // Container. 24 and 32 ft on two axles: Tata's booklet of built trucks
  // (light-trucks.tatamotors.com) and LPT 1918 (tatatrucks.tatamotors.com).
  TruckType._(
    'container_10ft',
    'Container',
    TruckKind.container,
    length: '10 ft',
    weightKg: 1000,
    words: 'closed box tata 407 canter',
  ),
  TruckType._(
    'container_14ft',
    'Container',
    TruckKind.container,
    length: '14 ft',
    weightKg: 3000,
    words: 'closed box canter eicher 6wheel',
  ),
  TruckType._(
    'container_17ft',
    'Container',
    TruckKind.container,
    length: '17 ft',
    weightKg: 3000,
    words: 'closed box canter eicher 6wheel',
  ),
  TruckType._(
    'container_19ft',
    'Container',
    TruckKind.container,
    length: '19 ft',
    weightKg: 5000,
    words: 'closed box canter eicher 6wheel',
  ),
  TruckType._(
    'container_20ft',
    'Container',
    TruckKind.container,
    length: '20 ft',
    weightKg: 5000,
    words: 'closed box canter eicher 6wheel',
  ),
  TruckType._(
    'container_22ft',
    'Container',
    TruckKind.container,
    length: '22 ft',
    weightKg: 5000,
    words: 'closed box 6wheel',
  ),
  TruckType._(
    'container_24ft',
    'Container',
    TruckKind.container,
    length: '24 ft',
    axles: 2,
    from: _law,
    weightKg: 18500,
    words: 'closed box 6wheel',
  ),
  TruckType._(
    'container_32ft_single',
    'Container, single axle',
    TruckKind.container,
    length: '32 ft',
    axles: 2,
    from: _law,
    weightKg: 18500,
    words: 'closed box sxl 6wheel',
  ),
  TruckType._(
    'container_32ft',
    'Container, multi axle',
    TruckKind.container,
    length: '32 ft',
    weightKg: 15000,
    words: 'closed box mxl 10wheel',
  ),

  // Refrigerated: Tata's booklet of built trucks; 2821.T for cold goods.
  TruckType._(
    'reefer_14ft',
    'Refrigerated truck',
    TruckKind.cold,
    length: '14 ft',
    from: _rc,
    words: 'reefer cold chain ac fridge frozen',
  ),
  TruckType._(
    'reefer_20ft',
    'Refrigerated truck',
    TruckKind.cold,
    length: '20 ft',
    from: _rc,
    words: 'reefer cold chain ac fridge frozen 19ft 22ft',
  ),
  TruckType._(
    'reefer_32ft',
    'Refrigerated truck',
    TruckKind.cold,
    length: '32 ft',
    wheels: 10,
    axles: 3,
    from: _law,
    weightKg: 28000,
    words: 'reefer cold chain ac fridge frozen',
  ),

  // Trailer. 40 ft, low bed and tipping trailers: Signa 5530.S and the built
  // trailers on tatatrucks.tatamotors.com. Car carrier: mahindratruckandbus.com.
  TruckType._(
    'trailer_20ft',
    'Flatbed trailer',
    TruckKind.trailer,
    length: '20 ft',
    weightKg: 15000,
    trailer: true,
    words: 'flat bed open',
  ),
  TruckType._(
    'trailer_22ft',
    'Flatbed trailer',
    TruckKind.trailer,
    length: '22 ft',
    weightKg: 18000,
    trailer: true,
    words: 'flat bed open',
  ),
  TruckType._(
    'trailer_24ft',
    'Flatbed trailer',
    TruckKind.trailer,
    length: '24 ft',
    weightKg: 20000,
    trailer: true,
    words: 'flat bed open',
  ),
  TruckType._(
    'trailer_28ft',
    'Flatbed trailer',
    TruckKind.trailer,
    length: '28 ft',
    weightKg: 25000,
    trailer: true,
    words: 'flat bed open',
  ),
  TruckType._(
    'trailer_32ft',
    'Flatbed trailer',
    TruckKind.trailer,
    length: '32 ft',
    weightKg: 30000,
    trailer: true,
    words: 'flat bed open',
  ),
  TruckType._(
    'trailer_40ft',
    'Flatbed trailer',
    TruckKind.trailer,
    length: '40 ft',
    axles: 6,
    from: _law,
    weightKg: 55000,
    trailer: true,
    words: 'flat bed open side wall 18wheel 22wheel',
  ),
  TruckType._(
    'container_trailer_40ft',
    'Container trailer',
    TruckKind.trailer,
    length: '40 ft',
    axles: 6,
    from: _law,
    weightKg: 55000,
    trailer: true,
    words: 'skeletal port sea closed 18wheel 22wheel',
  ),
  TruckType._(
    'low_bed_trailer',
    'Low bed trailer',
    TruckKind.trailer,
    axles: 6,
    from: _law,
    weightKg: 55000,
    trailer: true,
    words: 'lowbed semi slb machine odc jcb',
  ),
  TruckType._(
    'car_carrier',
    'Car carrier',
    TruckKind.trailer,
    from: _rc,
    trailer: true,
    words: 'auto vehicle bike gaadi',
  ),

  // Tipper: trucks.tatamotors.com (2832.K, 3525.K, 4832.TK) and bharatbenz.com
  // (1617RD); the totals are from the government table.
  TruckType._(
    'tipper_6_wheel',
    'Tipper, 6 wheeler',
    TruckKind.tipper,
    wheels: 6,
    axles: 2,
    from: _law,
    weightKg: 18500,
    words: 'dumper sand',
  ),
  TruckType._(
    'tipper_10_wheel',
    'Tipper, 10 wheeler',
    TruckKind.tipper,
    wheels: 10,
    axles: 3,
    from: _law,
    weightKg: 28000,
    words: 'dumper sand hyva',
  ),
  TruckType._(
    'tipper_12_wheel',
    'Tipper, 12 wheeler',
    TruckKind.tipper,
    wheels: 12,
    axles: 4,
    from: _law,
    weightKg: 35000,
    words: 'dumper sand hyva',
  ),
  TruckType._(
    'tipper_16_wheel',
    'Tipper, 16 wheeler',
    TruckKind.tipper,
    wheels: 16,
    axles: 5,
    from: _law,
    weightKg: 46500,
    words: 'dumper sand hyva',
  ),
  TruckType._(
    'tip_trailer',
    'Tipping trailer',
    TruckKind.tipper,
    axles: 6,
    from: _law,
    weightKg: 55000,
    trailer: true,
    words: 'tipper dumper coal',
  ),

  // Tanker and bulker: uses named by Tata (2821.T, 3525.T, 5530.S) and
  // BharatBenz (cement bulker); the totals are from the government table.
  TruckType._(
    'tanker_6_wheel',
    'Tanker, 6 wheeler',
    TruckKind.tank,
    wheels: 6,
    axles: 2,
    from: _law,
    weightKg: 18500,
    words: 'oil water milk petrol diesel chemical',
  ),
  TruckType._(
    'tanker_10_wheel',
    'Tanker, 10 wheeler',
    TruckKind.tank,
    wheels: 10,
    axles: 3,
    from: _law,
    weightKg: 28000,
    words: 'oil water milk petrol diesel chemical',
  ),
  TruckType._(
    'tanker_12_wheel',
    'Tanker, 12 wheeler',
    TruckKind.tank,
    wheels: 12,
    axles: 4,
    from: _law,
    weightKg: 35000,
    words: 'oil water milk petrol diesel chemical',
  ),
  TruckType._(
    'tanker_trailer',
    'Tanker trailer',
    TruckKind.tank,
    axles: 6,
    from: _law,
    weightKg: 55000,
    trailer: true,
    words: 'oil gas lpg bullet petrol diesel chemical',
  ),
  TruckType._(
    'bulker_12_wheel',
    'Bulker, 12 wheeler',
    TruckKind.tank,
    wheels: 12,
    axles: 4,
    from: _law,
    weightKg: 35000,
    words: 'cement fly ash powder silo',
  ),
  TruckType._(
    'bulker_trailer',
    'Bulker trailer',
    TruckKind.tank,
    axles: 6,
    from: _law,
    weightKg: 55000,
    trailer: true,
    words: 'cement fly ash powder silo',
  ),
];

final _byId = {for (final t in truckTypes) t.id: t};

/// Null for "Other" and for a type this version of the app does not know.
TruckType? truckTypeOf(String? id) => _byId[id];

bool isTrailerType(String id) =>
    _byId[id]?.trailer ?? (id == otherTrailer || id.startsWith('trailer'));

/// "Open truck 22 ft". [other] is what the transporter typed for "Other".
String truckTypeLabel(String id, [String? other]) {
  if (isOtherType(id)) return other ?? 'Other truck';
  final type = _byId[id];
  if (type != null) {
    return type.length == null ? type.name : '${type.name} ${type.length}';
  }
  final text = (id.isEmpty ? 'truck' : id).replaceAll('_', ' ');
  return text[0].toUpperCase() + text.substring(1);
}

/// Spaces tidied, as the server saves it.
String cleanOtherType(String text) =>
    text.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Why [text] is not the name of a kind of truck, or null. The server checks
/// the same.
String? otherTypeProblem(String text) {
  final name = cleanOtherType(text);
  final letter = RegExp(r'[^0-9\s!-/:-@\[-`{-~]');
  if (name.runes.length < 2 || !letter.hasMatch(name)) {
    return 'Write the kind of truck, for example "Milk van".';
  }
  if (name.runes.length > 40) return 'Keep it under 40 letters.';
  if (RegExp(
    '[<>\u0000-\u001f\u007f\u200e\u200f\u202a-\u202e\u2066-\u2069]',
  ).hasMatch(name)) {
    return 'Use only letters and numbers.';
  }
  return null;
}

// ---------------------------------------------------------------- Search

const _units = {
  'ft': 'ft', 'feet': 'ft', 'foot': 'ft', 'fit': 'ft', 'fut': 'ft', //
  'wheel': 'wheel', 'wheels': 'wheel', 'wheeler': 'wheel',
  'wheelers': 'wheel', 'tyre': 'wheel', 'tyres': 'wheel', 'tire': 'wheel',
  'chakka': 'wheel', 'axles': 'axle', 'axle': 'axle',
};

/// "12 Wheeler" and "12-wheeler" become `12wheel`; "32'" becomes `32ft`.
List<String> _tokens(String text) {
  final parts = RegExp(r'\d+|[^\s\d!-/:-@\[-`{-~]+')
      .allMatches(
        text.toLowerCase().replaceAll(RegExp("(?<=\\d)\\s*['’]"), ' ft '),
      )
      .map((m) => m[0]!)
      .toList();
  final out = <String>[];
  for (var i = 0; i < parts.length; i++) {
    final unit = i + 1 < parts.length ? _units[parts[i + 1]] : null;
    if (unit != null && int.tryParse(parts[i]) != null) {
      out.add('${parts[i]}$unit');
      i++;
    } else if (!const {'truck', 'trucks', 'gadi', 'gaadi'}.contains(parts[i]) ||
        parts.length == 1) {
      out.add(_units[parts[i]] ?? parts[i]);
    }
  }
  return out;
}

final Map<String, Set<String>> _index = {
  for (final t in truckTypes)
    t.id: {
      ..._tokens(
        '${t.name} ${t.length ?? ''} ${t.kind.label} ${t.words} '
        '${t.wheels == null ? '' : '${t.wheels} wheel wheel'} '
        '${t.axles == null ? '' : '${t.axles} axle'} '
        '${t.trailer ? 'trailer trolla trala' : ''} truck ft',
      ),
      'truck',
      // "pik-up" is typed as one word.
      if (t.words.contains('pick up')) 'pickup',
    },
};

/// One letter wrong, missing, extra or swapped.
bool _almost(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  var i = 0;
  while (i < a.length && i < b.length && a[i] == b[i]) {
    i++;
  }
  String rest(String s, int from) => from >= s.length ? '' : s.substring(from);
  return rest(a, i + 1) == rest(b, i + 1) ||
      rest(a, i + 1) == rest(b, i) ||
      rest(a, i) == rest(b, i + 1) ||
      (i + 1 < a.length &&
          i + 1 < b.length &&
          a[i] == b[i + 1] &&
          a[i + 1] == b[i] &&
          rest(a, i + 2) == rest(b, i + 2));
}

/// The types that fit every word of [search], in the order of the list.
List<TruckType> findTruckTypes(String search, {TruckKind? kind}) {
  final wanted = _tokens(search);
  List<TruckType> where(bool Function(String have, String want) fits) => [
    for (final t in truckTypes)
      if ((kind == null || t.kind == kind) &&
          wanted.every((w) => _index[t.id]!.any((have) => fits(have, w))))
        t,
  ];
  final found = where((have, want) => have.startsWith(want));
  return found.isNotEmpty
      ? found
      // A number is never guessed: 19 ft is not 99 ft.
      : where(
          (have, want) =>
              have.startsWith(want) ||
              want.length > 3 &&
                  !want.startsWith(RegExp(r'\d')) &&
                  _almost(have, want),
        );
}
