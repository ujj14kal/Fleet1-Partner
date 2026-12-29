import 'package:flutter/material.dart';

/// The side view of a truck of this type, as in the Fleet1 Logistics app.
class TruckPicture extends StatelessWidget {
  final String type;
  final double width;
  const TruckPicture(this.type, {super.key, this.width = 88});

  static String _file(String type) => switch (type) {
    'tata_ace_7ft' => 'tata_ace',
    'bolero_8ft' => 'bolero',
    'open_10ft' => 'open_small',
    'open_14ft' => 'open_medium',
    'container_10ft' => 'container_small',
    _ when type.startsWith('half_daala') => 'daala',
    _ when type.startsWith('container') => 'container_large',
    _ when type.startsWith('trailer') => 'trailer',
    _ => 'open_large',
  };

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/images/${_file(type)}.webp',
    width: width,
    // Kept in memory at the size it is shown, not at the size of the file.
    cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
    excludeFromSemantics: true,
  );
}
