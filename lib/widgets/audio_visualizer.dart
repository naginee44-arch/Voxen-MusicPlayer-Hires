import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 120Hz smooth animated multi-bar Audio Spectrum Visualizer.
/// Dances organically while music is playing and settles smoothly when paused.
class AudioVisualizer extends StatefulWidget {
  final bool isPlaying;
  final Color primaryColor;
  final Color secondaryColor;
  final double height;
  final int barCount;

  const AudioVisualizer({
    super.key,
    required this.isPlaying,
    required this.primaryColor,
    required this.secondaryColor,
    this.height = 34,
    this.barCount = 28,
  });

  @override
  State<AudioVisualizer> createState() => _AudioVisualizerState();
}

class _AudioVisualizerState extends State<AudioVisualizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    if (widget.isPlaying) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant AudioVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isPlaying && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (_, _) {
            return CustomPaint(
              painter: _SpectrumPainter(
                phase: _controller.value * math.pi * 2 * 4,
                isPlaying: widget.isPlaying,
                primaryColor: widget.primaryColor,
                secondaryColor: widget.secondaryColor,
                barCount: widget.barCount,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  final double phase;
  final bool isPlaying;
  final Color primaryColor;
  final Color secondaryColor;
  final int barCount;

  const _SpectrumPainter({
    required this.phase,
    required this.isPlaying,
    required this.primaryColor,
    required this.secondaryColor,
    required this.barCount,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final slotW = size.width / barCount;
    final barW = (slotW * 0.56).clamp(2.5, 6.0);
    final centerIdx = (barCount - 1) / 2.0;

    final shader = LinearGradient(
      begin: Alignment.bottomCenter,
      end: Alignment.topCenter,
      colors: [secondaryColor, primaryColor],
    ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final paint = Paint()
      ..shader = shader
      ..style = PaintingStyle.fill;

    for (int i = 0; i < barCount; i++) {
      final distFromCenter = (i - centerIdx).abs() / centerIdx;
      final envelope = 1.0 - distFromCenter * 0.55;
      double amp;
      if (isPlaying) {
        final w1 = math.sin(phase * 1.6 + i * 0.65);
        final w2 = math.sin(phase * 2.9 - i * 1.15);
        final w3 = math.cos(phase * 0.9 + i * 0.35);
        amp = ((w1 * 0.45 + w2 * 0.35 + w3 * 0.20) * 0.5 + 0.5) * envelope;
        amp = amp.clamp(0.14, 1.0);
      } else {
        amp = 0.14 * envelope;
      }

      final barH = (size.height * amp).clamp(3.0, size.height);
      final left = i * slotW + (slotW - barW) / 2;
      final top = size.height - barH;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, barW, barH),
        Radius.circular(barW / 2),
      );
      canvas.drawRRect(rrect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SpectrumPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor;
  }
}

