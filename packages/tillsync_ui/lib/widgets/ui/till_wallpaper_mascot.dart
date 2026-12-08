import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

enum _MascotAct { walk, eat, drink }

/// Tiny looping character for the launcher wallpaper (walk → eat → drink).
class TillWallpaperMascot extends StatefulWidget {
  const TillWallpaperMascot({super.key, this.size = 112});

  final double size;

  @override
  State<TillWallpaperMascot> createState() => _TillWallpaperMascotState();
}

class _TillWallpaperMascotState extends State<TillWallpaperMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  static const _walkEnd = 0.42;
  static const _eatEnd = 0.72;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: widget.size * 1.35,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final t = _ctrl.value;
            final act = t < _walkEnd
                ? _MascotAct.walk
                : t < _eatEnd
                    ? _MascotAct.eat
                    : _MascotAct.drink;
            final local = switch (act) {
              _MascotAct.walk => t / _walkEnd,
              _MascotAct.eat => (t - _walkEnd) / (_eatEnd - _walkEnd),
              _MascotAct.drink => (t - _eatEnd) / (1 - _eatEnd),
            };
            return CustomPaint(
              painter: _MascotPainter(act: act, local: local),
              size: Size(widget.size * 1.35, widget.size),
            );
          },
        ),
      ),
    );
  }
}

class _MascotPainter extends CustomPainter {
  const _MascotPainter({required this.act, required this.local});

  final _MascotAct act;
  final double local;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height;
    final walkX = act == _MascotAct.walk
        ? math.sin(local * math.pi * 2) * s * 0.12
        : 0.0;
    final bob = act == _MascotAct.walk
        ? (math.sin(local * math.pi * 4).abs() * s * 0.03)
        : (math.sin(local * math.pi * 2).abs() * s * 0.012);

    canvas.save();
    canvas.translate(size.width * 0.55 + walkX, size.height * 0.08 - bob);
    canvas.scale(s / 100);

    _drawShadow(canvas);
    _drawLegs(canvas);
    _drawBody(canvas);
    // Head first, then arms + food/drink so props stay in front of the face.
    _drawHead(canvas);
    _drawArmsAndProp(canvas);

    canvas.restore();
  }

  void _drawShadow(Canvas canvas) {
    canvas.drawOval(
      const Rect.fromLTWH(-18, 88, 36, 8),
      Paint()..color = TsColors.mascotShoe.withValues(alpha: 0.35),
    );
  }

  void _drawLegs(Canvas canvas) {
    final stride = act == _MascotAct.walk
        ? math.sin(local * math.pi * 4) * 10
        : 0.0;
    final legPaint = Paint()
      ..color = TsColors.mascotPants
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    final shoe = Paint()
      ..color = TsColors.mascotShoe
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;

    // Left leg
    canvas.drawLine(const Offset(-6, 58), Offset(-6 - stride, 82), legPaint);
    canvas.drawLine(Offset(-6 - stride, 82), Offset(-10 - stride, 84), shoe);
    // Right leg
    canvas.drawLine(const Offset(6, 58), Offset(6 + stride, 82), legPaint);
    canvas.drawLine(Offset(6 + stride, 82), Offset(10 + stride, 84), shoe);
  }

  void _drawBody(Canvas canvas) {
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-16, 28, 32, 34),
      const Radius.circular(10),
    );
    canvas.drawRRect(body, Paint()..color = TsColors.mascotShirt);
    // Apron / accent sash
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-12, 36, 24, 22),
        const Radius.circular(6),
      ),
      Paint()..color = TsColors.accent,
    );
  }

  void _drawArmsAndProp(Canvas canvas) {
    final arm = Paint()
      ..color = TsColors.mascotSkin
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;

    switch (act) {
      case _MascotAct.walk:
        final swing = math.sin(local * math.pi * 4) * 12;
        canvas.drawLine(const Offset(-14, 34), Offset(-22, 52 + swing), arm);
        canvas.drawLine(const Offset(14, 34), Offset(22, 52 - swing), arm);
      case _MascotAct.eat:
        final bite = (math.sin(local * math.pi * 3).abs());
        canvas.drawLine(const Offset(-14, 34), const Offset(-20, 50), arm);
        // Hold food slightly in front of the face (not buried in the head).
        canvas.drawLine(
          const Offset(14, 34),
          Offset(16, 14 - bite * 3),
          arm,
        );
        _drawBurger(canvas, Offset(18, 6 - bite * 3));
      case _MascotAct.drink:
        final tip = math.sin(local * math.pi * 2).clamp(0.0, 1.0);
        canvas.drawLine(const Offset(-14, 34), const Offset(-20, 50), arm);
        canvas.drawLine(
          const Offset(14, 34),
          Offset(18 - tip * 2, 10 - tip * 6),
          arm,
        );
        _drawCup(canvas, Offset(16 - tip * 2, 0 - tip * 6), tip);
    }
  }

  void _drawBurger(Canvas canvas, Offset c) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: 16, height: 10),
        const Radius.circular(3),
      ),
      Paint()..color = TsColors.accent,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: c.translate(0, 1), width: 14, height: 4),
        const Radius.circular(2),
      ),
      Paint()..color = TsColors.mascotFood,
    );
  }

  void _drawCup(Canvas canvas, Offset c, double tip) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.35 - tip * 0.45);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-5, 0, 10, 14),
        const Radius.circular(2),
      ),
      Paint()..color = TsColors.mascotShirt,
    );
    canvas.drawRect(
      const Rect.fromLTWH(-4, 2, 8, 8),
      Paint()..color = TsColors.mascotDrink,
    );
    // Straw
    canvas.drawLine(
      const Offset(0, 0),
      const Offset(2, -8),
      Paint()
        ..color = TsColors.accent
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  void _drawHead(Canvas canvas) {
    canvas.drawCircle(
      const Offset(0, 16),
      14,
      Paint()..color = TsColors.mascotSkin,
    );
    // Hair
    canvas.drawArc(
      const Rect.fromLTWH(-14, 2, 28, 20),
      math.pi,
      math.pi,
      true,
      Paint()..color = TsColors.mascotHair,
    );
    // Eyes
    final eyeY = act == _MascotAct.eat && math.sin(local * math.pi * 3) > 0.6
        ? 15.0
        : 16.0;
    final eye = Paint()..color = TsColors.mascotHair;
    canvas.drawCircle(Offset(-5, eyeY), 1.8, eye);
    canvas.drawCircle(Offset(5, eyeY), 1.8, eye);
    // Cheeks
    canvas.drawCircle(
      const Offset(-9, 20),
      2.2,
      Paint()..color = TsColors.mascotFood.withValues(alpha: 0.45),
    );
    canvas.drawCircle(
      const Offset(9, 20),
      2.2,
      Paint()..color = TsColors.mascotFood.withValues(alpha: 0.45),
    );
    // Mouth
    if (act == _MascotAct.eat) {
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(0, 22),
          width: 6,
          height: 3 + math.sin(local * math.pi * 3).abs() * 2,
        ),
        Paint()..color = TsColors.mascotHair,
      );
    } else if (act == _MascotAct.drink) {
      canvas.drawOval(
        const Rect.fromLTWH(-2, 20, 4, 3),
        Paint()..color = TsColors.mascotHair,
      );
    } else {
      canvas.drawArc(
        const Rect.fromLTWH(-4, 18, 8, 6),
        0.15,
        math.pi - 0.3,
        false,
        Paint()
          ..color = TsColors.mascotHair
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MascotPainter oldDelegate) =>
      oldDelegate.act != act || oldDelegate.local != local;
}
