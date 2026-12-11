import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_motion.dart';
import 'app_theme.dart';

/// 1. Tactile press wrapper: scales down to `0.97` (`120ms`) and settles back
/// to `1.0` (`200ms`) with subtle haptic feedback (`selectionClick`).
/// Respects `MediaQuery.disableAnimationsOf(context)`.
class PressableSurface extends StatefulWidget {
  const PressableSurface({
    super.key,
    required this.child,
    this.enabled = true,
    this.haptic = true,
    this.pressedScale = 0.97,
  });

  final Widget child;
  final bool enabled;
  final bool haptic;
  final double pressedScale;

  @override
  State<PressableSurface> createState() => _PressableSurfaceState();
}

class _PressableSurfaceState extends State<PressableSurface> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || !AppMotion.shouldAnimate(context)) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        _setPressed(true);
        if (widget.haptic) {
          HapticFeedback.selectionClick();
        }
      },
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: _pressed ? AppMotion.pressDown : AppMotion.pressSettle,
        curve: _pressed ? AppMotion.standardCurve : AppMotion.enter,
        child: widget.child,
      ),
    );
  }
}

/// 2. Staggered card entrance (first 5 items only, 40ms/item delay, total budget
/// `< 380ms`, `16px` upward slide + fade). Uses a single `Interval` controller
/// (zero timers) and snaps immediately when Reduced Motion is enabled.
class StaggeredFadeSlide extends StatefulWidget {
  const StaggeredFadeSlide({
    super.key,
    required this.index,
    required this.child,
    this.offsetY = 16,
  });

  final int index;
  final Widget child;
  final double offsetY;

  @override
  State<StaggeredFadeSlide> createState() => _StaggeredFadeSlideState();
}

class _StaggeredFadeSlideState extends State<StaggeredFadeSlide>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Animation<double>? _curve;
  bool _started = false;

  bool get _eligible =>
      widget.index >= 0 && widget.index < AppMotion.maxStaggerItems;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!_eligible || !AppMotion.shouldAnimate(context)) return;

    final delayMs = widget.index * AppMotion.staggerStep.inMilliseconds;
    // Cap total budget under 380ms (e.g. index 4 -> 160ms delay + 210ms anim = 370ms).
    final baseMs = AppMotion.standard.inMilliseconds;
    final totalMs = math.min(delayMs + baseMs, 375);
    final startFrac = (delayMs / totalMs).clamp(0.0, 0.65);

    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs),
    );
    _curve = CurvedAnimation(
      parent: _controller!,
      curve: Interval(startFrac, 1.0, curve: AppMotion.enter),
    );
    _controller!.forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = _curve;
    if (curve == null || !AppMotion.shouldAnimate(context)) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: curve,
      child: widget.child,
      builder: (context, child) {
        final t = curve.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, widget.offsetY * (1.0 - t)),
            child: child,
          ),
        );
      },
    );
  }
}

/// 3. Horizontal validation error shake (`±8px`, `320ms`, 2.5 oscillations, zero
/// overshoot) + `HapticFeedback.heavyImpact()`. Increment [trigger] to replay.
class ErrorShakeBox extends StatefulWidget {
  const ErrorShakeBox({
    super.key,
    required this.trigger,
    required this.child,
    this.amplitude = 8.0,
  });

  final int trigger;
  final Widget child;
  final double amplitude;

  @override
  State<ErrorShakeBox> createState() => _ErrorShakeBoxState();
}

class _ErrorShakeBoxState extends State<ErrorShakeBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.errorShake,
  );

  @override
  void didUpdateWidget(covariant ErrorShakeBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trigger > oldWidget.trigger) {
      HapticFeedback.heavyImpact();
      final dur = AppMotion.duration(context, AppMotion.errorShake);
      if (dur == Duration.zero) {
        _controller.value = 1.0;
      } else {
        _controller.duration = dur;
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!AppMotion.shouldAnimate(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final t = _controller.value;
        // 2.5 full sine cycles damped cleanly to 0 at t = 1 (0 overshoot).
        final dx = _controller.isAnimating
            ? math.sin(t * 5.0 * math.pi) * (1.0 - t) * widget.amplitude
            : 0.0;
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
    );
  }
}

/// 4. Smooth SDK shimmer skeleton (`1200ms` sine ease-in-out) replacing dry
/// spinners during initial remote loads. Renders statically in Reduced Motion.
class ShimmerSkeleton extends StatefulWidget {
  const ShimmerSkeleton({
    super.key,
    this.itemCount = 3,
    this.includeHero = false,
  });

  final int itemCount;
  final bool includeHero;

  @override
  State<ShimmerSkeleton> createState() => _ShimmerSkeletonState();
}

class _ShimmerSkeletonState extends State<ShimmerSkeleton>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate = AppMotion.shouldAnimate(context);
    if (animate && _controller == null) {
      _controller = AnimationController(
        vsync: this,
        duration: AppMotion.shimmerCycle,
      )..repeat(reverse: true);
    } else if (!animate && _controller != null) {
      _controller!.stop();
      _controller!.dispose();
      _controller = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Widget _bar(double widthFactor, double pulse, {double height = 12}) {
    final color = Color.lerp(AppColors.surfaceMuted, AppColors.border, pulse)!;
    return FractionallySizedBox(
      widthFactor: widthFactor,
      alignment: Alignment.centerLeft,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Semantics(
      label: 'Đang tải dữ liệu',
      child: controller == null
          ? _buildContent(0.35)
          : AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final t = Curves.easeInOutSine.transform(controller.value);
                return _buildContent(t);
              },
            ),
    );
  }

  Widget _buildContent(double pulse) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.includeHero) ...[
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.navy.withAlpha(220),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FractionallySizedBox(
                widthFactor: 0.35,
                child: Container(
                  height: 11,
                  decoration: BoxDecoration(
                    color: AppColors.onNavy.withAlpha(
                      (28 + 26 * pulse).round(),
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FractionallySizedBox(
                widthFactor: 0.72,
                child: Container(
                  height: 18,
                  decoration: BoxDecoration(
                    color: AppColors.onNavy.withAlpha(
                      (38 + 30 * pulse).round(),
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FractionallySizedBox(
                widthFactor: 1.0,
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: AppColors.onNavy.withAlpha(
                      (22 + 22 * pulse).round(),
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
      for (var i = 0; i < widget.itemCount; i++) ...[
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Color.lerp(
                    AppColors.surfaceMuted,
                    AppColors.border,
                    pulse,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _bar(0.68, pulse, height: 13),
                    const SizedBox(height: 8),
                    _bar(0.45, pulse, height: 11),
                    const SizedBox(height: 8),
                    _bar(0.84, pulse, height: 11),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (i < widget.itemCount - 1) const SizedBox(height: 10),
      ],
    ],
  );
}

/// 5. Custom-painted green confirmation badge drawing a crisp white checkmark
/// stroke (`320ms`, `easeOutCubic`) paired with a gentle scale pop (`easeOutBack`).
class CheckmarkDrawBadge extends StatefulWidget {
  const CheckmarkDrawBadge({
    super.key,
    this.size = 52,
    this.semanticLabel = 'Hoàn tất thành công',
  });

  final double size;
  final String semanticLabel;

  @override
  State<CheckmarkDrawBadge> createState() => _CheckmarkDrawBadgeState();
}

class _CheckmarkDrawBadgeState extends State<CheckmarkDrawBadge>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final dur = AppMotion.duration(context, AppMotion.checkmarkDraw);
    if (dur == Duration.zero) return;
    _controller = AnimationController(vsync: this, duration: dur)..forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Semantics(
      label: widget.semanticLabel,
      child: controller == null
          ? SizedBox.square(
              dimension: widget.size,
              child: CustomPaint(painter: _CheckmarkPainter(progress: 1.0)),
            )
          : AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final scale = AppMotion.celebrate
                    .transform(controller.value.clamp(0.0, 1.0))
                    .clamp(0.75, 1.08);
                final strokeProgress = Curves.easeOutCubic.transform(
                  controller.value.clamp(0.0, 1.0),
                );
                return Transform.scale(
                  scale: scale,
                  child: SizedBox.square(
                    dimension: widget.size,
                    child: CustomPaint(
                      painter: _CheckmarkPainter(progress: strokeProgress),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _CheckmarkPainter extends CustomPainter {
  const _CheckmarkPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;

    final fillPaint = Paint()
      ..color = AppColors.success
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, fillPaint);

    final ringPaint = Paint()
      ..color = AppColors.successBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(center, radius - 1, ringPaint);

    final p1 = Offset(size.width * 0.28, size.height * 0.52);
    final p2 = Offset(size.width * 0.44, size.height * 0.67);
    final p3 = Offset(size.width * 0.73, size.height * 0.35);

    final strokePaint = Paint()
      ..color = AppColors.surface
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.085
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()..moveTo(p1.dx, p1.dy);
    const split = 0.42;
    if (progress <= split) {
      final seg = (progress / split).clamp(0.0, 1.0);
      final pt = Offset.lerp(p1, p2, seg)!;
      path.lineTo(pt.dx, pt.dy);
    } else {
      path.lineTo(p2.dx, p2.dy);
      final seg = ((progress - split) / (1.0 - split)).clamp(0.0, 1.0);
      final pt = Offset.lerp(p2, p3, seg)!;
      path.lineTo(pt.dx, pt.dy);
    }
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _CheckmarkPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// 6. Detail page route sliding horizontally `24px` + fading (`280ms` enter /
/// `200ms` exit), snapping instantaneously under Reduced Motion.
class AppPageRoute<T> extends PageRouteBuilder<T> {
  AppPageRoute({required WidgetBuilder builder, super.settings})
    : super(
        pageBuilder: (context, animation, secondaryAnimation) =>
            builder(context),
        transitionDuration: AppMotion.routeEnter,
        reverseTransitionDuration: AppMotion.routeExit,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          if (!AppMotion.shouldAnimate(context)) return child;
          final isReverse = animation.status == AnimationStatus.reverse;
          final curved = CurvedAnimation(
            parent: animation,
            curve: isReverse ? AppMotion.exit : AppMotion.enter,
          );
          return AnimatedBuilder(
            animation: curved,
            child: child,
            builder: (context, child) {
              final t = curved.value.clamp(0.0, 1.0);
              return Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(24.0 * (1.0 - t), 0),
                  child: child,
                ),
              );
            },
          );
        },
      );
}
