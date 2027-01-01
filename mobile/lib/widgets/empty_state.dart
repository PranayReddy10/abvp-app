import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// A friendly empty screen: a small illustration, a title, one line of help
/// and at most one action, so people know what to do next.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.top = 48,
  });
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  /// Space above the illustration.
  final double top;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(32, top, 32, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Illustration(icon: icon),
          const SizedBox(height: 22),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Anek',
              fontSize: AppText.section,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.muted,
                fontSize: AppText.small,
                height: 1.45,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 46),
                padding: const EdgeInsets.symmetric(horizontal: 22),
              ),
              onPressed: onAction,
              icon: Icon(actionIcon ?? Icons.arrow_forward_rounded, size: 19),
              label: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Soft saffron circle, the icon on a slightly tilted card, and a few floating dots.
class _Illustration extends StatelessWidget {
  const _Illustration({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    Widget dot(double size, Color c) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: 168,
        height: 140,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 132,
              height: 132,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppColors.saffron.withValues(
                      alpha: AppColors.dark ? 0.22 : 0.16,
                    ),
                    AppColors.saffron.withValues(alpha: 0.03),
                  ],
                ),
              ),
            ),
            // Faint back card for depth.
            Transform.rotate(
              angle: 10 * math.pi / 180,
              child: Container(
                width: 70,
                height: 78,
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.cardLine),
                ),
              ),
            ),
            Transform.rotate(
              angle: -6 * math.pi / 180,
              child: Container(
                width: 76,
                height: 84,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.cardLine),
                  boxShadow: AppShadow.card,
                ),
                child: Center(
                  child: ShaderMask(
                    shaderCallback: (r) => const LinearGradient(
                      colors: [Color(0xFFF59A4C), AppColors.saffronDeep],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ).createShader(r),
                    child: Icon(icon, size: 40, color: Colors.white),
                  ),
                ),
              ),
            ),
            Positioned(top: 14, right: 18, child: dot(12, AppColors.saffron)),
            Positioned(
              top: 40,
              left: 10,
              child: dot(8, const Color(0xFF34418C)),
            ),
            Positioned(
              bottom: 16,
              right: 12,
              child: dot(9, AppColors.saffron.withValues(alpha: 0.45)),
            ),
            Positioned(
              bottom: 26,
              left: 24,
              child: dot(6, AppColors.saffron.withValues(alpha: 0.7)),
            ),
          ],
        ),
      ),
    );
  }
}
