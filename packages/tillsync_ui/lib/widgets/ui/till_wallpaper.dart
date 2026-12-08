import 'package:flutter/material.dart';

import 'package:tillsync_ui/theme/tillsync_tokens.dart';

import 'till_wallpaper_mascot.dart';

/// Flat night hills + moon from Launcher.html SVG (viewBox 1440×900).
class TillWallpaper extends StatelessWidget {
  const TillWallpaper({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final h = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        return SizedBox(
          width: w,
          height: h,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: const _WallpaperPainter(),
                size: Size(w, h),
              ),
              const Positioned(
                right: 28,
                bottom: 24,
                child: TillWallpaperMascot(size: 120),
              ),
              if (child != null) Positioned.fill(child: child!),
            ],
          ),
        );
      },
    );
  }
}

class _WallpaperPainter extends CustomPainter {
  const _WallpaperPainter();

  static const _vbW = 1440.0;
  static const _vbH = 900.0;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = (size.width / _vbW > size.height / _vbH)
        ? size.width / _vbW
        : size.height / _vbH;
    final dx = (size.width - _vbW * scale) / 2;
    final dy = (size.height - _vbH * scale) / 2;
    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale);

    canvas.drawRect(const Rect.fromLTWH(0, 0, _vbW, _vbH), Paint()..color = TsColors.wallBase);

    canvas.drawCircle(
      const Offset(1120, 210),
      78,
      Paint()..color = TsColors.wallMoon,
    );

    canvas.drawPath(_hill1(), Paint()..color = TsColors.wallHill1);
    canvas.drawPath(_hill2(), Paint()..color = TsColors.wallHill2);
    canvas.drawPath(_hill3(), Paint()..color = TsColors.wallHill3);
    canvas.restore();
  }

  Path _hill1() => Path()
    ..moveTo(0, 560)
    ..lineTo(220, 470)
    ..lineTo(420, 540)
    ..lineTo(640, 430)
    ..lineTo(860, 520)
    ..lineTo(1080, 440)
    ..lineTo(1300, 510)
    ..lineTo(1440, 470)
    ..lineTo(1440, 900)
    ..lineTo(0, 900)
    ..close();

  Path _hill2() => Path()
    ..moveTo(0, 650)
    ..lineTo(260, 580)
    ..lineTo(520, 660)
    ..lineTo(760, 590)
    ..lineTo(1020, 670)
    ..lineTo(1260, 600)
    ..lineTo(1440, 640)
    ..lineTo(1440, 900)
    ..lineTo(0, 900)
    ..close();

  Path _hill3() => Path()
    ..moveTo(0, 760)
    ..lineTo(300, 700)
    ..lineTo(620, 770)
    ..lineTo(940, 710)
    ..lineTo(1240, 780)
    ..lineTo(1440, 740)
    ..lineTo(1440, 900)
    ..lineTo(0, 900)
    ..close();

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
