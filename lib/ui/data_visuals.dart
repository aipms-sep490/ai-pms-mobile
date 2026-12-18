import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'mobile_components.dart';

/// Zero-dependency animated radial progress ring (donut gauge) built strictly
/// with FPT Academic Edition design tokens and reduced-motion accessibility.
class AcademicProgressRing extends StatelessWidget {
  const AcademicProgressRing({
    super.key,
    required this.progress,
    this.size = 64,
    this.strokeWidth = 6.5,
    this.color = AppColors.primary,
    this.trackColor = AppColors.border,
    this.centerLabel,
    this.caption,
  });

  final double progress;
  final double size;
  final double strokeWidth;
  final Color color;
  final Color trackColor;
  final String? centerLabel;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    final pct = (clamped * 100).round();
    final label = centerLabel ?? '$pct%';
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    Widget buildRing(double value) => SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ProgressRingPainter(
          progress: value,
          strokeWidth: strokeWidth,
          color: color,
          trackColor: trackColor,
        ),
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(strokeWidth + 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: size >= 64 ? 15.5 : 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (caption != null && caption!.isNotEmpty)
                    Text(
                      caption!,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return Semantics(
      label: caption == null ? 'Tiến độ $label' : '$caption: $label',
      child: ExcludeSemantics(
        child: reduceMotion
            ? buildRing(clamped)
            : TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.0, end: clamped),
                duration: const Duration(milliseconds: 520),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => buildRing(v),
              ),
      ),
    );
  }
}

class _ProgressRingPainter extends CustomPainter {
  const _ProgressRingPainter({
    required this.progress,
    required this.strokeWidth,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final double strokeWidth;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    if (radius <= 0) return;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0) return;
    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.strokeWidth != strokeWidth;
}

/// Segment data point for [SegmentedDistributionBar].
class DistributionSegment {
  const DistributionSegment({
    required this.label,
    required this.count,
    required this.color,
    this.selected = false,
    this.onTap,
  });

  final String label;
  final int count;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;
}

/// Compact proportional horizontal stacked bar chart with clean interactive
/// legend pills (used for Task status, Risk health, Lecturer workload, Attendance).
class SegmentedDistributionBar extends StatelessWidget {
  const SegmentedDistributionBar({
    super.key,
    required this.segments,
    this.title,
    this.trailing,
    this.barHeight = 10,
    this.showZeroSegmentsInLegend = false,
  });

  final List<DistributionSegment> segments;
  final String? title;
  final Widget? trailing;
  final double barHeight;
  final bool showZeroSegmentsInLegend;

  @override
  Widget build(BuildContext context) {
    final total = segments.fold<int>(0, (sum, s) => sum + math.max(0, s.count));
    final visibleLegend = segments
        .where((s) => showZeroSegmentsInLegend || s.count > 0 || s.selected)
        .toList();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null || trailing != null) ...[
          Row(
            children: [
              if (title != null)
                Expanded(
                  child: Text(
                    title!,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
        ],
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: Container(
            height: barHeight,
            color: AppColors.surfaceMuted,
            child: total <= 0
                ? const SizedBox.shrink()
                : TweenAnimationBuilder<double>(
                    tween: Tween(begin: reduceMotion ? 1.0 : 0.0, end: 1.0),
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    builder: (_, factor, _) => CustomPaint(
                      painter: _SegmentedBarPainter(
                        segments: segments,
                        total: total,
                        factor: factor,
                      ),
                      size: Size(double.infinity, barHeight),
                    ),
                  ),
          ),
        ),
        if (visibleLegend.isNotEmpty) ...[
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final seg in visibleLegend) _LegendPill(segment: seg),
            ],
          ),
        ],
      ],
    );
  }
}

class _SegmentedBarPainter extends CustomPainter {
  const _SegmentedBarPainter({
    required this.segments,
    required this.total,
    required this.factor,
  });

  final List<DistributionSegment> segments;
  final int total;
  final double factor;

  @override
  void paint(Canvas canvas, Size size) {
    if (total <= 0 || size.width <= 0) return;
    final active = segments.where((s) => s.count > 0).toList();
    if (active.isEmpty) return;
    const gap = 2.0;
    final totalGaps = gap * math.max(0, active.length - 1);
    final usable = math.max(0.0, (size.width - totalGaps) * factor);
    var x = 0.0;
    for (var i = 0; i < active.length; i++) {
      final seg = active[i];
      final w = usable * (seg.count / total);
      if (w > 0) {
        final rect = Rect.fromLTWH(x, 0, w, size.height);
        canvas.drawRect(rect, Paint()..color = seg.color);
        x += w + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SegmentedBarPainter old) {
    if (old.total != total ||
        old.factor != factor ||
        old.segments.length != segments.length) {
      return true;
    }
    for (var i = 0; i < segments.length; i++) {
      if (old.segments[i].count != segments[i].count ||
          old.segments[i].color != segments[i].color) {
        return true;
      }
    }
    return false;
  }
}

class _LegendPill extends StatelessWidget {
  const _LegendPill({required this.segment});

  final DistributionSegment segment;

  @override
  Widget build(BuildContext context) {
    final child = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: segment.selected
            ? segment.color.withAlpha(28)
            : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: segment.selected ? segment.color : AppColors.border,
          width: segment.selected ? 1.3 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: segment.color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${segment.label}: ${segment.count}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: segment.selected
                    ? FontWeight.w700
                    : FontWeight.w600,
                color: segment.selected ? AppColors.navy : AppColors.textSoft,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
    if (segment.onTap == null) return child;
    return Semantics(
      button: true,
      selected: segment.selected,
      label: '${segment.label} (${segment.count})',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: segment.onTap,
        child: child,
      ),
    );
  }
}

/// Visual state of a node in [VisualFlowStepper].
enum FlowStepState { completed, active, pending, blocked }

/// Step descriptor for [VisualFlowStepper].
class FlowStepNode {
  const FlowStepNode({
    required this.label,
    required this.state,
    this.caption,
    this.onTap,
  });

  final String label;
  final FlowStepState state;
  final String? caption;
  final VoidCallback? onTap;
}

/// Connected horizontal process diagram for multi-stage flows (Mốc 1–4,
/// Final Handover steps: Box Voting → Mentor MKT → GVHD Xác nhận).
class VisualFlowStepper extends StatelessWidget {
  const VisualFlowStepper({super.key, required this.steps});

  final List<FlowStepNode> steps;

  @override
  Widget build(BuildContext context) {
    if (steps.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < steps.length; i++) ...[
            Expanded(
              child: _FlowStepItem(index: i + 1, node: steps[i]),
            ),
            if (i < steps.length - 1)
              Padding(
                padding: const EdgeInsets.only(top: 13),
                child: SizedBox(
                  width: 18,
                  height: 2.5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: steps[i].state == FlowStepState.completed
                          ? AppColors.success
                          : AppColors.border,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _FlowStepItem extends StatelessWidget {
  const _FlowStepItem({required this.index, required this.node});

  final int index;
  final FlowStepNode node;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (node.state) {
      FlowStepState.completed => (
        AppColors.success,
        AppColors.surface,
        AppColors.success,
      ),
      FlowStepState.active => (
        AppColors.primary,
        AppColors.surface,
        AppColors.primary,
      ),
      FlowStepState.blocked => (
        AppColors.dangerSoft,
        AppColors.danger,
        AppColors.dangerBorder,
      ),
      FlowStepState.pending => (
        AppColors.surfaceMuted,
        AppColors.textMuted,
        AppColors.border,
      ),
    };
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: Border.all(color: border, width: 1.5),
          ),
          alignment: Alignment.center,
          child: switch (node.state) {
            FlowStepState.completed => Icon(Icons.check, size: 16, color: fg),
            FlowStepState.blocked => Icon(
              Icons.priority_high,
              size: 16,
              color: fg,
            ),
            _ => Text(
              '$index',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: fg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          },
        ),
        const SizedBox(height: 6),
        Text(
          node.label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            height: 1.25,
            fontWeight: node.state == FlowStepState.active
                ? FontWeight.w800
                : FontWeight.w600,
            color: node.state == FlowStepState.pending
                ? AppColors.textMuted
                : AppColors.navy,
          ),
        ),
        if (node.caption != null && node.caption!.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            node.caption!,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
          ),
        ],
      ],
    );
    if (node.onTap == null) return content;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: node.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: content,
      ),
    );
  }
}

/// Reusable tone helper for consistent badge/chart mapping.
Color chartColorForTone(StatusTone tone) => switch (tone) {
  StatusTone.primary => AppColors.primary,
  StatusTone.success => AppColors.success,
  StatusTone.warning => AppColors.warning,
  StatusTone.danger => AppColors.danger,
  StatusTone.info => AppColors.info,
  StatusTone.neutral => AppColors.textMuted,
};
