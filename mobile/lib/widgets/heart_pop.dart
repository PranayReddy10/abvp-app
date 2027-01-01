import 'package:flutter/material.dart';

import '../util/haptics.dart';

/// Double-tap anywhere on [child] to like it: a big heart pops up in the middle.
/// Single taps still reach the child (they wait a moment to rule out a double-tap).
class HeartPop extends StatefulWidget {
  const HeartPop({super.key, required this.child, required this.onLike});
  final Widget child;

  /// Called on each double-tap; should only ever like, never unlike.
  final VoidCallback onLike;

  @override
  State<HeartPop> createState() => _HeartPopState();
}

class _HeartPopState extends State<HeartPop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _pop() {
    _c.forward(from: 0);
    Haptic.tap();
    widget.onLike();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTap: _pop,
      child: Stack(
        alignment: Alignment.center,
        children: [
          widget.child,
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) {
                final v = _c.value;
                if (v == 0 || v == 1) return const SizedBox.shrink();
                // Grows past full size, settles, then fades away.
                final scale = v < 0.25
                    ? 0.3 + v / 0.25 * 0.95
                    : v < 0.4
                    ? 1.25 - (v - 0.25) / 0.15 * 0.25
                    : 1.0;
                return Opacity(
                  opacity: v < 0.7 ? 1 : (1 - v) / 0.3,
                  child: Transform.scale(
                    scale: scale,
                    child: const Icon(
                      Icons.favorite_rounded,
                      size: 96,
                      color: Colors.white,
                      shadows: [
                        Shadow(color: Color(0x66000000), blurRadius: 18),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
