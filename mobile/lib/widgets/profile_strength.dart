import 'package:flutter/material.dart';

import '../l10n.dart';
import '../theme.dart';

/// "Profile 70% complete": a ring with the percent and the next things to add.
/// Tapping opens Edit profile.
class ProfileStrengthCard extends StatelessWidget {
  const ProfileStrengthCard({
    super.key,
    required this.percent,
    required this.todo,
    required this.onTap,
  });
  final int percent;
  final List<String> todo;
  final VoidCallback onTap;

  static ProfileStrengthCard? from(
    Map<String, dynamic>? json, {
    required VoidCallback onTap,
  }) {
    final p = json?['percent'];
    if (p is! int) return null;
    return ProfileStrengthCard(
      percent: p,
      todo: [
        for (final t in (json!['todo'] as List? ?? const []))
          if (t is Map && t['label'] is String) t['label'] as String,
      ],
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final done = percent >= 100;
    final color = done
        ? AppColors.ok
        : percent >= 60
        ? AppColors.saffron
        : AppColors.warn;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 56,
                height: 56,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: percent / 100),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, _) => SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: v,
                          strokeWidth: 6,
                          strokeCap: StrokeCap.round,
                          backgroundColor: AppColors.line,
                          color: color,
                        ),
                      ),
                    ),
                    done
                        ? Icon(Icons.check_rounded, color: color, size: 26)
                        : Text(
                            '$percent%',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: AppText.small,
                              color: color,
                            ),
                          ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      done
                          ? t('Profile complete')
                          : t('Profile {n}% complete', {'n': percent}),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.body,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      done
                          ? t('Everything is filled in. Thank you!')
                          : '${t('Next')}: ${t(todo.first)}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: AppText.small,
                      ),
                    ),
                    if (todo.length > 1) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final s in todo.skip(1).take(3))
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.saffronSoft,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                t(s),
                                style: const TextStyle(
                                  fontSize: AppText.xs,
                                  color: AppColors.saffronInk,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (todo.length > 4)
                            Text(
                              '+${todo.length - 4}',
                              style: const TextStyle(
                                fontSize: AppText.label,
                                color: AppColors.muted,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (!done)
                const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
