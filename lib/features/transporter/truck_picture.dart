import 'package:flutter/material.dart';

import '../../core/models/truck_types.dart';

/// The side view of a truck of this type, the same as on FLEET1's quotations.
/// A type without a picture of its own shows the covered truck.
class TruckPicture extends StatelessWidget {
  final String type;
  final double width;
  const TruckPicture(this.type, {super.key, this.width = 88});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: width * .6,
    child: Image.asset(
      'assets/trucks/${truckTypeOf(type)?.id ?? otherTruck}.webp',
      // All trucks stand on the same line, also the long flat ones.
      alignment: Alignment.bottomCenter,
      // Kept in memory at the size it is shown, not at the size of the file.
      cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
      excludeFromSemantics: true,
    ),
  );
}
