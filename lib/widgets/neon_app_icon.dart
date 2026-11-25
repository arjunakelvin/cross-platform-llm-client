import 'package:flutter/material.dart';

/// Logo aplikasi dengan bingkai & cahaya neon (cyan + magenta) — sama seperti
/// badge logo di halaman portofolio. Dipakai di layar utama, Pengaturan, dan
/// fallback vendor yang tidak dikenal.
class NeonAppIcon extends StatelessWidget {
  final double size;
  final double radius;
  final bool circular;

  const NeonAppIcon({
    super.key,
    this.size = 44,
    this.radius = 12,
    this.circular = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF071522),
        shape: circular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circular ? null : BorderRadius.circular(radius),
        border: Border.all(color: const Color(0xFF00E5FF), width: 1.2),
        boxShadow: const [
          BoxShadow(color: Color(0x6600E5FF), blurRadius: 16, spreadRadius: -2),
          BoxShadow(color: Color(0x55FF41C8), blurRadius: 9, spreadRadius: -3),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        'assets/icons/appicon.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const Icon(
          Icons.auto_awesome,
          color: Color(0xFFFF41C8),
        ),
      ),
    );
  }
}
