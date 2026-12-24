import 'package:fleet1_driver/core/models/account.dart';
import 'package:fleet1_driver/core/models/shipment.dart';
import 'package:fleet1_driver/core/router/app_router.dart';
import 'package:fleet1_driver/shared/actions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a notification opens the page of the right role', () {
    expect(newsPage(PartnerRole.driver, '/shipment/1'), '/d/shipment/1');
    expect(newsPage(PartnerRole.manager, '/shipment/1'), '/t/shipment/1');
    expect(newsPage(PartnerRole.driver, null), isNull);
    expect(newsPage(PartnerRole.driver, '/m/billing'), isNull);
    expect(newsPage(null, '/shipment/1'), isNull);
    expect(newsPage(PartnerRole.driver, '/support/1'), '/d/support/1');
    expect(newsPage(PartnerRole.manager, '/support/1'), '/t/support/1');
  });

  test('navigation goes to the exact Google place when it is known', () {
    final shipment = Shipment.fromJson({
      'id': 's',
      'shipment_code': 'F1-1',
      'status': 'assigned',
      'created_at': '2026-12-23T10:00:00Z',
      'pickup_address': 'Plot 1',
      'pickup_city': 'Delhi',
      'pickup_place_id': 'ChIJ_pickup-01',
      'receiver_address': 'Shop 9',
      'receiver_city': 'Pune',
      'receiver_instructions': 'Gate 2',
    });
    expect(directionsTo(shipment.pickup).queryParameters, {
      'api': '1',
      'destination': 'Plot 1, Delhi',
      'destination_place_id': 'ChIJ_pickup-01',
      'travelmode': 'driving',
      'dir_action': 'navigate',
    });
    expect(shipment.receiver.details, 'Gate 2');
    // Older bookings have only the address.
    expect(directionsTo(shipment.receiver).queryParameters, {
      'api': '1',
      'destination': 'Shop 9, Pune',
      'travelmode': 'driving',
      'dir_action': 'navigate',
    });
  });
}
