import 'dart:ui';
import 'package:flutter/material.dart';
import '../services/theme_controller.dart';

class AppColors {
  static const bgDark = Color(0xFF050A08);
  static const bgMid = Color(0xFF0B1411);
  static const bgDeepTeal = Color(0xFF08221A);
  static const accent = Color(0xFF10B981);
  static const accentBright = Color(0xFF6EE7B7);
  static const cyan = Color(0xFF34D399);
  static const onGold = Color(0xFF041610);
  static const cardBorder = Color(0x4510B981);
  static const cardFill = Color(0xCC0D1814);
  static const textPrimary = Color(0xFFF2FFF9);
  static const textMuted = Color(0xFF93B4A7);
}

class ForgeScaffold extends StatelessWidget {
  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;

  const ForgeScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.floatingActionButton,
    this.bottomNavigationBar,
  });

  @override
  Widget build(BuildContext context) {
    final t = AppThemeController.current;
    return Scaffold(
      backgroundColor: t.bgDark,
      extendBody: bottomNavigationBar != null,
      appBar: appBar,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Base deep atmospheric gradient
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                stops: const [0.0, 0.52, 1.0],
                colors: [t.bgDark, t.bgMid, t.bgDeep],
              ),
            ),
          ),
          // Top-right ambient aura glow orb
          Positioned(
            top: -110,
            right: -90,
            child: IgnorePointer(
              child: Container(
                width: 280,
                height: 280,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      t.accent.withValues(alpha: 0.22),
                      t.accent.withValues(alpha: 0.06),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Bottom-left secondary depth glow orb
          Positioned(
            bottom: -120,
            left: -100,
            child: IgnorePointer(
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      t.accentBright.withValues(alpha: 0.14),
                      t.accent.withValues(alpha: 0.04),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Ultra-subtle studio dot matrix overlay
          IgnorePointer(
            child: CustomPaint(
              painter: _AuraDotGridPainter(
                dotColor: t.accentBright.withValues(alpha: 0.055),
              ),
            ),
          ),
          SafeArea(
            top: false,
            bottom: bottomNavigationBar == null,
            child: body,
          ),
        ],
      ),
    );
  }
}

class _AuraDotGridPainter extends CustomPainter {
  final Color dotColor;
  const _AuraDotGridPainter({required this.dotColor});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = dotColor;
    const step = 28.0;
    for (double y = 14; y < size.height; y += step) {
      for (double x = 14; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 1.0, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AuraDotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
}

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final Color? borderColor;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.borderRadius = 24,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final t = AppThemeController.current;
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.48),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: t.accent.withValues(alpha: 0.07),
            blurRadius: 24,
            spreadRadius: -4,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.065),
                  t.cardFill,
                  t.bgMid.withValues(alpha: 0.88),
                ],
              ),
              borderRadius: BorderRadius.circular(borderRadius),
              border: Border.all(
                color: borderColor ?? t.cardBorder,
                width: 1.15,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

void showForgeSnack(BuildContext context, String msg) {
  final t = AppThemeController.current;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 92),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: t.accent.withValues(alpha: 0.55), width: 1.1),
      ),
      content: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: t.accentBright,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: t.accentBright.withValues(alpha: 0.7),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              msg,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
      backgroundColor: t.bgMid.withValues(alpha: 0.96),
    ),
  );
}
