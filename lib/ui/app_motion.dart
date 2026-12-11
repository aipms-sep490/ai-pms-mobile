import 'package:material_ui/material_ui.dart';

/// Brand Motion Identity constants for AI-PMS Mobile V5.2 (100% Flutter SDK).
///
/// Personality:
/// - **Corporate-Warm** for core academic workflows (`standardCurve`).
/// - **Playful-Light** for Champion Box Voting & Confirmation celebrations (`celebrateCurve`).
///
/// Every transition must resolve its duration through [AppMotion.duration] so
/// Reduced Motion (`MediaQuery.disableAnimationsOf(context)`) snaps instantly
/// without ticker leaks or stuck states.
abstract final class AppMotion {
  /// 140ms — micro-feedback, button press, chip toggle.
  static const Duration quick = Duration(milliseconds: 140);

  /// 260ms — card entrance, expand/collapse, state switch.
  static const Duration standard = Duration(milliseconds: 260);

  /// 420ms — route transition, success celebration reveal.
  static const Duration slow = Duration(milliseconds: 420);

  /// Tactile press-down / release durations.
  static const Duration pressDown = Duration(milliseconds: 120);
  static const Duration pressSettle = Duration(milliseconds: 200);

  /// Error validation shake duration (2.5 horizontal oscillations, 0 overshoot).
  static const Duration errorShake = Duration(milliseconds: 320);

  /// Checkmark custom-paint stroke reveal duration.
  static const Duration checkmarkDraw = Duration(milliseconds: 320);

  /// Shimmer ambient loading sweep cycle.
  static const Duration shimmerCycle = Duration(milliseconds: 1200);

  /// Route push / pop durations (`Enter > Exit`).
  static const Duration routeEnter = Duration(milliseconds: 280);
  static const Duration routeExit = Duration(milliseconds: 200);

  /// Stagger step & maximum staggered card count (keeps total budget < 380ms).
  static const Duration staggerStep = Duration(milliseconds: 40);
  static const int maxStaggerItems = 5;

  /// Material Design 3 Emphasized Decelerate — entrances.
  static const Curve enter = Cubic(0.05, 0.7, 0.1, 1.0);

  /// Material Design 3 Emphasized Accelerate — exits.
  static const Curve exit = Cubic(0.3, 0.0, 1.0, 1.0);

  /// Corporate-Warm default on-screen easing.
  static const Curve standardCurve = Cubic(0.2, 0.0, 0.0, 1.0);

  /// Playful-Light overshoot easing for Champion vote & confirmation badges.
  static const Curve celebrate = Curves.easeOutBack;

  /// Returns `false` when the platform requests reduced motion.
  static bool shouldAnimate(BuildContext context) =>
      !MediaQuery.disableAnimationsOf(context);

  /// Resolves [base] to [Duration.zero] when Reduced Motion is active.
  static Duration duration(BuildContext context, Duration base) =>
      shouldAnimate(context) ? base : Duration.zero;
}
