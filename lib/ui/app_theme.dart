import 'package:material_ui/material_ui.dart';

import 'aipms_colors.dart';

/// Shared FAMS-aligned color tokens synchronized 1:1 with `ai-pms-frontend/src/index.css`.
abstract final class AppColors {
  static const background = Color(0xFFF8F9FB); // --color-canvas
  static const surface = Color(0xFFFFFFFF); // --color-surface
  static const surfaceMuted = Color(0xFFF1F5F9); // --color-subtle
  static const warmTint = Color(0xFFFFF8F4); // --color-table-header-bg
  static const tableHeaderBg = Color(0xFFFFF8F4); // --color-table-header-bg

  static const text = Color(0xFF222836); // --color-ink
  static const textSoft = Color(0xFF3C4757); // --color-ink-soft
  static const textMuted = Color(0xFF647083); // --color-ink-muted

  static const primary = Color(0xFFC2410C); // --color-primary
  static const primaryHover = Color(0xFF9A3412); // --color-primary-hover
  static const primarySoft = Color(0xFFFFF3EB); // --color-primary-subtle
  static const attentionBg = Color(0xFFFFF4EA); // --color-attention-bg
  static const attentionBorder = Color(
    0xFFF37021,
  ); // --color-attention-border (decorative only)

  static const navy = Color(0xFF222836); // --color-brand-navy
  static const navyDeep = Color(0xFF1A1F2B); // subtle deepened brand navy
  static const navyRaised = Color(0xFF303747); // --color-brand-navy-raised
  static const onNavy = Color(0xFFFFFFFF); // --color-on-navy
  static const onNavyMuted = Color(0xFFC4CBD6); // --color-on-navy-muted

  static const border = Color(0xFFE4E7EC); // --color-hairline / --color-line
  static const borderStrong = Color(0xFFCED3DC); // --color-line-strong

  static const teal = Color(0xFF39C58F); // --color-brand-teal
  static const tealSoft = Color(0xFFE8F9F1); // --color-brand-teal-soft
  static const amber = Color(
    0xFFF7AE70,
  ); // --color-accent-amber (decorative / dark surface)
  static const violet = Color(0xFF7C3AED); // --color-accent-violet
  static const violetSoft = Color(0xFFFAF5FF); // --color-tag-uiux-bg
  static const violetBorder = Color(0xFFDDD6FE);

  static const success = Color(0xFF0B7B52); // --color-status-success-text
  static const successBg = Color(0xFFE8F9F1); // --color-status-success-bg
  static const successBorder = Color(
    0xFFA7E7C7,
  ); // --color-status-success-border

  static const warning = Color(
    0xFFA94808,
  ); // --color-status-warning-text / --color-warning-strong
  static const warningHover = Color(0xFF873909); // --color-warning-strong-hover
  static const warningBg = Color(0xFFFFF8F1); // --color-status-warning-bg
  static const warningBorder = Color(
    0xFFFED7B4,
  ); // --color-status-warning-border

  static const dangerDecorative = Color(
    0xFFF65C65,
  ); // --color-danger (non-text only)
  static const danger = Color(
    0xFFBE2638,
  ); // --color-danger-text / --color-danger-strong
  static const dangerHover = Color(0xFF9F1D2E); // --color-danger-strong-hover
  static const dangerSoft = Color(0xFFFFF1F2); // --color-status-error-bg
  static const dangerBorder = Color(0xFFF8B9C0); // --color-status-error-border

  static const info = Color(0xFF1D4ED8); // --color-status-info-text
  static const infoBg = Color(0xFFEFF6FF); // --color-status-info-bg
  static const infoBorder = Color(0xFFBFDBFE); // --color-status-info-border

  // Multidisciplinary Major Tags synchronized with FE `index.css`
  static const tagSe = Color(0xFF1D4ED8);
  static const tagSeBg = Color(0xFFEFF6FF);
  static const tagUiux = Color(0xFF6D28D9);
  static const tagUiuxBg = Color(0xFFFAF5FF);
  static const tagAi = Color(0xFFA94808);
  static const tagAiBg = Color(0xFFFFF8F1);
  static const tagQa = Color(0xFF0B7B52);
  static const tagQaBg = Color(0xFFE8F9F1);
  static const tagIs = Color(0xFF475569);
  static const tagIsBg = Color(0xFFF1F5F9);
  static const tagMkt = Color(0xFF9A3412);
  static const tagMktBg = Color(0xFFFFF3EB);
  static const tagSec = Color(0xFF0F766E);
  static const tagSecBg = Color(0xFFF0FDFA);

  // FPT Tri-Mascot Palette synchronized 1:1 with FE `src/index.css`
  static const assistantPrimary = Color(0xFF0066B3);
  static const assistantHover = Color(0xFF004E8C);
  static const assistantDeep = Color(0xFF0F294A);
  static const assistantAccent = Color(0xFF0EA5E9);
  static const assistantSubtle = Color(0xFFEFF6FF);
  static const assistantBorder = Color(0xFFBFDBFE);

  static const chatPrimary = Color(0xFF0B7B52);
  static const chatDeep = Color(0xFF064E3B);
  static const chatAccent = Color(0xFF0DB14B);
  static const chatSubtle = Color(0xFFE8F9F1);
  static const chatBorder = Color(0xFFA7E7C7);

  // Native 3D Campus Map Isometric & Status Tokens
  static const mapCanvasTop = Color(0xFFF0F4FA);
  static const mapCanvasBottom = Color(0xFFE7EEF7);
  static const mapDropShadow = Color(0x160F172A);
  static const mapSlabLeft = Color(0xFFCBD5E1);
  static const mapSlabRight = Color(0xFF94A3B8);
  static const mapAtrium = Color(0xFFE2E8F0);
  static const mapMine = Color(0xFF2563EB);
  static const mapMineStrong = Color(0xFF1D4ED8);
  static const mapAvailable = Color(0xFF10B981);
  static const mapInUse = Color(0xFFEF4444);
  static const mapUpcoming = Color(0xFFF97316);
  static const mapMaintenance = Color(0xFF64748B);

  static const cardShadow = Color(0x10222836);
  static const heroShadow = Color(0x221A1F2B);
  static const primaryShadow = Color(0x30C2410C);
}

ThemeData buildAppTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: Brightness.light,
      ).copyWith(
        primary: AppColors.primary,
        onPrimary: AppColors.surface,
        secondary: AppColors.navy,
        onSecondary: AppColors.onNavy,
        surface: AppColors.surface,
        onSurface: AppColors.text,
        onSurfaceVariant: AppColors.textSoft,
        error: AppColors.danger,
        outline: AppColors.border,
      );
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: const BorderSide(color: AppColors.textMuted),
  );
  return ThemeData(
    colorScheme: scheme,
    extensions: const [AipmsColors.light],
    scaffoldBackgroundColor: AppColors.background,
    visualDensity: VisualDensity.standard,
    appBarTheme: const AppBarThemeData(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.text,
      elevation: 0,
      scrolledUnderElevation: 1,
      shadowColor: AppColors.cardShadow,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleSpacing: 20,
      shape: Border(bottom: BorderSide(color: AppColors.border)),
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: AppColors.navy,
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.border,
      thickness: 1,
      space: 1,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: AppColors.cardShadow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: AppColors.navy,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shadowColor: AppColors.cardShadow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: AppColors.primary,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.textSoft,
      ),
      secondaryLabelStyle: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: AppColors.primary,
      ),
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontSize: 28,
        height: 1.25,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        color: AppColors.navy,
      ),
      headlineMedium: TextStyle(
        fontSize: 24,
        height: 1.25,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: AppColors.navy,
      ),
      headlineSmall: TextStyle(
        fontSize: 20,
        height: 1.3,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: AppColors.navy,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        height: 1.32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: AppColors.navy,
      ),
      titleMedium: TextStyle(
        fontSize: 15.5,
        height: 1.4,
        fontWeight: FontWeight.w700,
        color: AppColors.text,
      ),
      bodyLarge: TextStyle(fontSize: 15, height: 1.55, color: AppColors.text),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.5,
        color: AppColors.textMuted,
      ),
      bodySmall: TextStyle(
        fontSize: 12.5,
        height: 1.45,
        color: AppColors.textMuted,
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      errorMaxLines: 3,
      helperMaxLines: 3,
      fillColor: AppColors.surface,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: AppColors.primary, width: 1.8),
      ),
      errorBorder: border.copyWith(
        borderSide: const BorderSide(color: AppColors.danger),
      ),
      focusedErrorBorder: border.copyWith(
        borderSide: const BorderSide(color: AppColors.danger, width: 1.8),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 50),
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.surface,
        elevation: 1,
        shadowColor: AppColors.primaryShadow,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: AppColors.text,
        backgroundColor: AppColors.surface,
        side: const BorderSide(color: AppColors.borderStrong),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      indicatorColor: AppColors.primarySoft,
      surfaceTintColor: Colors.transparent,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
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
          fontSize: 11.5,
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

/// High-contrast button style for OutlinedButtons rendered inside dark [NavyHeroCard]
/// containers (explicitly overrides global white outlinedButtonTheme background).
ButtonStyle navyHeroOutlinedButtonStyle({bool fullWidth = false}) =>
    OutlinedButton.styleFrom(
      minimumSize: Size(fullWidth ? double.infinity : 48, 48),
      backgroundColor: AppColors.navyRaised.withAlpha(210),
      foregroundColor: AppColors.onNavy,
      disabledBackgroundColor: AppColors.navyRaised.withAlpha(110),
      disabledForegroundColor: AppColors.onNavyMuted,
      side: BorderSide(color: AppColors.onNavy.withAlpha(115)),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    );
