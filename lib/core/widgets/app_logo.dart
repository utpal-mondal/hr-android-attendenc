import 'package:flutter/material.dart';

/// Company logo on a white rounded tile, so it stays readable on the navy
/// splash / sidebar backgrounds as well as on light surfaces.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, required this.size, this.radius});

  static const String assetPath = 'assets/images/logo.png';

  /// Width and height of the square tile.
  final double size;

  /// Corner radius; defaults to ~28% of [size].
  final double? radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius ?? size * 0.28),
      ),
      child: Image.asset(assetPath, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
    );
  }
}
