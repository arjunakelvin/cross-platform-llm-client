import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/dashboard_config_service.dart';

/// Halaman portofolio bergaya cyberpunk-neon.
///
/// Nama & statistik skill tetap; teks, foto, dan link media sosial diatur
/// dari dashboard admin (worker) lewat DashboardConfigService.
class PortfolioView extends StatelessWidget {
  const PortfolioView({super.key});

  static const _cyan = Color(0xFF00E5FF);
  static const _magenta = Color(0xFFFF41C8);
  static const _green = Color(0xFF00FF9C);
  static const _bg = Color(0xFF04070E);
  static const _panel = Color(0xFF0A1220);

  // Statistik skill — nilai tetap sesuai permintaan.
  static const _skills = <(String, int, Color)>[
    ('HTML', 89, _cyan),
    ('CSS', 89, _magenta),
    ('JavaScript · TypeScript · Dart', 78, _green),
    ('C++', 94, _cyan),
    ('C#', 88, _magenta),
    ('C', 67, _green),
  ];

  static const _socials = <(String, String, String, Color)>[
    ('instagram', 'Instagram', 'assets/icons/social/instagram.svg',
        Color(0xFFE1306C)),
    ('discord', 'Discord', 'assets/icons/social/discord.svg',
        Color(0xFF5865F2)),
    ('whatsapp', 'WhatsApp', 'assets/icons/social/whatsapp.svg',
        Color(0xFF25D366)),
  ];

  Future<void> _openExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Biarkan diam bila browser eksternal tidak tersedia.
    }
  }

  Widget _neonPanel({required Widget child, EdgeInsetsGeometry? padding}) {
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _cyan.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(
            color: _cyan.withValues(alpha: 0.10),
            blurRadius: 24,
            spreadRadius: -6,
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _sectionTitle(String text) => Row(
        children: [
          Text('// ',
              style: const TextStyle(
                  color: _magenta,
                  fontSize: 14,
                  fontWeight: FontWeight.bold)),
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: const TextStyle(
                color: _cyan,
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
          ),
        ],
      );

  Widget _photo(String url) {
    Widget image;
    if (url.startsWith('data:image')) {
      final comma = url.indexOf(',');
      image = comma > 0
          ? Image.memory(
              base64Decode(url.substring(comma + 1)),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _photoFallback(),
            )
          : _photoFallback();
    } else if (url.startsWith('http://') || url.startsWith('https://')) {
      image = Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _photoFallback(),
      );
    } else {
      image = _photoFallback();
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 116,
        height: 140,
        decoration: BoxDecoration(
          color: const Color(0xFF0E2030),
          border: Border.all(color: _magenta, width: 1.5),
          boxShadow: [
            BoxShadow(color: _magenta.withValues(alpha: 0.35), blurRadius: 22),
          ],
        ),
        child: image,
      ),
    );
  }

  Widget _photoFallback() => const Icon(
        Icons.person_outline,
        size: 64,
        color: Color(0xFF3A7389),
      );

  Widget _skillBar(String label, int percent, Color neon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                      color: Color(0xFFCDEDF7), fontSize: 13),
                ),
              ),
              Text(
                '$percent%',
                style: TextStyle(
                    color: neon, fontWeight: FontWeight.w800, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: percent / 100),
              duration: const Duration(milliseconds: 900),
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 10,
                backgroundColor: const Color(0xFF123047),
                valueColor: AlwaysStoppedAnimation<Color>(neon),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _socialButton(
    String label,
    String asset,
    Color color,
    String url,
  ) {
    return Expanded(
      child: InkWell(
        onTap: () => _openExternal(url),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF071522),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.55)),
            boxShadow: [
              BoxShadow(color: color.withValues(alpha: 0.15), blurRadius: 14),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SvgPicture.asset(
                asset,
                width: 18,
                height: 18,
                colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = Get.isRegistered<DashboardConfigService>()
        ? Get.find<DashboardConfigService>()
        : null;
    final socials = <String, String>{
      if (config != null) ...config.socials,
    };
    final availableSocials = _socials
        .where((s) => (socials[s.$1] ?? '').trim().isNotEmpty)
        .toList();

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: _cyan),
          onPressed: () => Get.back(),
        ),
        title: const Text(
          'PORTFOLIO // NEON',
          style: TextStyle(
            color: _cyan,
            fontSize: 15,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.5,
          ),
        ),
      ),
      body: Stack(
        children: [
          // Grid cyberpunk tipis di latar belakang.
          IgnorePointer(
            child: CustomPaint(painter: _NeonGridPainter(), child: Container()),
          ),
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
            child: Obx(() {
              final name = config?.portfolioName.value ??
                  'Arjuna Kelvin Pratama';
              final tagline = config?.portfolioTagline.value ?? '';
              final about = config?.portfolioAbout.value ?? '';
              final photo = config?.portfolioPhotoUrl.value ?? '';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _neonPanel(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        _photo(photo),
                        const SizedBox(height: 16),
                        Text(
                          name.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFE9FFFF),
                            letterSpacing: 0.6,
                            shadows: [
                              Shadow(color: _cyan, blurRadius: 20),
                              Shadow(
                                  color: _magenta,
                                  offset: Offset(3, 3),
                                  blurRadius: 12),
                            ],
                          ),
                        ),
                        if (tagline.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            tagline,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: _magenta, fontSize: 13.5),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: _cyan.withValues(alpha: 0.6)),
                          ),
                          child: const Text(
                            'CREATIVE DEVELOPER',
                            style: TextStyle(
                                color: _cyan,
                                fontSize: 10,
                                letterSpacing: 2.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (availableSocials.isNotEmpty) ...[
                    _neonPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _sectionTitle('Find me'),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              for (final s in availableSocials) ...[
                                _socialButton(s.$2, s.$3, s.$4,
                                    socials[s.$1]!),
                                if (s != availableSocials.last)
                                  const SizedBox(width: 8),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (about.isNotEmpty) ...[
                    _neonPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _sectionTitle('About'),
                          const SizedBox(height: 10),
                          Text(
                            about,
                            style: const TextStyle(
                                color: Color(0xFFCDEDF7),
                                fontSize: 13.5,
                                height: 1.6),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  _neonPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _sectionTitle('Skill stats'),
                        const SizedBox(height: 16),
                        for (final skill in _skills)
                          _skillBar(skill.$1, skill.$2, skill.$3),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Center(
                    child: Text(
                      'Teks, foto & link diatur dari dashboard admin',
                      style: TextStyle(color: Color(0xFF547588), fontSize: 11),
                    ),
                  ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _NeonGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF00E5FF).withValues(alpha: 0.055)
      ..strokeWidth = 1;
    const step = 38.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    final glow = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0x2200E5FF),
          Color(0x00000000),
        ],
      ).createShader(Rect.fromCircle(
        center: Offset(size.width / 2, 90),
        radius: size.width * 0.8,
      ));
    canvas.drawRect(Offset.zero & size, glow);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
