import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/skin_provider.dart';

/// Full-screen dynamic background that adapts to the selected skin:
/// - Clear Glass (translucent crystal sapphire gradient + light orbs)
/// - Frosted Blur (soft matte frosted ambiance)
/// - Dark (pure AMOLED black)
/// - Cool (cyber neon gradient + glowing ambient blobs)
/// - Custom Photo (user's photo with adjustable blur & dim overlay)
class SkinBackground extends StatelessWidget {
  final Widget child;

  const SkinBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final skin = context.watch<SkinProvider>();
    final usePhoto = skin.hasCustomBg &&
        (skin.skinType == AppSkinType.customPhoto ||
            skin.skinType == AppSkinType.clearGlass ||
            skin.skinType == AppSkinType.frosted);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Base gradient layer
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: skin.backgroundGradient,
            ),
          ),
        ),

        // Ambient decorative glows for Clear Glass, Frosted, and Cool skins
        if (!usePhoto && skin.skinType == AppSkinType.cool) ...[
          Positioned(
            top: -80,
            right: -60,
            child: _glowOrb(skin.accentColor.withValues(alpha: 0.35), 260),
          ),
          Positioned(
            bottom: 80,
            left: -80,
            child: _glowOrb(const Color(0xFF00E5FF).withValues(alpha: 0.25), 280),
          ),
        ],
        if (!usePhoto && skin.skinType == AppSkinType.clearGlass) ...[
          Positioned(
            top: -60,
            left: -40,
            child: _glowOrb(const Color(0xFF38BDF8).withValues(alpha: 0.28), 260),
          ),
          Positioned(
            bottom: 60,
            right: -60,
            child: _glowOrb(const Color(0xFF818CF8).withValues(alpha: 0.24), 280),
          ),
        ],
        if (!usePhoto && skin.skinType == AppSkinType.frosted) ...[
          Positioned(
            top: 40,
            right: -50,
            child: _glowOrb(const Color(0xFFA78BFA).withValues(alpha: 0.18), 240),
          ),
          Positioned(
            bottom: 100,
            left: -50,
            child: _glowOrb(const Color(0xFF2DD4BF).withValues(alpha: 0.16), 240),
          ),
        ],
        if (!usePhoto && skin.skinType == AppSkinType.duoTone)
          RepaintBoundary(
            child: CustomPaint(
              painter: _MechaSplitPainter(
                primary: skin.duoPrimary,
                secondary: skin.duoSecondary,
                intensity: skin.duoIntensity,
              ),
              size: Size.infinite,
            ),
          ),

        // Personal photo background (wrapped in RepaintBoundary so BackdropFilter is cached on GPU!)
        if (usePhoto)
          RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.file(
                  File(skin.customBgPath!),
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  cacheWidth: 1080,
                  gaplessPlayback: true,
                ),
                if (skin.skinType == AppSkinType.frosted || skin.bgBlur > 0.5)
                  BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: skin.skinType == AppSkinType.frosted
                          ? 20.0
                          : (skin.skinType == AppSkinType.clearGlass
                              ? 2.5
                              : skin.bgBlur),
                      sigmaY: skin.skinType == AppSkinType.frosted
                          ? 20.0
                          : (skin.skinType == AppSkinType.clearGlass
                              ? 2.5
                              : skin.bgBlur),
                    ),
                    child: const SizedBox.expand(),
                  ),
                Container(
                  color: Colors.black.withValues(
                    alpha: skin.skinType == AppSkinType.clearGlass
                        ? (skin.bgDim * 0.6).clamp(0.15, 0.65)
                        : skin.bgDim,
                  ),
                ),
              ],
            ),
          ),

        // Foreground UI
        child,
      ],
    );
  }

  Widget _glowOrb(Color color, double size) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0.0)],
          ),
        ),
      ),
    );
  }
}

/// Adaptive glass/frosted/neon/dark panel container.
class SkinSurface extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final bool elevated;
  final bool useBlur;

  const SkinSurface({
    super.key,
    required this.child,
    this.borderRadius = 16,
    this.padding,
    this.margin,
    this.elevated = false,
    this.useBlur = true,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.watch<SkinProvider>();
    final blur = useBlur ? skin.surfaceBlurSigma : 0.0;

    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: elevated ? skin.elevatedSurfaceColor : skin.surfaceColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: skin.borderColor,
          width: skin.hasNeonGlow ? 1.2 : 0.9,
        ),
        boxShadow: skin.hasNeonGlow
            ? [
                BoxShadow(
                  color: skin.accentColor.withValues(alpha: 0.16),
                  blurRadius: 16,
                  spreadRadius: 0.5,
                ),
              ]
            : null,
      ),
      child: child,
    );

    Widget result = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: blur > 0.5
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: box,
            )
          : box,
    );

    if (margin != null) {
      result = Padding(padding: margin!, child: result);
    }
    return result;
  }
}

/// Razor-sharp Evangelion / Mecha armor diagonal 2-color split background.
/// No muddy color blending — crisp solid dark-tinted armor panels separated by
/// neon energy slash lines and angular NERV-style corner accents.
class _MechaSplitPainter extends CustomPainter {
  final Color primary;
  final Color secondary;
  final double intensity;

  const _MechaSplitPainter({
    required this.primary,
    required this.secondary,
    required this.intensity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final darkPrimary = Color.lerp(
      const Color(0xFF0A0812),
      primary,
      (0.38 * intensity).clamp(0.14, 0.48),
    )!;
    final deepPrimary = Color.lerp(
      const Color(0xFF06050B),
      primary,
      (0.24 * intensity).clamp(0.08, 0.32),
    )!;
    final darkSecondary = Color.lerp(
      const Color(0xFF060E09),
      secondary,
      (0.30 * intensity).clamp(0.12, 0.40),
    )!;
    final deepSecondary = Color.lerp(
      const Color(0xFF040906),
      secondary,
      (0.18 * intensity).clamp(0.07, 0.26),
    )!;

    // 1) Upper-left sharp angular armor plate (Color 1 — EVA Purple)
    final topPlate = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.28)
      ..lineTo(w * 0.64, h * 0.42)
      ..lineTo(w * 0.56, h * 0.50)
      ..lineTo(0, h * 0.66)
      ..close();
    canvas.drawPath(
      topPlate,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [darkPrimary, deepPrimary],
        ).createShader(Rect.fromLTWH(0, 0, w, h * 0.66)),
    );

    // 2) Lower-right sharp angular armor plate (Color 2 — EVA Acid Green)
    final bottomPlate = Path()
      ..moveTo(w, h * 0.28)
      ..lineTo(w * 0.64, h * 0.42)
      ..lineTo(w * 0.56, h * 0.50)
      ..lineTo(0, h * 0.66)
      ..lineTo(0, h)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(
      bottomPlate,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [darkSecondary, deepSecondary],
        ).createShader(Rect.fromLTWH(0, h * 0.28, w, h * 0.72)),
    );

    // 3) Secondary armor bevel plate in top-right (subtle Color 2 sharp wedge)
    final topRightWedge = Path()
      ..moveTo(w * 0.68, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h * 0.11)
      ..close();
    canvas.drawPath(
      topRightWedge,
      Paint()..color = secondary.withValues(alpha: 0.16 * intensity),
    );

    // 4) Secondary armor bevel plate in bottom-left (subtle Color 1 sharp wedge)
    final bottomLeftWedge = Path()
      ..moveTo(0, h * 0.87)
      ..lineTo(w * 0.34, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      bottomLeftWedge,
      Paint()..color = primary.withValues(alpha: 0.22 * intensity),
    );

    // 5) Main razor-sharp neon divider slash between Color 1 and Color 2
    final dividerPath = Path()
      ..moveTo(w + 4, h * 0.28)
      ..lineTo(w * 0.64, h * 0.42)
      ..lineTo(w * 0.56, h * 0.50)
      ..lineTo(-4, h * 0.66);

    // Crisp outer neon halo on the cut line
    canvas.drawPath(
      dividerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7.0
        ..color = secondary.withValues(alpha: 0.28 * intensity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    // Razor-sharp core line
    canvas.drawPath(
      dividerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.miter
        ..color = secondary.withValues(alpha: (0.95 * intensity).clamp(0.55, 1.0)),
    );

    // 6) Parallel accent mecha pinstripe in Color 1 just above the cut line
    final parallelTop = Path()
      ..moveTo(w + 4, h * 0.28 - 11)
      ..lineTo(w * 0.64 - 4, h * 0.42 - 11)
      ..lineTo(w * 0.56 - 4, h * 0.50 - 11)
      ..lineTo(-4, h * 0.66 - 11);
    canvas.drawPath(
      parallelTop,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = primary.withValues(alpha: (0.85 * intensity).clamp(0.45, 0.95)),
    );

    // 7) Sharp diagonal edge accent lines on the corner wedges
    canvas.drawLine(
      Offset(w * 0.68, 0),
      Offset(w, h * 0.11),
      Paint()
        ..strokeWidth = 1.8
        ..color = secondary.withValues(alpha: 0.72 * intensity),
    );
    canvas.drawLine(
      Offset(0, h * 0.87),
      Offset(w * 0.34, h),
      Paint()
        ..strokeWidth = 1.8
        ..color = primary.withValues(alpha: 0.75 * intensity),
    );
  }

  @override
  bool shouldRepaint(covariant _MechaSplitPainter oldDelegate) {
    return oldDelegate.primary != primary ||
        oldDelegate.secondary != secondary ||
        oldDelegate.intensity != intensity;
  }
}


