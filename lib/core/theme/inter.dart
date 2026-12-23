import 'package:flutter/widgets.dart';

/// Text in the bundled Inter font, so nothing is downloaded at run time.
TextStyle inter({
  double? fontSize,
  FontWeight? fontWeight,
  Color? color,
  double? letterSpacing,
  double? height,
}) => TextStyle(
  fontFamily: 'Inter',
  fontSize: fontSize,
  fontWeight: fontWeight,
  color: color,
  // Material's own styles spread the letters; Inter does not need that.
  letterSpacing: letterSpacing ?? 0,
  height: height,
);
