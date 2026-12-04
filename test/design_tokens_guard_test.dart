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
  test('AppColors & AipmsColors.light match ai-pms-frontend/src/index.css 1:1', () {
    final expectedTokens = <String, (Color, Color)>{
      '--color-canvas': (AppColors.background, AipmsColors.light.canvas),
      '--color-surface': (AppColors.surface, AipmsColors.light.surface),
      '--color-subtle': (AppColors.surfaceMuted, AipmsColors.light.subtle),
      '--color-table-header-bg': (
        AppColors.tableHeaderBg,
        AipmsColors.light.tableHeaderBg,
      ),
      '--color-hairline': (AppColors.border, AipmsColors.light.hairline),
      '--color-line-strong': (
        AppColors.borderStrong,
        AipmsColors.light.lineStrong,
      ),
      '--color-primary': (AppColors.primary, AipmsColors.light.primary),
      '--color-primary-hover': (
        AppColors.primaryHover,
        AipmsColors.light.primaryHover,
      ),
      '--color-primary-subtle': (
        AppColors.primarySoft,
        AipmsColors.light.primarySubtle,
      ),
      '--color-attention-bg': (
        AppColors.attentionBg,
        AipmsColors.light.attentionBg,
      ),
      '--color-attention-border': (
        AppColors.attentionBorder,
        AipmsColors.light.attentionBorder,
      ),
      '--color-brand-navy': (AppColors.navy, AipmsColors.light.navy),
      '--color-brand-navy-raised': (
        AppColors.navyRaised,
        AipmsColors.light.navyRaised,
      ),
      '--color-on-navy': (AppColors.onNavy, AipmsColors.light.onNavy),
      '--color-on-navy-muted': (
        AppColors.onNavyMuted,
        AipmsColors.light.onNavyMuted,
      ),
      '--color-ink': (AppColors.text, AipmsColors.light.ink),
      '--color-ink-soft': (AppColors.textSoft, AipmsColors.light.inkSoft),
      '--color-ink-muted': (AppColors.textMuted, AipmsColors.light.inkMuted),
      '--color-brand-teal': (AppColors.teal, AipmsColors.light.teal),
      '--color-brand-teal-soft': (
        AppColors.tealSoft,
        AipmsColors.light.tealSoft,
      ),
      '--color-accent-amber': (AppColors.amber, AipmsColors.light.amber),
      '--color-accent-violet': (AppColors.violet, AipmsColors.light.violet),
      '--color-danger': (
        AppColors.dangerDecorative,
        AipmsColors.light.dangerDecorative,
      ),
      '--color-danger-text': (AppColors.danger, AipmsColors.light.dangerStrong),
      '--color-danger-strong-hover': (
        AppColors.dangerHover,
        AipmsColors.light.dangerStrongHover,
      ),
      '--color-warning-strong': (
        AppColors.warning,
        AipmsColors.light.warningStrong,
      ),
      '--color-warning-strong-hover': (
        AppColors.warningHover,
        AipmsColors.light.warningStrongHover,
      ),
      '--color-status-success-text': (
        AppColors.success,
        AipmsColors.light.success,
      ),
      '--color-status-success-bg': (
        AppColors.successBg,
        AipmsColors.light.successBg,
      ),
      '--color-status-success-border': (
        AppColors.successBorder,
        AipmsColors.light.successBorder,
      ),
      '--color-status-warning-bg': (
        AppColors.warningBg,
        AipmsColors.light.warningBg,
      ),
      '--color-status-warning-border': (
        AppColors.warningBorder,
        AipmsColors.light.warningBorder,
      ),
      '--color-status-error-bg': (
        AppColors.dangerSoft,
        AipmsColors.light.dangerBg,
      ),
      '--color-status-error-border': (
        AppColors.dangerBorder,
        AipmsColors.light.dangerBorder,
      ),
      '--color-status-info-text': (AppColors.info, AipmsColors.light.info),
      '--color-status-info-bg': (AppColors.infoBg, AipmsColors.light.infoBg),
      '--color-status-info-border': (
        AppColors.infoBorder,
        AipmsColors.light.infoBorder,
      ),
      '--color-tag-se': (AppColors.tagSe, AipmsColors.light.tagSe),
      '--color-tag-se-bg': (AppColors.tagSeBg, AipmsColors.light.tagSeBg),
      '--color-tag-uiux': (AppColors.tagUiux, AipmsColors.light.tagUiux),
      '--color-tag-uiux-bg': (AppColors.tagUiuxBg, AipmsColors.light.tagUiuxBg),
      '--color-tag-ai': (AppColors.tagAi, AipmsColors.light.tagAi),
      '--color-tag-ai-bg': (AppColors.tagAiBg, AipmsColors.light.tagAiBg),
      '--color-tag-qa': (AppColors.tagQa, AipmsColors.light.tagQa),
      '--color-tag-qa-bg': (AppColors.tagQaBg, AipmsColors.light.tagQaBg),
      '--color-tag-is': (AppColors.tagIs, AipmsColors.light.tagIs),
      '--color-tag-is-bg': (AppColors.tagIsBg, AipmsColors.light.tagIsBg),
    };

    // Every AppColors static token must match AipmsColors.light exactly.
    for (final entry in expectedTokens.entries) {
      expect(
        entry.value.$1,
        entry.value.$2,
        reason: '${entry.key} drifted between AppColors and AipmsColors',
      );
    }

    // If running inside the AI-PMS monorepo, verify directly against FE CSS file!
    final feCss = File('../ai-pms-frontend/src/index.css');
    if (feCss.existsSync()) {
      final content = feCss.readAsStringSync();
      for (final entry in expectedTokens.entries) {
        final cssRegex = RegExp(
          '${RegExp.escape(entry.key)}\\s*:\\s*(#[0-9A-Fa-f]{6})\\s*;',
        );
        final match = cssRegex.firstMatch(content);
        expect(
          match,
          isNotNull,
          reason: 'Token ${entry.key} missing from FE index.css',
        );
        final feHex = match!.group(1)!.toUpperCase();
        expect(
          _hexRgb(entry.value.$1),
          feHex,
          reason:
              'Token ${entry.key} must match FE $feHex (got ${_hexRgb(entry.value.$1)})',
        );
      }
    }
  });

  test('All text-on-surface color pairs satisfy WCAG AA (>= 4.5:1)', () {
    const pairs = <(String, Color, Color)>[
      ('ink / surface', AppColors.text, AppColors.surface),
      ('inkSoft / surface', AppColors.textSoft, AppColors.surface),
      ('inkMuted / surface', AppColors.textMuted, AppColors.surface),
      ('ink / canvas', AppColors.text, AppColors.background),
      ('onPrimary / primary', AppColors.surface, AppColors.primary),
      ('onNavy / navy', AppColors.onNavy, AppColors.navy),
      ('onNavyMuted / navy', AppColors.onNavyMuted, AppColors.navy),
      ('success / successBg', AppColors.success, AppColors.successBg),
      ('warning / warningBg', AppColors.warning, AppColors.warningBg),
      ('danger / dangerSoft', AppColors.danger, AppColors.dangerSoft),
      ('info / infoBg', AppColors.info, AppColors.infoBg),
      ('primary / primarySoft', AppColors.primary, AppColors.primarySoft),
      ('tagSe / tagSeBg', AppColors.tagSe, AppColors.tagSeBg),
      ('tagUiux / tagUiuxBg', AppColors.tagUiux, AppColors.tagUiuxBg),
      ('tagAi / tagAiBg', AppColors.tagAi, AppColors.tagAiBg),
      ('tagQa / tagQaBg', AppColors.tagQa, AppColors.tagQaBg),
      ('tagIs / tagIsBg', AppColors.tagIs, AppColors.tagIsBg),
      ('tagMkt / tagMktBg', AppColors.tagMkt, AppColors.tagMktBg),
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
