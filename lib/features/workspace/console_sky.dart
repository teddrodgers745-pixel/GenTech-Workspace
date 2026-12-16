// Copyright (c) 2026 Minkail. All rights reserved.
import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Draw at device resolution. All coordinates are relative to the upper right,
/// independent of how many lines the greeting occupies.
class ConsoleSky extends CustomPainter {
  const ConsoleSky();

  @override
  void paint(Canvas canvas, Size size) {
    final width = math.min(size.width, 420.0);
    final height = math.min(size.height, width * .47);
    if (width <= 0 || height <= 0) return;
    canvas.save();
    canvas.translate(size.width - width, 0);
    canvas.scale(width / 360, height / 166);
    final random = math.Random(719);
    final ink = Paint();
    const copper = Color(0xffed8848);
    const gold = Color(0xffffd6a1);
    void glow(Offset center, double radius, Color color) {
      final bounds = Rect.fromCircle(center: center, radius: radius);
      canvas.drawCircle(
          center,
          radius,
          Paint()
            ..shader = RadialGradient(
              colors: [color, color.withAlpha(0)],
            ).createShader(bounds));
    }

    glow(const Offset(278, 70), 70, copper.withAlpha(45));
    final rim = Path()
      ..moveTo(115, 150)
      ..quadraticBezierTo(187, 30, 353, 62);
    final horizon = Paint()
      ..style = PaintingStyle.stroke
      ..shader = const LinearGradient(colors: [
        Color(0x00ed8848),
        Color(0x66ed8848),
        gold,
        Color(0x00ed8848)
      ], stops: [
        0,
        .4,
        .64,
        1
      ]).createShader(const Rect.fromLTWH(115, 0, 238, 166));
    for (final blur in [6.0, 2.0, 0.0]) {
      horizon
        ..strokeWidth = blur + .7
        ..maskFilter =
            blur == 0 ? null : MaskFilter.blur(BlurStyle.normal, blur);
      canvas.drawPath(rim, horizon);
    }
    for (var i = 0; i < 220; i++) {
      final x = random.nextDouble() * 190 + 154;
      final y = random.nextDouble() * 125 + 12;
      canvas.drawCircle(Offset(x, y), random.nextDouble() * .76,
          ink..color = copper.withAlpha(random.nextInt(105)));
    }

    // Two strands with perspective, lit nodes and fine connecting filaments.
    canvas.translate(286, 74);
    canvas.rotate(-.74);
    Offset point(double t, int side) =>
        Offset(174 * (t - .5), side * (13 + 13 * t) * math.cos(8.7 * t - .8));
    double fade(double t) => math.pow(math.sin(math.pi * t), 1.4).toDouble();
    for (var i = 1; i < 35; i++) {
      final t = i / 35;
      canvas.drawLine(
          point(t, 1),
          point(t, -1),
          ink
            ..strokeWidth = .85
            ..color = copper.withValues(alpha: .56 * fade(t)));
    }
    for (final side in [-1, 1]) {
      for (var i = 1; i <= 140; i++) {
        final t = i / 140;
        final pos = point(t, side);
        final light = (1 + side * math.sin(8.7 * t - .8)) / 2;
        final shade = Color.lerp(copper, gold, light)!;
        final alpha = fade(t) * (.38 + .62 * light);
        canvas.drawLine(
            point((i - 1) / 140, side),
            pos,
            ink
              ..strokeCap = StrokeCap.round
              ..strokeWidth = .9 + light
              ..color = shade.withValues(alpha: alpha));
        if (i % 4 == 0) {
          glow(pos, 7, copper.withValues(alpha: alpha * .8));
          canvas.drawCircle(
              pos, 1.3 + light, ink..color = shade.withValues(alpha: alpha));
        }
        canvas.drawCircle(pos + Offset(0, random.nextDouble() * 9 - 4.5),
            random.nextDouble(), ink..color = copper.withValues(alpha: alpha));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ConsoleSky oldDelegate) => false;
}
