import 'package:flutter/material.dart';

import '../theme.dart';

/// On an iPad (or any wide screen) the app fills the screen height but keeps
/// a comfortable width, centred, so forms, feed photos and reels don't stretch
/// edge to edge. Phones are untouched.
class TabletFrame extends StatelessWidget {
  const TabletFrame({super.key, required this.child});
  final Widget child;

  /// Every iPad held upright (744–1032 wide) fills the screen; landscape is centred.
  static const maxWidth = 1040.0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = mq.size.width;
    if (w <= maxWidth) return child;
    return ColoredBox(
      color: AppColors.saffronSoft,
      child: Center(
        child: SizedBox(
          width: maxWidth,
          child: ClipRect(
            // Screens that measure the width see the framed width.
            child: MediaQuery(
              data: mq.copyWith(size: Size(maxWidth, mq.size.height)),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  boxShadow: [
                    BoxShadow(color: Color(0x22000000), blurRadius: 24),
                  ],
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
