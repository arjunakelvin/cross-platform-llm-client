// Animasi promosi "sale" untuk aplikasi (UI user saja, bukan dashboard).
//
// Tiga efek:
// 1. [SaleNavBadge]  — badge kuning keemasan (ikon jam + tulisan SALE) yang
//    melayang di atas logo tombol nav Subscribe. Muncul hanya saat Limited
//    Sale sedang aktif.
// 2. [ShimmerSweep]  — sapuan cahaya diagonal di header kartu Limited Sale.
// 3. [SuperSaleFireworks] — kembang api berjalan di belakang kartu Super Sale
//    (biru, "Super Sale" = Limited Sale dengan nama event mengandung "super").

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Palet biru untuk kartu Super Sale (kartu tetap TERANG; hanya aksen &
/// header yang biru).
const Color saleBlue = Color(0xFF60A5FA);
const Color saleBlueDeep = Color(0xFF3B82F6);
const Color saleBlueOnBlue = Color(0xFF2563EB); // teks/harga di atas tint biru
const Color saleBlueFill = Color(0x1F3B82F6);   // tint biru transparan

/// Badge "SALE" kuning keemasan dengan ikon jam — melayang di atas logo
/// tombol nav Subscribe. Berdenyut halus supaya menarik perhatian.
///
/// Badge ini tidak pernah di-render kalau tidak ada Limited Sale aktif;
/// visibilitasnya dikendalikan dari pemanggil (tombol nav).
class SaleNavBadge extends StatefulWidget {
  const SaleNavBadge({super.key});

  @override
  State<SaleNavBadge> createState() => _SaleNavBadgeState();
}

class _SaleNavBadgeState extends State<SaleNavBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pulse = Tween<double>(begin: 1.0, end: 1.18).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    final glow = Tween<double>(begin: 0.45, end: 0.9).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Transform.scale(
          scale: pulse.value,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2.4),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFFE88A), Color(0xFFF3B61F)],
              ),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: const Color(0xFF8A6D1F).withValues(alpha: 0.85),
                width: 0.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFF3B61F).withValues(alpha: glow.value),
                  blurRadius: 10,
                  spreadRadius: 0.6,
                ),
              ],
            ),
            child: child,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.access_time_rounded,
                size: 10, color: Color(0xFF3A2A00)),
            const SizedBox(width: 2.5),
            Text(
              'SALE',
              style: GoogleFonts.inter(
                fontSize: 8.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
                height: 1.0,
                color: const Color(0xFF3A2A00),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sapuan cahaya diagonal yang berulang di atas [child] (dipakai header
/// emas kartu Limited Sale). [radius] menyamakan lekuk dengan kartu.
class ShimmerSweep extends StatefulWidget {
  const ShimmerSweep({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
    this.period = const Duration(milliseconds: 2400),
  });

  final Widget child;
  final BorderRadius borderRadius;
  final Duration period;

  @override
  State<ShimmerSweep> createState() => _ShimmerSweepState();
}

class _ShimmerSweepState extends State<ShimmerSweep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.period)
      ..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: Stack(
        children: [
          widget.child,
          // Sapuan cahaya — di-fill mengikuti lebar kartu; bekerja di dalam
          // Column tak terbatas (header tidak punya tinggi dari constraint).
          Positioned.fill(
            child: LayoutBuilder(builder: (context, constraints) {
              final width = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 240.0;
              final slide = Tween<double>(begin: -0.45, end: 1.45).animate(
                CurvedAnimation(
                    parent: _controller, curve: Curves.easeInOutCubic),
              );
              return AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => IgnorePointer(
                  child: Transform.translate(
                    offset: Offset(slide.value * width, 0),
                    child: Transform(
                      transform: Matrix4.skewX(-0.35),
                      child: Container(
                        width: 46,
                        height: double.infinity,
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(0x00FFFFFF),
                              Color(0xBFFFFFFF),
                              Color(0x00FFFFFF),
                            ],
                            stops: [0.0, 0.5, 1.0],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

/// Kembang api berjalan di belakang kartu Super Sale.
///
/// Render-nya murah: roket kecil dari bawah yang meledak jadi percikan
/// terang. Warna dipilih supaya kontras di atas gradien navy.
class SuperSaleFireworks extends StatefulWidget {
  const SuperSaleFireworks({super.key});

  @override
  State<SuperSaleFireworks> createState() => _SuperSaleFireworksState();
}

class _Rocket {
  _Rocket(this.x, this.targetY, this.speed, this.color);
  double x;
  double y = 0;
  double targetY;
  double speed;
  Color color;
}

class _Spark {
  _Spark({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.color,
    required this.maxLife,
    required this.phase,
  }) : life = 0;

  double x;
  double y;
  double vx;
  double vy;
  final Color color;
  final double maxLife;
  final double phase;
  double life;

  double get t => (life / maxLife).clamp(0.0, 1.0);
}

class _SuperSaleFireworksState extends State<SuperSaleFireworks>
    with SingleTickerProviderStateMixin {
  // Warna jenuh yang terbaca di atas kartu terang (tint biru muda) —
  // putih/magenta muda terlalu pudar di latar terang.
  static const _palette = <Color>[
    Color(0xFFF97316), // oranye
    Color(0xFFEF4444), // merah
    Color(0xFFDB2777), // pink tua
    Color(0xFF7C3AED), // ungu
    Color(0xFF0EA5E9), // cyan
    Color(0xFFEAB308), // amber
  ];

  late final AnimationController _controller;
  final math.Random _rng = math.Random();
  final List<_Rocket> _rockets = [];
  final List<_Spark> _sparks = [];
  DateTime _last = DateTime.now();
  double _launchIn = 0.15;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat();
    _controller.addListener(_tick);
  }

  @override
  void dispose() {
    _controller.removeListener(_tick);
    _controller.dispose();
    super.dispose();
  }

  void _tick() {
    final now = DateTime.now();
    var dt = now.difference(_last).inMicroseconds / 1e6;
    _last = now;
    if (dt > 0.05) dt = 0.05;
    if (_size.isEmpty) return;
    _advance(dt);
    if (mounted) setState(() {});
  }

  void _advance(double dt) {
    // ── Roket ──
    _launchIn -= dt;
    if (_launchIn <= 0 && _rockets.length < 4 && _size.width > 0) {
      _launchIn = 0.35 + _rng.nextDouble() * 0.55;
      _rockets.add(_Rocket(
        24 + _rng.nextDouble() * (_size.width - 48),
        _size.height * (0.10 + _rng.nextDouble() * 0.45),
        _size.height / (0.85 + _rng.nextDouble() * 0.45),
        _palette[_rng.nextInt(_palette.length)],
      ));
    }
    final deadRockets = <_Rocket>[];
    for (final rocket in _rockets) {
      rocket.y -= rocket.speed * dt;
      if (rocket.y <= rocket.targetY) deadRockets.add(rocket);
    }
    for (final rocket in deadRockets) {
      _rockets.remove(rocket);
      _burst(rocket.x, rocket.targetY, rocket.color);
    }

    // ── Percikan ──
    final deadSparks = <_Spark>[];
    for (final spark in _sparks) {
      spark.life += dt;
      if (spark.life >= spark.maxLife) {
        deadSparks.add(spark);
        continue;
      }
      spark.vy += 88 * dt; // gravitasi
      final drag = math.exp(-1.6 * dt);
      spark.vx *= drag;
      spark.vy *= drag;
      spark.x += spark.vx * dt;
      spark.y += spark.vy * dt;
    }
    _sparks.removeWhere(deadSparks.contains);
  }

  void _burst(double x, double y, Color accent) {
    final count = 26 + _rng.nextInt(16);
    for (var i = 0; i < count; i++) {
      if (_sparks.length > 220) break;
      final angle = _rng.nextDouble() * math.pi * 2;
      final speed = 34 + _rng.nextDouble() * 128;
      _sparks.add(_Spark(
        x: x,
        y: y,
        vx: math.cos(angle) * speed,
        vy: math.sin(angle) * speed,
        color: i % 7 == 0 ? accent : _palette[_rng.nextInt(_palette.length)],
        maxLife: 0.9 + _rng.nextDouble() * 0.8,
        phase: _rng.nextDouble() * math.pi * 2,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        return CustomPaint(
          painter: _FireworksPainter(_rockets, _sparks),
        );
      },
    );
  }
}

class _FireworksPainter extends CustomPainter {
  _FireworksPainter(this.rockets, this.sparks);

  final List<_Rocket> rockets;
  final List<_Spark> sparks;

  @override
  void paint(Canvas canvas, Size size) {
    final time = DateTime.now().millisecondsSinceEpoch / 1000.0;

    // Ekor roket: garis pendek searah gerak + kepala bercahaya.
    for (final rocket in rockets) {
      final tail = Paint()
        ..color = rocket.color.withValues(alpha: 0.55)
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(rocket.x, rocket.y + 16),
        Offset(rocket.x, rocket.y),
        tail,
      );
      canvas.drawCircle(
        Offset(rocket.x, rocket.y),
        2.6,
        Paint()
          ..color = rocket.color
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
      );
    }

    // Percikan: melingkar + kedip (sin) + sedikit garis bintang silang.
    for (final spark in sparks) {
      final t = spark.t;
      final twinkle = 0.62 + 0.38 * math.sin(time * 16 + spark.phase);
      final alpha = math.pow(1 - t, 1.5).toDouble() * twinkle;
      if (alpha <= 0.02) continue;
      final radius = 1.8 + (1 - t) * 1.5;
      final paint = Paint()..color = spark.color.withValues(alpha: alpha);
      final pos = Offset(spark.x, spark.y);
      canvas.drawCircle(pos, radius, paint);
      // Kilau bintang sesekali.
      if (((spark.phase * 10).floor() + (time * 3).floor()) % 4 == 0) {
        final flare = Paint()
          ..color = spark.color.withValues(alpha: alpha * 0.85)
          ..strokeWidth = 0.9
          ..strokeCap = StrokeCap.round;
        final arm = radius * 2.4;
        canvas.drawLine(pos - Offset(arm, 0), pos + Offset(arm, 0), flare);
        canvas.drawLine(pos - Offset(0, arm), pos + Offset(0, arm), flare);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FireworksPainter oldDelegate) => true;
}
