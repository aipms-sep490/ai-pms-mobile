import 'package:material_ui/material_ui.dart';

import 'aipms_colors.dart';

/// Shared geometry and spacing tokens from FPT Academic 02 (`docs/mobile/academic/tokens.json`).
abstract final class AcademicTokens {
  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;

  static const double radiusControl = 14;
  static const double radiusCard = 22;
  static const double radiusSheet = 28;
  static const double radiusNav = 31;
  static const double v1Gutter = 18;
  static const double v1NavContentHeight = 68;

  static const int v1StateMs = 160;
  static const int v1SheetMs = 220;
  static const int v1ScreenMs = 250;
  static const int v1TrendMs = 600;
  static const int v1PlaneMs = 580;

  static const double strokeWidth = 1;
  static const double minTouch = 48;

  /// Horizontal screen gutter: 18dp V1 standard, 12dp on narrow (< 360dp) screens.
  static double edgePadding(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 360 ? space12 : v1Gutter;

  /// Reduced-motion helper honoring both `disableAnimations` & `accessibleNavigation`.
  static Duration v1Motion(BuildContext context, int milliseconds) {
    final media = MediaQuery.of(context);
    return media.disableAnimations || media.accessibleNavigation
        ? Duration.zero
        : Duration(milliseconds: milliseconds);
  }
}

/// Unified FPT Academic 02 color tokens synchronized 1:1 with `docs/mobile/academic/tokens.json`.
///
/// Color governance:
/// - **Primary Action (Blue):** `#0066B3` (pressed `#00538F`) for navigation, save, send, submit.
/// - **Confirmation Action (Green):** `#0B7B52` (pressed `#075F3F`) for approve, accept, confirm final.
/// - **Danger Action (Red):** `#BE2638` (pressed `#94182A`) for return-for-revision, delete, destructive confirm.
/// - **Waiting / Warning Status (Amber):** `#A16207` on `#FFFBEB` (never for buttons).
/// - **FPT Brand Orange (`#F37021`):** strictly decorative brand identity (logo, tri-ribbon, wave, fox).
///   NEVER used for CTA buttons, small text, or status warnings.
abstract final class AppColors {
  // Canvas, Surfaces & Borders
  static const background = Color(0xFFF6F8FB); // color.canvas
  static const surface = Color(0xFFFFFFFF); // color.surface
  static const surfaceMuted = Color(0xFFF1F5F9); // color.subtle
  static const warmTint = Color(0xFFF6F8FB); // calm light surface tint
  static const tableHeaderBg = Color(0xFFF1F5F9); // neutral table header bg

  static const border = Color(0xFFDFE7EE); // color.border
  static const borderStrong = Color(0xFFCED3DC); // color.borderStrong

  // Ink / Typography Hierarchy
  static const text = Color(0xFF182639); // color.ink
  static const textSoft = Color(0xFF3C4757); // color.inkSoft
  static const textMuted = Color(0xFF526175); // color.inkMuted

  // Disabled States (explicit fill + accessible ink, never opacity-only)
  static const disabledInk = Color(0xFF526175); // color.disabledInk
  static const disabledFill = Color(0xFFDFE7EE); // color.disabledFill

  // Primary Action Intent (Academic Blue)
  static const primary = Color(0xFF0066B3); // color.primary
  static const primaryHover = Color(0xFF00538F); // color.primaryHover
  static const primarySoft = Color(0xFFEFF6FF); // color.primarySubtle
  static const attentionBg = Color(0xFFEFF6FF); // calm info attention surface

  // Brand Identity & FPT Tri-Ribbon (decorative only: Blue -> Green -> Orange)
  static const brandGreen = Color(0xFF0DB14B); // color.brandGreen
  static const brandOrange = Color(
    0xFFF37021,
  ); // color.brandOrange (decorative)
  static const attentionBorder = Color(
    0xFFF37021,
  ); // decorative FPT brand orange alias
  static const ribbon = <Color>[primary, brandGreen, brandOrange];

  // Deep Ink & Video Call Dark Stage (`color.call`)
  static const navy = Color(0xFF182639); // color.ink
  static const navyDeep = Color(0xFF111622); // color.call[0]
  static const navyRaised = Color(0xFF1C2333); // color.call[1]
  static const callStage = Color(0xFF111622); // color.call[0]
  static const callSurface = Color(0xFF1C2333); // color.call[1]
  static const onNavy = Color(0xFFFFFFFF);
  static const onNavyMuted = Color(0xFFC4CBD6);

  // Decorative Accents
  static const teal = Color(0xFF0DB14B); // FPT Green decorative accent
  static const tealSoft = Color(0xFFE8F9F1);
  static const amber = Color(0xFFFDE68A); // light decorative accent on dark
  static const violet = Color(0xFF6435A8); // MKT / creative accent
  static const violetSoft = Color(0xFFF3EFFF);
  static const violetBorder = Color(0xFFDDD6FE);

  // Confirmation Action & Success Status (Academic Green)
  static const confirm = Color(0xFF0B7B52); // color.success
  static const confirmHover = Color(0xFF075F3F); // color.successPressed
  static const success = Color(0xFF0B7B52); // color.success
  static const successInk = Color(
    0xFF086644,
  ); // color.successInk (on successBg)
  static const successBg = Color(0xFFE8F9F1); // color.successSurface
  static const successBorder = Color(0xFFA7E7C7);

  // Waiting / Warning Status (Academic Amber — never for primary buttons)
  static const warning = Color(0xFFA16207); // color.warning (4.75:1 on #FFFBEB)
  static const warningHover = Color(0xFF854D0E);
  static const warningBg = Color(0xFFFFFBEB); // color.warningSurface
  static const warningBorder = Color(0xFFFDE68A);

  // Danger Action & Problem Status (Academic Red)
  static const dangerDecorative = Color(0xFFF65C65); // non-text decorative only
  static const danger = Color(0xFFBE2638); // color.danger (5.96:1 w/ white)
  static const dangerHover = Color(0xFF94182A); // color.dangerPressed
  static const dangerInk = Color(0xFFB52033); // color.dangerInk (5.94:1 on bg)
  static const dangerSoft = Color(0xFFFFF1F2); // color.dangerSurface
  static const dangerBorder = Color(0xFFF8B9C0);

  // Informational Status
  static const info = Color(0xFF005B9E); // color.info (6.45:1 on #EFF6FF)
  static const infoBg = Color(0xFFEFF6FF); // color.infoSurface
  static const infoBorder = Color(0xFFBFDBFE);

  // Multidisciplinary Major Tags (decoupled from status colors!)
  static const tagSe = Color(0xFF005B9E); // color.major.SE / IT
  static const tagSeBg = Color(0xFFEFF6FF);
  static const tagMkt = Color(0xFF6435A8); // color.major.MKT (purple, 7.11:1)
  static const tagMktBg = Color(0xFFF3EFFF); // color.majorMktSurface
  static const tagUiux = Color(0xFF6D28D9); // color.major.UIUX
  static const tagUiuxBg = Color(0xFFFAF5FF);
  static const tagAi = Color(0xFF354B86); // color.major.AI
  static const tagAiBg = Color(0xFFEEF2FA);
  static const tagQa = Color(0xFF0B7B52); // color.major.QA
  static const tagQaBg = Color(0xFFE8F9F1);
  static const tagSec = Color(0xFF0F766E); // color.major.SEC
  static const tagSecBg = Color(0xFFF0FDFA);
  static const tagIs = Color(0xFF475569); // color.major.IS
  static const tagIsBg = Color(0xFFF1F5F9);

  // FPT Tri-Mascot Palettes (`color.octo` & `color.froggy`)
  static const assistantPrimary = Color(0xFF0066B3);
  static const assistantHover = Color(0xFF00538F);
  static const assistantDeep = Color(0xFF0F294A);
  static const assistantAccent = Color(0xFF0EA5E9);
  static const assistantSubtle = Color(0xFFEFF6FF);
  static const assistantBorder = Color(0xFFBFDBFE);

  static const chatPrimary = Color(0xFF0B7B52);
  static const chatDeep = Color(0xFF064E3B);
  static const chatAccent = Color(0xFF0DB14B);
  static const chatSubtle = Color(0xFFE8F9F1);
  static const chatBorder = Color(0xFFA7E7C7);

  // Subtle academic shadows
  static const cardShadow = Color(0x0E182639);
  static const heroShadow = Color(0x1E111622);
  static const primaryShadow = Color(0x280066B3);

  // V1 illustration, trend & semantic accent tokens (mapped alongside locked FPT tokens)
  static const campusSkyStart = Color(0xFFEEF7FF);
  static const campusSkyEnd = Color(0xFFAEDBFF);
  static const trendStart = Color(0xFF008EEC);
  static const trendEnd = Color(0xFF075BC1);
  static const v1AttentionText = Color(0xFFB94F08);
  static const v1ErrorText = Color(0xFF913B06);
  static const v1ErrorSurface = Color(0xFFFFF4E8);
}

/// Three semantic button intents in FPT Academic 02 (decoupled from status tones).
enum ActionIntent {
  /// Default primary action: login, save, create, submit, request, open portal, retry.
  primary(AppColors.primary, AppColors.primaryHover),

  /// Positive academic/workflow confirmation: approve task, accept invite, confirm MKT, confirm final.
  confirm(AppColors.confirm, AppColors.confirmHover),

  /// Destructive or return-for-revision confirmation inside a dedicated dialog/sheet.
  danger(AppColors.danger, AppColors.dangerHover);

  const ActionIntent(this.normal, this.pressed);

  final Color normal;
  final Color pressed;

  ButtonStyle get style =>
      FilledButton.styleFrom(
        minimumSize: const Size(
          AcademicTokens.minTouch,
          AcademicTokens.minTouch,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        foregroundColor: AppColors.surface,
        disabledForegroundColor: AppColors.disabledInk,
        disabledBackgroundColor: AppColors.disabledFill,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        ),
      ).copyWith(
        backgroundColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.disabledFill;
          }
          if (states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.hovered)) {
            return pressed;
          }
          return normal;
        }),
        overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
        side: WidgetStateProperty.resolveWith<BorderSide?>(
          (states) => states.contains(WidgetState.focused)
              ? const BorderSide(color: AppColors.text, width: 3)
              : null,
        ),
      );
}

/// Four semantic status notice tones in FPT Academic 02 (always paired with icon + text).
enum NoticeTone {
  info(
    AppColors.info,
    AppColors.infoBg,
    AppColors.infoBorder,
    Icons.info_outline,
  ),
  waiting(
    AppColors.warning,
    AppColors.warningBg,
    AppColors.warningBorder,
    Icons.schedule,
  ),
  success(
    AppColors.successInk,
    AppColors.successBg,
    AppColors.successBorder,
    Icons.check_circle_outline,
  ),
  problem(
    AppColors.dangerInk,
    AppColors.dangerSoft,
    AppColors.dangerBorder,
    Icons.error_outline,
  );

  const NoticeTone(this.ink, this.surface, this.border, this.icon);

  final Color ink;
  final Color surface;
  final Color border;
  final IconData icon;
}

/// Canonical modern status/condition alert banner with left semantic accent bar,
/// tinted icon badge, optional title, optional follow-up action/retry, and
/// accessible reduced-motion entrance.
class AcademicNotice extends StatelessWidget {
  const AcademicNotice({
    super.key,
    required this.tone,
    required this.message,
    this.title,
    this.glyph,
    this.action,
    this.retry,
    this.retryLabel = 'Thử lại',
    this.onDismiss,
  });

  final NoticeTone tone;
  final String? title;
  final String message;
  final Widget? glyph;
  final Widget? action;
  final VoidCallback? retry;
  final String retryLabel;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final card = Semantics(
      container: true,
      liveRegion: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tone.surface,
            borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
            border: Border.all(color: tone.border),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: tone.ink),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ExcludeSemantics(
                              child:
                                  glyph ??
                                  Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: tone.ink.withAlpha(22),
                                      borderRadius: BorderRadius.circular(9),
                                    ),
                                    alignment: Alignment.center,
                                    child: Icon(
                                      tone.icon,
                                      size: 17,
                                      color: tone.ink,
                                    ),
                                  ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (title != null &&
                                      title!.trim().isNotEmpty) ...[
                                    Text(
                                      title!,
                                      style: TextStyle(
                                        color: tone.ink,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                        height: 1.35,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                  ],
                                  Text(
                                    message,
                                    style: TextStyle(
                                      color: title == null
                                          ? tone.ink
                                          : AppColors.text,
                                      fontSize: 13.5,
                                      height: 1.48,
                                      fontWeight: title == null
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (onDismiss != null)
                              IconButton(
                                tooltip: 'Đóng thông báo',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: AcademicTokens.minTouch,
                                  minHeight: AcademicTokens.minTouch,
                                ),
                                onPressed: onDismiss,
                                icon: Icon(
                                  Icons.close,
                                  size: 18,
                                  color: tone.ink,
                                ),
                              ),
                          ],
                        ),
                        if (action != null || retry != null) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ?action,
                              if (retry != null)
                                OutlinedButton.icon(
                                  onPressed: retry,
                                  icon: const Icon(Icons.refresh, size: 17),
                                  label: Text(retryLabel),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (reduceMotion) return card;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 6),
          child: child,
        ),
      ),
      child: card,
    );
  }
}

/// Shows a modern, tone-consistent floating SnackBar for transient feedback or
/// concise error notices without jarring dark-only error toasts.
void showAppFeedbackSnackBar(
  BuildContext context,
  String message, {
  NoticeTone tone = NoticeTone.info,
  Duration duration = const Duration(seconds: 4),
  SnackBarAction? action,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: duration,
      backgroundColor: tone.surface,
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        side: BorderSide(color: tone.border, width: 1.2),
      ),
      content: Row(
        children: [
          Icon(tone.icon, size: 19, color: tone.ink),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: tone.ink,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
      action: action,
    ),
  );
}

/// Primary semantic button enforcing Academic 02 intent coloring, leading checkmark
/// for confirmation actions, accessible disabled fill, and text wrapping at 2.0x scale.
class AcademicAction extends StatelessWidget {
  const AcademicAction({
    super.key,
    this.buttonKey,
    required this.label,
    required this.onPressed,
    this.intent = ActionIntent.primary,
    this.glyph,
    this.loading = false,
  });

  final Key? buttonKey;
  final String label;
  final VoidCallback? onPressed;
  final ActionIntent intent;
  final Widget? glyph;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final effectiveOnPressed = loading ? null : onPressed;
    final leading = loading
        ? const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : glyph ??
              (intent == ActionIntent.confirm
                  ? const Icon(Icons.check, size: 20)
                  : null);
    return FilledButton(
      key: buttonKey,
      style: intent.style,
      onPressed: effectiveOnPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (leading != null) ...[
            ExcludeSemantics(child: leading),
            const SizedBox(width: AcademicTokens.space8),
          ],
          Flexible(
            child: Text(label, textAlign: TextAlign.center, softWrap: true),
          ),
        ],
      ),
    );
  }
}

ThemeData buildAppTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: Brightness.light,
      ).copyWith(
        primary: AppColors.primary,
        onPrimary: AppColors.surface,
        primaryContainer: AppColors.primarySoft,
        onPrimaryContainer: AppColors.info,
        secondary: AppColors.confirm,
        onSecondary: AppColors.surface,
        surface: AppColors.surface,
        onSurface: AppColors.text,
        onSurfaceVariant: AppColors.textSoft,
        error: AppColors.danger,
        onError: AppColors.surface,
        errorContainer: AppColors.dangerSoft,
        onErrorContainer: AppColors.dangerInk,
        outline: AppColors.border,
        outlineVariant: AppColors.borderStrong,
      );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
    borderSide: const BorderSide(color: AppColors.borderStrong),
  );
  return ThemeData(
    fontFamily: 'Inter',
    colorScheme: scheme,
    extensions: const [AipmsColors.light],
    scaffoldBackgroundColor: AppColors.background,
    dividerColor: AppColors.border,
    focusColor: AppColors.primarySoft,
    visualDensity: VisualDensity.standard,
    appBarTheme: const AppBarThemeData(
      backgroundColor: AppColors.background,
      foregroundColor: AppColors.text,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      shadowColor: AppColors.cardShadow,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleSpacing: 18,
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 20,
        height: 1.3,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: AppColors.text,
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.border,
      thickness: AcademicTokens.strokeWidth,
      space: 1,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: AppColors.cardShadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
      ),
      titleTextStyle: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 18,
        height: 1.33,
        fontWeight: FontWeight.w700,
        color: AppColors.text,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shadowColor: AppColors.cardShadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(
          AcademicTokens.minTouch,
          AcademicTokens.minTouch,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(
          AcademicTokens.minTouch,
          AcademicTokens.minTouch,
        ),
        foregroundColor: AppColors.primary,
        disabledForegroundColor: AppColors.disabledInk,
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        ),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AcademicTokens.radiusSheet),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.surface,
      selectedColor: AppColors.primarySoft,
      secondarySelectedColor: AppColors.primarySoft,
      showCheckmark: true,
      checkmarkColor: AppColors.primary,
      side: const BorderSide(color: AppColors.border),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
      ),
      labelStyle: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.textSoft,
      ),
      secondaryLabelStyle: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: AppColors.primary,
      ),
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontSize: 26,
        height: 1.23,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: AppColors.text,
      ),
      headlineMedium: TextStyle(
        fontSize: 22,
        height: 1.27,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: AppColors.text,
      ),
      headlineSmall: TextStyle(
        fontSize: 18,
        height: 1.33,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: AppColors.text,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        height: 1.33,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: AppColors.text,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        height: 1.4,
        fontWeight: FontWeight.w700,
        color: AppColors.text,
      ),
      bodyLarge: TextStyle(fontSize: 14, height: 1.5, color: AppColors.text),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.5,
        color: AppColors.textSoft,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        height: 1.5,
        color: AppColors.textMuted,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      errorMaxLines: 3,
      helperMaxLines: 3,
      fillColor: AppColors.surface,
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: AppColors.primary, width: 2),
      ),
      errorBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: AppColors.danger),
      ),
      focusedErrorBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: AppColors.danger, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(style: ActionIntent.primary.style),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(
          AcademicTokens.minTouch,
          AcademicTokens.minTouch,
        ),
        foregroundColor: AppColors.text,
        backgroundColor: AppColors.surface,
        disabledForegroundColor: AppColors.disabledInk,
        disabledBackgroundColor: AppColors.surfaceMuted,
        side: const BorderSide(color: AppColors.borderStrong),
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      indicatorColor: AppColors.primarySoft,
      surfaceTintColor: Colors.transparent,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 23,
          color: states.contains(WidgetState.selected)
              ? AppColors.primary
              : AppColors.textMuted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 11,
          height: 1.45,
          overflow: TextOverflow.ellipsis,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? AppColors.primary
              : AppColors.textMuted,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.navy,
      contentTextStyle: const TextStyle(color: AppColors.onNavy, fontSize: 14),
      actionTextColor: AppColors.amber,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
      ),
    ),
  );
}

/// Destructive text-only button style used beside a green confirmation action
/// (e.g. `Xác nhận` + `Trả về sửa`), avoiding two heavy solid fills side by side.
ButtonStyle dangerTextButtonStyle() => TextButton.styleFrom(
  minimumSize: const Size(AcademicTokens.minTouch, AcademicTokens.minTouch),
  foregroundColor: AppColors.danger,
  disabledForegroundColor: AppColors.disabledInk,
  textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
  ),
);

/// High-contrast button style for OutlinedButtons rendered inside dark [NavyHeroCard]
/// or LiveKit dark call stage containers.
ButtonStyle navyHeroOutlinedButtonStyle({bool fullWidth = false}) =>
    OutlinedButton.styleFrom(
      minimumSize: Size(
        fullWidth ? double.infinity : AcademicTokens.minTouch,
        AcademicTokens.minTouch,
      ),
      backgroundColor: AppColors.navyRaised.withAlpha(220),
      foregroundColor: AppColors.onNavy,
      disabledBackgroundColor: AppColors.navyRaised.withAlpha(110),
      disabledForegroundColor: AppColors.onNavyMuted,
      side: BorderSide(color: AppColors.onNavy.withAlpha(115)),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
      ),
    );

ThemeData buildDarkTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: Brightness.dark,
      ).copyWith(
        surface: const Color(0xff1b2636),
        primary: const Color(0xff91cdff),
        onSurface: const Color(0xffedf3fc),
      );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: const Color(0xff101823),
    appBarTheme: const AppBarThemeData(backgroundColor: Color(0xff101823)),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: const Color(0xff243245),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
  );
}

extension AdaptivePalette on BuildContext {
  Color get pmsSurface => adaptive(AppColors.surface, const Color(0xff1b2636));
  Color get pmsBorder => adaptive(AppColors.border, const Color(0xff384a60));
  Color get pmsNavy => adaptive(AppColors.navy, const Color(0xffedf3fc));
  Color get pmsTextMuted =>
      adaptive(AppColors.textMuted, const Color(0xffb0c0d6));
  Color get pmsPrimarySoft =>
      adaptive(AppColors.primarySoft, const Color(0xff163b5a));
  Color get pmsSurfaceMuted =>
      adaptive(AppColors.surfaceMuted, const Color(0xff253449));
  Color get pmsText => adaptive(AppColors.text, const Color(0xffedf3fc));
  Color get pmsTextSoft =>
      adaptive(AppColors.textSoft, const Color(0xffccd8e8));
  Color get pmsCampusSkyStart =>
      adaptive(AppColors.campusSkyStart, const Color(0xff172b41));
  Color get pmsCampusSkyEnd =>
      adaptive(AppColors.campusSkyEnd, const Color(0xff213e5e));
  Color get pmsBackground =>
      adaptive(AppColors.background, const Color(0xff101823));
  Color get pmsInfoBg => adaptive(AppColors.infoBg, const Color(0xff173853));
  Color get pmsBorderStrong =>
      adaptive(AppColors.borderStrong, const Color(0xff54677e));

  Color adaptive(Color light, Color dark) =>
      Theme.of(this).brightness == Brightness.dark ? dark : light;
}

abstract final class CallPalette {
  static const panel = Color(0xff202633);
  static const active = Color(0xff87d4ff);
  static const muted = Color(0xff713b47);
  static const leave = Color(0xffc32e3b);
  static const shadow = Colors.black54;
  static const disabled = Colors.white38;
  static const speaking = Colors.greenAccent;
}
