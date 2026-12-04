import 'package:material_ui/material_ui.dart';

/// ThemeExtension holding exact FAMS design tokens synchronized 1:1 with
/// `ai-pms-frontend/src/index.css` (`@theme`).
@immutable
class AipmsColors extends ThemeExtension<AipmsColors> {
  const AipmsColors({
    required this.canvas,
    required this.surface,
    required this.subtle,
    required this.tableHeaderBg,
    required this.hairline,
    required this.lineStrong,
    required this.primary,
    required this.primaryHover,
    required this.primarySubtle,
    required this.attentionBg,
    required this.attentionBorder,
    required this.navy,
    required this.navyRaised,
    required this.navyDeep,
    required this.onNavy,
    required this.onNavyMuted,
    required this.ink,
    required this.inkSoft,
    required this.inkMuted,
    required this.teal,
    required this.tealSoft,
    required this.amber,
    required this.violet,
    required this.dangerDecorative,
    required this.dangerStrong,
    required this.dangerStrongHover,
    required this.warningStrong,
    required this.warningStrongHover,
    required this.success,
    required this.successBg,
    required this.successBorder,
    required this.warningBg,
    required this.warningBorder,
    required this.dangerBg,
    required this.dangerBorder,
    required this.info,
    required this.infoBg,
    required this.infoBorder,
    required this.tagSe,
    required this.tagSeBg,
    required this.tagUiux,
    required this.tagUiuxBg,
    required this.tagAi,
    required this.tagAiBg,
    required this.tagQa,
    required this.tagQaBg,
    required this.tagIs,
    required this.tagIsBg,
    required this.tagMkt,
    required this.tagMktBg,
  });

  final Color canvas;
  final Color surface;
  final Color subtle;
  final Color tableHeaderBg;
  final Color hairline;
  final Color lineStrong;

  final Color primary;
  final Color primaryHover;
  final Color primarySubtle;
  final Color attentionBg;
  final Color attentionBorder;

  final Color navy;
  final Color navyRaised;
  final Color navyDeep;
  final Color onNavy;
  final Color onNavyMuted;

  final Color ink;
  final Color inkSoft;
  final Color inkMuted;

  final Color teal;
  final Color tealSoft;
  final Color amber;
  final Color violet;

  final Color dangerDecorative;
  final Color dangerStrong;
  final Color dangerStrongHover;
  final Color warningStrong;
  final Color warningStrongHover;

  final Color success;
  final Color successBg;
  final Color successBorder;
  final Color warningBg;
  final Color warningBorder;
  final Color dangerBg;
  final Color dangerBorder;
  final Color info;
  final Color infoBg;
  final Color infoBorder;

  final Color tagSe;
  final Color tagSeBg;
  final Color tagUiux;
  final Color tagUiuxBg;
  final Color tagAi;
  final Color tagAiBg;
  final Color tagQa;
  final Color tagQaBg;
  final Color tagIs;
  final Color tagIsBg;
  final Color tagMkt;
  final Color tagMktBg;

  static const light = AipmsColors(
    canvas: Color(0xFFF8F9FB),
    surface: Color(0xFFFFFFFF),
    subtle: Color(0xFFF1F5F9),
    tableHeaderBg: Color(0xFFFFF8F4),
    hairline: Color(0xFFE4E7EC),
    lineStrong: Color(0xFFCED3DC),
    primary: Color(0xFFC2410C),
    primaryHover: Color(0xFF9A3412),
    primarySubtle: Color(0xFFFFF3EB),
    attentionBg: Color(0xFFFFF4EA),
    attentionBorder: Color(0xFFF37021),
    navy: Color(0xFF222836),
    navyRaised: Color(0xFF303747),
    navyDeep: Color(0xFF1A1F2B),
    onNavy: Color(0xFFFFFFFF),
    onNavyMuted: Color(0xFFC4CBD6),
    ink: Color(0xFF222836),
    inkSoft: Color(0xFF3C4757),
    inkMuted: Color(0xFF647083),
    teal: Color(0xFF39C58F),
    tealSoft: Color(0xFFE8F9F1),
    amber: Color(0xFFF7AE70),
    violet: Color(0xFF7C3AED),
    dangerDecorative: Color(0xFFF65C65),
    dangerStrong: Color(0xFFBE2638),
    dangerStrongHover: Color(0xFF9F1D2E),
    warningStrong: Color(0xFFA94808),
    warningStrongHover: Color(0xFF873909),
    success: Color(0xFF0B7B52),
    successBg: Color(0xFFE8F9F1),
    successBorder: Color(0xFFA7E7C7),
    warningBg: Color(0xFFFFF8F1),
    warningBorder: Color(0xFFFED7B4),
    dangerBg: Color(0xFFFFF1F2),
    dangerBorder: Color(0xFFF8B9C0),
    info: Color(0xFF1D4ED8),
    infoBg: Color(0xFFEFF6FF),
    infoBorder: Color(0xFFBFDBFE),
    tagSe: Color(0xFF1D4ED8),
    tagSeBg: Color(0xFFEFF6FF),
    tagUiux: Color(0xFF6D28D9),
    tagUiuxBg: Color(0xFFFAF5FF),
    tagAi: Color(0xFFA94808),
    tagAiBg: Color(0xFFFFF8F1),
    tagQa: Color(0xFF0B7B52),
    tagQaBg: Color(0xFFE8F9F1),
    tagIs: Color(0xFF475569),
    tagIsBg: Color(0xFFF1F5F9),
    tagMkt: Color(0xFF9A3412),
    tagMktBg: Color(0xFFFFF3EB),
  );

  static AipmsColors of(BuildContext context) =>
      Theme.of(context).extension<AipmsColors>() ?? light;

  @override
  AipmsColors copyWith({
    Color? canvas,
    Color? surface,
    Color? subtle,
    Color? tableHeaderBg,
    Color? hairline,
    Color? lineStrong,
    Color? primary,
    Color? primaryHover,
    Color? primarySubtle,
    Color? attentionBg,
    Color? attentionBorder,
    Color? navy,
    Color? navyRaised,
    Color? navyDeep,
    Color? onNavy,
    Color? onNavyMuted,
    Color? ink,
    Color? inkSoft,
    Color? inkMuted,
    Color? teal,
    Color? tealSoft,
    Color? amber,
    Color? violet,
    Color? dangerDecorative,
    Color? dangerStrong,
    Color? dangerStrongHover,
    Color? warningStrong,
    Color? warningStrongHover,
    Color? success,
    Color? successBg,
    Color? successBorder,
    Color? warningBg,
    Color? warningBorder,
    Color? dangerBg,
    Color? dangerBorder,
    Color? info,
    Color? infoBg,
    Color? infoBorder,
    Color? tagSe,
    Color? tagSeBg,
    Color? tagUiux,
    Color? tagUiuxBg,
    Color? tagAi,
    Color? tagAiBg,
    Color? tagQa,
    Color? tagQaBg,
    Color? tagIs,
    Color? tagIsBg,
    Color? tagMkt,
    Color? tagMktBg,
  }) => AipmsColors(
    canvas: canvas ?? this.canvas,
    surface: surface ?? this.surface,
    subtle: subtle ?? this.subtle,
    tableHeaderBg: tableHeaderBg ?? this.tableHeaderBg,
    hairline: hairline ?? this.hairline,
    lineStrong: lineStrong ?? this.lineStrong,
    primary: primary ?? this.primary,
    primaryHover: primaryHover ?? this.primaryHover,
    primarySubtle: primarySubtle ?? this.primarySubtle,
    attentionBg: attentionBg ?? this.attentionBg,
    attentionBorder: attentionBorder ?? this.attentionBorder,
    navy: navy ?? this.navy,
    navyRaised: navyRaised ?? this.navyRaised,
    navyDeep: navyDeep ?? this.navyDeep,
    onNavy: onNavy ?? this.onNavy,
    onNavyMuted: onNavyMuted ?? this.onNavyMuted,
    ink: ink ?? this.ink,
    inkSoft: inkSoft ?? this.inkSoft,
    inkMuted: inkMuted ?? this.inkMuted,
    teal: teal ?? this.teal,
    tealSoft: tealSoft ?? this.tealSoft,
    amber: amber ?? this.amber,
    violet: violet ?? this.violet,
    dangerDecorative: dangerDecorative ?? this.dangerDecorative,
    dangerStrong: dangerStrong ?? this.dangerStrong,
    dangerStrongHover: dangerStrongHover ?? this.dangerStrongHover,
    warningStrong: warningStrong ?? this.warningStrong,
    warningStrongHover: warningStrongHover ?? this.warningStrongHover,
    success: success ?? this.success,
    successBg: successBg ?? this.successBg,
    successBorder: successBorder ?? this.successBorder,
    warningBg: warningBg ?? this.warningBg,
    warningBorder: warningBorder ?? this.warningBorder,
    dangerBg: dangerBg ?? this.dangerBg,
    dangerBorder: dangerBorder ?? this.dangerBorder,
    info: info ?? this.info,
    infoBg: infoBg ?? this.infoBg,
    infoBorder: infoBorder ?? this.infoBorder,
    tagSe: tagSe ?? this.tagSe,
    tagSeBg: tagSeBg ?? this.tagSeBg,
    tagUiux: tagUiux ?? this.tagUiux,
    tagUiuxBg: tagUiuxBg ?? this.tagUiuxBg,
    tagAi: tagAi ?? this.tagAi,
    tagAiBg: tagAiBg ?? this.tagAiBg,
    tagQa: tagQa ?? this.tagQa,
    tagQaBg: tagQaBg ?? this.tagQaBg,
    tagIs: tagIs ?? this.tagIs,
    tagIsBg: tagIsBg ?? this.tagIsBg,
    tagMkt: tagMkt ?? this.tagMkt,
    tagMktBg: tagMktBg ?? this.tagMktBg,
  );

  @override
  AipmsColors lerp(ThemeExtension<AipmsColors>? other, double t) {
    if (other is! AipmsColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return AipmsColors(
      canvas: mix(canvas, other.canvas),
      surface: mix(surface, other.surface),
      subtle: mix(subtle, other.subtle),
      tableHeaderBg: mix(tableHeaderBg, other.tableHeaderBg),
      hairline: mix(hairline, other.hairline),
      lineStrong: mix(lineStrong, other.lineStrong),
      primary: mix(primary, other.primary),
      primaryHover: mix(primaryHover, other.primaryHover),
      primarySubtle: mix(primarySubtle, other.primarySubtle),
      attentionBg: mix(attentionBg, other.attentionBg),
      attentionBorder: mix(attentionBorder, other.attentionBorder),
      navy: mix(navy, other.navy),
      navyRaised: mix(navyRaised, other.navyRaised),
      navyDeep: mix(navyDeep, other.navyDeep),
      onNavy: mix(onNavy, other.onNavy),
      onNavyMuted: mix(onNavyMuted, other.onNavyMuted),
      ink: mix(ink, other.ink),
      inkSoft: mix(inkSoft, other.inkSoft),
      inkMuted: mix(inkMuted, other.inkMuted),
      teal: mix(teal, other.teal),
      tealSoft: mix(tealSoft, other.tealSoft),
      amber: mix(amber, other.amber),
      violet: mix(violet, other.violet),
      dangerDecorative: mix(dangerDecorative, other.dangerDecorative),
      dangerStrong: mix(dangerStrong, other.dangerStrong),
      dangerStrongHover: mix(dangerStrongHover, other.dangerStrongHover),
      warningStrong: mix(warningStrong, other.warningStrong),
      warningStrongHover: mix(warningStrongHover, other.warningStrongHover),
      success: mix(success, other.success),
      successBg: mix(successBg, other.successBg),
      successBorder: mix(successBorder, other.successBorder),
      warningBg: mix(warningBg, other.warningBg),
      warningBorder: mix(warningBorder, other.warningBorder),
      dangerBg: mix(dangerBg, other.dangerBg),
      dangerBorder: mix(dangerBorder, other.dangerBorder),
      info: mix(info, other.info),
      infoBg: mix(infoBg, other.infoBg),
      infoBorder: mix(infoBorder, other.infoBorder),
      tagSe: mix(tagSe, other.tagSe),
      tagSeBg: mix(tagSeBg, other.tagSeBg),
      tagUiux: mix(tagUiux, other.tagUiux),
      tagUiuxBg: mix(tagUiuxBg, other.tagUiuxBg),
      tagAi: mix(tagAi, other.tagAi),
      tagAiBg: mix(tagAiBg, other.tagAiBg),
      tagQa: mix(tagQa, other.tagQa),
      tagQaBg: mix(tagQaBg, other.tagQaBg),
      tagIs: mix(tagIs, other.tagIs),
      tagIsBg: mix(tagIsBg, other.tagIsBg),
      tagMkt: mix(tagMkt, other.tagMkt),
      tagMktBg: mix(tagMktBg, other.tagMktBg),
    );
  }
}
