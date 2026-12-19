import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'mobile_components.dart';

/// Shared V1 presentation components implementing the AI-PMS Mobile V1 design
/// language (`design_tokens.json` & `THIET_KE.md`) strictly on top of locked
/// FPT Academic tokens (`AppColors` / `AipmsColors`), with full accessibility,
/// reduced-motion compliance, and zero business-logic or mock data.

/// Resolvable V1 primary action color honoring dark mode & high-contrast OS settings.
Color pmsV1ActionColor(BuildContext context) {
  final theme = Theme.of(context);
  return theme.brightness == Brightness.dark ||
          MediaQuery.highContrastOf(context)
      ? theme.colorScheme.primary
      : AppColors.primary;
}

/// V1 Role Header (`05`, `38`, `08`, `45`, `47`, `69`).
///
/// Renders user avatar, bold greeting/title, and crisp role subtitle derived
/// from real assignment data. Only turns the role subtitle into an interactive
/// role-picker button when [onPickRole] is explicitly supplied (multiple roles).
class PmsV1RoleHeader extends StatelessWidget {
  const PmsV1RoleHeader({
    super.key,
    required this.title,
    required this.roleLabel,
    this.subtitle,
    this.onPickRole,
    this.avatar,
    this.trailing,
  });

  final String title;
  final String roleLabel;
  final String? subtitle;
  final VoidCallback? onPickRole;
  final Widget? avatar;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final actionColor = pmsV1ActionColor(context);
    final compact =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(1.0) > 1.35;
    final roleText = Text(
      roleLabel,
      softWrap: true,
      style: TextStyle(
        fontSize: 14,
        height: 1.35,
        fontWeight: FontWeight.w700,
        color: actionColor,
      ),
    );
    final infoColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            softWrap: true,
            style: const TextStyle(
              fontSize: 20,
              height: 1.25,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: AppColors.text,
            ),
          ),
        ),
        if (onPickRole == null)
          Padding(padding: const EdgeInsets.only(top: 2), child: roleText)
        else
          Semantics(
            button: true,
            label: 'Đổi vai trò hiển thị: $roleLabel',
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const Key('v1-role-picker-btn'),
                onTap: onPickRole,
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 36,
                    minWidth: AcademicTokens.minTouch,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: roleText),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: actionColor,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            softWrap: true,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ],
    );

    if (compact && trailing != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (avatar != null) ...[avatar!, const SizedBox(width: 12)],
              Expanded(child: infoColumn),
            ],
          ),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerLeft, child: trailing!),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (avatar != null) ...[avatar!, const SizedBox(width: 12)],
        Expanded(child: infoColumn),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Flexible(flex: 0, child: trailing!),
        ],
      ],
    );
  }
}

/// V1 Campus & Gliding Paper-Plane Hero Banner (`05_leader` & `45_supervisor`).
///
/// Uses layered `campus_no_plane.png` + `plane.png` with a single 580ms gliding
/// entrance on first open, falling back to static `campus.png` when reduced
/// motion or accessible navigation is enabled. Never repeats on forms/docs/tasks.
class PmsV1CampusHeroCard extends StatefulWidget {
  const PmsV1CampusHeroCard({
    super.key,
    required this.title,
    this.subtitle,
    this.badges = const <Widget>[],
    this.bottomContent,
    this.onTap,
    this.ctaLabel,
    this.onCtaPressed,
    this.ctaKey,
  });

  final String title;
  final String? subtitle;
  final List<Widget> badges;
  final Widget? bottomContent;
  final VoidCallback? onTap;
  final String? ctaLabel;
  final VoidCallback? onCtaPressed;
  final Key? ctaKey;

  @override
  State<PmsV1CampusHeroCard> createState() => _PmsV1CampusHeroCardState();
}

class _PmsV1CampusHeroCardState extends State<PmsV1CampusHeroCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _planeCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: AcademicTokens.v1PlaneMs),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final dur = AcademicTokens.v1Motion(context, AcademicTokens.v1PlaneMs);
    if (dur == Duration.zero) {
      _planeCtrl.value = 1.0;
    } else {
      _planeCtrl.duration = dur;
      _planeCtrl.forward();
    }
  }

  @override
  void dispose() {
    _planeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final compactArt = textScale > 1.35;

    final cardContent = ClipRRect(
      borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.campusSkyStart, AppColors.campusSkyEnd],
          ),
          borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
          border: Border.all(color: AppColors.infoBorder),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 354.0;
            final planeSize = (width * 0.11).clamp(28.0, 46.0);
            return Stack(
              children: [
                // Background campus illustration pinned softly to bottom-right
                if (!compactArt)
                  Positioned.fill(
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: ExcludeSemantics(
                        child: Image.asset(
                          reduceMotion
                              ? 'assets/pms_v1/graphics/campus.png'
                              : 'assets/pms_v1/graphics/campus_no_plane.png',
                          fit: BoxFit.cover,
                          width: width,
                          alignment: Alignment.bottomRight,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                // Animated paper plane (1x on open, final pos x=210/354, y=12/168)
                if (!compactArt && !reduceMotion)
                  Positioned.fill(
                    child: ExcludeSemantics(
                      child: AnimatedBuilder(
                        animation: _planeCtrl,
                        builder: (context, child) {
                          final t = Curves.easeOutCubic.transform(
                            _planeCtrl.value,
                          );
                          final targetX = width * (210.0 / 354.0);
                          final x =
                              (width * 0.30) + (targetX - width * 0.30) * t;
                          final y =
                              52.0 - 40.0 * t - math.sin(t * math.pi) * 14;
                          return Stack(
                            children: [
                              Positioned(
                                left: x,
                                top: y,
                                child: Opacity(
                                  opacity: (0.25 + 0.75 * t).clamp(0.0, 1.0),
                                  child: Transform.rotate(
                                    angle: (1 - t) * 0.18,
                                    child: child,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                        child: Image.asset(
                          'assets/pms_v1/graphics/plane.png',
                          width: planeSize,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                // Soft left scrim so Vietnamese text always satisfies >= 4.5:1 WCAG AA
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: const [0.0, 0.58, 1.0],
                        colors: [
                          AppColors.campusSkyStart.withAlpha(235),
                          AppColors.campusSkyStart.withAlpha(170),
                          AppColors.campusSkyStart.withAlpha(15),
                        ],
                      ),
                    ),
                  ),
                ),
                // Foreground real project / role summary content
                Padding(
                  padding: const EdgeInsets.all(AcademicTokens.v1Gutter),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.badges.isNotEmpty) ...[
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: widget.badges,
                        ),
                        const SizedBox(height: 8),
                      ],
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: compactArt ? width : width * 0.68,
                        ),
                        child: Text(
                          widget.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 21,
                            height: 1.24,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.35,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      if (widget.subtitle != null &&
                          widget.subtitle!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: compactArt ? width : width * 0.66,
                          ),
                          child: Text(
                            widget.subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.4,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textSoft,
                            ),
                          ),
                        ),
                      ],
                      if (widget.bottomContent != null) ...[
                        const SizedBox(height: 12),
                        widget.bottomContent!,
                      ],
                      if (widget.ctaLabel != null &&
                          widget.onCtaPressed != null) ...[
                        const SizedBox(height: 14),
                        Material(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(999),
                          elevation: 0,
                          child: InkWell(
                            key: widget.ctaKey,
                            onTap: widget.onCtaPressed,
                            borderRadius: BorderRadius.circular(999),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minHeight: 42,
                                minWidth: AcademicTokens.minTouch,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 10,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        widget.ctaLabel!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 17,
                                      color: AppColors.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );

    if (widget.onTap == null) return cardContent;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
        child: cardContent,
      ),
    );
  }
}

/// V1 Clean White Section Container (`22dp` radius, 1px hairline border, `18dp` inset).
class PmsV1Section extends StatelessWidget {
  const PmsV1Section({
    super.key,
    this.title,
    this.action,
    required this.child,
    this.padding = const EdgeInsets.all(AcademicTokens.v1Gutter),
  });

  final String? title;
  final Widget? action;
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final useTheme =
        theme.brightness == Brightness.dark ||
        MediaQuery.highContrastOf(context);
    return Material(
      color: useTheme ? theme.colorScheme.surface : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
        side: BorderSide(
          color: useTheme ? theme.dividerColor : AppColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null || action != null) ...[
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact =
                      MediaQuery.textScalerOf(context).scale(1.0) > 1.35 ||
                      constraints.maxWidth < 260;
                  final titleNode = title != null
                      ? Semantics(
                          header: true,
                          child: Text(
                            title!,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 17,
                              height: 1.3,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: AppColors.text,
                            ),
                          ),
                        )
                      : null;
                  if (compact && titleNode != null && action != null) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        titleNode,
                        const SizedBox(height: 6),
                        Align(alignment: Alignment.centerLeft, child: action!),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (titleNode != null) Expanded(child: titleNode),
                      if (action != null) ...[
                        if (titleNode != null) const SizedBox(width: 8),
                        Flexible(flex: 0, child: action!),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

/// V1 Compact Section Title Row outside white cards (e.g. `Hôm nay` + `Lịch tuần`).
class PmsV1HeadingRow extends StatelessWidget {
  const PmsV1HeadingRow({
    super.key,
    required this.title,
    this.trailingLabel,
    this.onTrailingTap,
    this.trailing,
  });

  final String title;
  final String? trailingLabel;
  final VoidCallback? onTrailingTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final trailingWidget = trailing != null
        ? trailing!
        : (trailingLabel != null && onTrailingTap != null)
        ? TextButton(
            onPressed: onTrailingTap,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              minimumSize: const Size(AcademicTokens.minTouch, 40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              trailingLabel!,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          )
        : null;
    final titleWidget = Semantics(
      header: true,
      child: Text(
        title,
        softWrap: true,
        style: const TextStyle(
          fontSize: 17,
          height: 1.3,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: AppColors.text,
        ),
      ),
    );
    if (trailingWidget == null) return titleWidget;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            MediaQuery.textScalerOf(context).scale(1.0) > 1.35 ||
            constraints.maxWidth < 260;
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              titleWidget,
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerLeft, child: trailingWidget),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: titleWidget),
            const SizedBox(width: 8),
            Flexible(flex: 0, child: trailingWidget),
          ],
        );
      },
    );
  }
}

/// V1 Clean Hairline Row replacing repetitive nested cards (`08_project`, `69_mentor`).
class PmsV1HairlineRow extends StatelessWidget {
  const PmsV1HairlineRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.trailingTone,
    this.leadingIcon,
    this.leading,
    this.trailing,
    this.onTap,
    this.showDivider = true,
  });

  final String title;
  final String? subtitle;
  final String? trailingText;
  final StatusTone? trailingTone;
  final IconData? leadingIcon;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final trailingColor = trailingTone == null
        ? AppColors.textMuted
        : statusTonePalette(trailingTone!).$1;
    final row = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 12),
                ] else if (leadingIcon != null) ...[
                  Icon(leadingIcon, size: 20, color: AppColors.textMuted),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        softWrap: true,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.35,
                          fontWeight: FontWeight.w600,
                          color: AppColors.text,
                        ),
                      ),
                      if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  trailing!,
                ] else ...[
                  if (trailingText != null &&
                      trailingText!.trim().isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 0,
                      child: Text(
                        trailingText!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: trailingColor,
                        ),
                      ),
                    ),
                  ],
                  if (onTap != null) ...[
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );

    if (!showDivider) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row,
        const Divider(height: 1, thickness: 1, color: AppColors.border),
      ],
    );
  }
}

/// V1 Timeline Agenda Row (`14:00 | [bar] Title / Subtitle >` or action button)
/// used on `05_leader`, `38_member`, and `47_reviewer`.
class PmsV1AgendaRow extends StatelessWidget {
  const PmsV1AgendaRow({
    super.key,
    required this.timeLabel,
    required this.title,
    this.subtitle,
    this.barColor = AppColors.primary,
    this.urgent = false,
    this.actionLabel,
    this.onAction,
    this.onTap,
    this.showDivider = true,
  });

  final String timeLabel;
  final String title;
  final String? subtitle;
  final Color barColor;
  final bool urgent;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final accent = urgent ? AppColors.v1AttentionText : barColor;
    final row = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 56,
                  child: Text(
                    timeLabel,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: urgent
                          ? AppColors.v1AttentionText
                          : AppColors.text,
                    ),
                  ),
                ),
                Container(
                  width: 3.5,
                  height: 36,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        softWrap: true,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                      if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          softWrap: true,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: onAction,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(64, 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          AcademicTokens.radiusControl,
                        ),
                      ),
                    ),
                    child: Text(actionLabel!),
                  ),
                ] else if (onTap != null) ...[
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.textMuted,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    if (!showDivider) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row,
        const Divider(height: 1, thickness: 1, color: AppColors.border),
      ],
    );
  }
}

/// V1 Count Progress (`32sp` percent + `a/b caption` + linear bar).
/// Never invents `0%` when [done] or [total] is null, <= 0, or inconsistent.
class PmsV1CountProgress extends StatelessWidget {
  const PmsV1CountProgress({
    super.key,
    required this.done,
    required this.total,
    required this.caption,
    required this.unavailable,
  });

  final int? done;
  final int? total;
  final String caption;
  final String unavailable;

  @override
  Widget build(BuildContext context) {
    final a = done;
    final b = total;
    if (a == null || b == null || b <= 0 || a < 0 || a > b) {
      return Semantics(
        liveRegion: true,
        child: Text(
          unavailable,
          style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
        ),
      );
    }
    final value = a / b;
    final percent = '${(100 * value).round()}%';
    return Semantics(
      label: caption,
      value: '$a / $b, $percent',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                percent,
                style: const TextStyle(
                  fontSize: 32,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                '$a/$b $caption',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 8,
              backgroundColor: AppColors.surfaceMuted,
              valueColor: AlwaysStoppedAnimation<Color>(
                pmsV1ActionColor(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// V1 Semi-Circle Arc Gauge (`38_member` "Việc của tôi").
///
/// Only draws the arc when real valid counts (`0 <= done <= total` and `total > 0`)
/// or an explicit valid `0..1` [explicitRatio] with [centerValueText] are provided.
/// Never invents `0%` for missing or unavailable backend counts.
class PmsV1ArcGauge extends StatelessWidget {
  const PmsV1ArcGauge({
    super.key,
    this.done,
    this.total,
    this.explicitRatio,
    this.centerValueText,
    this.centerCaption = 'đã hoàn thành',
    this.unavailableText = 'Chưa có dữ liệu tiến độ',
    this.leftValue,
    this.leftLabel,
    this.leftColor = AppColors.primary,
    this.rightValue,
    this.rightLabel,
    this.rightColor = AppColors.confirm,
  });

  final int? done;
  final int? total;
  final double? explicitRatio;
  final String? centerValueText;
  final String centerCaption;
  final String unavailableText;
  final String? leftValue;
  final String? leftLabel;
  final Color leftColor;
  final String? rightValue;
  final String? rightLabel;
  final Color rightColor;

  @override
  Widget build(BuildContext context) {
    final hasCounts =
        done != null &&
        total != null &&
        total! > 0 &&
        done! >= 0 &&
        done! <= total!;
    final ratio = hasCounts
        ? done! / total!
        : (explicitRatio != null && !explicitRatio!.isNaN
              ? explicitRatio!.clamp(0.0, 1.0)
              : null);
    final displayText =
        centerValueText ??
        (hasCounts
            ? '$done/$total'
            : ratio != null
            ? '${(ratio * 100).round()}%'
            : null);

    final duration = AcademicTokens.v1Motion(context, AcademicTokens.v1TrendMs);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ratio == null || displayText == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              unavailableText,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
            ),
          )
        else
          Semantics(
            label: '$centerCaption: $displayText',
            excludeSemantics: true,
            child: TweenAnimationBuilder<double>(
              tween: Tween(
                begin: duration == Duration.zero ? ratio : 0.0,
                end: ratio,
              ),
              duration: duration,
              curve: Curves.easeOutCubic,
              builder: (_, v, _) => SizedBox(
                width: 210,
                height: 124,
                child: CustomPaint(
                  painter: _V1ArcPainter(
                    progress: v,
                    color: pmsV1ActionColor(context),
                    trackColor: AppColors.surfaceMuted,
                    knobFill: AppColors.surface,
                  ),
                  child: Align(
                    alignment: const Alignment(0, 0.58),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          displayText,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 32,
                            height: 1.1,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          centerCaption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (leftLabel != null || rightLabel != null) ...[
          const SizedBox(height: 12),
          const Divider(height: 1, thickness: 1, color: AppColors.border),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              children: [
                if (leftLabel != null)
                  Expanded(
                    child: _ArcStatColumn(
                      value: leftValue ?? '—',
                      label: leftLabel!,
                      color: leftColor,
                    ),
                  ),
                if (leftLabel != null && rightLabel != null)
                  const VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: AppColors.border,
                  ),
                if (rightLabel != null)
                  Expanded(
                    child: _ArcStatColumn(
                      value: rightValue ?? '—',
                      label: rightLabel!,
                      color: rightColor,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ArcStatColumn extends StatelessWidget {
  const _ArcStatColumn({
    required this.value,
    required this.label,
    required this.color,
  });

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        style: TextStyle(
          fontSize: 22,
          height: 1.2,
          fontWeight: FontWeight.w700,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      const SizedBox(height: 2),
      Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
      ),
    ],
  );
}

class _V1ArcPainter extends CustomPainter {
  const _V1ArcPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.knobFill,
  });

  final double progress;
  final Color color;
  final Color trackColor;
  final Color knobFill;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 12.0;
    const startAngle = math.pi * 0.92;
    const sweepTotal = math.pi * 1.16;
    final radius = math.min(
      size.width / 2 - stroke,
      size.height - stroke * 2.4,
    );
    final center = Offset(size.width / 2, size.height - stroke * 2.3);
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, startAngle, sweepTotal, false, trackPaint);

    final clamped = progress.clamp(0.0, 1.0);
    if (clamped <= 0) return;

    final sweep = sweepTotal * clamped;
    final activePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, startAngle, sweep, false, activePaint);

    // Subtle white inner-ring indicator knob at progress tip (matching V1 38_member)
    final tipAngle = startAngle + sweep;
    final tip = Offset(
      center.dx + radius * math.cos(tipAngle),
      center.dy + radius * math.sin(tipAngle),
    );
    canvas.drawCircle(tip, stroke * 0.56, Paint()..color = color);
    canvas.drawCircle(tip, stroke * 0.28, Paint()..color = knobFill);
  }

  @override
  bool shouldRepaint(covariant _V1ArcPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.trackColor != trackColor;
}

/// Step model for [PmsV1Stepper] (supports 2, 3, or N dynamic steps).
enum PmsV1StepState { completed, active, upcoming }

class PmsV1StepItem {
  const PmsV1StepItem({
    required this.label,
    required this.state,
    this.badgeNumber,
    this.onTap,
  });

  final String label;
  final PmsV1StepState state;
  final String? badgeNumber;
  final VoidCallback? onTap;
}

/// Dynamic horizontal V1 stepper (`08_project` & `69_mentor`).
class PmsV1Stepper extends StatelessWidget {
  const PmsV1Stepper({super.key, required this.steps});

  final List<PmsV1StepItem> steps;

  @override
  Widget build(BuildContext context) {
    if (steps.isEmpty) return const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 15),
                child: Container(
                  height: 2.5,
                  color: steps[i - 1].state == PmsV1StepState.completed
                      ? AppColors.confirm
                      : AppColors.border,
                ),
              ),
            ),
          Expanded(
            flex: 2,
            child: _StepNode(index: i + 1, item: steps[i]),
          ),
        ],
      ],
    );
  }
}

class _StepNode extends StatelessWidget {
  const _StepNode({required this.index, required this.item});

  final int index;
  final PmsV1StepItem item;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, halo) = switch (item.state) {
      PmsV1StepState.completed => (
        AppColors.confirm,
        AppColors.surface,
        AppColors.successBg,
      ),
      PmsV1StepState.active => (
        AppColors.primary,
        AppColors.surface,
        AppColors.primarySoft,
      ),
      PmsV1StepState.upcoming => (
        AppColors.surfaceMuted,
        AppColors.textMuted,
        Colors.transparent,
      ),
    };
    final labelColor = switch (item.state) {
      PmsV1StepState.completed => AppColors.confirm,
      PmsV1StepState.active => AppColors.primary,
      PmsV1StepState.upcoming => AppColors.textMuted,
    };

    final node = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(shape: BoxShape.circle, color: halo),
          alignment: Alignment.center,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
            alignment: Alignment.center,
            child: item.state == PmsV1StepState.completed
                ? Icon(Icons.check_rounded, size: 16, color: fg)
                : Text(
                    item.badgeNumber ?? '$index',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          item.label,
          textAlign: TextAlign.center,
          softWrap: true,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.25,
            fontWeight: item.state == PmsV1StepState.upcoming
                ? FontWeight.w500
                : FontWeight.w700,
            color: labelColor,
          ),
        ),
      ],
    );

    if (item.onTap == null) return node;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: item.onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
          child: node,
        ),
      ),
    );
  }
}

/// V1 Underline / Pill Tab Bar (`08_project`: `Tiến độ` | `Hồ sơ` | `Nhóm`).
class PmsV1UnderlineTabs extends StatelessWidget {
  const PmsV1UnderlineTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    this.badgeCounts,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<int?>? badgeCounts;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                selected: i == selectedIndex,
                button: true,
                label: labels[i],
                child: InkWell(
                  key: ValueKey('v1-tab-$i'),
                  onTap: () => onSelected(i),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: AcademicTokens.minTouch,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 11,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  labels[i],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: i == selectedIndex
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: i == selectedIndex
                                        ? AppColors.primary
                                        : AppColors.textMuted,
                                  ),
                                ),
                              ),
                              if (badgeCounts != null &&
                                  i < badgeCounts!.length &&
                                  (badgeCounts![i] ?? 0) > 0) ...[
                                const SizedBox(width: 5),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: i == selectedIndex
                                        ? AppColors.primarySoft
                                        : AppColors.surfaceMuted,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '${badgeCounts![i]}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: i == selectedIndex
                                          ? AppColors.primary
                                          : AppColors.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        AnimatedContainer(
                          duration: AcademicTokens.v1Motion(
                            context,
                            AcademicTokens.v1StateMs,
                          ),
                          height: 3,
                          width: i == selectedIndex ? 54 : 0,
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Destination entry for [PmsV1FloatingNavBar].
class PmsV1NavDestination {
  const PmsV1NavDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final Widget icon;
  final Widget selectedIcon;
  final String label;
}

/// V1 Floating Pill Bottom Navigation Bar (`radius: 31dp`, crisp hairline border,
/// soft floating shadow, `#E8F3FF` active pill highlight, full SafeArea & Semantics).
class PmsV1FloatingNavBar extends StatelessWidget {
  const PmsV1FloatingNavBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final List<PmsV1NavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 360;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(compact ? 8 : 14, 4, compact ? 8 : 14, 10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AcademicTokens.radiusNav),
            border: Border.all(color: AppColors.border),
            boxShadow: const [
              BoxShadow(
                color: AppColors.cardShadow,
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AcademicTokens.radiusNav),
              side: const BorderSide(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AcademicTokens.v1NavContentHeight,
              ),
              child: Row(
                children: [
                  for (var i = 0; i < destinations.length; i++)
                    Expanded(
                      child: _FloatingNavItem(
                        destination: destinations[i],
                        selected: i == selectedIndex,
                        onTap: () => onDestinationSelected(i),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingNavItem extends StatelessWidget {
  const _FloatingNavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final PmsV1NavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primary : AppColors.textMuted;
    return Semantics(
      selected: selected,
      button: true,
      label: destination.label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AcademicTokens.radiusNav),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: AcademicTokens.v1Motion(
                  context,
                  AcademicTokens.v1StateMs,
                ),
                curve: Curves.easeOutCubic,
                width: 48,
                height: 30,
                decoration: BoxDecoration(
                  color: selected ? AppColors.primarySoft : Colors.transparent,
                  borderRadius: BorderRadius.circular(15),
                ),
                alignment: Alignment.center,
                child: IconTheme(
                  data: IconThemeData(size: 22, color: color),
                  child: selected ? destination.selectedIcon : destination.icon,
                ),
              ),
              const SizedBox(height: 3),
              Flexible(
                child: Text(
                  destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.2,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Real multi-period data point for [PmsV1TrendChart].
class PmsV1TrendPoint {
  const PmsV1TrendPoint({required this.label, this.value, this.detail});

  final String label;
  final double?
  value; // null breaks the line (never interpolates missing period!)
  final String? detail;
}

/// Interactive V1 Trend Chart (`05_leader`) strictly backed by real multi-period
/// history. Missing periods (`value == null`) break the line rather than inventing
/// interpolated points. Always offers tap-to-inspect + readable text fallback.
class PmsV1TrendChart extends StatefulWidget {
  const PmsV1TrendChart({
    super.key,
    required this.points,
    this.unit = '%',
    this.unavailableText = 'Chưa đủ dữ liệu lịch sử để vẽ xu hướng.',
  });

  final List<PmsV1TrendPoint> points;
  final String unit;
  final String unavailableText;

  @override
  State<PmsV1TrendChart> createState() => _PmsV1TrendChartState();
}

class _PmsV1TrendChartState extends State<PmsV1TrendChart> {
  int? _selectedIdx;

  @override
  Widget build(BuildContext context) {
    final validPoints = widget.points.where((p) => p.value != null).toList();
    if (validPoints.length < 2) {
      return Text(
        widget.unavailableText,
        style: const TextStyle(fontSize: 13.5, color: AppColors.textMuted),
      );
    }
    final activeIndex =
        _selectedIdx != null &&
            _selectedIdx! >= 0 &&
            _selectedIdx! < widget.points.length &&
            widget.points[_selectedIdx!].value != null
        ? _selectedIdx!
        : widget.points.lastIndexWhere((p) => p.value != null);
    final activePoint = widget.points[activeIndex];
    final dur = AcademicTokens.v1Motion(context, AcademicTokens.v1TrendMs);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label:
              'Xu hướng ${widget.points.length} kỳ. Kỳ chọn ${activePoint.label}: ${activePoint.value?.round()}${widget.unit}',
          child: SizedBox(
            height: 112,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: dur == Duration.zero ? 1.0 : 0.0, end: 1.0),
              duration: dur,
              curve: Curves.easeOutCubic,
              builder: (_, factor, _) => CustomPaint(
                painter: _TrendLinePainter(
                  points: widget.points,
                  activeIndex: activeIndex,
                  factor: factor,
                ),
                size: const Size(double.infinity, 112),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < widget.points.length; i++)
              Expanded(
                child: InkWell(
                  onTap: widget.points[i].value == null
                      ? null
                      : () => setState(() => _selectedIdx = i),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      widget.points[i].label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: i == activeIndex
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: i == activeIndex
                            ? AppColors.primary
                            : AppColors.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (activePoint.detail != null && activePoint.detail!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '${activePoint.label}: ${activePoint.detail}',
            style: const TextStyle(fontSize: 12.5, color: AppColors.textSoft),
          ),
        ],
      ],
    );
  }
}

class _TrendLinePainter extends CustomPainter {
  const _TrendLinePainter({
    required this.points,
    required this.activeIndex,
    required this.factor,
  });

  final List<PmsV1TrendPoint> points;
  final int activeIndex;
  final double factor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    const padX = 16.0;
    const padTop = 14.0;
    const padBottom = 14.0;
    final usableW = math.max(1.0, size.width - padX * 2);
    final usableH = math.max(1.0, size.height - padTop - padBottom);

    // Subtle horizontal guide lines
    final gridPaint = Paint()
      ..color = AppColors.border
      ..strokeWidth = 1;
    for (final frac in const [0.0, 0.5, 1.0]) {
      final y = padTop + usableH * frac;
      canvas.drawLine(Offset(padX, y), Offset(size.width - padX, y), gridPaint);
    }

    final validVals = points.map((p) => p.value).whereType<double>().toList();
    if (validVals.isEmpty) return;
    final minV = math.min(0.0, validVals.reduce(math.min));
    final maxV = math.max(100.0, validVals.reduce(math.max));
    final span = math.max(1.0, maxV - minV);

    Offset posOf(int i, double v) {
      final x = padX + usableW * (i / (points.length - 1));
      final norm = ((v - minV) / span).clamp(0.0, 1.0) * factor;
      final y = padTop + usableH * (1 - norm);
      return Offset(x, y);
    }

    final linePaint = Paint()
      ..shader = const LinearGradient(
        colors: [AppColors.trendStart, AppColors.trendEnd],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Draw contiguous segments (break line whenever a period has null value!)
    final seg = <Offset>[];
    void flushSegment() {
      if (seg.length >= 2) {
        final path = Path()..moveTo(seg.first.dx, seg.first.dy);
        for (var k = 1; k < seg.length; k++) {
          path.lineTo(seg[k].dx, seg[k].dy);
        }
        canvas.drawPath(path, linePaint);
        final fillPath = Path.from(path)
          ..lineTo(seg.last.dx, size.height - padBottom)
          ..lineTo(seg.first.dx, size.height - padBottom)
          ..close();
        canvas.drawPath(
          fillPath,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.primarySoft.withAlpha(190),
                AppColors.surface.withAlpha(0),
              ],
            ).createShader(Rect.fromLTWH(0, padTop, size.width, usableH)),
        );
      }
      seg.clear();
    }

    for (var i = 0; i < points.length; i++) {
      final v = points[i].value;
      if (v == null) {
        flushSegment();
      } else {
        seg.add(posOf(i, v));
      }
    }
    flushSegment();

    // Draw real observation dots
    for (var i = 0; i < points.length; i++) {
      final v = points[i].value;
      if (v == null) continue;
      final p = posOf(i, v);
      if (i == activeIndex) {
        canvas.drawCircle(p, 9, Paint()..color = AppColors.primarySoft);
        canvas.drawCircle(p, 5.5, Paint()..color = AppColors.primary);
      } else {
        canvas.drawCircle(p, 4.5, Paint()..color = AppColors.primary);
        canvas.drawCircle(p, 2.5, Paint()..color = AppColors.surface);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendLinePainter old) =>
      old.activeIndex != activeIndex ||
      old.factor != factor ||
      old.points != points;
}
