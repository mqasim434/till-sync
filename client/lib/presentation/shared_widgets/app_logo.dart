import 'package:flutter/material.dart';

/// TillSync brand mark (`assets/logo.png`).
class AppLogo extends StatelessWidget {
  const AppLogo({
    super.key,
    this.size = 96,
    this.heroTag,
    this.framed = false,
  });

  /// Convenience sizes used across auth / chrome.
  const AppLogo.hero({super.key, this.heroTag})
      : size = 120,
        framed = false;
  const AppLogo.header({super.key, this.heroTag})
      : size = 40,
        framed = false;

  /// Sidebar sits on a dark background — frame keeps the black logo visible.
  const AppLogo.sidebar({super.key, this.heroTag})
      : size = 96,
        framed = true;

  static const assetPath = 'assets/logo.png';

  final double size;
  final Object? heroTag;
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, __, ___) => Icon(
        Icons.storefront_rounded,
        size: size * 0.7,
        color: framed ? const Color(0xFF131B2E) : Colors.white70,
      ),
    );

    Widget child = image;
    if (framed) {
      child = Container(
        width: size + 12,
        height: size + 12,
        padding: const EdgeInsets.all(6),
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
        child: ClipOval(child: image),
      );
    }

    if (heroTag == null) return child;
    return Hero(tag: heroTag!, child: child);
  }
}
