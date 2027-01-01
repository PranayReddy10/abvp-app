import 'package:flutter/material.dart';

import '../l10n.dart';
import '../theme.dart';

/// Fades and lifts its child into place, with a short delay per [index] so lists
/// arrive one item after another. Off when the phone asks for reduced motion.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  // The stagger delay is part of the curve (an Interval), so no timers are left running.
  static const _base = 420;
  late final int _delay = 40 * widget.index.clamp(0, 8);
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _base + _delay),
  )..forward();
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Interval(_delay / (_base + _delay), 1, curve: Curves.easeOutCubic),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _t,
      builder: (context, child) => Opacity(
        opacity: _t.value,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - _t.value)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// Wraps each item so a list arrives in a gentle cascade.
List<Widget> staggered(List<Widget> items) => [
  for (var i = 0; i < items.length; i++) FadeSlideIn(index: i, child: items[i]),
];

/// Shrinks slightly while pressed, like a physical button.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// The shape a loading placeholder takes, so it looks like what is coming.
enum SkeletonKind { cards, posts, profile, chatList, chat }

/// Grey outlines with a moving sheen, shown while a screen loads.
class SkeletonList extends StatefulWidget {
  const SkeletonList({
    super.key,
    this.rows = 5,
    this.kind = SkeletonKind.cards,
  });
  final int rows;
  final SkeletonKind kind;

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: t('Loading'),
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final base = AppColors.dark
              ? const Color(0xFF2B2726)
              : const Color(0xFFECEEF3);
          final shine = AppColors.dark
              ? const Color(0xFF3A3534)
              : const Color(0xFFF8F9FB);
          final shader = LinearGradient(
            colors: [base, shine, base],
            stops: const [0.1, 0.5, 0.9],
            begin: Alignment(-1.5 + 3 * _c.value, 0),
            end: Alignment(-0.5 + 3 * _c.value, 0),
          );
          Widget box(double h, {double? w, double r = 10}) => Container(
            height: h,
            width: w,
            decoration: BoxDecoration(
              gradient: shader,
              borderRadius: BorderRadius.circular(r),
            ),
          );
          Widget dot(double d) => box(d, w: d, r: d / 2);
          Widget lines(List<double> widths, {double h = 12}) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < widths.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                FractionallySizedBox(widthFactor: widths[i], child: box(h)),
              ],
            ],
          );
          final card = BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.cardLine),
            boxShadow: AppShadow.card,
          );
          final children = switch (widget.kind) {
            SkeletonKind.cards => [
              for (var i = 0; i < widget.rows; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(16),
                  decoration: card,
                  child: Row(
                    children: [
                      box(44, w: 44, r: 14),
                      const SizedBox(width: 14),
                      Expanded(child: lines([0.7, 0.45])),
                    ],
                  ),
                ),
            ],
            SkeletonKind.posts => [
              for (var i = 0; i < widget.rows; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: card,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          dot(40),
                          const SizedBox(width: 12),
                          Expanded(child: lines([0.5, 0.32], h: 11)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      lines([1, 0.85, 0.5]),
                      const SizedBox(height: 14),
                      AspectRatio(aspectRatio: 1.15, child: box(0, r: 16)),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          for (var j = 0; j < 4; j++) ...[
                            box(18, w: 42, r: 9),
                            const SizedBox(width: 18),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
            ],
            SkeletonKind.profile => [
              Row(
                children: [
                  dot(88),
                  const SizedBox(width: 20),
                  for (var j = 0; j < 3; j++)
                    Expanded(
                      child: Column(
                        children: [
                          box(18, w: 38),
                          const SizedBox(height: 8),
                          box(10, w: 54),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              lines([0.45], h: 16),
              const SizedBox(height: 12),
              Row(
                children: [
                  box(22, w: 150, r: 11),
                  const SizedBox(width: 8),
                  box(22, w: 90, r: 11),
                ],
              ),
              const SizedBox(height: 14),
              lines([0.9, 0.6]),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(child: box(40, r: 12)),
                  const SizedBox(width: 10),
                  Expanded(child: box(40, r: 12)),
                ],
              ),
              const SizedBox(height: 22),
              GridView.count(
                crossAxisCount: 3,
                mainAxisSpacing: 3,
                crossAxisSpacing: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [for (var j = 0; j < 9; j++) box(0, r: 4)],
              ),
            ],
            SkeletonKind.chatList => [
              for (var i = 0; i < widget.rows; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      dot(52),
                      const SizedBox(width: 14),
                      Expanded(
                        child: lines([
                          i.isEven ? 0.45 : 0.55,
                          i.isEven ? 0.7 : 0.5,
                        ]),
                      ),
                      const SizedBox(width: 12),
                      box(10, w: 28),
                    ],
                  ),
                ),
            ],
            SkeletonKind.chat => [
              for (var i = 0; i < widget.rows; i++)
                Align(
                  alignment: i % 3 == 1
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: box(
                      i.isEven ? 40 : 56,
                      w: [180.0, 220.0, 140.0, 240.0, 160.0][i % 5],
                      r: 18,
                    ),
                  ),
                ),
            ],
          };
          // Sized to its rows, so it also works inside another list (the feed, a section).
          return ListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: widget.kind == SkeletonKind.cards
                ? const EdgeInsets.fromLTRB(20, 16, 20, 16)
                : const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: children,
          );
        },
      ),
    );
  }
}

/// Blue tick for profiles an office has verified.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, this.size = 18, this.label = false});
  final double size;
  final bool label;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      Icons.verified,
      size: size,
      color: AppColors.verified,
      semanticLabel: t('Verified'),
    );
    if (!label) {
      return Tooltip(message: t('Verified by the office'), child: icon);
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 2, 10, 2),
      decoration: BoxDecoration(
        color: AppColors.soft(0xFFE3F0FD),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: 4),
          Text(
            t('Verified'),
            style: TextStyle(
              color: AppColors.verified,
              fontWeight: FontWeight.w700,
              fontSize: AppText.label,
            ),
          ),
        ],
      ),
    );
  }
}

/// A name with the blue tick after it when verified.
class NameWithBadge extends StatelessWidget {
  const NameWithBadge(
    this.name, {
    super.key,
    required this.verified,
    this.style,
    this.badgeSize = 16,
  });
  final String name;
  final bool verified;
  final TextStyle? style;
  final double badgeSize;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: name),
          if (verified)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: VerifiedBadge(size: badgeSize),
              ),
            ),
        ],
      ),
      style: style,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}
