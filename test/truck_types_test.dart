import 'dart:io';

import 'package:fleet1_driver/core/models/truck_types.dart';
import 'package:fleet1_driver/core/models/weight_limits.dart';
import 'package:flutter_test/flutter_test.dart';

/// What FLEET1 plans with, the same numbers as on the server and the website.
const fleet1 = {
  'tata_ace_7ft': 600, 'bolero_8ft': 1000, 'open_10ft': 1250, //
  'open_14ft': 3000, 'container_10ft': 1000, 'open_17ft': 3500,
  'open_19ft': 7000, 'open_20ft': 7000, 'open_22ft': 7000,
  'half_daala_32ft': 15000, 'container_14ft': 3000, 'container_17ft': 3000,
  'container_19ft': 5000, 'container_20ft': 5000, 'container_22ft': 5000,
  'container_32ft': 15000, 'trailer_20ft': 15000, 'trailer_22ft': 18000,
  'trailer_24ft': 20000, 'trailer_28ft': 25000, 'trailer_32ft': 30000,
};

void main() {
  List<String> find(String text, {TruckKind? kind}) => [
    for (final t in findTruckTypes(text, kind: kind)) t.id,
  ];

  test('the 21 types customers book keep their weights', () {
    expect({
      for (final t in truckTypes)
        if (t.from == WeightFrom.fleet1) t.id: t.weightKg,
    }, fleet1);
  });

  test('every type is there once, with a picture and an honest weight', () {
    expect({for (final t in truckTypes) t.id}.length, truckTypes.length);
    expect(
      {for (final t in truckTypes) truckTypeLabel(t.id)}.length,
      truckTypes.length,
    );
    for (final id in [...truckTypes.map((t) => t.id), otherTruck]) {
      final file = File('assets/trucks/$id.webp');
      expect(file.existsSync(), isTrue, reason: id);
      expect(file.lengthSync(), lessThan(30000), reason: id);
    }
    for (final t in truckTypes) {
      expect(t.weightKg == null, t.from == WeightFrom.rc, reason: t.id);
      if (t.axles == null) continue;
      final limit = axleLimits(t.id)[t.axles];
      expect(limit, isNotNull, reason: t.id);
      if (t.from == WeightFrom.law && t.id != 'open_14_wheel') {
        expect(t.weightKg, limit, reason: t.id);
      }
      expect(t.weightKg ?? 0, lessThanOrEqualTo(limit!), reason: t.id);
    }
  });

  test('a length finds only that length', () {
    final all32 = find('32');
    expect(all32, [
      'half_daala_32ft',
      'container_32ft_single',
      'container_32ft',
      'reefer_32ft',
      'trailer_32ft',
    ]);
    for (final text in ['32 ft', '32ft', '32 feet', "32'", ' 32-FT ', '32 f']) {
      expect(find(text), all32, reason: text);
    }
    expect(find('32 container'), ['container_32ft_single', 'container_32ft']);
    expect(find('32 ft sxl truck'), ['container_32ft_single']);
    expect(find('10 ft'), isNot(contains('open_10_wheel')));
  });

  test('wheels, nicknames and small mistakes', () {
    for (final text in ['12 wheeler', '12-wheel', '12 tyre', '12 chakka']) {
      expect(find(text), [
        'open_12_wheel',
        'tipper_12_wheel',
        'tanker_12_wheel',
        'bulker_12_wheel',
      ], reason: text);
    }
    expect(find('10 wheeler'), isNot(contains('open_10ft')));
    expect(find('taurus').first, 'open_10_wheel');
    for (final text in ['chhota hathi', 'chota haathi', 'Tata Ace']) {
      expect(find(text), ['tata_ace_7ft'], reason: text);
    }
    expect(find('pickup'), contains('bolero_pickup_9ft'));
    expect(find('contaner'), find('container'));
    expect(find('reefer'), hasLength(3));
    expect(find('trailor'), isNotEmpty);
    expect(find('truck'), hasLength(truckTypes.length));
    expect(find(''), hasLength(truckTypes.length));
    expect(find('  '), hasLength(truckTypes.length));
    expect(find('', kind: TruckKind.tipper), everyElement(startsWith('tip')));
    for (final text in ['spaceship', '99 ft', '%', '(', r'\']) {
      expect(
        find(text),
        text.length == 1 ? hasLength(truckTypes.length) : isEmpty,
        reason: text,
      );
    }
  });

  test('names', () {
    expect(truckTypeLabel('open_22ft'), 'Open truck 22 ft');
    expect(truckTypeLabel('open_12_wheel'), 'Open truck, 12 wheeler');
    expect(truckTypeLabel(otherTruck, 'Milk van'), 'Milk van');
    expect(truckTypeLabel('made_later_9ft'), 'Made later 9ft');
    expect(truckTypeLabel(''), 'Truck');
  });

  test('a trailer gets the trailer limits, also as Other', () {
    for (final id in [
      'trailer_20ft',
      'tanker_trailer',
      'car_carrier',
      otherTrailer,
    ]) {
      expect(axleLimits(id).keys, [3, 4, 5, 6], reason: id);
    }
    expect(axleLimits(otherTruck).keys.first, 2);
  });

  test('the typed name is checked like on the server', () {
    for (final good in [
      'Milk van',
      ' Gas  cylinder truck ',
      'दूध की गाड़ी',
      '6x4 mixer',
      'x' * 40,
    ]) {
      expect(otherTypeProblem(good), isNull, reason: good);
    }
    for (final bad in [
      '',
      ' ',
      'x',
      '12',
      '14-16',
      '...',
      'x' * 41,
      '<b>van</b>',
      'van\u202Egnp',
    ]) {
      expect(otherTypeProblem(bad), isNotNull, reason: bad);
    }
    expect(cleanOtherType('  Gas   cylinder\ttruck '), 'Gas cylinder truck');
  });
}
