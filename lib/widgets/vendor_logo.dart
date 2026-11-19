import 'package:flutter/material.dart';
import '../services/ai_vendors.dart';

/// Logo vendor/perusahaan pembuat model AI — tile membulat gradien brand
/// dengan monogram (mis. 'A' Anthropic, '∞' Meta). Dipakai di Model List
/// dan modal detail model.
class VendorLogo extends StatelessWidget {
  final String? vendorId;
  final double size;

  const VendorLogo({super.key, required this.vendorId, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final vendor = vendorFor(vendorId);
    final light = Color.lerp(vendor.tile, Colors.white, 0.22)!;
    final radius = size * 0.28;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          colors: [light, vendor.tile],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: vendor.id == 'other'
            ? Icon(Icons.auto_awesome_rounded,
                size: size * 0.44, color: vendor.text)
            : Text(
                vendor.monogram,
                style: TextStyle(
                  fontSize: size * 0.44,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: vendor.text,
                  height: 1,
                ),
              ),
      ),
    );
  }
}
