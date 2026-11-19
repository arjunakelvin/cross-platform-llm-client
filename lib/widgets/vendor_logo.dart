import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/ui.dart';
import '../services/ai_vendors.dart';

/// Logo vendor/perusahaan pembuat model AI — SVG brand asli (Lucide/lobe-icons,
/// dipakai di `assets/brands/<id>.svg`), tanpa tile/kotak. Model tanpa vendor
/// memakai logo aplikasi (lingkaran).
class VendorLogo extends StatelessWidget {
  final String? vendorId;
  final double size;

  const VendorLogo({super.key, required this.vendorId, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final vendor = vendorFor(vendorId);

    // Vendor tidak diketahui -> logo aplikasi (kubus ungu, lingkaran).
    if (vendor.id == 'other') {
      return ClipOval(
        child: Image.asset(
          'assets/icons/appicon.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    }

    // Logo satu warna: pakai warna brand (atau warna teks tema untuk OpenAI/xAI).
    final tint = vendor.themeText ? t.text : vendor.tint;
    return SizedBox(
      width: size,
      height: size,
      child: SvgPicture.asset(
        'assets/brands/${vendor.id}.svg',
        width: size,
        height: size,
        fit: BoxFit.contain,
        colorFilter: tint != null
            ? ColorFilter.mode(tint, BlendMode.srcIn)
            : null,
      ),
    );
  }
}
