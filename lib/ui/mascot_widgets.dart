import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_motion.dart';
import 'app_theme.dart';

/// Official FPT Tri-Mascot asset paths synchronized 1:1 with Web FE (`public/`).
abstract final class MascotAssets {
  static const fox = 'assets/mascots/aipms-mascot.png';
  static const goldenToad = 'assets/mascots/aipms-golden-toad.png';
  static const octoAvatar = 'assets/mascots/aipms-bot-avatar.png';
  static const octoMascot = 'assets/mascots/aipms-bot-mascot.png';
  static const froggy = 'assets/mascots/aipms-chat-froggy.png';
}

/// Visual presentation sizes for [AipmsFoxLoader] matching Web FE `PageLoading`.
enum FoxLoaderVariant { bootstrap, route, inline }

/// Animated FPT Orange Academic Fox loader synchronized with Web FE
/// (`PageLoading.tsx` & `page-loading.css`):
/// - Radiant halo pulse
/// - Dashed outer orbit rotating clockwise with blue particle
/// - Solid FPT tri-color inner orbit rotating counter-clockwise with orange/green particles
/// - Gently floating Academic Fox mascot (`aipms-mascot.png`)
/// - Staggered 3-dot FPT progress indicator
/// Automatically degrades to calm static artwork when `disableAnimations` is set.
class AipmsFoxLoader extends StatefulWidget {
  const AipmsFoxLoader({
    super.key,
    this.title,
    this.subtitle,
    this.variant = FoxLoaderVariant.route,
    this.darkSurface = false,
  });

  final String? title;
  final String? subtitle;
  final FoxLoaderVariant variant;
  final bool darkSurface;

  @override
  State<AipmsFoxLoader> createState() => _AipmsFoxLoaderState();
}

class _AipmsFoxLoaderState extends State<AipmsFoxLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    // Single 12s master clock drives outer orbit (1x), inner reverse (~2x),
    // gentle float (4x), and 3-dot pulse (~9x) smoothly with minimal overhead.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) {
      if (_controller.isAnimating) _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final isInline = widget.variant == FoxLoaderVariant.inline;
    final isBootstrap = widget.variant == FoxLoaderVariant.bootstrap;
    final stageSize = isInline ? 96.0 : (isBootstrap ? 156.0 : 136.0);
    final foxSize = isInline ? 64.0 : (isBootstrap ? 104.0 : 90.0);

    final heading =
        widget.title ??
        (isBootstrap
            ? 'Đang khởi tạo hệ thống AI-PMS'
            : 'Đợi AI-PMS một xíu nhé!');
    final desc =
        widget.subtitle ??
        (isBootstrap
            ? 'Chuẩn bị không gian quản lý đồ án học thuật…'
            : 'Dữ liệu mới nhất đang được tải cho bạn…');

    final titleColor = widget.darkSurface ? AppColors.onNavy : AppColors.text;
    final mutedColor = widget.darkSurface
        ? AppColors.onNavyMuted
        : AppColors.textMuted;

    return Semantics(
      container: true,
      liveRegion: true,
      label: '$heading. $desc',
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: isInline ? 14 : 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final t = reduced ? 0.0 : _controller.value;
                  final floatDy = reduced
                      ? 0.0
                      : math.sin(t * 2 * math.pi * 4) * -4.5;
                  final haloScale = reduced
                      ? 1.0
                      : 0.96 +
                            0.06 * (0.5 + 0.5 * math.sin(t * 2 * math.pi * 3));

                  return SizedBox(
                    width: stageSize,
                    height: stageSize,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Transform.scale(
                          scale: haloScale,
                          child: Container(
                            width: stageSize,
                            height: stageSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  AppColors.attentionBorder.withAlpha(
                                    widget.darkSurface ? 56 : 42,
                                  ),
                                  AppColors.assistantPrimary.withAlpha(
                                    widget.darkSurface ? 32 : 24,
                                  ),
                                  AppColors.chatAccent.withAlpha(
                                    widget.darkSurface ? 18 : 14,
                                  ),
                                  Colors.transparent,
                                ],
                                stops: const [0.0, 0.45, 0.72, 1.0],
                              ),
                            ),
                          ),
                        ),
                        CustomPaint(
                          size: Size.square(stageSize),
                          painter: _FoxOrbitPainter(
                            outerAngle: t * 2 * math.pi,
                            innerAngle: -t * 2 * math.pi * 2,
                            darkSurface: widget.darkSurface,
                          ),
                        ),
                        Transform.translate(
                          offset: Offset(0, floatDy),
                          child: child,
                        ),
                      ],
                    ),
                  );
                },
                child: ExcludeSemantics(
                  child: Image.asset(
                    MascotAssets.fox,
                    width: foxSize,
                    height: foxSize,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, _, _) => Container(
                      width: foxSize * 0.72,
                      height: foxSize * 0.72,
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Icon(
                        Icons.school_outlined,
                        size: 32,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: isInline ? 10 : 14),
            Text(
              heading,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: isInline ? 14.5 : 16.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: titleColor,
              ),
            ),
            if (desc.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                desc,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: isInline ? 12.5 : 13,
                  height: 1.4,
                  color: mutedColor,
                ),
              ),
            ],
            SizedBox(height: isInline ? 10 : 14),
            _FptTriDots(controller: _controller, reduced: reduced),
          ],
        ),
      ),
    );
  }
}

class _FoxOrbitPainter extends CustomPainter {
  const _FoxOrbitPainter({
    required this.outerAngle,
    required this.innerAngle,
    required this.darkSurface,
  });

  final double outerAngle;
  final double innerAngle;
  final bool darkSurface;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.46;
    final innerR = size.width * 0.37;

    // 1. Dashed outer orbit ring (FPT Blue)
    final dashPaint = Paint()
      ..color = AppColors.assistantPrimary.withAlpha(darkSurface ? 135 : 95)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    const dashCount = 18;
    const step = (2 * math.pi) / dashCount;
    for (var i = 0; i < dashCount; i++) {
      final start = outerAngle + i * step;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerR),
        start,
        step * 0.46,
        false,
        dashPaint,
      );
    }

    // Blue glowing particle on outer orbit
    final blueDot = Offset(
      center.dx + outerR * math.cos(outerAngle - math.pi / 2),
      center.dy + outerR * math.sin(outerAngle - math.pi / 2),
    );
    canvas.drawCircle(
      blueDot,
      5.2,
      Paint()..color = AppColors.assistantPrimary.withAlpha(55),
    );
    canvas.drawCircle(
      blueDot,
      3.4,
      Paint()..color = AppColors.assistantPrimary,
    );

    // 2. Solid tri-color inner orbit arcs (Blue, Orange, Green)
    final arcRect = Rect.fromCircle(center: center, radius: innerR);
    final arcColors = [
      AppColors.assistantPrimary.withAlpha(darkSurface ? 175 : 130),
      AppColors.attentionBorder.withAlpha(darkSurface ? 210 : 165),
      AppColors.chatAccent.withAlpha(darkSurface ? 185 : 145),
    ];
    for (var i = 0; i < 3; i++) {
      final paint = Paint()
        ..color = arcColors[i]
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        arcRect,
        innerAngle + i * (2 * math.pi / 3),
        (2 * math.pi / 3) * 0.68,
        false,
        paint,
      );
    }

    // Orange & Green particles on inner orbit
    final orangeAngle = innerAngle + math.pi * 0.35;
    final greenAngle = innerAngle + math.pi * 1.15;
    final orangeDot = Offset(
      center.dx + innerR * math.cos(orangeAngle),
      center.dy + innerR * math.sin(orangeAngle),
    );
    final greenDot = Offset(
      center.dx + innerR * math.cos(greenAngle),
      center.dy + innerR * math.sin(greenAngle),
    );
    canvas.drawCircle(
      orangeDot,
      3.4,
      Paint()..color = AppColors.attentionBorder,
    );
    canvas.drawCircle(greenDot, 3.4, Paint()..color = AppColors.chatAccent);
  }

  @override
  bool shouldRepaint(covariant _FoxOrbitPainter oldDelegate) =>
      oldDelegate.outerAngle != outerAngle ||
      oldDelegate.innerAngle != innerAngle ||
      oldDelegate.darkSurface != darkSurface;
}

class _FptTriDots extends StatelessWidget {
  const _FptTriDots({required this.controller, required this.reduced});

  final AnimationController controller;
  final bool reduced;

  @override
  Widget build(BuildContext context) {
    const colors = [
      AppColors.assistantPrimary,
      AppColors.attentionBorder,
      AppColors.chatAccent,
    ];
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return SizedBox(
          width: 120,
          height: 20,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 1.5,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      AppColors.borderStrong.withAlpha(150),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var i = 0; i < 3; i++)
                    _buildDot(colors[i], i, reduced ? 0.5 : controller.value),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDot(Color color, int index, double t) {
    final phase = reduced
        ? 0.5
        : 0.5 + 0.5 * math.sin((t * 9 + index * 0.22) * 2 * math.pi);
    final scale = reduced ? 1.0 : 0.78 + 0.42 * phase;
    final alpha = reduced ? 220 : (145 + 110 * phase).round();
    return Transform.scale(
      scale: scale,
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: color.withAlpha(alpha),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// Visual variants for Blue Octo-AI assistant mascot.
enum OctoMascotVariant { fab, header, welcome, badge, typing }

/// Emotional states for Blue Octo-AI assistant mascot.
enum OctoMascotMood { idle, happy, thinking, celebrate, oops }

/// Blue Octo-AI multitask mascot synchronized with Web FE (`AssistantMascot.tsx`).
/// Uses one-shot tap cheer animation (zero idle GPU drain) except in `typing`
/// mode while AI is actively streaming/thinking.
class OctoAiMascot extends StatefulWidget {
  const OctoAiMascot({
    super.key,
    this.variant = OctoMascotVariant.header,
    this.mood = OctoMascotMood.idle,
    this.interactive = false,
    this.onQuipChanged,
  });

  final OctoMascotVariant variant;
  final OctoMascotMood mood;
  final bool interactive;
  final ValueChanged<String>? onQuipChanged;

  static const welcomeQuips = [
    'Sẵn sàng đa nhiệm cùng bạn!',
    'Gửi PDF, DOCX hay TXT mình đọc giúp nhé!',
    'Gõ / để mở lệnh nhanh cực tiện!',
    'Cùng về đích các Chặng nào!',
  ];

  @override
  State<OctoAiMascot> createState() => _OctoAiMascotState();
}

class _OctoAiMascotState extends State<OctoAiMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _quipIndex = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.variant == OctoMascotVariant.typing
          ? const Duration(milliseconds: 1400)
          : const Duration(milliseconds: 520),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTypingAnimation();
  }

  @override
  void didUpdateWidget(covariant OctoAiMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.variant != widget.variant) {
      _controller.duration = widget.variant == OctoMascotVariant.typing
          ? const Duration(milliseconds: 1400)
          : const Duration(milliseconds: 520);
      _syncTypingAnimation();
    }
  }

  void _syncTypingAnimation() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (widget.variant == OctoMascotVariant.typing && !reduced) {
      if (!_controller.isAnimating) _controller.repeat();
    } else if (widget.variant != OctoMascotVariant.typing &&
        _controller.isAnimating &&
        _controller.status == AnimationStatus.forward) {
      // Let one-shot cheer finish naturally.
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _poke() {
    if (!widget.interactive) return;
    if (!MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
    _quipIndex = (_quipIndex + 1) % OctoAiMascot.welcomeQuips.length;
    widget.onQuipChanged?.call(OctoAiMascot.welcomeQuips[_quipIndex]);
  }

  @override
  Widget build(BuildContext context) {
    final size = switch (widget.variant) {
      OctoMascotVariant.welcome => 78.0,
      OctoMascotVariant.fab => 44.0,
      OctoMascotVariant.header => 36.0,
      OctoMascotVariant.typing => 28.0,
      OctoMascotVariant.badge => 20.0,
    };
    final asset = widget.variant == OctoMascotVariant.welcome
        ? MascotAssets.octoMascot
        : MascotAssets.octoAvatar;

    final haloColor = switch (widget.mood) {
      OctoMascotMood.oops => AppColors.dangerSoft,
      OctoMascotMood.celebrate => AppColors.chatSubtle,
      _ => AppColors.assistantSubtle,
    };
    final borderColor = switch (widget.mood) {
      OctoMascotMood.oops => AppColors.dangerBorder,
      OctoMascotMood.celebrate => AppColors.chatBorder,
      _ => AppColors.assistantBorder,
    };

    Widget artwork = AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        double dy = 0;
        double scale = 1.0;
        if (widget.variant == OctoMascotVariant.typing) {
          dy = math.sin(t * 2 * math.pi) * -2.5;
        } else if (t > 0 && t < 1) {
          // One-shot hop-cheer curve
          dy = -math.sin(t * math.pi) * 8.0;
          scale = 1.0 + math.sin(t * math.pi) * 0.08;
        }
        return Transform.translate(
          offset: Offset(0, dy),
          child: Transform.scale(scale: scale, child: child),
        );
      },
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(
          widget.variant == OctoMascotVariant.badge ? 1.5 : 3,
        ),
        decoration: BoxDecoration(
          color: haloColor,
          shape: BoxShape.circle,
          border: Border.all(color: borderColor, width: 1.2),
        ),
        child: ClipOval(
          child: Image.asset(
            asset,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => Icon(
              Icons.auto_awesome_outlined,
              size: size * 0.55,
              color: AppColors.assistantPrimary,
            ),
          ),
        ),
      ),
    );

    if (widget.variant == OctoMascotVariant.typing) {
      artwork = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          artwork,
          const SizedBox(width: 8),
          _FptTriDots(
            controller: _controller,
            reduced: MediaQuery.disableAnimationsOf(context),
          ),
        ],
      );
    }

    if (!widget.interactive) return ExcludeSemantics(child: artwork);
    return Semantics(
      button: true,
      label: 'Chạm vào Octo-AI để xem gợi ý nhanh',
      child: GestureDetector(onTap: _poke, child: artwork),
    );
  }
}

/// Visual variants for Green F-Froggy team chat mascot.
enum FroggyMascotVariant { fab, header, welcome, badge }

/// Green F-Froggy team chat mascot synchronized with Web FE (`ChatMascot.tsx`).
class FroggyChatMascot extends StatefulWidget {
  const FroggyChatMascot({
    super.key,
    this.variant = FroggyMascotVariant.header,
    this.interactive = false,
    this.online = false,
    this.onTapCheer,
  });

  final FroggyMascotVariant variant;
  final bool interactive;
  final bool online;
  final VoidCallback? onTapCheer;

  @override
  State<FroggyChatMascot> createState() => _FroggyChatMascotState();
}

class _FroggyChatMascotState extends State<FroggyChatMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _hop;

  @override
  void initState() {
    super.initState();
    _hop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    );
  }

  @override
  void dispose() {
    _hop.dispose();
    super.dispose();
  }

  void _cheer() {
    if (!widget.interactive) return;
    if (!MediaQuery.disableAnimationsOf(context)) {
      _hop.forward(from: 0);
    }
    widget.onTapCheer?.call();
  }

  @override
  Widget build(BuildContext context) {
    final size = switch (widget.variant) {
      FroggyMascotVariant.welcome => 72.0,
      FroggyMascotVariant.fab => 44.0,
      FroggyMascotVariant.header => 36.0,
      FroggyMascotVariant.badge => 24.0,
    };

    final body = AnimatedBuilder(
      animation: _hop,
      builder: (context, child) {
        final t = _hop.value;
        final dy = (t > 0 && t < 1) ? -math.sin(t * math.pi) * 7.0 : 0.0;
        final scale = (t > 0 && t < 1)
            ? 1.0 + math.sin(t * math.pi) * 0.08
            : 1.0;
        return Transform.translate(
          offset: Offset(0, dy),
          child: Transform.scale(scale: scale, child: child),
        );
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppColors.chatSubtle,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.chatBorder, width: 1.3),
            ),
            child: ClipOval(
              child: Image.asset(
                MascotAssets.froggy,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => Icon(
                  Icons.chat_bubble_outline,
                  size: size * 0.55,
                  color: AppColors.chatPrimary,
                ),
              ),
            ),
          ),
          if (widget.online)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: AppColors.chatAccent,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.surface, width: 1.8),
                ),
              ),
            ),
        ],
      ),
    );

    if (!widget.interactive) return ExcludeSemantics(child: body);
    return Semantics(
      button: true,
      label: 'Chạm vào F-Froggy để chào',
      child: GestureDetector(onTap: _cheer, child: body),
    );
  }
}

/// Animated Academic Fox hero mascot for the full-screen Login header (Mẫu 4).
///
/// Renders the official high-resolution Academic Fox (`MascotAssets.fox`) with:
/// - Breathing FPT tri-color radial halo (brand identity only)
/// - Dual counter-rotating delicate orbital arcs + glowing star particles
/// - Smooth buoyant float, subtle playful tilt, and synced ground shadow
/// - Interactive tap bounce + sparkle burst + light haptic feedback
///
/// Respects `MediaQuery.disableAnimationsOf(context)` and automatically pauses
/// ambient infinite motion in test bindings unless [animate] is `true`.
class AipmsLoginFoxHero extends StatefulWidget {
  const AipmsLoginFoxHero({
    super.key,
    this.stageSize = 112,
    this.animate,
    this.onTapGreet,
  });

  final double stageSize;

  /// Optional override for ambient floating/orbit animation (used in tests).
  final bool? animate;

  /// Optional callback fired whenever the user taps the Fox mascot.
  final VoidCallback? onTapGreet;

  @override
  State<AipmsLoginFoxHero> createState() => _AipmsLoginFoxHeroState();
}

class _AipmsLoginFoxHeroState extends State<AipmsLoginFoxHero>
    with TickerProviderStateMixin {
  static const _ambientDuration = Duration(seconds: 10);

  AnimationController? _ambient;
  late final AnimationController _tapPulse;

  @override
  void initState() {
    super.initState();
    _tapPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
  }

  bool _shouldRunAmbient(BuildContext context) {
    if (!AppMotion.shouldAnimate(context) ||
        !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    if (widget.animate != null) return widget.animate!;
    return WidgetsBinding.instance is WidgetsFlutterBinding;
  }

  void _syncAmbient(BuildContext context) {
    final shouldRun = _shouldRunAmbient(context);
    if (shouldRun) {
      _ambient ??= AnimationController(vsync: this, duration: _ambientDuration);
      if (!_ambient!.isAnimating) {
        _ambient!.repeat();
      }
    } else if (_ambient != null && _ambient!.isAnimating) {
      _ambient!.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAmbient(context);
  }

  @override
  void didUpdateWidget(covariant AipmsLoginFoxHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncAmbient(context);
    }
  }

  @override
  void dispose() {
    _ambient?.dispose();
    _tapPulse.dispose();
    super.dispose();
  }

  void _handleTap() {
    HapticFeedback.lightImpact();
    if (AppMotion.shouldAnimate(context)) {
      _tapPulse.forward(from: 0);
    }
    widget.onTapGreet?.call();
  }

  @override
  Widget build(BuildContext context) {
    final stage = widget.stageSize;
    final foxSize = stage * 0.74;
    final listenable = _ambient != null
        ? Listenable.merge([_ambient!, _tapPulse])
        : _tapPulse;

    final artwork = ExcludeSemantics(
      child: Image.asset(
        MascotAssets.fox,
        width: foxSize,
        height: foxSize,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => Container(
          width: foxSize * 0.78,
          height: foxSize * 0.78,
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.infoBorder),
          ),
          child: const Icon(
            Icons.school_outlined,
            size: 32,
            color: AppColors.primary,
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      label: 'Cáo Học Thuật AI-PMS',
      hint: 'Chạm để tương tác',
      child: GestureDetector(
        key: const Key('login-fox-mascot'),
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: listenable,
            builder: (context, child) {
              final t = _ambient?.value ?? 0.0;
              final tap = _tapPulse.value;
              final floatWave = math.sin(t * 2 * math.pi * 2);
              final floatDy = _ambient == null ? 0.0 : floatWave * -4.2;
              final idleTilt = _ambient == null
                  ? 0.0
                  : math.sin(t * 2 * math.pi) * 0.032;

              // Playful elastic bounce + wiggle on tap.
              final tapActive = tap > 0 && tap < 1;
              final tapScale = tapActive
                  ? 1.0 + math.sin(tap * math.pi) * 0.13
                  : 1.0;
              final tapLift = tapActive ? -math.sin(tap * math.pi) * 6.0 : 0.0;
              final tapWiggle = tapActive
                  ? math.sin(tap * math.pi * 3) * 0.08 * (1 - tap)
                  : 0.0;

              final haloScale = _ambient == null
                  ? 1.0
                  : 0.95 + 0.06 * (0.5 + 0.5 * math.sin(t * 2 * math.pi * 2));
              final shadowScale = (1.0 - (floatDy.abs() / 22.0)).clamp(
                0.76,
                1.0,
              );

              return SizedBox(
                width: stage,
                height: stage,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    // 1. Soft breathing FPT tri-color radial halo.
                    Transform.scale(
                      scale: haloScale,
                      child: Container(
                        width: stage,
                        height: stage,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              AppColors.surface.withAlpha(235),
                              AppColors.infoBg.withAlpha(190),
                              AppColors.attentionBorder.withAlpha(34),
                              Colors.transparent,
                            ],
                            stops: const [0.0, 0.52, 0.78, 1.0],
                          ),
                        ),
                      ),
                    ),
                    // 2. Rotating FPT orbital arcs + twinkling star particles + tap ripple.
                    CustomPaint(
                      key: const Key('login-fox-orbit-paint'),
                      size: Size.square(stage),
                      painter: _LoginFoxOrbitPainter(
                        phase: t,
                        tapProgress: tap,
                      ),
                    ),
                    // 3. Soft ground shadow synced with float height.
                    Positioned(
                      bottom: stage * 0.07,
                      child: Transform.scale(
                        scaleX: shadowScale,
                        scaleY: 0.35,
                        child: Container(
                          width: foxSize * 0.62,
                          height: foxSize * 0.24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.navy.withAlpha(
                              (34 * shadowScale).round(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // 4. Floating & interactive high-res Academic Fox mascot.
                    Transform.translate(
                      offset: Offset(0, floatDy + tapLift - 2),
                      child: Transform.rotate(
                        angle: idleTilt + tapWiggle,
                        child: Transform.scale(scale: tapScale, child: child),
                      ),
                    ),
                  ],
                ),
              );
            },
            child: artwork,
          ),
        ),
      ),
    );
  }
}

class _LoginFoxOrbitPainter extends CustomPainter {
  const _LoginFoxOrbitPainter({required this.phase, required this.tapProgress});

  final double phase;
  final double tapProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.46;
    final innerR = size.width * 0.39;
    final outerAngle = phase * 2 * math.pi;
    final innerAngle = -phase * 2 * math.pi * 1.5;

    // Delicate white-glass inner badge backing.
    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..color = AppColors.surface.withAlpha(185)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..color = AppColors.infoBorder.withAlpha(170)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Outer dashed FPT Blue arc rotating clockwise.
    final dashPaint = Paint()
      ..color = AppColors.assistantPrimary.withAlpha(90)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    const dashCount = 16;
    const step = (2 * math.pi) / dashCount;
    for (var i = 0; i < dashCount; i++) {
      final start = outerAngle + i * step;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerR),
        start,
        step * 0.42,
        false,
        dashPaint,
      );
    }

    // Orbiting FPT brand particles (Blue, Green, Orange).
    final blueOrb = Offset(
      center.dx + outerR * math.cos(outerAngle - 0.5),
      center.dy + outerR * math.sin(outerAngle - 0.5),
    );
    canvas.drawCircle(
      blueOrb,
      3.4,
      Paint()..color = AppColors.assistantPrimary,
    );

    final greenOrb = Offset(
      center.dx + outerR * math.cos(outerAngle + math.pi * 0.85),
      center.dy + outerR * math.sin(outerAngle + math.pi * 0.85),
    );
    canvas.drawCircle(greenOrb, 3.0, Paint()..color = AppColors.chatAccent);

    final orangeStar = Offset(
      center.dx + innerR * math.cos(innerAngle + 0.4),
      center.dy + innerR * math.sin(innerAngle + 0.4),
    );
    _drawFourPointStar(
      canvas,
      orangeStar,
      4.4,
      Paint()..color = AppColors.attentionBorder,
    );

    // Subtle secondary twinkling sparkle at upper-left.
    final twinkle = 0.65 + 0.35 * math.sin(phase * 2 * math.pi * 3);
    final topStar = Offset(
      center.dx - outerR * 0.78,
      center.dy - outerR * 0.68,
    );
    _drawFourPointStar(
      canvas,
      topStar,
      3.8 * twinkle,
      Paint()
        ..color = AppColors.assistantPrimary.withAlpha((210 * twinkle).round()),
    );

    // Expanding interactive ripple & sparkle burst on tap.
    if (tapProgress > 0 && tapProgress < 1) {
      final ease = Curves.easeOut.transform(tapProgress);
      final alpha = ((1.0 - ease) * 190).round().clamp(0, 255);
      final rippleR = innerR + (outerR * 0.22) * ease;
      canvas.drawCircle(
        center,
        rippleR,
        Paint()
          ..color = AppColors.assistantPrimary.withAlpha(alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0 * (1.0 - ease * 0.5),
      );
      for (var i = 0; i < 4; i++) {
        final a = (i * math.pi / 2) + math.pi / 4 + ease * 0.35;
        final dist = innerR + (outerR * 0.28) * ease;
        final pos = Offset(
          center.dx + dist * math.cos(a),
          center.dy + dist * math.sin(a),
        );
        final color = i.isEven
            ? AppColors.attentionBorder
            : AppColors.chatAccent;
        _drawFourPointStar(
          canvas,
          pos,
          4.2 * (1.0 - ease * 0.45),
          Paint()..color = color.withAlpha(alpha),
        );
      }
    }
  }

  void _drawFourPointStar(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint,
  ) {
    final inner = radius * 0.34;
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final r = i.isEven ? radius : inner;
      final angle = (i * math.pi / 4) - math.pi / 2;
      final pt = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _LoginFoxOrbitPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.tapProgress != tapProgress;
}

/// Animated FPT Golden Toad ("Cóc Vàng" — Best Student symbol) hero mascot for
/// the full-screen Login header (Mẫu 2 + Kiểu 2A).
///
/// Renders `MascotAssets.goldenToad` with pure Flutter SDK effects:
/// - Breathing warm golden & academic-blue radial halo
/// - Cream-white glass disc with diagonal metallic shimmer sweep
/// - Dual counter-rotating orbital rings + golden 4-point star & FPT particles
/// - Smooth buoyant float, subtle playful tilt, and synced ground shadow
/// - Interactive tap hop + expanding golden ripple + 6-star celebration burst
///
/// Respects `MediaQuery.disableAnimationsOf(context)` and automatically pauses
/// ambient infinite motion in test bindings unless [animate] is `true`.
class AipmsGoldenToadHero extends StatefulWidget {
  const AipmsGoldenToadHero({
    super.key,
    this.stageSize = 112,
    this.animate,
    this.onTapCelebrate,
  });

  final double stageSize;

  /// Optional override for ambient floating/orbit/shimmer animation (used in tests).
  final bool? animate;

  /// Optional callback fired whenever the user taps the Golden Toad mascot.
  final VoidCallback? onTapCelebrate;

  @override
  State<AipmsGoldenToadHero> createState() => _AipmsGoldenToadHeroState();
}

class _AipmsGoldenToadHeroState extends State<AipmsGoldenToadHero>
    with TickerProviderStateMixin {
  static const _ambientDuration = Duration(seconds: 12);

  AnimationController? _ambient;
  late final AnimationController _tapPulse;

  @override
  void initState() {
    super.initState();
    _tapPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 540),
    );
  }

  bool _shouldRunAmbient(BuildContext context) {
    if (!AppMotion.shouldAnimate(context) ||
        !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    if (widget.animate != null) return widget.animate!;
    return WidgetsBinding.instance is WidgetsFlutterBinding;
  }

  void _syncAmbient(BuildContext context) {
    final shouldRun = _shouldRunAmbient(context);
    if (shouldRun) {
      _ambient ??= AnimationController(vsync: this, duration: _ambientDuration);
      if (!_ambient!.isAnimating) {
        _ambient!.repeat();
      }
    } else if (_ambient != null && _ambient!.isAnimating) {
      _ambient!.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAmbient(context);
  }

  @override
  void didUpdateWidget(covariant AipmsGoldenToadHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncAmbient(context);
    }
  }

  @override
  void dispose() {
    _ambient?.dispose();
    _tapPulse.dispose();
    super.dispose();
  }

  void _handleTap() {
    HapticFeedback.lightImpact();
    if (AppMotion.shouldAnimate(context)) {
      _tapPulse.forward(from: 0);
    }
    widget.onTapCelebrate?.call();
  }

  @override
  Widget build(BuildContext context) {
    final stage = widget.stageSize;
    final toadSize = stage * 0.74;
    final listenable = _ambient != null
        ? Listenable.merge([_ambient!, _tapPulse])
        : _tapPulse;

    final artwork = ExcludeSemantics(
      child: Image.asset(
        MascotAssets.goldenToad,
        width: toadSize,
        height: toadSize,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => Container(
          width: toadSize * 0.78,
          height: toadSize * 0.78,
          decoration: BoxDecoration(
            color: AppColors.warningBg,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.warningBorder),
          ),
          child: const Icon(
            Icons.workspace_premium_outlined,
            size: 32,
            color: AppColors.warning,
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      label: 'Cóc Vàng FPT — Biểu tượng Sinh viên Xuất sắc',
      hint: 'Chạm để tương tác',
      child: GestureDetector(
        key: const Key('login-golden-toad-mascot'),
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: listenable,
            builder: (context, child) {
              final t = _ambient?.value ?? 0.0;
              final tap = _tapPulse.value;
              final floatWave = math.sin(t * 2 * math.pi * 3);
              final floatDy = _ambient == null ? 0.0 : floatWave * -4.2;
              final idleTilt = _ambient == null
                  ? 0.0
                  : math.sin(t * 2 * math.pi * 1.5) * 0.028;

              final tapActive = tap > 0 && tap < 1;
              final tapScale = tapActive
                  ? 1.0 + math.sin(tap * math.pi) * 0.14
                  : 1.0;
              final tapLift = tapActive ? -math.sin(tap * math.pi) * 6.5 : 0.0;
              final tapWiggle = tapActive
                  ? math.sin(tap * math.pi * 3) * 0.08 * (1 - tap)
                  : 0.0;

              final haloScale = _ambient == null
                  ? 1.0
                  : 0.95 + 0.06 * (0.5 + 0.5 * math.sin(t * 2 * math.pi * 2));
              final shadowScale = (1.0 - (floatDy.abs() / 22.0)).clamp(
                0.76,
                1.0,
              );

              return SizedBox(
                width: stage,
                height: stage,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    // 1. Warm golden + academic-blue radiant aura.
                    Transform.scale(
                      scale: haloScale,
                      child: Container(
                        width: stage,
                        height: stage,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              AppColors.warningBg.withAlpha(245),
                              AppColors.warningBorder.withAlpha(110),
                              AppColors.primary.withAlpha(24),
                              Colors.transparent,
                            ],
                            stops: const [0.0, 0.54, 0.78, 1.0],
                          ),
                        ),
                      ),
                    ),
                    // 2. Rotating golden orbital arcs, metallic shimmer & tap stars.
                    CustomPaint(
                      key: const Key('login-golden-toad-orbit-paint'),
                      size: Size.square(stage),
                      painter: _GoldenToadOrbitPainter(
                        phase: t,
                        tapProgress: tap,
                      ),
                    ),
                    // 3. Soft warm ground shadow synced with floating height.
                    Positioned(
                      bottom: stage * 0.09,
                      child: Transform.scale(
                        scaleX: shadowScale,
                        scaleY: 0.34,
                        child: Container(
                          width: toadSize * 0.60,
                          height: toadSize * 0.22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.warningHover.withAlpha(
                              (46 * shadowScale).round(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // 4. Floating & interactive Golden Toad mascot artwork.
                    Transform.translate(
                      offset: Offset(0, floatDy + tapLift - 2),
                      child: Transform.rotate(
                        angle: idleTilt + tapWiggle,
                        child: Transform.scale(scale: tapScale, child: child),
                      ),
                    ),
                  ],
                ),
              );
            },
            child: artwork,
          ),
        ),
      ),
    );
  }
}

class _GoldenToadOrbitPainter extends CustomPainter {
  const _GoldenToadOrbitPainter({
    required this.phase,
    required this.tapProgress,
  });

  final double phase;
  final double tapProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width * 0.46;
    final innerR = size.width * 0.39;
    final outerAngle = phase * 2 * math.pi;
    final innerAngle = -phase * 2 * math.pi * 1.5;

    // 1. Cream-white golden emblem disc with subtle diagonal shimmer sweep.
    final discRect = Rect.fromCircle(center: center, radius: innerR);
    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.surface, AppColors.warningBg],
        ).createShader(discRect),
    );

    // Metallic diagonal shimmer sweeping cleanly every ~4s.
    final shimmerCycle = (phase * 3.0) % 1.0;
    if (shimmerCycle < 0.42) {
      final sweep = (shimmerCycle / 0.42) * 2.2 - 1.1;
      canvas.save();
      canvas.clipPath(Path()..addOval(discRect));
      canvas.translate(center.dx + sweep * innerR * 1.4, center.dy);
      canvas.rotate(0.45);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset.zero,
          width: innerR * 0.48,
          height: innerR * 2.6,
        ),
        Paint()
          ..shader =
              LinearGradient(
                colors: [
                  AppColors.surface.withAlpha(0),
                  AppColors.surface.withAlpha(185),
                  AppColors.surface.withAlpha(0),
                ],
              ).createShader(
                Rect.fromCenter(
                  center: Offset.zero,
                  width: innerR * 0.48,
                  height: innerR * 2.6,
                ),
              ),
      );
      canvas.restore();
    }

    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..color = AppColors.warningBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // 2. Outer dashed golden-amber orbit rotating clockwise.
    final dashPaint = Paint()
      ..color = AppColors.warning.withAlpha(115)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    const dashCount = 16;
    const step = (2 * math.pi) / dashCount;
    for (var i = 0; i < dashCount; i++) {
      final start = outerAngle + i * step;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: outerR),
        start,
        step * 0.42,
        false,
        dashPaint,
      );
    }

    // 3. Orbiting golden & FPT identity particles.
    final goldOrb = Offset(
      center.dx + outerR * math.cos(outerAngle - 0.7),
      center.dy + outerR * math.sin(outerAngle - 0.7),
    );
    canvas.drawCircle(
      goldOrb,
      5.2,
      Paint()..color = AppColors.warningBorder.withAlpha(170),
    );
    canvas.drawCircle(goldOrb, 3.3, Paint()..color = AppColors.warning);

    final blueOrb = Offset(
      center.dx + outerR * math.cos(outerAngle + math.pi * 0.78),
      center.dy + outerR * math.sin(outerAngle + math.pi * 0.78),
    );
    canvas.drawCircle(blueOrb, 3.0, Paint()..color = AppColors.primary);

    final greenOrb = Offset(
      center.dx + innerR * math.cos(innerAngle + math.pi * 1.15),
      center.dy + innerR * math.sin(innerAngle + math.pi * 1.15),
    );
    canvas.drawCircle(greenOrb, 2.8, Paint()..color = AppColors.confirm);

    final orbitStar = Offset(
      center.dx + innerR * math.cos(innerAngle + 0.25),
      center.dy + innerR * math.sin(innerAngle + 0.25),
    );
    _drawStar(canvas, orbitStar, 4.8, Paint()..color = AppColors.warning);

    // Twinkling corner golden star.
    final twinkle = 0.65 + 0.35 * math.sin(phase * 2 * math.pi * 4);
    final cornerStar = Offset(
      center.dx - outerR * 0.80,
      center.dy - outerR * 0.68,
    );
    _drawStar(
      canvas,
      cornerStar,
      4.4 * twinkle,
      Paint()..color = AppColors.warning.withAlpha((220 * twinkle).round()),
    );

    // 4. Interactive golden ripple & 6-star celebration burst on tap.
    if (tapProgress > 0 && tapProgress < 1) {
      final ease = Curves.easeOut.transform(tapProgress);
      final alpha = ((1.0 - ease) * 215).round().clamp(0, 255);
      final rippleR = innerR + (outerR * 0.26) * ease;
      canvas.drawCircle(
        center,
        rippleR,
        Paint()
          ..color = AppColors.warning.withAlpha(alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * (1.0 - ease * 0.5),
      );
      for (var i = 0; i < 6; i++) {
        final a = (i * math.pi / 3) + ease * 0.35;
        final dist = innerR + (outerR * 0.30) * ease;
        final pos = Offset(
          center.dx + dist * math.cos(a),
          center.dy + dist * math.sin(a),
        );
        final color = i % 3 == 0
            ? AppColors.warning
            : (i % 3 == 1 ? AppColors.primary : AppColors.confirm);
        _drawStar(
          canvas,
          pos,
          4.6 * (1.0 - ease * 0.45),
          Paint()..color = color.withAlpha(alpha),
        );
      }
    }
  }

  void _drawStar(Canvas canvas, Offset center, double radius, Paint paint) {
    final inner = radius * 0.34;
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final r = i.isEven ? radius : inner;
      final angle = (i * math.pi / 4) - math.pi / 2;
      final pt = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _GoldenToadOrbitPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.tapProgress != tapProgress;
}
