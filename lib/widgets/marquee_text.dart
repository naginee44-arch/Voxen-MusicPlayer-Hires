import 'package:flutter/material.dart';

/// Smooth back-and-forth marquee text that automatically scrolls horizontally
/// when the text is wider than its available space, pausing cleanly at both ends.
class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final Duration pauseDuration;
  final double pixelsPerSecond;

  const MarqueeText(
    this.text, {
    super.key,
    this.style,
    this.pauseDuration = const Duration(milliseconds: 1400),
    this.pixelsPerSecond = 38.0,
  });

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText> {
  final ScrollController _scrollController = ScrollController();
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startLoop());
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text && _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _startLoop() async {
    while (!_disposed && mounted) {
      await Future.delayed(widget.pauseDuration);
      if (_disposed || !mounted) break;
      if (!_scrollController.hasClients) {
        await Future.delayed(const Duration(milliseconds: 300));
        continue;
      }
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 2.0) {
        await Future.delayed(const Duration(milliseconds: 1500));
        continue;
      }

      final travelMs =
          ((maxExtent / widget.pixelsPerSecond) * 1000).round().clamp(900, 8000);
      await _scrollController.animateTo(
        maxExtent,
        duration: Duration(milliseconds: travelMs),
        curve: Curves.easeInOut,
      );
      if (_disposed || !mounted) break;

      await Future.delayed(widget.pauseDuration);
      if (_disposed || !mounted) break;

      await _scrollController.animateTo(
        0.0,
        duration: Duration(milliseconds: travelMs),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Colors.white,
          Colors.white,
          Colors.transparent,
        ],
        stops: [0.0, 0.92, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            style: widget.style,
          ),
        ),
      ),
    );
  }
}

