import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'app_motion.dart';
import 'app_theme.dart';

/// Visual intensity presets for [TriRibbonWaveBackground] (Proposal #1 — FPT Tri-Ribbon Mesh).
enum TriRibbonVariant {
  /// Full-bleed startup/loading splash canvas with top and bottom flowing waves.
  splash,

  /// Authentication screens (Sign-In, Forgot/Reset, Force Change Password).
  auth,

  /// Main authenticated workspace shell: airy, low-opacity waves preserving WCAG AAA readability.
  workspace,
}

/// Pure Flutter SDK animated FPT Tri-Ribbon wave backdrop (`CustomPainter` + `RepaintBoundary`).
///
/// Renders 3 translucent flowing sinusoidal wave ribbons synchronized with the FPT
/// Tri-Ribbon brand colors (`AppColors.attentionBorder`, `AppColors.teal`,
/// `AppColors.assistantPrimary`) over a warm-to-clean canvas gradient.
///
/// Respects `MediaQuery.disableAnimationsOf(context)` and `TickerMode.of(context)`.
/// Ambient infinite motion automatically runs on real app bindings (`WidgetsFlutterBinding`)
/// and pauses gracefully in test bindings unless [animate] is explicitly set to `true`,
/// keeping `pumpAndSettle()` deterministic while allowing explicit frame-by-frame motion tests.
class TriRibbonWaveBackground extends StatefulWidget {
  const TriRibbonWaveBackground({
    super.key,
    required this.child,
    this.variant = TriRibbonVariant.auth,
    this.animate,
  });

  final Widget child;
  final TriRibbonVariant variant;

  /// Optional override for ambient wave animation (useful in animation tests).
  final bool? animate;

  @override
  State<TriRibbonWaveBackground> createState() =>
      _TriRibbonWaveBackgroundState();
}

class _TriRibbonWaveBackgroundState extends State<TriRibbonWaveBackground>
    with SingleTickerProviderStateMixin {
  static const _cycleDuration = Duration(seconds: 11);

  AnimationController? _controller;

  bool _shouldRunAmbientWave(BuildContext context) {
    if (!AppMotion.shouldAnimate(context) ||
        !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    if (widget.animate != null) return widget.animate!;
    return WidgetsBinding.instance is WidgetsFlutterBinding;
  }

  void _syncAnimation(BuildContext context) {
    final shouldRun = _shouldRunAmbientWave(context);
    if (shouldRun) {
      _controller ??= AnimationController(
        vsync: this,
        duration: _cycleDuration,
      );
      if (!_controller!.isAnimating) {
        _controller!.repeat();
      }
    } else if (_controller != null) {
      if (_controller!.isAnimating) _controller!.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation(context);
  }

  @override
  void didUpdateWidget(covariant TriRibbonWaveBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncAnimation(context);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            context.pmsBackground,
            context.pmsSurface,
            context.pmsInfoBg,
          ],
          stops: [0.0, 0.52, 1.0],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: controller == null
                      ? CustomPaint(
                          key: const Key('tri-ribbon-wave-paint'),
                          painter: TriRibbonWavePainter(
                            phase: 0.0,
                            variant: widget.variant,
                          ),
                        )
                      : AnimatedBuilder(
                          animation: controller,
                          builder: (_, _) => CustomPaint(
                            key: const Key('tri-ribbon-wave-paint'),
                            painter: TriRibbonWavePainter(
                              phase: controller.value * 2.0 * math.pi,
                              variant: widget.variant,
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

/// Custom painter rendering the 3 layered FPT Tri-Ribbon sinusoidal waves.
class TriRibbonWavePainter extends CustomPainter {
  const TriRibbonWavePainter({required this.phase, required this.variant});

  /// Periodic angular phase in `[0, 2π)`.
  final double phase;
  final TriRibbonVariant variant;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final double intensity = switch (variant) {
      TriRibbonVariant.splash => 1.0,
      TriRibbonVariant.auth => 0.92,
      TriRibbonVariant.workspace => 0.48,
    };

    final double topScale = switch (variant) {
      TriRibbonVariant.splash => 0.30,
      TriRibbonVariant.auth => 0.28,
      TriRibbonVariant.workspace => 0.16,
    };

    // Wave 1: FPT Blue ribbon flowing smoothly left-to-right (Tri-Ribbon order: Blue -> Green -> Orange).
    _paintTopWave(
      canvas: canvas,
      size: size,
      baseY: size.height * (topScale * 0.64),
      amplitude: (size.height * 0.022).clamp(9.0, 20.0),
      frequency: 1.25,
      phaseShift: phase,
      secondaryFreq: 0.70,
      secondaryShift: -phase * 1.0,
      topColor: AppColors.primary.withAlpha((46 * intensity).round()),
      bottomColor: AppColors.primary.withAlpha((6 * intensity).round()),
    );

    // Wave 2: FPT Green ribbon counter-flowing for soft liquid depth.
    _paintTopWave(
      canvas: canvas,
      size: size,
      baseY: size.height * (topScale * 0.86),
      amplitude: (size.height * 0.020).clamp(8.0, 18.0),
      frequency: 1.05,
      phaseShift: -phase + 1.15,
      secondaryFreq: 1.80,
      secondaryShift: phase + 0.6,
      topColor: AppColors.brandGreen.withAlpha((38 * intensity).round()),
      bottomColor: AppColors.brandGreen.withAlpha((5 * intensity).round()),
      crestColor: AppColors.brandGreen.withAlpha((42 * intensity).round()),
    );

    // Wave 3: Whisper-light FPT Orange brand identity accent ribbon.
    _paintTopWave(
      canvas: canvas,
      size: size,
      baseY: size.height * (topScale * 1.08),
      amplitude: (size.height * 0.018).clamp(7.0, 16.0),
      frequency: 0.90,
      phaseShift: phase + 2.45,
      secondaryFreq: 1.50,
      secondaryShift: -phase + 1.8,
      topColor: AppColors.brandOrange.withAlpha((30 * intensity).round()),
      bottomColor: AppColors.brandOrange.withAlpha((4 * intensity).round()),
      crestColor: AppColors.brandOrange.withAlpha((28 * intensity).round()),
    );

    // Bottom echoing ambient waves on splash & auth (and whisper-light on workspace).
    final bottomIntensity = variant == TriRibbonVariant.workspace
        ? 0.26
        : intensity * 0.78;
    _paintBottomWave(
      canvas: canvas,
      size: size,
      baseY: size.height * 0.88,
      amplitude: (size.height * 0.017).clamp(7.0, 15.0),
      frequency: 1.10,
      phaseShift: -phase + 0.8,
      topColor: AppColors.teal.withAlpha((8 * bottomIntensity).round()),
      bottomColor: AppColors.teal.withAlpha((34 * bottomIntensity).round()),
    );
    _paintBottomWave(
      canvas: canvas,
      size: size,
      baseY: size.height * 0.92,
      amplitude: (size.height * 0.015).clamp(6.0, 14.0),
      frequency: 1.35,
      phaseShift: phase + 2.1,
      topColor: AppColors.attentionBorder.withAlpha(
        (6 * bottomIntensity).round(),
      ),
      bottomColor: AppColors.attentionBorder.withAlpha(
        (32 * bottomIntensity).round(),
      ),
    );
  }

  void _paintTopWave({
    required Canvas canvas,
    required Size size,
    required double baseY,
    required double amplitude,
    required double frequency,
    required double phaseShift,
    required double secondaryFreq,
    required double secondaryShift,
    required Color topColor,
    required Color bottomColor,
    Color? crestColor,
  }) {
    final steps = (size.width / 12).clamp(24, 72).round();
    final fillPath = Path()..moveTo(0, 0);
    final crestPath = Path();

    for (var i = 0; i <= steps; i++) {
      final nx = i / steps;
      final x = nx * size.width;
      final y =
          baseY +
          amplitude * math.sin(nx * frequency * 2.0 * math.pi + phaseShift) +
          (amplitude * 0.42) *
              math.cos(nx * secondaryFreq * 2.0 * math.pi + secondaryShift);
      if (i == 0) {
        fillPath.lineTo(x, y);
        crestPath.moveTo(x, y);
      } else {
        fillPath.lineTo(x, y);
        crestPath.lineTo(x, y);
      }
    }
    fillPath
      ..lineTo(size.width, 0)
      ..close();

    final rect = Rect.fromLTWH(0, 0, size.width, baseY + amplitude * 2.0);
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [topColor, bottomColor],
      ).createShader(rect)
      ..style = PaintingStyle.fill;
    canvas.drawPath(fillPath, fillPaint);

    if (crestColor != null) {
      final strokePaint = Paint()
        ..color = crestColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25;
      canvas.drawPath(crestPath, strokePaint);
    }
  }

  void _paintBottomWave({
    required Canvas canvas,
    required Size size,
    required double baseY,
    required double amplitude,
    required double frequency,
    required double phaseShift,
    required Color topColor,
    required Color bottomColor,
  }) {
    final steps = (size.width / 12).clamp(24, 72).round();
    final path = Path()..moveTo(0, size.height);
    for (var i = 0; i <= steps; i++) {
      final nx = i / steps;
      final x = nx * size.width;
      final y =
          baseY +
          amplitude * math.sin(nx * frequency * 2.0 * math.pi + phaseShift);
      path.lineTo(x, y);
    }
    path
      ..lineTo(size.width, size.height)
      ..close();

    final rect = Rect.fromLTRB(0, baseY - amplitude, size.width, size.height);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [topColor, bottomColor],
      ).createShader(rect)
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant TriRibbonWavePainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.variant != variant;
}
