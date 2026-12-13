import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:ai_pms_mobile/ui/aipms_colors.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _channelLinear(double channel) => channel <= 0.03928
    ? channel / 12.92
    : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();

double _relativeLuminance(Color c) {
  final r = _channelLinear(c.r);
  final g = _channelLinear(c.g);
  final b = _channelLinear(c.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

String _hexRgb(Color c) {
  final argb = c.toARGB32() & 0x00FFFFFF;
  return '#${argb.toRadixString(16).toUpperCase().padLeft(6, '0')}';
}

void main() {
  test('AppColors & AipmsColors.light match FPT Academic 02 tokens.json 1:1', () {
    final tokenFile = File('docs/mobile/academic/tokens.json');
    expect(
      tokenFile.existsSync(),
      isTrue,
      reason: 'docs/mobile/academic/tokens.json must exist in repo',
    );
    final parsed =
        jsonDecode(tokenFile.readAsStringSync()) as Map<String, dynamic>;
    final colors = parsed['color'] as Map<String, dynamic>;
    final majors = colors['major'] as Map<String, dynamic>;
    final ribbon = (colors['ribbon'] as List).cast<String>();
    final call = (colors['call'] as List).cast<String>();

    final checks = <String, (Color, Color, String)>{
      'canvas': (
        AppColors.background,
        AipmsColors.light.canvas,
        colors['canvas'] as String,
      ),
      'surface': (
        AppColors.surface,
        AipmsColors.light.surface,
        colors['surface'] as String,
      ),
      'subtle': (
        AppColors.surfaceMuted,
        AipmsColors.light.subtle,
        colors['subtle'] as String,
      ),
      'border': (
        AppColors.border,
        AipmsColors.light.hairline,
        colors['border'] as String,
      ),
      'borderStrong': (
        AppColors.borderStrong,
        AipmsColors.light.lineStrong,
        colors['borderStrong'] as String,
      ),
      'ink': (AppColors.text, AipmsColors.light.ink, colors['ink'] as String),
      'inkSoft': (
        AppColors.textSoft,
        AipmsColors.light.inkSoft,
        colors['inkSoft'] as String,
      ),
      'inkMuted': (
        AppColors.textMuted,
        AipmsColors.light.inkMuted,
        colors['inkMuted'] as String,
      ),
      'primary': (
        AppColors.primary,
        AipmsColors.light.primary,
        colors['primary'] as String,
      ),
      'primaryHover': (
        AppColors.primaryHover,
        AipmsColors.light.primaryHover,
        colors['primaryHover'] as String,
      ),
      'primarySubtle': (
        AppColors.primarySoft,
        AipmsColors.light.primarySubtle,
        colors['primarySubtle'] as String,
      ),
      'success': (
        AppColors.confirm,
        AipmsColors.light.success,
        colors['success'] as String,
      ),
      'successPressed': (
        AppColors.confirmHover,
        AipmsColors.light.successHover,
        colors['successPressed'] as String,
      ),
      'successInk': (
        AppColors.successInk,
        AipmsColors.light.successInk,
        colors['successInk'] as String,
      ),
      'successSurface': (
        AppColors.successBg,
        AipmsColors.light.successBg,
        colors['successSurface'] as String,
      ),
      'warning': (
        AppColors.warning,
        AipmsColors.light.warningStrong,
        colors['warning'] as String,
      ),
      'warningSurface': (
        AppColors.warningBg,
        AipmsColors.light.warningBg,
        colors['warningSurface'] as String,
      ),
      'danger': (
        AppColors.danger,
        AipmsColors.light.dangerStrong,
        colors['danger'] as String,
      ),
      'dangerPressed': (
        AppColors.dangerHover,
        AipmsColors.light.dangerStrongHover,
        colors['dangerPressed'] as String,
      ),
      'dangerInk': (
        AppColors.dangerInk,
        AipmsColors.light.dangerInk,
        colors['dangerInk'] as String,
      ),
      'dangerSurface': (
        AppColors.dangerSoft,
        AipmsColors.light.dangerBg,
        colors['dangerSurface'] as String,
      ),
      'info': (
        AppColors.info,
        AipmsColors.light.info,
        colors['info'] as String,
      ),
      'infoSurface': (
        AppColors.infoBg,
        AipmsColors.light.infoBg,
        colors['infoSurface'] as String,
      ),
      'brandOrange': (
        AppColors.brandOrange,
        AipmsColors.light.brandOrange,
        colors['brandOrange'] as String,
      ),
      'brandGreen': (
        AppColors.brandGreen,
        AipmsColors.light.brandGreen,
        colors['brandGreen'] as String,
      ),
      'disabledInk': (
        AppColors.disabledInk,
        AipmsColors.light.disabledInk,
        colors['disabledInk'] as String,
      ),
      'disabledFill': (
        AppColors.disabledFill,
        AipmsColors.light.disabledFill,
        colors['disabledFill'] as String,
      ),
      'callStage': (AppColors.callStage, AipmsColors.light.navyDeep, call[0]),
      'callSurface': (
        AppColors.callSurface,
        AipmsColors.light.navyRaised,
        call[1],
      ),
      'major.SE': (
        AppColors.tagSe,
        AipmsColors.light.tagSe,
        majors['SE'] as String,
      ),
      'major.MKT': (
        AppColors.tagMkt,
        AipmsColors.light.tagMkt,
        majors['MKT'] as String,
      ),
      'majorMktSurface': (
        AppColors.tagMktBg,
        AipmsColors.light.tagMktBg,
        colors['majorMktSurface'] as String,
      ),
      'major.UIUX': (
        AppColors.tagUiux,
        AipmsColors.light.tagUiux,
        majors['UIUX'] as String,
      ),
      'major.AI': (
        AppColors.tagAi,
        AipmsColors.light.tagAi,
        majors['AI'] as String,
      ),
      'major.QA': (
        AppColors.tagQa,
        AipmsColors.light.tagQa,
        majors['QA'] as String,
      ),
      'major.SEC': (
        AppColors.tagSec,
        AipmsColors.light.tagSec,
        majors['SEC'] as String,
      ),
      'major.IS': (
        AppColors.tagIs,
        AipmsColors.light.tagIs,
        majors['IS'] as String,
      ),
    };

    for (final entry in checks.entries) {
      final (appColor, extColor, expectedHex) = entry.value;
      expect(
        appColor,
        extColor,
        reason: '${entry.key} drifted between AppColors and AipmsColors',
      );
      expect(
        _hexRgb(appColor),
        expectedHex.toUpperCase(),
        reason:
            '${entry.key} must match tokens.json $expectedHex (got ${_hexRgb(appColor)})',
      );
    }

    // FPT Tri-Ribbon decorative sequence: Blue -> Green -> Orange.
    expect(
      AppColors.ribbon.map(_hexRgb).toList(),
      ribbon.map((e) => e.toUpperCase()).toList(),
    );
  });

  test('ActionIntent & NoticeTone separate action vs status with >= 4.5:1 contrast and zero orange CTAs', () {
    for (final intent in ActionIntent.values) {
      expect(
        _contrastRatio(intent.normal, AppColors.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$intent normal failed WCAG AA against white',
      );
      expect(
        _contrastRatio(intent.pressed, AppColors.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$intent pressed failed WCAG AA against white',
      );
      expect(
        intent.normal,
        isNot(AppColors.brandOrange),
        reason: 'FPT Orange (#F37021) must never be used as an ActionIntent',
      );
      expect(
        intent.pressed,
        isNot(AppColors.brandOrange),
        reason: 'FPT Orange (#F37021) must never be used as an ActionIntent',
      );
      expect(
        intent.style.backgroundColor!.resolve({WidgetState.disabled}),
        AppColors.disabledFill,
      );
      expect(
        intent.style.foregroundColor!.resolve({WidgetState.disabled}),
        AppColors.disabledInk,
      );
    }

    // Confirmation action is Green (#0B7B52), distinct from Primary Blue (#0066B3) and Danger Red (#BE2638).
    expect(ActionIntent.primary.normal, isNot(ActionIntent.confirm.normal));
    expect(ActionIntent.confirm.normal, isNot(ActionIntent.danger.normal));
    expect(ActionIntent.primary.normal, isNot(ActionIntent.danger.normal));

    for (final tone in NoticeTone.values) {
      expect(
        _contrastRatio(tone.ink, tone.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$tone failed WCAG AA on tinted surface',
      );
    }
  });

  test('All text-on-surface color pairs satisfy WCAG AA (>= 4.5:1)', () {
    const pairs = <(String, Color, Color)>[
      ('ink / surface', AppColors.text, AppColors.surface),
      ('inkSoft / surface', AppColors.textSoft, AppColors.surface),
      ('inkMuted / surface', AppColors.textMuted, AppColors.surface),
      ('ink / canvas', AppColors.text, AppColors.background),
      (
        'disabledInk / disabledFill',
        AppColors.disabledInk,
        AppColors.disabledFill,
      ),
      ('onPrimary / primary', AppColors.surface, AppColors.primary),
      ('onConfirm / confirm', AppColors.surface, AppColors.confirm),
      ('onDanger / danger', AppColors.surface, AppColors.danger),
      ('onNavy / navy', AppColors.onNavy, AppColors.navy),
      ('onNavyMuted / navy', AppColors.onNavyMuted, AppColors.navy),
      ('successInk / successBg', AppColors.successInk, AppColors.successBg),
      ('warning / warningBg', AppColors.warning, AppColors.warningBg),
      ('dangerInk / dangerSoft', AppColors.dangerInk, AppColors.dangerSoft),
      ('info / infoBg', AppColors.info, AppColors.infoBg),
      ('primary / primarySoft', AppColors.primary, AppColors.primarySoft),
      ('tagSe / tagSeBg', AppColors.tagSe, AppColors.tagSeBg),
      ('tagUiux / tagUiuxBg', AppColors.tagUiux, AppColors.tagUiuxBg),
      ('tagAi / tagAiBg', AppColors.tagAi, AppColors.tagAiBg),
      ('tagQa / tagQaBg', AppColors.tagQa, AppColors.tagQaBg),
      ('tagIs / tagIsBg', AppColors.tagIs, AppColors.tagIsBg),
      ('tagMkt / tagMktBg', AppColors.tagMkt, AppColors.tagMktBg),
      ('tagSec / tagSecBg', AppColors.tagSec, AppColors.tagSecBg),
    ];

    for (final (label, fg, bg) in pairs) {
      final ratio = _contrastRatio(fg, bg);
      expect(
        ratio,
        greaterThanOrEqualTo(4.5),
        reason:
            'WCAG AA contrast failure on $label: ${ratio.toStringAsFixed(2)}:1 < 4.5:1',
      );
    }
  });

  testWidgets(
    'Chờ MKT, nút xác nhận bị vô hiệu hóa ở cỡ chữ lớn (2.0x / 288dp)',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SizedBox(
                width: 288,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AcademicNotice(
                        tone: NoticeTone.waiting,
                        message: 'Đang chờ Mentor MKT kiểm tra.',
                      ),
                      SizedBox(height: 12),
                      AcademicAction(
                        label: 'Xác nhận phiên bản cuối',
                        intent: ActionIntent.confirm,
                        onPressed: null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).enabled,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test('Zero raw Color(0x...) or Colors.* literals outside theme files in lib/', () {
    final libDir = Directory('lib');
    final violations = <String>[];
    final pattern = RegExp(r'\bColor\(0x|\bColors\.(?!transparent\b)');
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final normalized = entity.path.replaceAll('\\', '/');
      if (normalized.endsWith('lib/ui/app_theme.dart') ||
          normalized.endsWith('lib/ui/aipms_colors.dart')) {
        continue;
      }
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.contains('Color(0xFF000000 | parsed)')) continue;
        if (pattern.hasMatch(line)) {
          violations.add('$normalized:${i + 1}: ${line.trim()}');
        }
      }
    }
    expect(
      violations,
      isEmpty,
      reason:
          'Raw color literals must use AppColors / AipmsColors:\n${violations.join('\n')}',
    );
  });
}
