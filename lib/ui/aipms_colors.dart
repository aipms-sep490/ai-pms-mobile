import 'package:material_ui/material_ui.dart';

/// ThemeExtension holding exact FPT Academic 02 design tokens synchronized 1:1
/// with `docs/mobile/academic/tokens.json` and `AppColors`.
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
    required this.brandOrange,
    required this.brandGreen,
    required this.disabledInk,
    required this.disabledFill,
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
    required this.dangerInk,
    required this.warningStrong,
    required this.warningStrongHover,
    required this.success,
    required this.successHover,
    required this.successInk,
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
    required this.tagSec,
    required this.tagSecBg,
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
  final Color brandOrange;
  final Color brandGreen;
  final Color disabledInk;
  final Color disabledFill;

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
  final Color dangerInk;
  final Color warningStrong;
  final Color warningStrongHover;

  final Color success;
  final Color successHover;
  final Color successInk;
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
  final Color tagSec;
  final Color tagSecBg;

  static const light = AipmsColors(
    canvas: Color(0xFFF6F8FB),
    surface: Color(0xFFFFFFFF),
    subtle: Color(0xFFF1F5F9),
    tableHeaderBg: Color(0xFFF1F5F9),
    hairline: Color(0xFFDFE7EE),
    lineStrong: Color(0xFFCED3DC),
    primary: Color(0xFF0066B3),
    primaryHover: Color(0xFF00538F),
    primarySubtle: Color(0xFFEFF6FF),
    attentionBg: Color(0xFFEFF6FF),
    attentionBorder: Color(0xFFF37021),
    brandOrange: Color(0xFFF37021),
    brandGreen: Color(0xFF0DB14B),
    disabledInk: Color(0xFF526175),
    disabledFill: Color(0xFFDFE7EE),
    navy: Color(0xFF182639),
    navyRaised: Color(0xFF1C2333),
    navyDeep: Color(0xFF111622),
    onNavy: Color(0xFFFFFFFF),
    onNavyMuted: Color(0xFFC4CBD6),
    ink: Color(0xFF182639),
    inkSoft: Color(0xFF3C4757),
    inkMuted: Color(0xFF526175),
    teal: Color(0xFF0DB14B),
    tealSoft: Color(0xFFE8F9F1),
    amber: Color(0xFFFDE68A),
    violet: Color(0xFF6435A8),
    dangerDecorative: Color(0xFFF65C65),
    dangerStrong: Color(0xFFBE2638),
    dangerStrongHover: Color(0xFF94182A),
    dangerInk: Color(0xFFB52033),
    warningStrong: Color(0xFFA16207),
    warningStrongHover: Color(0xFF854D0E),
    success: Color(0xFF0B7B52),
    successHover: Color(0xFF075F3F),
    successInk: Color(0xFF086644),
    successBg: Color(0xFFE8F9F1),
    successBorder: Color(0xFFA7E7C7),
    warningBg: Color(0xFFFFFBEB),
    warningBorder: Color(0xFFFDE68A),
    dangerBg: Color(0xFFFFF1F2),
    dangerBorder: Color(0xFFF8B9C0),
    info: Color(0xFF005B9E),
    infoBg: Color(0xFFEFF6FF),
    infoBorder: Color(0xFFBFDBFE),
    tagSe: Color(0xFF005B9E),
    tagSeBg: Color(0xFFEFF6FF),
    tagUiux: Color(0xFF6D28D9),
    tagUiuxBg: Color(0xFFFAF5FF),
    tagAi: Color(0xFF354B86),
    tagAiBg: Color(0xFFEEF2FA),
    tagQa: Color(0xFF0B7B52),
    tagQaBg: Color(0xFFE8F9F1),
    tagIs: Color(0xFF475569),
    tagIsBg: Color(0xFFF1F5F9),
    tagMkt: Color(0xFF6435A8),
    tagMktBg: Color(0xFFF3EFFF),
    tagSec: Color(0xFF0F766E),
    tagSecBg: Color(0xFFF0FDFA),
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
    Color? brandOrange,
    Color? brandGreen,
    Color? disabledInk,
    Color? disabledFill,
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
    Color? dangerInk,
    Color? warningStrong,
    Color? warningStrongHover,
    Color? success,
    Color? successHover,
    Color? successInk,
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
    Color? tagSec,
    Color? tagSecBg,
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
    brandOrange: brandOrange ?? this.brandOrange,
    brandGreen: brandGreen ?? this.brandGreen,
    disabledInk: disabledInk ?? this.disabledInk,
    disabledFill: disabledFill ?? this.disabledFill,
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
    dangerInk: dangerInk ?? this.dangerInk,
    warningStrong: warningStrong ?? this.warningStrong,
    warningStrongHover: warningStrongHover ?? this.warningStrongHover,
    success: success ?? this.success,
    successHover: successHover ?? this.successHover,
    successInk: successInk ?? this.successInk,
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
    tagSec: tagSec ?? this.tagSec,
    tagSecBg: tagSecBg ?? this.tagSecBg,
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
      brandOrange: mix(brandOrange, other.brandOrange),
      brandGreen: mix(brandGreen, other.brandGreen),
      disabledInk: mix(disabledInk, other.disabledInk),
      disabledFill: mix(disabledFill, other.disabledFill),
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
      dangerInk: mix(dangerInk, other.dangerInk),
      warningStrong: mix(warningStrong, other.warningStrong),
      warningStrongHover: mix(warningStrongHover, other.warningStrongHover),
      success: mix(success, other.success),
      successHover: mix(successHover, other.successHover),
      successInk: mix(successInk, other.successInk),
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
      tagSec: mix(tagSec, other.tagSec),
      tagSecBg: mix(tagSecBg, other.tagSecBg),
    );
  }
}
