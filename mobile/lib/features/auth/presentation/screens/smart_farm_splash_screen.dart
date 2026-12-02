import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';

/// Animasi Pembuka Smart Farm & GIS Pertanian (60fps CustomPainter)
/// Tampil bersih, halus, dan rapi sebelum masuk ke layar Login / Beranda.
class SmartFarmSplashScreen extends StatefulWidget {
  final VoidCallback onFinished;

  const SmartFarmSplashScreen({
    super.key,
    required this.onFinished,
  });

  @override
  State<SmartFarmSplashScreen> createState() => _SmartFarmSplashScreenState();
}

class _SmartFarmSplashScreenState extends State<SmartFarmSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _mainCtrl;
  late final AnimationController _pulseCtrl;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _mainCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    _mainCtrl.forward().whenComplete(() {
      Future.delayed(const Duration(milliseconds: 450), _finish);
    });
  }

  void _finish() {
    if (_completed || !mounted) return;
    _completed = true;
    widget.onFinished();
  }

  @override
  void dispose() {
    _mainCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFFF8FAFC),
              Color(0xFFECFDF5),
              Color(0xFFD1FAE5),
            ],
          ),
        ),
        child: SafeArea(
          child: Stack(
            children: [
              // Tombol Lewati halus di pojok kanan atas
              Positioned(
                top: 12,
                right: 16,
                child: TextButton(
                  onPressed: _finish,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primaryDark,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: const Text(
                    'Lewati',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),

              // Konten utama animasi Smart Farm
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 240,
                      height: 240,
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_mainCtrl, _pulseCtrl]),
                        builder: (context, _) {
                          return CustomPaint(
                            painter: _SmartFarmPainter(
                              progress: _mainCtrl.value,
                              pulse: _pulseCtrl.value,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 18),
                    AnimatedBuilder(
                      animation: _mainCtrl,
                      builder: (context, _) {
                        final textT = Curves.easeOutCubic.transform(
                          ((_mainCtrl.value - 0.35) / 0.45).clamp(0.0, 1.0),
                        );
                        return Opacity(
                          opacity: textT,
                          child: Transform.translate(
                            offset: Offset(0, 14 * (1 - textT)),
                            child: Column(
                              children: [
                                const Text(
                                  'SGP LEMBEYAN',
                                  style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.4,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.85),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: AppColors.primaryBorder),
                                  ),
                                  child: const Text(
                                    'Smart Farm & GIS Pertanian Terpadu',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0F766E),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),

              // Footer halus BPP Kecamatan Lembeyan
              Positioned(
                bottom: 24,
                left: 0,
                right: 0,
                child: Column(
                  children: [
                    SizedBox(
                      width: 120,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: AnimatedBuilder(
                          animation: _mainCtrl,
                          builder: (_, __) => LinearProgressIndicator(
                            value: _mainCtrl.value,
                            minHeight: 3,
                            backgroundColor: AppColors.primaryBorder,
                            valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primaryDark),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'BPP Kecamatan Lembeyan · Kab. Magetan',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmartFarmPainter extends CustomPainter {
  final double progress;
  final double pulse;

  _SmartFarmPainter({required this.progress, required this.pulse});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final radius = size.width * 0.42;

    // 1. Latar lingkaran putih bersih dengan bayangan lembut
    final bgPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final shadowPaint = Paint()
      ..color = AppColors.primaryDark.withOpacity(0.10)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);
    canvas.drawCircle(Offset(cx, cy + 6), radius, shadowPaint);
    canvas.drawCircle(Offset(cx, cy), radius, bgPaint);

    // 2. Cincin radar GPS / Smart Farm berdenyut halus
    final ringT = Curves.easeOut.transform((progress / 0.6).clamp(0.0, 1.0));
    final pulseRadius = radius + 6 + (pulse * 18);
    final pulseOpacity = (1.0 - pulse) * 0.35 * ringT;
    if (pulseOpacity > 0) {
      canvas.drawCircle(
        Offset(cx, cy),
        pulseRadius,
        Paint()
          ..color = AppColors.primaryLight.withOpacity(pulseOpacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }

    // Clip dalam lingkaran emblem
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: radius - 2)));

    // 3. Langit lembut + Matahari terbit keemasan
    final sunT = Curves.easeOutBack.transform((progress / 0.55).clamp(0.0, 1.0));
    final sunY = cy + 16 - (54 * sunT);
    final sunCenter = Offset(cx + 34, sunY);
    canvas.drawCircle(
      sunCenter,
      20,
      Paint()..color = const Color(0xFFFDE68A).withOpacity(0.55 * sunT),
    );
    canvas.drawCircle(
      sunCenter,
      13,
      Paint()..color = const Color(0xFFF59E0B).withOpacity(0.95 * sunT),
    );

    // 4. Bukit sawah terasering naik perlahan
    final hillT = Curves.easeOutCubic.transform((progress / 0.50).clamp(0.0, 1.0));
    final hillOffset = 50 * (1 - hillT);

    // Bukit belakang (Teal lembut)
    final backHill = Path()
      ..moveTo(cx - radius, cy + radius)
      ..lineTo(cx - radius, cy + 18 + hillOffset)
      ..quadraticBezierTo(cx - 10, cy - 2 + hillOffset, cx + radius, cy + 24 + hillOffset)
      ..lineTo(cx + radius, cy + radius)
      ..close();
    canvas.drawPath(backHill, Paint()..color = const Color(0xFF0F766E).withOpacity(0.22));

    // Bukit depan (Emerald)
    final frontHill = Path()
      ..moveTo(cx - radius, cy + radius)
      ..lineTo(cx - radius, cy + 32 + hillOffset)
      ..quadraticBezierTo(cx + 8, cy + 14 + hillOffset, cx + radius, cy + 34 + hillOffset)
      ..lineTo(cx + radius, cy + radius)
      ..close();
    canvas.drawPath(frontHill, Paint()..color = AppColors.primaryDark);

    // Garis kontur terasering putih tipis
    final contourPaint = Paint()
      ..color = Colors.white.withOpacity(0.28 * hillT)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final contour = Path()
      ..moveTo(cx - radius, cy + 50 + hillOffset)
      ..quadraticBezierTo(cx, cy + 34 + hillOffset, cx + radius, cy + 52 + hillOffset);
    canvas.drawPath(contour, contourPaint);

    // 5. Tunas Padi / Tanaman tumbuh & membuka daun
    final growT = Curves.easeOutCubic.transform(((progress - 0.22) / 0.55).clamp(0.0, 1.0));
    if (growT > 0) {
      final stemBase = Offset(cx, cy + 28);
      final stemTop = Offset(cx, cy + 28 - (64 * growT));

      final stemPaint = Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(stemBase, stemTop, stemPaint);

      // Daun kiri & kanan membuka setelah batang tumbuh
      final leafT = Curves.easeOutBack.transform(((progress - 0.38) / 0.45).clamp(0.0, 1.0));
      if (leafT > 0) {
        final leafBase = Offset(cx, cy + 28 - (44 * growT));
        final leftLeaf = Path()
          ..moveTo(leafBase.dx, leafBase.dy)
          ..quadraticBezierTo(
            leafBase.dx - 28 * leafT,
            leafBase.dy - 24 * leafT,
            leafBase.dx - 34 * leafT,
            leafBase.dy - 4 * leafT,
          )
          ..quadraticBezierTo(
            leafBase.dx - 16 * leafT,
            leafBase.dy + 4 * leafT,
            leafBase.dx,
            leafBase.dy,
          );
        canvas.drawPath(leftLeaf, Paint()..color = AppColors.primaryLight);

        final rightLeaf = Path()
          ..moveTo(leafBase.dx, leafBase.dy - 6)
          ..quadraticBezierTo(
            leafBase.dx + 28 * leafT,
            leafBase.dy - 30 * leafT,
            leafBase.dx + 34 * leafT,
            leafBase.dy - 8 * leafT,
          )
          ..quadraticBezierTo(
            leafBase.dx + 16 * leafT,
            leafBase.dy,
            leafBase.dx,
            leafBase.dy - 6,
          );
        canvas.drawPath(rightLeaf, Paint()..color = AppColors.primary);
      }
    }

    canvas.restore();

    // 6. Cincin luar + Titik Satelit Smart-Farm mengorbit halus
    canvas.drawCircle(
      Offset(cx, cy),
      radius,
      Paint()
        ..color = AppColors.primaryBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    final angle = (-math.pi / 2) + (pulse * 2 * math.pi);
    final satPos = Offset(
      cx + radius * math.cos(angle),
      cy + radius * math.sin(angle),
    );
    canvas.drawCircle(satPos, 5.5, Paint()..color = Colors.white);
    canvas.drawCircle(satPos, 3.8, Paint()..color = const Color(0xFFF59E0B));
  }

  @override
  bool shouldRepaint(covariant _SmartFarmPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.pulse != pulse;
  }
}
