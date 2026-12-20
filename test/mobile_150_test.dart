import 'dart:convert';

import 'package:ai_pms_mobile/features/meetings/video_meeting_screen.dart';
import 'package:ai_pms_mobile/features/workspace/task_editor_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/preferences.dart';
import 'package:ai_pms_mobile/ui/safe_document_preview_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'Vietnam schedule rolls over at 17:00 UTC without changing the instant',
    () {
      expect(
        vietnamDisplay(DateTime.utc(2026, 12, 31, 17)),
        '01/01/2027 · 00:00',
      );
      expect(
        vietnamDisplay(DateTime.parse('2026-12-31T23:59:00+07:00')),
        '31/12/2026 · 23:59',
      );
    },
  );
  test(
    'LiveKit chat accepts UTF-8 reactions and drops invalid or oversized data',
    () {
      expect(decodeCallMessage(utf8.encode(' ✋ ')), '✋');
      expect(decodeCallMessage([255]), isNull);
      expect(decodeCallMessage(utf8.encode(' ' * 3)), isNull);
      expect(decodeCallMessage(utf8.encode('x' * 501)), isNull);
    },
  );
  test(
    'Literal comment matches retain context and highlight every occurrence',
    () {
      const source = 'A+B and a+b, aaaab';
      final spans = highlightQuote(source, 'a+b');
      expect(spans.map((s) => s.text).join(), source);
      expect(spans.where((s) => s.style != null).length, 2);
      expect(highlightQuote(source, 'missing').single.style, isNull);
    },
  );
  testWidgets('Changing locale and theme updates visible labels and colors', (
    tester,
  ) async {
    addTearDown(() {
      preferences.language = 'vi';
    });
    for (final dark in [false, true]) {
      preferences.language = dark ? 'en' : 'vi';
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          darkTheme: buildDarkTheme(),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          locale: Locale(dark ? 'en' : 'vi'),
          supportedLocales: const [Locale('vi'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: Text(
                context.tr('Cài đặt'),
                style: TextStyle(color: context.pmsText),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final text = tester.widget<Text>(
        find.text(dark ? 'Settings' : 'Cài đặt'),
      );
      expect(
        text.style!.color!.computeLuminance(),
        dark ? greaterThan(.6) : lessThan(.1),
      );
    }
  });
}
