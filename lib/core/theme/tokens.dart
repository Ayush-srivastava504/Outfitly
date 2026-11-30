import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

/// Spacing scale (4-pt grid). Use these instead of literal paddings.
abstract final class Space {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 20.0; // screen gutter
  static const xl = 24.0;
  static const xxl = 32.0;
  static const xxxl = 48.0;

  static const gutter = EdgeInsets.symmetric(horizontal: lg);
}

/// Corner radii.
abstract final class Radii {
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 20.0;
  static const xl = 28.0;

  static final smAll = BorderRadius.circular(sm);
  static final mdAll = BorderRadius.circular(md);
  static final lgAll = BorderRadius.circular(lg);
  static final xlAll = BorderRadius.circular(xl);
}

/// Motion tokens. Durations follow Material 3's short/medium/long bands.
abstract final class Motion {
  static const fast = Duration(milliseconds: 120);
  static const short = Duration(milliseconds: 200);
  static const medium = Duration(milliseconds: 320);
  static const long = Duration(milliseconds: 480);

  /// Delay between items in a staggered entrance.
  static const stagger = Duration(milliseconds: 45);

  static const standard = Curves.easeInOutCubicEmphasized;
  static const enter = Curves.easeOutCubic;
  static const exit = Curves.easeInCubic;

  /// Slight overshoot for press-release and pop-ins.
  static const spring = Curves.easeOutBack;
}

/// Font families bundled in assets/fonts (offline; no runtime download).
abstract final class Fonts {
  static const display = 'Fraunces';
  static const body = 'Manrope';
}
