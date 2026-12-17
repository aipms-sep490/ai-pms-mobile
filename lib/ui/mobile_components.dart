import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'mascot_widgets.dart';
import 'motion_widgets.dart';

export 'mascot_widgets.dart';

/// Shared Vietnamese role label mapping across all screens.
String roleDisplayName(String role) => switch (role.trim().toUpperCase()) {
  'STUDENT' => 'Sinh viên',
  'LECTURER' => 'Giảng viên',
  'SUPERVISOR' || 'PRIMARY' || 'PRIMARY_SUPERVISOR' => 'GVHD chính',
  'DISCIPLINE_MENTOR' => 'Mentor chuyên ngành',
  'DEPARTMENT_STAFF' => 'Cán bộ bộ môn',
  'HEAD_OF_DEPARTMENT' => 'Trưởng bộ môn',
  'MENTOR' => 'Cố vấn (Mentor)',
  'REVIEWER' => 'Phản biện',
  'COMMITTEE_MEMBER' => 'Thành viên hội đồng',
  'ADMIN' => 'Quản trị viên',
  _ => role,
};

StatusTone roleStatusTone(String role) => switch (role.trim().toUpperCase()) {
  'STUDENT' => StatusTone.primary,
  'LECTURER' ||
  'SUPERVISOR' ||
  'PRIMARY' ||
  'PRIMARY_SUPERVISOR' => StatusTone.info,
  'ADMIN' || 'HEAD_OF_DEPARTMENT' => StatusTone.warning,
  'MENTOR' ||
  'DISCIPLINE_MENTOR' ||
  'REVIEWER' ||
  'DEPARTMENT_STAFF' => StatusTone.success,
  _ => StatusTone.neutral,
};

/// Human-readable short file format pill (`PDF`, `DOCX`, `XLSX`, `ZIP`, `PNG`, ...).
/// Never exposes raw MIME strings like `application/vnd.openxmlformats-officedocument...`.
String humanizeFileFormat(String? contentType, String fileName) {
  final lowerName = fileName.trim().toLowerCase();
  if (lowerName.endsWith('.pdf')) return 'PDF';
  if (lowerName.endsWith('.docx') || lowerName.endsWith('.doc')) return 'DOCX';
  if (lowerName.endsWith('.xlsx') ||
      lowerName.endsWith('.xls') ||
      lowerName.endsWith('.csv')) {
    return lowerName.endsWith('.csv') ? 'CSV' : 'XLSX';
  }
  if (lowerName.endsWith('.pptx') || lowerName.endsWith('.ppt')) return 'PPTX';
  if (lowerName.endsWith('.zip') ||
      lowerName.endsWith('.rar') ||
      lowerName.endsWith('.7z')) {
    return 'ZIP';
  }
  if (lowerName.endsWith('.png')) return 'PNG';
  if (lowerName.endsWith('.jpg') || lowerName.endsWith('.jpeg')) return 'JPG';
  if (lowerName.endsWith('.webp')) return 'WEBP';
  if (lowerName.endsWith('.gif')) return 'GIF';
  if (lowerName.endsWith('.md')) return 'MD';
  if (lowerName.endsWith('.txt')) return 'TXT';
  if (lowerName.endsWith('.json')) return 'JSON';

  final ct = (contentType ?? '').trim().toLowerCase();
  if (ct.contains('pdf')) return 'PDF';
  if (ct.contains('wordprocessingml') || ct.contains('msword')) return 'DOCX';
  if (ct.contains('spreadsheetml') || ct.contains('ms-excel')) return 'XLSX';
  if (ct.contains('presentationml') || ct.contains('powerpoint')) return 'PPTX';
  if (ct.contains('zip') || ct.contains('compressed')) return 'ZIP';
  if (ct.startsWith('image/png')) return 'PNG';
  if (ct.startsWith('image/jpeg') || ct.startsWith('image/jpg')) return 'JPG';
  if (ct.startsWith('image/webp')) return 'WEBP';
  if (ct.startsWith('image/')) return 'ẢNH';
  if (ct.contains('markdown')) return 'MD';
  if (ct.startsWith('text/plain')) return 'TXT';
  if (ct.contains('json')) return 'JSON';
  final dot = lowerName.lastIndexOf('.');
  if (dot > 0 && dot < lowerName.length - 1) {
    final ext = lowerName.substring(dot + 1).toUpperCase();
    if (ext.length <= 5) return ext;
  }
  return 'TỆP';
}

/// Formats byte sizes concisely (`12 KB`, `2.4 MB`).
String formatFileSize(num? raw) {
  if (raw == null || raw < 0) return '';
  if (raw < 1024) return '${raw.round()} B';
  if (raw < 1024 * 1024) return '${(raw / 1024).toStringAsFixed(1)} KB';
  return '${(raw / (1024 * 1024)).toStringAsFixed(2)} MB';
}

/// Official decorative FPT Tri-Ribbon bar (`#0066B3` -> `#0DB14B` -> `#F37021`).
/// Decorative brand identity only; carries no semantic status meaning.
class FptTriRibbonBar extends StatelessWidget {
  const FptTriRibbonBar({super.key, this.height = 3});

  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: height,
      child: Row(
        children: [
          for (final color in AppColors.ribbon)
            Expanded(child: ColoredBox(color: color)),
        ],
      ),
    ),
  );
}

/// Light-first FPT Academic 02 hero card (white surface, 1dp hairline border,
/// optional decorative FPT Tri-Ribbon top accent).
class AcademicHeroCard extends StatelessWidget {
  const AcademicHeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.showRibbon = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool showRibbon;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    elevation: 1,
    shadowColor: AppColors.cardShadow,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
      side: const BorderSide(color: AppColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.42],
          colors: [AppColors.primarySoft.withAlpha(70), AppColors.surface],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showRibbon) const FptTriRibbonBar(),
          Padding(padding: padding, child: child),
        ],
      ),
    ),
  );
}

/// Native horizontal scrolling keeps category controls out of the reading axis.
class HorizontalChoices extends StatelessWidget {
  const HorizontalChoices({
    super.key,
    required this.children,
    this.padding = EdgeInsets.zero,
    this.spacing = 8,
  });
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final double spacing;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: padding,
    physics: const BouncingScrollPhysics(),
    child: Row(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(width: spacing),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: children[i],
          ),
        ],
      ],
    ),
  );
}

enum StatusTone { neutral, primary, success, warning, danger, info }

(Color, Color, Color) statusTonePalette(StatusTone tone) => switch (tone) {
  StatusTone.primary => (
    AppColors.primary,
    AppColors.primarySoft,
    AppColors.infoBorder,
  ),
  StatusTone.success => (
    AppColors.successInk,
    AppColors.successBg,
    AppColors.successBorder,
  ),
  StatusTone.warning => (
    AppColors.warning,
    AppColors.warningBg,
    AppColors.warningBorder,
  ),
  StatusTone.danger => (
    AppColors.dangerInk,
    AppColors.dangerSoft,
    AppColors.dangerBorder,
  ),
  StatusTone.info => (AppColors.info, AppColors.infoBg, AppColors.infoBorder),
  StatusTone.neutral => (
    AppColors.textSoft,
    AppColors.surfaceMuted,
    AppColors.border,
  ),
};

/// Semantic badge matching Web FAMS tinted pill badges with crisp hairline border.
class StatusBadge extends StatelessWidget {
  const StatusBadge(
    this.label, {
    super.key,
    this.tone = StatusTone.neutral,
    this.icon,
  });

  final String label;
  final StatusTone tone;
  final IconData? icon;

  static StatusTone toneForStatus(String? raw) => switch (raw?.toUpperCase()) {
    'DONE' ||
    'COMPLETED' ||
    'ACTIVE' ||
    'ACCEPTED' ||
    'APPROVED' ||
    'PUBLISHED' ||
    'HEALTHY' ||
    'GREEN' ||
    'READY' ||
    'PASS' ||
    'PASSED' ||
    'ELIGIBLE' ||
    'COMPLETE_SECTION' ||
    'VERIFIED' ||
    'ATTENDED' ||
    'RESOLVED' ||
    'REVIEWED' => StatusTone.success,
    'IN_PROGRESS' ||
    'IN_REVIEW' ||
    'UNDER_REVIEW' ||
    'SUBMITTED' ||
    'SCHEDULED' ||
    'LOCKED' ||
    'EXEMPT' ||
    'CLOSED_BY_OVERRIDE' ||
    'OPEN' => StatusTone.info,
    'BLOCKED' ||
    'OVERDUE' ||
    'REJECTED' ||
    'DECLINED' ||
    'ABSENT' ||
    'FAIL' ||
    'FAILED' ||
    'NOT_ELIGIBLE' ||
    'NOT_FOUND' ||
    'REVOKED' ||
    'CRITICAL' ||
    'HIGH' ||
    'RED' ||
    'AT_RISK' => StatusTone.danger,
    'PENDING' ||
    'PENDING_MENTOR_CHECK' ||
    'PENDING_SUPERVISOR_LOCK' ||
    'SECOND_DEFENSE' ||
    'NEEDS_REVIEW' ||
    'REVISE_REQUIRED' ||
    'INVITED' ||
    'TENTATIVE' ||
    'DRAFT' ||
    'MEDIUM' ||
    'YELLOW' ||
    'WATCH' ||
    'WARNING' => StatusTone.warning,
    'INSUFFICIENT_DATA' || 'WITHDRAWN' || 'SUPERSEDED' => StatusTone.neutral,
    _ => StatusTone.neutral,
  };

  @override
  Widget build(BuildContext context) {
    final (fg, bg, border) = statusTonePalette(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Multidisciplinary tag aligned with Web FAMS major colors (SE / UIUX / AI / QA / IS).
class MajorTag extends StatelessWidget {
  const MajorTag(this.label, {super.key, this.code, this.colorHex});

  final String label;
  final String? code;
  final String? colorHex;

  @override
  Widget build(BuildContext context) {
    final custom = _parseHex(colorHex);
    final rawKey = (code ?? label).trim().toUpperCase();
    final tokens = rawKey
        .split(RegExp(r'[^A-Z0-9]+'))
        .where((token) => token.isNotEmpty)
        .toSet();
    bool hasAny(Set<String> candidates) =>
        candidates.any((c) => rawKey == c || tokens.contains(c));
    final customBg = custom != null
        ? Color.alphaBlend(custom.withAlpha(24), AppColors.surface)
        : null;
    final (fg, bg) = custom != null
        ? (_ensureAccessibleForeground(custom, customBg!), customBg)
        : hasAny({'SE', 'IT', 'BE', 'BACKEND', 'FE', 'FRONTEND', 'SOFTWARE'})
        ? (AppColors.tagSe, AppColors.tagSeBg)
        : hasAny({'UI', 'UX', 'UIUX', 'DESIGN', 'GD'})
        ? (AppColors.tagUiux, AppColors.tagUiuxBg)
        : hasAny({'MKT', 'MARKETING'})
        ? (AppColors.tagMkt, AppColors.tagMktBg)
        : hasAny({'AI', 'ML', 'DS', 'DATA'})
        ? (AppColors.tagAi, AppColors.tagAiBg)
        : hasAny({'QA', 'QC', 'TEST', 'TESTING'})
        ? (AppColors.tagQa, AppColors.tagQaBg)
        : hasAny({'IA', 'SEC', 'SECURITY'})
        ? (AppColors.tagSec, AppColors.tagSecBg)
        : (AppColors.tagIs, AppColors.tagIsBg);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: fg.withAlpha(65)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  static double _contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final lighter = la > lb ? la : lb;
    final darker = la > lb ? lb : la;
    return (lighter + 0.05) / (darker + 0.05);
  }

  static Color _ensureAccessibleForeground(Color color, Color bg) {
    var candidate = color;
    var hsl = HSLColor.fromColor(color);
    while (_contrastRatio(candidate, bg) < 4.5 && hsl.lightness > 0.08) {
      hsl = hsl.withLightness((hsl.lightness - 0.06).clamp(0.05, 1.0));
      candidate = hsl.toColor();
    }
    return _contrastRatio(candidate, bg) >= 4.5 ? candidate : AppColors.navy;
  }

  static Color? _parseHex(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().replaceFirst('#', '');
    if (clean.length != 6) return null;
    final parsed = int.tryParse(clean, radix: 16);
    return parsed == null ? null : Color(0xFF000000 | parsed);
  }
}

/// Authority hero panel with subtle depth gradient and FPT Tri-Ribbon top accent.
class NavyHeroCard extends StatelessWidget {
  const NavyHeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.accentColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final haloColor = accentColor ?? AppColors.primary;
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.navyRaised, AppColors.navy, AppColors.navyDeep],
          stops: [0.0, 0.55, 1.0],
        ),
        borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
        border: Border.all(color: AppColors.onNavy.withAlpha(24)),
        boxShadow: const [
          BoxShadow(
            color: AppColors.heroShadow,
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            top: -36,
            right: -28,
            child: IgnorePointer(
              child: Container(
                width: 136,
                height: 136,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: haloColor.withAlpha(28),
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (accentColor == null)
                const FptTriRibbonBar()
              else
                Container(height: 3, color: accentColor),
              Padding(padding: padding, child: child),
            ],
          ),
        ],
      ),
    );
  }
}

/// Compact KPI pill inside a `NavyHeroCard` for consistent Student / Lecturer / Role headers.
class HeroMetricPill extends StatelessWidget {
  const HeroMetricPill({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.highlight = false,
  });

  final String label;
  final String value;
  final IconData? icon;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    excludeSemantics: true,
    label: '$label: $value',
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.onNavy.withAlpha(highlight ? 26 : 16),
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        border: Border.all(
          color: highlight
              ? AppColors.amber.withAlpha(185)
              : AppColors.onNavy.withAlpha(26),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 16,
                  color: highlight ? AppColors.amber : AppColors.onNavyMuted,
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: highlight ? AppColors.amber : AppColors.onNavy,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              height: 1.3,
              color: AppColors.onNavyMuted,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Deterministic initials or icon avatar for team members, chat contacts, participants, and profile.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({
    super.key,
    required this.name,
    this.size = 42,
    this.imageBytes,
    this.onImageError,
    this.isGroup = false,
    this.highlighted = false,
    this.darkSurface = false,
  });

  final String name;
  final double size;
  final Uint8List? imageBytes;
  final VoidCallback? onImageError;
  final bool isGroup;
  final bool highlighted;
  final bool darkSurface;

  static const _palettes = <(Color, Color)>[
    (AppColors.primary, AppColors.primarySoft),
    (AppColors.info, AppColors.infoBg),
    (AppColors.success, AppColors.successBg),
    (AppColors.violet, AppColors.violetSoft),
    (AppColors.warning, AppColors.warningBg),
    (AppColors.tagSec, AppColors.tagSecBg),
  ];

  static String _initialsOf(String raw) {
    final parts = raw
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return String.fromCharCode(parts.first.runes.first).toUpperCase();
    }
    final first = String.fromCharCode(parts.first.runes.first);
    final last = String.fromCharCode(parts.last.runes.first);
    return '$first$last'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final hash = name.codeUnits.fold<int>(0, (acc, c) => acc + c);
    final (fg, bg) = isGroup
        ? (AppColors.primary, AppColors.primarySoft)
        : _palettes[hash % _palettes.length];
    final effectiveBg = darkSurface ? AppColors.navyRaised : bg;
    final effectiveFg = darkSurface ? AppColors.amber : fg;
    final borderColor = highlighted
        ? AppColors.primary
        : darkSurface
        ? AppColors.onNavy.withAlpha(45)
        : fg.withAlpha(60);

    if (imageBytes != null && imageBytes!.isNotEmpty) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: borderColor, width: 2),
        ),
        child: CircleAvatar(
          radius: size / 2,
          backgroundColor: effectiveBg,
          backgroundImage: MemoryImage(imageBytes!),
          onBackgroundImageError: onImageError == null
              ? null
              : (_, _) => onImageError!(),
        ),
      );
    }
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: effectiveBg,
          borderRadius: BorderRadius.circular(isGroup ? size * 0.32 : size / 2),
          border: Border.all(color: borderColor),
        ),
        alignment: Alignment.center,
        child: isGroup
            ? Icon(Icons.groups_outlined, size: size * 0.5, color: effectiveFg)
            : Text(
                _initialsOf(name),
                style: TextStyle(
                  fontSize: (size * 0.36).clamp(12.0, 22.0),
                  fontWeight: FontWeight.w800,
                  color: effectiveFg,
                  letterSpacing: 0.2,
                ),
              ),
      ),
    );
  }
}

/// Model describing a single tile inside `QuickActionGrid`.
class QuickActionItem {
  const QuickActionItem({
    this.key,
    required this.label,
    required this.icon,
    this.subtitle,
    this.tone = StatusTone.primary,
    this.onTap,
    this.badge,
  });

  final Key? key;
  final String label;
  final String? subtitle;
  final IconData icon;
  final StatusTone tone;
  final VoidCallback? onTap;
  final String? badge;
}

/// Responsive 2-column Bento grid for workspace quick actions; auto-stacks cleanly on narrow/2x textScale.
/// Avoids `IntrinsicHeight` so layout remains O(n) and never clips at high textScale.
class QuickActionGrid extends StatelessWidget {
  const QuickActionGrid({super.key, required this.items});

  final List<QuickActionItem> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(14) > 19;
        final singleColumn = largeText || constraints.maxWidth < 310;
        const spacing = 10.0;
        if (singleColumn) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(height: spacing),
                _QuickActionTile(item: items[i]),
              ],
            ],
          );
        }
        final rows = <Widget>[];
        for (var i = 0; i < items.length; i += 2) {
          final hasSecond = i + 1 < items.length;
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _QuickActionTile(item: items[i])),
                  const SizedBox(width: spacing),
                  Expanded(
                    child: hasSecond
                        ? _QuickActionTile(item: items[i + 1])
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
          if (i + 2 < items.length) {
            rows.add(const SizedBox(height: spacing));
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({required this.item});

  final QuickActionItem item;

  @override
  Widget build(BuildContext context) {
    final (fg, bg, border) = statusTonePalette(item.tone);
    final disabled = item.onTap == null;
    return PressableSurface(
      enabled: !disabled,
      child: Material(
        key: item.key,
        color: AppColors.surface,
        elevation: 1,
        shadowColor: AppColors.cardShadow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: disabled ? AppColors.border : border.withAlpha(110),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: item.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 74),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: disabled ? AppColors.surfaceMuted : bg,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        item.icon,
                        size: 20,
                        color: disabled ? AppColors.textMuted : fg,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              item.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.3,
                                fontWeight: FontWeight.w700,
                                color: disabled
                                    ? AppColors.textMuted
                                    : AppColors.text,
                              ),
                            ),
                            if (item.badge != null)
                              StatusBadge(item.badge!, tone: item.tone),
                          ],
                        ),
                        if (item.subtitle != null &&
                            item.subtitle!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            item.subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              height: 1.3,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ],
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

/// Deliberate empty-state card with tinted icon enclosure, heading, optional detail and CTA.
class EmptyStateCard extends StatelessWidget {
  const EmptyStateCard({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = Icons.inbox_outlined,
    this.tone = StatusTone.neutral,
    this.action,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final StatusTone tone;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final (fg, bg, border) = statusTonePalette(tone);
    return Material(
      color: AppColors.surface,
      elevation: 1,
      shadowColor: AppColors.cardShadow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border.withAlpha(110)),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 22, color: fg),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                height: 1.4,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: AppColors.textMuted,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}

/// Structured loading placeholder list (zero animations to stay smooth & test-friendly).
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.itemCount = 3, this.includeHero = false});

  final int itemCount;
  final bool includeHero;

  Widget _bar(double widthFactor, {double height = 12, Color? color}) =>
      FractionallySizedBox(
        widthFactor: widthFactor,
        alignment: Alignment.centerLeft,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: color ?? AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Đang tải dữ liệu',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (includeHero) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _bar(0.35, height: 11, color: AppColors.surfaceMuted),
                const SizedBox(height: 12),
                _bar(0.75, height: 18, color: AppColors.border),
                const SizedBox(height: 14),
                _bar(1.0, height: 8, color: AppColors.surfaceMuted),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        for (var i = 0; i < itemCount; i++) ...[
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
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _bar(0.68, height: 13),
                      const SizedBox(height: 8),
                      _bar(0.45, height: 11),
                      const SizedBox(height: 8),
                      _bar(0.85, height: 11),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (i < itemCount - 1) const SizedBox(height: 10),
        ],
      ],
    ),
  );
}

/// Key-value metadata item for structured detail screens.
class InfoMetaItem {
  const InfoMetaItem({
    required this.label,
    required this.value,
    required this.icon,
    this.tone = StatusTone.neutral,
  });

  final String label;
  final String value;
  final IconData icon;
  final StatusTone tone;
}

/// Clean grouped metadata surface replacing stacked plain-text sections.
class InfoMetaGrid extends StatelessWidget {
  const InfoMetaGrid({super.key, required this.items});

  final List<InfoMetaItem> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Material(
      color: AppColors.surface,
      elevation: 1,
      shadowColor: AppColors.cardShadow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, color: AppColors.border),
                ),
              _InfoMetaRow(item: items[i]),
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoMetaRow extends StatelessWidget {
  const _InfoMetaRow({required this.item});

  final InfoMetaItem item;

  @override
  Widget build(BuildContext context) {
    final (fg, bg, _) = statusTonePalette(item.tone);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(item.icon, size: 17, color: fg),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                item.value,
                style: const TextStyle(
                  fontSize: 14.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Semantic labeled progress bar for projects, milestones, and stage timelines.
class ProgressBarRow extends StatelessWidget {
  const ProgressBarRow({
    super.key,
    required this.label,
    required this.valueLabel,
    required this.progress,
    this.color,
    this.backgroundColor = AppColors.surfaceMuted,
    this.darkSurface = false,
  });

  final String label;
  final String valueLabel;
  final double progress;
  final Color? color;
  final Color backgroundColor;
  final bool darkSurface;

  @override
  Widget build(BuildContext context) {
    final resolvedColor =
        color ?? (darkSurface ? AppColors.teal : AppColors.primary);
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 19;
    final labelStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: darkSurface ? AppColors.onNavyMuted : AppColors.textSoft,
    );
    final valueStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: darkSurface ? AppColors.onNavy : AppColors.navy,
    );
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (largeText)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(label, style: labelStyle),
                Text(valueLabel, style: valueStyle),
              ],
            )
          else
            Row(
              children: [
                Expanded(child: Text(label, style: labelStyle)),
                const SizedBox(width: 8),
                Text(valueLabel, style: valueStyle),
              ],
            ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                minHeight: 7,
                color: resolvedColor,
                backgroundColor: darkSurface
                    ? AppColors.navyRaised
                    : backgroundColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Semantic inline feedback banner (success / danger / info) replacing raw colored status texts.
class FeedbackBanner extends StatelessWidget {
  const FeedbackBanner(
    this.message, {
    super.key,
    this.failed = false,
    this.tone,
  });

  final String message;
  final bool failed;
  final StatusTone? tone;

  @override
  Widget build(BuildContext context) {
    final resolvedTone =
        tone ?? (failed ? StatusTone.danger : StatusTone.success);
    final (fg, bg, border) = statusTonePalette(resolvedTone);
    final icon = switch (resolvedTone) {
      StatusTone.danger => Icons.error_outline,
      StatusTone.warning => Icons.warning_amber_rounded,
      StatusTone.info => Icons.info_outline,
      _ => Icons.check_circle_outline,
    };
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 19, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grouped form card with leading icon header for editors and settings.
class FormSectionCard extends StatelessWidget {
  const FormSectionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    elevation: 1,
    shadowColor: AppColors.cardShadow,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: AppColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Icon(icon, size: 18, color: AppColors.primary),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              title,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                          ),
                          if (subtitle != null && subtitle!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle!,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                ?trailing,
              ],
            ),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );
}

/// Adaptive calendar day/month tile used as leading widget in schedule & calendar lists.
/// Uses flexible width constraints + `FittedBox` so `Th12`/`31` never clip at 2.0x textScale.
class DateBadge extends StatelessWidget {
  const DateBadge({
    super.key,
    required this.day,
    required this.month,
    this.urgent = false,
  });

  final String day;
  final String month;
  final bool urgent;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, maxWidth: 68),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
        decoration: BoxDecoration(
          color: urgent ? AppColors.dangerSoft : AppColors.primarySoft,
          borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
          border: Border.all(
            color: urgent ? AppColors.dangerBorder : AppColors.infoBorder,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                month,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: urgent ? AppColors.danger : AppColors.primary,
                ),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                day,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: urgent ? AppColors.danger : AppColors.navy,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Semantic attention banner following Academic 02 status tones (default waiting amber).
class AttentionBanner extends StatelessWidget {
  const AttentionBanner({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.info_outline,
    this.tone = NoticeTone.waiting,
    this.action,
  });

  final String title;
  final String message;
  final IconData icon;
  final NoticeTone tone;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tone.surface,
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        border: Border.all(color: tone.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: tone.ink.withAlpha(20),
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: Icon(icon, color: tone.ink, size: 18),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: tone.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.48,
                    color: AppColors.textSoft,
                  ),
                ),
                if (action != null) ...[const SizedBox(height: 10), action!],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Reusable Academic 02 file attachment card with short format badge (`PDF`, `DOCX`, ...)
/// and antivirus scan status badge, avoiding raw MIME strings and providing a >=48dp tap target.
class AcademicFileRow extends StatelessWidget {
  const AcademicFileRow({
    super.key,
    required this.fileName,
    this.contentType,
    this.sizeBytes,
    this.scanStatus,
    this.subtitle,
    this.annotationBadge,
    this.trailing,
    this.onTap,
  });

  final String fileName;
  final String? contentType;
  final num? sizeBytes;
  final String? scanStatus;
  final String? subtitle;
  final Widget? annotationBadge;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final format = humanizeFileFormat(contentType, fileName);
    final sizeLabel = formatFileSize(sizeBytes);
    final normalizedScan = (scanStatus ?? '').trim().toUpperCase();
    final blocked =
        normalizedScan == 'QUARANTINED' ||
        normalizedScan == 'INFECTED' ||
        normalizedScan == 'FAILED';
    final scanning =
        normalizedScan == 'SCANNING' || normalizedScan == 'PENDING';
    final iconData = switch (format) {
      'PDF' => Icons.picture_as_pdf_outlined,
      'DOCX' || 'TXT' || 'MD' => Icons.description_outlined,
      'XLSX' || 'CSV' => Icons.table_chart_outlined,
      'ZIP' => Icons.folder_zip_outlined,
      'PNG' || 'JPG' || 'WEBP' || 'GIF' || 'ẢNH' => Icons.image_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
    final formatTone = switch (format) {
      'PDF' => StatusTone.danger,
      'XLSX' || 'CSV' => StatusTone.success,
      'ZIP' => StatusTone.warning,
      _ => StatusTone.info,
    };
    final (formatFg, formatBg, formatBorder) = statusTonePalette(formatTone);
    final iconColor = blocked
        ? AppColors.dangerInk
        : scanning
        ? AppColors.warning
        : formatFg;
    final iconBg = blocked
        ? AppColors.dangerSoft
        : scanning
        ? AppColors.warningBg
        : formatBg;
    final cardBorder = blocked
        ? AppColors.dangerBorder
        : scanning
        ? AppColors.warningBorder
        : (format == 'PDF' ||
                  format == 'XLSX' ||
                  format == 'CSV' ||
                  format == 'ZIP'
              ? formatBorder.withAlpha(170)
              : AppColors.border);

    final scanBadge = normalizedScan.isEmpty
        ? null
        : switch (normalizedScan) {
            'READY' || 'CLEAN' => const StatusBadge(
              'Đã quét an toàn',
              tone: StatusTone.success,
              icon: Icons.verified_user_outlined,
            ),
            'SCANNING' || 'PENDING' => const StatusBadge(
              'Đang quét bảo mật',
              tone: StatusTone.warning,
              icon: Icons.hourglass_top_outlined,
            ),
            'QUARANTINED' || 'INFECTED' || 'FAILED' => const StatusBadge(
              'Đã cách ly',
              tone: StatusTone.danger,
              icon: Icons.gpp_bad_outlined,
            ),
            _ => null,
          };

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
          side: BorderSide(color: cardBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AcademicTokens.minTouch,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: iconBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Icon(iconData, size: 20, color: iconColor),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fileName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            height: 1.35,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            StatusBadge(format, tone: formatTone),
                            if (sizeLabel.isNotEmpty)
                              Text(
                                sizeLabel,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ?scanBadge,
                            ?annotationBadge,
                          ],
                        ),
                        if (subtitle != null &&
                            subtitle!.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 4),
                    trailing!,
                  ] else if (onTap != null) ...[
                    const SizedBox(width: 4),
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: ExcludeSemantics(
                        child: Icon(
                          Icons.visibility_outlined,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact section header row with optional trailing count/action.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing, this.icon});

  final String title;
  final Widget? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Semantics(
          header: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: AppColors.primary),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17.5,
                    height: 1.35,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.25,
                    color: AppColors.navy,
                  ),
                ),
              ),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Compact live connection dot safe for narrow AppBars (320dp @ 2.0x) with accessible tooltip.
class CompactLiveDot extends StatelessWidget {
  const CompactLiveDot({
    super.key,
    required this.connected,
    this.reconnecting = false,
    this.onTap,
  });

  final bool connected;
  final bool reconnecting;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = connected
        ? AppColors.success
        : reconnecting
        ? AppColors.warning
        : AppColors.textMuted;
    final bg = connected
        ? AppColors.successBg
        : reconnecting
        ? AppColors.warningBg
        : AppColors.surfaceMuted;
    final label = connected
        ? 'Trực tiếp (SignalR đang kết nối)'
        : reconnecting
        ? 'Đang kết nối lại realtime…'
        : 'Đồng bộ định kỳ';
    final statusIcon = connected
        ? Icons.wifi
        : reconnecting
        ? Icons.sync
        : Icons.cloud_queue_outlined;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: label,
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: bg,
                  shape: BoxShape.circle,
                  border: Border.all(color: color.withAlpha(110)),
                ),
                alignment: Alignment.center,
                child: Icon(statusIcon, size: 15, color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact identity strip (Project Code + Status + Major tags + optional scope pill).
class EntityIdentityStrip extends StatelessWidget {
  const EntityIdentityStrip({
    super.key,
    required this.code,
    required this.title,
    this.status,
    this.scopeLabel,
    this.majors = const [],
  });

  final String code;
  final String title;
  final String? status;
  final String? scopeLabel;
  final List<(String label, String? code, String? hex)> majors;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StatusBadge(code, tone: StatusTone.primary),
            if (status != null && status!.trim().isNotEmpty)
              StatusBadge(status!, tone: StatusBadge.toneForStatus(status)),
            if (scopeLabel != null && scopeLabel!.trim().isNotEmpty)
              StatusBadge(scopeLabel!, tone: StatusTone.info),
            for (final major in majors)
              MajorTag(major.$1, code: major.$2, colorHex: major.$3),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            height: 1.35,
            fontWeight: FontWeight.w800,
            color: AppColors.navy,
          ),
        ),
      ],
    ),
  );
}

/// Grouped Bento section replacing long flat button walls with clear semantic grouping.
class GroupedBentoSection extends StatelessWidget {
  const GroupedBentoSection({
    super.key,
    required this.title,
    required this.icon,
    required this.items,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final List<QuickActionItem> items;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title, icon: icon, trailing: trailing),
        const SizedBox(height: 10),
        QuickActionGrid(items: items),
      ],
    );
  }
}

/// Branded Orange Academic Fox loader synchronized with Web FE `PageLoading`,
/// respecting `MediaQuery.disableAnimationsOf(context)`.
class AipmsMascotLoader extends StatelessWidget {
  const AipmsMascotLoader({
    super.key,
    this.message = 'Đợi AI-PMS một xíu nhé!',
    this.subtitle,
    this.darkSurface = false,
    this.variant = FoxLoaderVariant.route,
  });

  final String message;
  final String? subtitle;
  final bool darkSurface;
  final FoxLoaderVariant variant;

  @override
  Widget build(BuildContext context) => AipmsFoxLoader(
    title: message,
    subtitle: subtitle,
    darkSurface: darkSurface,
    variant: variant,
  );
}

/// Small live status dot for realtime SignalR connection visibility.
class LiveStatusPill extends StatelessWidget {
  const LiveStatusPill({
    super.key,
    required this.connected,
    this.reconnecting = false,
  });

  final bool connected;
  final bool reconnecting;

  @override
  Widget build(BuildContext context) {
    final color = connected
        ? AppColors.success
        : reconnecting
        ? AppColors.warning
        : AppColors.textMuted;
    final bg = connected
        ? AppColors.successBg
        : reconnecting
        ? AppColors.warningBg
        : AppColors.surfaceMuted;
    final label = connected
        ? 'Trực tiếp'
        : reconnecting
        ? 'Đang nối lại…'
        : 'Đồng bộ định kỳ';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
