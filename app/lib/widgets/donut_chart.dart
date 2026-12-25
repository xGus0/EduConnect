import 'dart:math' as math;
import 'package:flutter/material.dart';

class DonutSegment {
  final String label;
  final double value;
  final Color color;

  const DonutSegment({
    required this.label,
    required this.value,
    required this.color,
  });
}

class DonutChart extends StatelessWidget {
  final double? percentage;
  final List<DonutSegment>? segments;
  final double size;
  final double strokeWidth;
  final Color? color;
  final Color? backgroundColor;
  final String? centerLabel;
  final String? centerSubLabel;

  const DonutChart({
    super.key,
    this.percentage,
    this.segments,
    this.size = 160,
    this.strokeWidth = 16,
    this.color,
    this.backgroundColor,
    this.centerLabel,
    this.centerSubLabel,
  }) : assert(percentage != null || segments != null,
            'Informe percentage ou segments para DonutChart.');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primaryColor = color ?? scheme.primary;
    final bg = backgroundColor ??
        scheme.surfaceContainerHighest.withValues(alpha: 0.5);

    final resolvedSegments = segments ??
        [
          DonutSegment(
            label: 'Concluído',
            value: percentage ?? 0.0,
            color: primaryColor,
          ),
        ];

    final total = resolvedSegments.fold<double>(0, (sum, s) => sum + s.value);
    final displayedPct = percentage != null
        ? '${(percentage! * 100).round()}%'
        : (total > 0
            ? '${((resolvedSegments.first.value / total) * 100).round()}%'
            : '0%');

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: Size(size, size),
                painter: _DonutMultiPainter(
                  segments: resolvedSegments,
                  total: percentage != null ? 1.0 : (total > 0 ? total : 1.0),
                  strokeWidth: strokeWidth,
                  backgroundColor: bg,
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    centerLabel ?? displayedPct,
                    style: TextStyle(
                      fontSize: size * 0.18,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                      height: 1.1,
                    ),
                  ),
                  if (centerSubLabel != null)
                    Text(
                      centerSubLabel!,
                      style: TextStyle(
                        fontSize: size * 0.075,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (segments != null && segments!.length > 1) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: segments!.map((seg) {
              final pct = total > 0
                  ? ((seg.value / total) * 100).toStringAsFixed(0)
                  : '0';
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: seg.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${seg.label} ($pct%)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

class _DonutMultiPainter extends CustomPainter {
  final List<DonutSegment> segments;
  final double total;
  final double strokeWidth;
  final Color backgroundColor;

  _DonutMultiPainter({
    required this.segments,
    required this.total,
    required this.strokeWidth,
    required this.backgroundColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final bgPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = backgroundColor
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, bgPaint);

    if (total <= 0) return;

    double startAngle = -math.pi / 2;
    final nonZeroCount = segments.where((s) => s.value > 0).length;

    for (final seg in segments) {
      if (seg.value <= 0) continue;
      final sweep = (seg.value / total) * 2 * math.pi;

      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = seg.color
        ..strokeCap = StrokeCap.round;

      final gap = nonZeroCount > 1 ? 0.03 : 0.0;
      final adjustedSweep = math.max(0.01, sweep - gap);

      canvas.drawArc(rect, startAngle + (gap / 2), adjustedSweep, false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutMultiPainter oldDelegate) {
    return oldDelegate.segments != segments ||
        oldDelegate.total != total ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.backgroundColor != backgroundColor;
  }
}

/// Gráfico de Frequência em Meio Círculo (Arco de 180° com porcentagem dentro).
/// Ocupa apenas a metade superior de um círculo, liberando espaço vertical essencial.
class SemiDonutChart extends StatelessWidget {
  final double percentage;
  final double size;
  final double strokeWidth;
  final Color? color;
  final Color? backgroundColor;
  final String? centerLabel;
  final String? centerSubLabel;

  const SemiDonutChart({
    super.key,
    required this.percentage,
    this.size = 140,
    this.strokeWidth = 12,
    this.color,
    this.backgroundColor,
    this.centerLabel,
    this.centerSubLabel,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primaryColor = color ?? scheme.tertiary;
    final bg = backgroundColor ??
        scheme.surfaceContainerHighest.withValues(alpha: 0.5);

    final height = (size / 2) + strokeWidth;
    final pctText = centerLabel ?? '${(percentage * 100).round()}%';

    return SizedBox(
      width: size,
      height: height + 16,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          CustomPaint(
            size: Size(size, size / 2),
            painter: _SemiDonutPainter(
              percentage: percentage.clamp(0.0, 1.0),
              strokeWidth: strokeWidth,
              color: primaryColor,
              backgroundColor: bg,
            ),
          ),
          Positioned(
            bottom: 4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  pctText,
                  style: TextStyle(
                    fontSize: size * 0.22,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                    letterSpacing: -0.5,
                    height: 1.0,
                  ),
                ),
                if (centerSubLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      centerSubLabel!,
                      style: TextStyle(
                        fontSize: size * 0.08,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SemiDonutPainter extends CustomPainter {
  final double percentage;
  final double strokeWidth;
  final Color color;
  final Color backgroundColor;

  _SemiDonutPainter({
    required this.percentage,
    required this.strokeWidth,
    required this.color,
    required this.backgroundColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height);
    final radius = (size.width - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final bgPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = backgroundColor
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, math.pi, math.pi, false, bgPaint);

    if (percentage <= 0) return;

    final progressPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = color
      ..strokeCap = StrokeCap.round;

    final sweep = percentage * math.pi;
    canvas.drawArc(rect, math.pi, sweep, false, progressPaint);
  }

  @override
  bool shouldRepaint(covariant _SemiDonutPainter oldDelegate) {
    return oldDelegate.percentage != percentage ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.color != color ||
        oldDelegate.backgroundColor != backgroundColor;
  }
}

/// Indicador de Frequência em Formato Quadrado/Squircle.
/// Traça o progresso perimétrico ao longo de um retângulo arredondado (squircle),
/// com percentual central e rótulo de apoio.
class SquareGaugeChart extends StatelessWidget {
  final double percentage;
  final double size;
  final double strokeWidth;
  final double cornerRadius;
  final Color? color;
  final Color? backgroundColor;
  final String? centerLabel;
  final String? centerSubLabel;

  const SquareGaugeChart({
    super.key,
    required this.percentage,
    this.size = 88,
    this.strokeWidth = 7,
    this.cornerRadius = 18,
    this.color,
    this.backgroundColor,
    this.centerLabel,
    this.centerSubLabel,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primaryColor = color ?? scheme.tertiary;
    final bg = backgroundColor ??
        scheme.surfaceContainerHighest.withValues(alpha: 0.35);

    final pctText = centerLabel ?? '${(percentage * 100).round()}%';

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _SquareGaugePainter(
              percentage: percentage.clamp(0.0, 1.0),
              strokeWidth: strokeWidth,
              cornerRadius: cornerRadius,
              color: primaryColor,
              backgroundColor: bg,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                pctText,
                style: TextStyle(
                  fontSize: size * 0.22,
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                  letterSpacing: -0.6,
                  height: 1.0,
                ),
              ),
              if (centerSubLabel != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    centerSubLabel!,
                    style: TextStyle(
                      fontSize: size * 0.095,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SquareGaugePainter extends CustomPainter {
  final double percentage;
  final double strokeWidth;
  final double cornerRadius;
  final Color color;
  final Color backgroundColor;

  _SquareGaugePainter({
    required this.percentage,
    required this.strokeWidth,
    required this.cornerRadius,
    required this.color,
    required this.backgroundColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final half = strokeWidth / 2;
    final rect = Rect.fromLTWH(
      half,
      half,
      size.width - strokeWidth,
      size.height - strokeWidth,
    );
    final clampedRadius = cornerRadius.clamp(0.0, (size.width - strokeWidth) / 2);

    final bgPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = backgroundColor
      ..strokeCap = StrokeCap.round;

    final progressPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = color
      ..strokeCap = StrokeCap.round;

    final squirclePath = _buildClockwiseSquircle(rect, clampedRadius);
    canvas.drawPath(squirclePath, bgPaint);

    if (percentage <= 0.0) return;

    final metrics = squirclePath.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final totalLength = metric.length;
    final targetLength = totalLength * percentage.clamp(0.0, 1.0);
    final progressPath = metric.extractPath(0.0, targetLength);

    canvas.drawPath(progressPath, progressPaint);
  }

  Path _buildClockwiseSquircle(Rect rect, double r) {
    final path = Path();
    final cx = (rect.left + rect.right) / 2;
    final top = rect.top;
    final right = rect.right;
    final bottom = rect.bottom;
    final left = rect.left;

    path.moveTo(cx, top);
    path.lineTo(right - r, top);
    path.arcToPoint(Offset(right, top + r), radius: Radius.circular(r));
    path.lineTo(right, bottom - r);
    path.arcToPoint(Offset(right - r, bottom), radius: Radius.circular(r));
    path.lineTo(left + r, bottom);
    path.arcToPoint(Offset(left, bottom - r), radius: Radius.circular(r));
    path.lineTo(left, top + r);
    path.arcToPoint(Offset(left + r, top), radius: Radius.circular(r));
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(covariant _SquareGaugePainter oldDelegate) {
    return oldDelegate.percentage != percentage ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.cornerRadius != cornerRadius ||
        oldDelegate.color != color ||
        oldDelegate.backgroundColor != backgroundColor;
  }
}

