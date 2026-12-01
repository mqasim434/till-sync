import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:tillsync_core/tillsync_core.dart';

class ProductPhoto extends StatelessWidget {
  const ProductPhoto({super.key, required this.product, this.fit = BoxFit.cover});

  final Product product;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final url = product.imageUrl;
    if (url == null || url.isEmpty) return _fallback();
    if (url.startsWith('data:')) {
      try {
        final b64 = url.split(',').last;
        return Image.memory(
          base64Decode(b64),
          fit: fit,
          errorBuilder: (_, __, ___) => _fallback(),
        );
      } catch (_) {
        return _fallback();
      }
    }
    if (url.startsWith('assets/')) {
      return Image.asset(url, fit: fit, errorBuilder: (_, __, ___) => _fallback());
    }
    if (url.startsWith('http')) {
      return Image.network(url, fit: fit, errorBuilder: (_, __, ___) => _fallback());
    }
    return _fallback();
  }

  Widget _fallback() {
    return ColoredBox(
      color: const Color(0xFFE6E8EA),
      child: Center(
        child: Text(
          product.name.isEmpty ? '?' : product.name.characters.first.toUpperCase(),
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Color(0xFF45464D)),
        ),
      ),
    );
  }
}