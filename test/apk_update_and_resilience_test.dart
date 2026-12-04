import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/core/update/apk_update_service.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/profile/profile_screen.dart';
import 'package:ai_pms_mobile/ui/app_error_boundary.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

void main() {
  group('ApkUpdateService — Versioning, Security & Release Selection', () {
    test(
      'compareSemanticVersions compares semver cleanly with v/build suffixes',
      () {
        expect(compareSemanticVersions('v1.2.1', '1.2.0'), greaterThan(0));
        expect(compareSemanticVersions('v1.10.0', '1.2.9'), greaterThan(0));
        expect(compareSemanticVersions('1.2.1+13', 'v1.2.1'), equals(0));
        expect(compareSemanticVersions('v1.2.0', '1.2.1'), lessThan(0));
      },
    );

    test('parseTrustedApkReleaseUri rejects non-HTTPS and untrusted hosts', () {
      expect(
        parseTrustedApkReleaseUri(
          'https://github.com/aipms-sep490/ai-pms-mobile/releases/download/v1.3.0/app.apk',
        ),
        isNotNull,
      );
      expect(
        parseTrustedApkReleaseUri(
          'http://github.com/aipms-sep490/ai-pms-mobile/releases/latest',
        ),
        isNull,
      );
      expect(
        parseTrustedApkReleaseUri('https://evil.example.com/fake.apk'),
        isNull,
      );
      expect(parseTrustedApkReleaseUri('javascript:alert(1)'), isNull);
    });

    test(
      'selects arm64-v8a release APK when newer version is published',
      () async {
        final service = ApkUpdateService(
          currentVersion: '1.2.1',
          releasesApiUrl: 'https://api.github.com/repos/aipms-sep490/ai-pms-mobile/releases/latest',
          client: MockClient((_) async {
            return http.Response(
              jsonEncode({
                'tag_name': 'v1.3.0',
                'html_url': 'https://github.com/aipms-sep490/ai-pms-mobile/releases/tag/v1.3.0',
                'draft': false,
                'prerelease': false,
                'assets': [
                  {
                    'name': 'ai-pms-v1.3.0-universal-release.apk',
                    'browser_download_url': 'https://github.com/aipms-sep490/ai-pms-mobile/releases/download/v1.3.0/ai-pms-v1.3.0-universal-release.apk',
                  },
                  {
                    'name': 'ai-pms-v1.3.0-arm64-v8a-release.apk',
                    'browser_download_url': 'https://github.com/aipms-sep490/ai-pms-mobile/releases/download/v1.3.0/ai-pms-v1.3.0-arm64-v8a-release.apk',
                  },
                ],
              }),
              200,
            );
          }),
        );
        addTearDown(service.dispose);

        final info = await service.checkForUpdate(force: true);
        expect(info, isNotNull);
        expect(info!.versionName, '1.3.0');
        expect(info.assetName, 'ai-pms-v1.3.0-arm64-v8a-release.apk');
        expect(service.shouldShowBanner, isTrue);

        service.dismissBanner();
        expect(service.shouldShowBanner, isFalse);
        expect(service.hasUpdate, isTrue);
      },
    );

    test('reports upToDate when remote release is equal or older, and unavailable on 503', () async {
      final upToDate = ApkUpdateService(
        currentVersion: '1.2.1',
        releasesApiUrl: 'https://api.github.com/repos/aipms-sep490/ai-pms-mobile/releases/latest',
        client: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'tag_name': 'v1.2.1',
              'html_url': 'https://github.com/aipms-sep490/ai-pms-mobile/releases/tag/v1.2.1',
              'draft': false,
              'prerelease': false,
              'assets': [],
            }),
            200,
          );
        }),
      );
      addTearDown(upToDate.dispose);
      expect(await upToDate.checkForUpdate(force: true), isNull);
      expect(upToDate.status, ApkUpdateCheckStatus.upToDate);

      final failing = ApkUpdateService(
        currentVersion: '1.2.1',
        releasesApiUrl: 'https://api.github.com/repos/aipms-sep490/ai-pms-mobile/releases/latest',
        client: MockClient((_) async => http.Response('err', 503)),
      );
      addTearDown(failing.dispose);
      expect(await failing.checkForUpdate(force: true), isNull);
      expect(failing.status, ApkUpdateCheckStatus.unavailable);
    });
  });

  group('ProfileScreen APK Update UI & ReleaseErrorFallbackCard', () {
    testWidgets(
      'ProfileScreen checks APK update on demand and renders new release card without overflow at 320dp@2.0x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(() {
          tester.view.reset();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });

        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return json(loginFixture());
            }
            if (request.url.path == '/api/v1/auth/me') return json(user);
            if (request.url.path == '/api/v1/users/me/avatar/metadata') {
              return json({'hasAvatar': false});
            }
            if (request.url.path == '/api/v1/auth/external-logins') {
              return json([]);
            }
            return json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
          ownsApi: true,
        );
        addTearDown(auth.dispose);
        await auth.signIn('mobile-smoke@example.test', 'secret');

        final updateService = ApkUpdateService(
          currentVersion: '1.2.1',
          releasesApiUrl: 'https://api.github.com/repos/aipms-sep490/ai-pms-mobile/releases/latest',
          client: MockClient((_) async {
            return http.Response(
              jsonEncode({
                'tag_name': 'v1.4.0',
                'html_url': 'https://github.com/aipms-sep490/ai-pms-mobile/releases/tag/v1.4.0',
                'draft': false,
                'prerelease': false,
                'assets': [
                  {
                    'name': 'ai-pms-v1.4.0-arm64-v8a-release.apk',
                    'browser_download_url': 'https://github.com/aipms-sep490/ai-pms-mobile/releases/download/v1.4.0/ai-pms-v1.4.0-arm64-v8a-release.apk',
                  },
                ],
              }),
              200,
            );
          }),
        );
        addTearDown(updateService.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: ProfileScreen(auth: auth, updateService: updateService),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final checkBtn = find.byKey(const Key('check-apk-update-btn'));
        await tester.scrollUntilVisible(
          checkBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(checkBtn);
        await tester.pumpAndSettle();

        expect(find.text('Đã có bản APK mới v1.4.0'), findsOneWidget);
        expect(
          find.byKey(const Key('download-apk-update-btn')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('ReleaseErrorFallbackCard renders clean Vietnamese fallback', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: ReleaseErrorFallbackCard()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Đã xảy ra sự cố hiển thị nhỏ'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
