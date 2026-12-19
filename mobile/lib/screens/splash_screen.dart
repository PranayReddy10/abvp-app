import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The opening screen: the ABVP Connect picture fills the screen, fades in with
/// a gentle zoom, then hands over to the app after about 2.2 seconds ([onDone]).
class AbvpSplash extends StatefulWidget {
  const AbvpSplash({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<AbvpSplash> createState() => _AbvpSplashState();
}

class _AbvpSplashState extends State<AbvpSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = CurvedAnimation(
      parent: _c,
      curve: const Interval(0, 0.3, curve: Curves.easeOut),
    );
    final zoom = Tween<double>(
      begin: 1.06,
      end: 1,
    ).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ColoredBox(
        // Same orange as the phone's own launch screen, so there is no flash.
        color: const Color(0xFFF26B0F),
        child: FadeTransition(
          opacity: Tween<double>(begin: 0.4, end: 1).animate(fade),
          child: ScaleTransition(
            scale: zoom,
            child: const SizedBox.expand(
              child: Image(
                image: AssetImage('assets/brand/splash.webp'),
                fit: BoxFit.cover,
                alignment: Alignment.center,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
