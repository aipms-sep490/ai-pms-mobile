import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Official FPT Tri-Mascot asset paths synchronized 1:1 with Web FE (`public/`).
abstract final class MascotAssets {
  static const fox = 'assets/mascots/aipms-mascot.png';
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
            AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final t = reduced ? 0.0 : _controller.value;
                final floatDy = reduced
                    ? 0.0
                    : math.sin(t * 2 * math.pi * 4) * -4.5;
                final haloScale = reduced
                    ? 1.0
                    : 0.96 + 0.06 * (0.5 + 0.5 * math.sin(t * 2 * math.pi * 3));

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
    'Gửi PDF hay ảnh mình đọc giúp nhé!',
    'Gõ / để mở lệnh nhanh cực tiện!',
    'Cùng về đích Review Gate nào!',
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
