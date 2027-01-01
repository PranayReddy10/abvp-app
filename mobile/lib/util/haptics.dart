import 'package:flutter/services.dart';

/// Small vibrations that confirm a tap, like most social apps.
/// Phones with vibration turned off in their settings feel nothing.
class Haptic {
  /// Like, double-tap heart, send.
  static void tap() => HapticFeedback.lightImpact();

  /// Follow, save, accept.
  static void confirm() => HapticFeedback.mediumImpact();

  /// Switching a choice (tabs, chips).
  static void select() => HapticFeedback.selectionClick();
}
