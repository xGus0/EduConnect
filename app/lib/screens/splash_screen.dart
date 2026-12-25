import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../services/app_auth.dart';
import '../theme/app_colors.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    this.duration = const Duration(milliseconds: 2500),
  });

  final Duration duration;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late AnimationController _fadeController;
  late AnimationController _meshController;
  late Animation<double> _fadeAnimation;
  Timer? _navigationTimer;

  @override
  void initState() {
    super.initState();

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );
    _fadeController.forward();

    _meshController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();

    _navigationTimer = Timer(widget.duration, () {
      if (mounted) {
        if (AppAuth.isSignedIn) {
          context.go('/home');
        } else {
          context.go('/login');
        }
      }
    });
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _fadeController.dispose();
    _meshController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      body: Stack(
        children: [
          // Animated gradient mesh background
          AnimatedBuilder(
            animation: _meshController,
            builder: (context, child) {
              return CustomPaint(
                painter: _GradientMeshPainter(
                  progress: _meshController.value,
                ),
                size: MediaQuery.of(context).size,
              );
            },
          ),
          // Logo and text
          Center(
            child: FadeTransition(
              opacity: _fadeAnimation,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Image.asset(
                  'assets/logo_secondary.png',
                  width: 380,
                  height: 380,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  semanticLabel: 'EduConnect — Aprender, Conectar, Evoluir',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GradientMeshPainter extends CustomPainter {
  final double progress;

  _GradientMeshPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;

    // Animated gradient blobs
    final blob1Center = Offset(
      size.width * (0.2 + 0.3 * sin(progress * 2 * pi)),
      size.height * (0.3 + 0.2 * cos(progress * 2 * pi)),
    );
    final blob2Center = Offset(
      size.width * (0.8 + 0.2 * cos(progress * 2 * pi + 1)),
      size.height * (0.7 + 0.15 * sin(progress * 2 * pi + 2)),
    );
    final blob3Center = Offset(
      size.width * (0.5 + 0.25 * sin(progress * 2 * pi + 3)),
      size.height * (0.5 + 0.25 * cos(progress * 2 * pi + 1)),
    );

    paint.shader = RadialGradient(
      colors: [
        AppColors.purple.withValues(alpha: 0.3),
        Colors.transparent,
      ],
    ).createShader(Rect.fromCircle(center: blob1Center, radius: 200));
    canvas.drawCircle(blob1Center, 200, paint);

    paint.shader = RadialGradient(
      colors: [
        AppColors.cyan.withValues(alpha: 0.2),
        Colors.transparent,
      ],
    ).createShader(Rect.fromCircle(center: blob2Center, radius: 180));
    canvas.drawCircle(blob2Center, 180, paint);

    paint.shader = RadialGradient(
      colors: [
        AppColors.mint.withValues(alpha: 0.15),
        Colors.transparent,
      ],
    ).createShader(Rect.fromCircle(center: blob3Center, radius: 160));
    canvas.drawCircle(blob3Center, 160, paint);
  }

  @override
  bool shouldRepaint(covariant _GradientMeshPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
