import 'package:flutter/material.dart';

import '../theme.dart';
import 'motion.dart';
import '../l10n.dart';

/// Round white icon button used in top bars (back, bell, filter).
class CircleIconButton extends StatelessWidget {
  CircleIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.dark = false,
    this.accent = false,
    this.badge,
  });
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool dark;
  final bool accent;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final bg = accent
        ? AppColors.saffron
        : dark
        ? AppColors.ink
        : AppColors.surface;
    final fg = accent || dark ? Colors.white : AppColors.ink;
    Widget btn = Pressable(
      onTap: onTap,
      child: Container(
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
          boxShadow: accent
              ? [
                  BoxShadow(
                    color: Color(0x55E3620C),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                    spreadRadius: -4,
                  ),
                ]
              : null,
        ),
        child: Icon(icon, color: fg, size: 22),
      ),
    );
    if (badge != null && badge! > 0) {
      btn = Badge(label: Text('$badge'), offset: Offset(-4, 4), child: btn);
    }
    return tooltip == null
        ? btn
        : Tooltip(
            message: tooltip!,
            child: Semantics(button: true, label: tooltip, child: btn),
          );
  }
}

/// Pill chip with an icon; dark when selected, as in the references.
class PillChip extends StatelessWidget {
  PillChip({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    this.onTap,
  });
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Duration(milliseconds: 220),
        curve: Curves.easeOut,
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? AppColors.inkFill : AppColors.surface,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 18,
                color: selected ? Colors.white : AppColors.ink,
              ),
              SizedBox(width: 8),
            ],
            Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : AppColors.ink,
                fontWeight: FontWeight.w600,
                fontSize: AppText.small,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Plain white rounded panel.
class Panel extends StatelessWidget {
  Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    Color? color,
  }) : color = color ?? AppColors.surface;
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppShadow.radius),
        border: Border.all(color: AppColors.cardLine),
        boxShadow: AppShadow.card,
      ),
      child: child,
    );
    return onTap == null ? box : Pressable(onTap: onTap, child: box);
  }
}

/// Section title with an optional t("See all") on the right.
class SectionTitle extends StatelessWidget {
  SectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: TextStyle(
            fontFamily: 'Anek',
            fontSize: AppText.section,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
      ),
      if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
    ],
  );
}

/// Round translucent arrow used on image cards.
class ArrowBadge extends StatelessWidget {
  ArrowBadge({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.35),
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white24),
    ),
    child: Icon(Icons.north_east, color: Colors.white, size: 20),
  );
}

/// Floating dark pill navigation bar with round icons; the selected one turns saffron.
class FloatingNavBar extends StatelessWidget {
  FloatingNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    this.dots = const {},
    this.accent = const {},
  });

  /// Filled icon and label for each button; the outline version shows when it isn't open.
  final List<(IconData, String)> items;

  /// Action buttons (e.g. + for a new post): always a filled round button.
  final Set<int> accent;
  final int index;
  final ValueChanged<int> onTap;

  /// Items with a small red dot (e.g. Live).
  final Set<int> dots;

  static final _outline = {
    Icons.home_rounded: Icons.home_outlined,
    Icons.forum_rounded: Icons.forum_outlined,
    Icons.person_rounded: Icons.person_outline_rounded,
    Icons.slow_motion_video_rounded: Icons.slow_motion_video_outlined,
    Icons.live_tv_rounded: Icons.live_tv_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final crowded = items.length > 5;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 10),
      // Phone width on phones; on tablets it stays a centred bar, not edge to edge.
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: _bar(crowded),
        ),
      ),
    );
  }

  Widget _bar(bool crowded) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.cardLine),
        boxShadow: AppColors.dark
            ? const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 20,
                  offset: Offset(0, 8),
                ),
              ]
            : const [
                BoxShadow(
                  color: Color(0x2EE3620C),
                  blurRadius: 24,
                  offset: Offset(0, 10),
                  spreadRadius: -6,
                ),
                BoxShadow(
                  color: Color(0x0F000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: Semantics(
                selected: i == index,
                button: true,
                label: items[i].$2,
                excludeSemantics: true,
                child: Tooltip(
                  message: items[i].$2,
                  child: Pressable(
                    onTap: () => onTap(i),
                    child: accent.contains(i)
                        ? _action(items[i].$1, crowded)
                        : _tab(i, crowded),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _action(IconData icon, bool crowded) => SizedBox(
    height: 56,
    child: Center(
      child: Container(
        width: crowded ? 50 : 54,
        height: crowded ? 50 : 54,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: [Color(0xFF34418C), Color(0xFF1B2459)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: [
            BoxShadow(
              color: Color(0x551B2459),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Icon(icon, color: Colors.white, size: 30),
      ),
    ),
  );

  Widget _tab(int i, bool crowded) {
    final on = i == index;
    final icon = on ? items[i].$1 : (_outline[items[i].$1] ?? items[i].$1);
    return SizedBox(
      height: 56,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // Highlight pill that grows in behind the open tab.
              AnimatedContainer(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                width: on ? (crowded ? 48 : 56) : 28,
                height: 32,
                decoration: BoxDecoration(
                  gradient: on
                      ? const LinearGradient(
                          colors: [Color(0xFFF59A4C), AppColors.saffronDeep],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : null,
                  color: on ? null : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: a, child: c),
                child: Icon(
                  icon,
                  key: ValueKey(on),
                  size: 26,
                  color: on ? Colors.white : AppColors.muted,
                ),
              ),
              if (dots.contains(i))
                Positioned(
                  top: 1,
                  right: crowded ? 6 : 10,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE53935),
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.surface, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          // Text (not a default style) so it keeps the app font.
          Text(
            items[i].$2,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppText.xs,
              height: 1.1,
              fontWeight: on ? FontWeight.w800 : FontWeight.w600,
              color: on ? AppColors.saffronInk : AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps every tab alive like an IndexedStack, and fades the new tab in with a small rise.
class FadeIndexedStack extends StatefulWidget {
  const FadeIndexedStack({
    super.key,
    required this.index,
    required this.children,
  });
  final int index;
  final List<Widget> children;

  @override
  State<FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<FadeIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );

  @override
  void didUpdateWidget(FadeIndexedStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return IndexedStack(
      index: widget.index,
      children: [
        // Same wrapper on every tab, so switching never rebuilds a tab from scratch.
        for (var i = 0; i < widget.children.length; i++)
          FadeTransition(
            opacity: i == widget.index ? a : kAlwaysCompleteAnimation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.015),
                end: Offset.zero,
              ).animate(i == widget.index ? a : kAlwaysCompleteAnimation),
              child: KeyedSubtree(key: ValueKey(i), child: widget.children[i]),
            ),
          ),
      ],
    );
  }
}

/// A ticket with a perforated divider and side notches, like a boarding pass.
class TicketClipper extends CustomClipper<Path> {
  TicketClipper(this.notchY, {this.radius = 14});
  final double notchY;
  final double radius;

  @override
  Path getClip(Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(28)),
      );
    final notches = Path()
      ..addOval(Rect.fromCircle(center: Offset(0, notchY), radius: radius))
      ..addOval(
        Rect.fromCircle(center: Offset(size.width, notchY), radius: radius),
      );
    return Path.combine(PathOperation.difference, path, notches);
  }

  @override
  bool shouldReclip(TicketClipper old) => old.notchY != notchY;
}

class DashedLine extends StatelessWidget {
  DashedLine({super.key, Color? color}) : color = color ?? AppColors.line;
  final Color color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => Row(
      children: List.generate(
        (c.maxWidth / 10).floor(),
        (_) => Container(
          width: 5,
          height: 1.5,
          margin: const EdgeInsets.only(right: 5),
          color: color,
        ),
      ),
    ),
  );
}

String greeting() => t('Namaste');
