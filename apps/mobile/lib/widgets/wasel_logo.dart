import 'package:flutter/material.dart';

/// The official WASEL mark supplied by the project owner.
class WaselLogoMark extends StatelessWidget {
  const WaselLogoMark({super.key, this.size = 64});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          'assets/brand/wasel-logo.webp',
          width: size,
          height: size,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Icon(
            Icons.restaurant,
            color: Color(0xFFF1592A),
          ),
        ),
      );
}
