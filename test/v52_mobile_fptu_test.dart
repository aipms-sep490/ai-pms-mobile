import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_pms_mobile/app.dart';
import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/formatting/vietnamese_humanizer.dart';
import 'package:ai_pms_mobile/core/network/offline_cache_store.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/core/routing/deep_link_router.dart';
import 'package:ai_pms_mobile/features/ai/ai_screen.dart';
import 'package:ai_pms_mobile/features/ai/ai_suite_screens.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/auth/sign_in_screen.dart';
import 'package:ai_pms_mobile/features/calendar/calendar_screen.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/final_lock_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/gate_detail_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/gate_timeline_screen.dart';
import 'package:ai_pms_mobile/features/lecturer/lecturer_assignments_screen.dart';
import 'package:ai_pms_mobile/features/peer_eval/champion_box_voting_screen.dart';
import 'package:ai_pms_mobile/features/results/student_result_screen.dart';
import 'package:ai_pms_mobile/features/supervisor/supervisor_screens.dart';
import 'package:ai_pms_mobile/features/workspace/workspace_models.dart';
import 'package:ai_pms_mobile/ui/app_motion.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/mobile_components.dart';
import 'package:ai_pms_mobile/ui/motion_widgets.dart';
import 'package:ai_pms_mobile/ui/tri_ribbon_wave_background.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

const _studentAccount = <String, Object?>{
  'id': 17,
  'email': 'sv.v52@fpt.edu.vn',
  'fullName': 'Nguyễn Minh Anh',
  'roles': ['STUDENT'],
  'mustChangePassword': false,
};

const _mentorMktAccount = <String, Object?>{
  'id': 51,
  'email': 'mentor.mkt@fpt.edu.vn',
  'fullName': 'ThS. Phạm Lan Hương',
  'roles': ['LECTURER'],
  'mustChangePassword': false,
};

const _primarySupervisorAccount = <String, Object?>{
  'id': 42,
  'email': 'gvhd.chinh@fpt.edu.vn',
  'fullName': 'TS. Lê Quốc Bảo',
  'roles': ['LECTURER'],
  'mustChangePassword': false,
};

Widget _themed(Widget home, {bool disableAnimations = false, Key? appKey}) {
  final app = MaterialApp(key: appKey, theme: buildAppTheme(), home: home);
  if (!disableAnimations) return app;
  return MediaQuery(
    data: const MediaQueryData(disableAnimations: true),
    child: app,
  );
}

Future<AuthController> _signedIn(
  Future<http.Response> Function(http.Request) handler, {
  Map<String, Object?> account = _studentAccount,
}) async {
  OfflineCacheStore.instance.wipeAll();
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return json({
          'accessToken': 'v52-access-token',
          'refreshToken': 'v52-refresh-token',
          'tokenType': 'Bearer',
          'expiresAtUtc': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 1))
              .toIso8601String(),
          'refreshTokenExpiresAtUtc': DateTime.now()
              .toUtc()
              .add(const Duration(days: 1))
              .toIso8601String(),
          'user': account,
        });
      }
      if (request.url.path == '/api/v1/auth/me') return json(account);
      if (request.url.path == '/api/v1/auth/logout') {
        return http.Response('', 204);
      }
      return handler(request);
    }),
  );
  final auth = AuthController(
    api: api,
    storage: MemoryRefreshTokenStore(),
    ownsApi: true,
  );
  await auth.signIn(account['email']! as String, 'ValidPass123!');
  return auth;
}

void main() {
  group('V5.2 Unit — HTTP 410, Error Codes, Terminology & Motion Tokens', () {
    test('V4ErrorMapper parses HTTP 410 and all 6 V5.2 codes safely', () {
      Uint8List encode(Map<String, Object?> body) =>
          Uint8List.fromList(utf8.encode(jsonEncode(body)));

      final gone = V4ErrorMapper.fromResponse(
        410,
        encode({
          'code': 'FEATURE_DECOMMISSIONED_V5',
          'detail': 'System.InvalidOperationException: leak',
        }),
      );
      expect(gone.errorCode, 'FEATURE_DECOMMISSIONED_V5');
      expect(gone.message, contains('ngừng áp dụng'));
      expect(gone.message, isNot(contains('System.InvalidOperationException')));

      final goneEmpty = V4ErrorMapper.fromResponse(410, Uint8List(0));
      expect(goneEmpty.message, isNotEmpty);

      final codes = <String, int>{
        'PEER_VOTING_REQUIRED': 409,
        'MENTOR_MKT_REVIEW_REQUIRED': 409,
        'BOX_VOTING_SUM_INVALID': 422,
        'MAJOR_QUOTA_FULL': 409,
        'DEFENSE_NOT_ELIGIBLE': 409,
      };
      for (final entry in codes.entries) {
        final parsed = V4ErrorMapper.fromResponse(
          entry.value,
          encode({'code': entry.key}),
        );
        expect(parsed.errorCode, entry.key);
        expect(parsed.message.trim(), isNotEmpty);
        expect(parsed.message, isNot(contains(entry.key)));
      }
    });

    test('Vietnamese humanizer & status badges normalize all V5.2 terms', () {
      expect(humanizeStageTitle('Review Gate G1'), 'Chặng 1');
      expect(humanizeStageTitle('Cổng kiểm duyệt G2'), 'Chặng 2');
      expect(
        humanizeBlockerCode('PEER_VOTING_REQUIRED'),
        contains('Đánh giá chéo'),
      );
      expect(
        humanizeBlockerCode('MENTOR_MKT_REVIEW_REQUIRED'),
        contains('Mentor Marketing'),
      );

      const v52Statuses = <String>[
        'PENDING_MENTOR_CHECK',
        'PENDING_SUPERVISOR_LOCK',
        'LOCKED',
        'EXEMPT',
        'CLOSED_BY_OVERRIDE',
        'APPROVE_MENTOR_CHECK',
        'ELIGIBLE',
        'NOT_ELIGIBLE',
        'EDUNEXT_SUBMITTED',
        'HIGH',
        'CRITICAL',
      ];
      for (final st in v52Statuses) {
        final label = statusText(st);
        expect(label, isNot(equals(st)));
        expect(label.trim(), isNotEmpty);
        expect(StatusBadge.toneForStatus(st), isNotNull);
      }
      expect(statusText('LOCKED'), isNot(contains('Ký khóa')));
      expect(statusText('PENDING_SUPERVISOR_LOCK'), contains('Xác nhận'));
    });

    testWidgets('AppMotion.duration honors MediaQuery.disableAnimations', (
      tester,
    ) async {
      late Duration normalDuration;
      late Duration reducedDuration;

      await tester.pumpWidget(
        _themed(
          Builder(
            builder: (context) {
              normalDuration = AppMotion.duration(context, AppMotion.standard);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(normalDuration, AppMotion.standard);

      await tester.pumpWidget(
        _themed(
          Builder(
            builder: (context) {
              reducedDuration = AppMotion.duration(context, AppMotion.standard);
              return const SizedBox.shrink();
            },
          ),
          disableAnimations: true,
        ),
      );
      expect(reducedDuration, Duration.zero);
    });
  });

  group('V5.2 Motion System — SDK Widgets & Reduced Motion', () {
    for (final reduced in [false, true]) {
      testWidgets(
        'All 6 motion widgets render and settle cleanly (reduced=$reduced)',
        (tester) async {
          var tapped = 0;
          var shake = 0;
          late StateSetter triggerShake;

          await tester.pumpWidget(
            _themed(
              StatefulBuilder(
                builder: (context, setState) {
                  triggerShake = setState;
                  return Scaffold(
                    body: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        FilledButton(
                          key: const Key('push-app-route-btn'),
                          onPressed: () => Navigator.push(
                            context,
                            AppPageRoute<void>(
                              builder: (_) => const Scaffold(
                                body: Center(child: Text('Màn hình đích')),
                              ),
                            ),
                          ),
                          child: const Text('Mở trang'),
                        ),
                        const SizedBox(height: 12),
                        StaggeredFadeSlide(
                          index: 0,
                          child: PressableSurface(
                            child: InkWell(
                              key: const Key('pressable-test'),
                              onTap: () => tapped++,
                              child: const Padding(
                                padding: EdgeInsets.all(12),
                                child: Text('Chạm để thử'),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        ErrorShakeBox(
                          trigger: shake,
                          child: const Text('Hộp kiểm tra rung lỗi'),
                        ),
                        const SizedBox(height: 12),
                        const ShimmerSkeleton(itemCount: 2, includeHero: true),
                        const SizedBox(height: 12),
                        const Center(
                          child: CheckmarkDrawBadge(
                            semanticLabel: 'Hoàn tất xác nhận',
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              disableAnimations: reduced,
            ),
          );

          await tester.pump(const Duration(milliseconds: 500));
          await tester.tap(find.byKey(const Key('pressable-test')));
          await tester.pump(const Duration(milliseconds: 200));
          expect(tapped, 1);

          triggerShake(() => shake++);
          await tester.pump(const Duration(milliseconds: 400));

          await tester.tap(find.byKey(const Key('push-app-route-btn')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('Màn hình đích'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('V5.2 Live Contract Features & Parity', () {
    testWidgets(
      'FAP Waiting Screen renders live ExternalResultDto (NOT_CONNECTED / SYNCED) and surfaces real 503 error with retry',
      (tester) async {
        var fail503 = true;
        var synced = false;
        var hitLegacyResult = false;
        final auth = await _signedIn((request) async {
          if (request.url.path == '/api/v1/projects/1/external-result') {
            if (fail503) {
              return json({'code': 'SERVICE_UNAVAILABLE'}, 503);
            }
            return json({
              'projectId': 1,
              'provider': 'FAP',
              'connectionStatus': synced ? 'SYNCED' : 'NOT_CONNECTED',
              'fapPortalUrl': 'https://fap.fpt.edu.vn/',
              'lastSyncedAt': synced ? '2026-12-12T08:00:00Z' : null,
              'message':
                  'Điểm học phần chính thức được Trường công bố trên cổng FAP.',
            });
          }
          if (request.url.path.endsWith('/result')) {
            hitLegacyResult = true;
            return json({'code': 'FEATURE_DECOMMISSIONED_V5'}, 410);
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        // 503 surfaces real error via RemotePage (no fake placeholder).
        await tester.pumpWidget(
          _themed(StudentResultScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Thử lại'), findsOneWidget);
        expect(find.byKey(const Key('fap-waiting-card')), findsNothing);
        expect(hitLegacyResult, isFalse);

        // 200 NOT_CONNECTED live DTO.
        fail503 = false;
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('fap-waiting-card')), findsOneWidget);
        expect(find.text('Tra cứu trên FAP'), findsOneWidget);
        expect(find.byKey(const Key('open-fap-portal-btn')), findsOneWidget);
        expect(hitLegacyResult, isFalse);

        // 200 SYNCED with lastSyncedAt timestamp.
        synced = true;
        await tester.pumpWidget(
          _themed(
            StudentResultScreen(
              key: const ValueKey('v52-fap-synced'),
              auth: auth,
              projectId: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Đã kết nối FAP'), findsOneWidget);
        expect(find.textContaining('Đồng bộ gần nhất:'), findsOneWidget);
      },
    );

    testWidgets(
      'Champion Box Voting: Student CLOSED makes 0 /summary calls (P0 fix); Lecturer opens M4, override-closes (409 reload + 200), views 2-col & handles 403',
      (tester) async {
        var submitCount = 0;
        var studentSummaryRequests = 0;
        final studentAuth = await _signedIn((request) async {
          final p = request.url.path;
          if (p == '/api/v1/projects/1/peer-evaluations/rounds') {
            return json(
              pageFixture([
                {
                  'id': 1,
                  'title': 'Nhóm 1 thành viên',
                  'status': 'EXEMPT',
                  'canSubmit': false,
                },
                {
                  'id': 2,
                  'title': 'Box Voting Mốc 4',
                  'status': 'OPEN',
                  'canSubmit': true,
                  'roster': [
                    {'userId': 17, 'fullName': 'Nguyễn Minh Anh'},
                    {
                      'userId': 18,
                      'fullName': 'Trần Quốc Huy',
                      'majorCode': 'SE',
                    },
                    {
                      'userId': 19,
                      'fullName': 'Lê Thảo Vy',
                      'majorCode': 'MKT',
                    },
                  ],
                },
                {
                  'id': 3,
                  'title': 'Vòng Mốc 4 đã chốt',
                  'status': 'CLOSED_BY_OVERRIDE',
                  'closedAt': '2026-12-10T10:00:00Z',
                  'overrideCloseReason': 'Quá hạn nộp phiếu sau nhắc nhở 48h',
                  'canSubmit': false,
                },
              ]),
            );
          }
          if (p == '/api/v1/projects/1/peer-evaluations/mine') {
            final roundId = request.url.queryParameters['roundId'];
            if (roundId == '3') {
              return json({
                'roundId': 3,
                'status': 'SUBMITTED',
                'submission': {
                  'id': 91,
                  'roundId': 3,
                  'status': 'SUBMITTED',
                  'submittedAt': '2026-12-09T11:30:00Z',
                  'concurrencyToken': 'tok-closed',
                  'items': [],
                },
              });
            }
            return json({
              'status': 'DRAFT',
              'submission': {'concurrencyToken': 'tok-1', 'items': []},
            });
          }
          if (p == '/api/v1/projects/1/peer-evaluations/rounds/2/mine' &&
              request.method == 'PUT') {
            return json({'concurrencyToken': 'tok-2', 'status': 'DRAFT'});
          }
          if (p == '/api/v1/projects/1/peer-evaluations/rounds/2/mine/submit' &&
              request.method == 'POST') {
            submitCount++;
            return json({'status': 'SUBMITTED'});
          }
          if (p.endsWith('/summary')) {
            studentSummaryRequests++;
            return json({'code': 'FORBIDDEN'}, 403);
          }
          return json({}, 404);
        });
        addTearDown(studentAuth.dispose);

        await tester.pumpWidget(
          _themed(
            PeerEvaluationScreen(
              auth: studentAuth,
              projectId: 1,
              onChanged: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. EXEMPT card renders with CTA to Final Handover.
        expect(find.byKey(const Key('box-voting-exempt-card')), findsOneWidget);
        expect(
          find.byKey(const Key('box-exempt-goto-final-btn')),
          findsOneWidget,
        );

        // 2. OPEN round: decrease points -> sum != 100 blocks submit, Chia đều restores 100, Champion + Submit succeeds.
        await tester.tap(find.text('Box Voting Mốc 4'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('box-dec-18')));
        await tester.pumpAndSettle();
        expect(find.text('Đã chia 95/100 điểm'), findsOneWidget);

        await tester.tap(find.byKey(const Key('peer-eval-submit-btn')));
        await tester.pumpAndSettle();
        expect(submitCount, 0);
        expect(find.textContaining('đúng 100 điểm'), findsOneWidget);

        await tester.tap(find.byKey(const Key('box-voting-equal-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Đã chia 100/100 điểm'), findsOneWidget);

        await tester.tap(find.byKey(const Key('box-champion-18')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('peer-eval-submit-btn')));
        await tester.pumpAndSettle();
        expect(submitCount, 1);
        expect(
          find.byKey(const Key('box-voting-submitted-card')),
          findsOneWidget,
        );
        expect(find.byType(CheckmarkDrawBadge), findsOneWidget);

        // 3. P0 Security Negative Test: Student opens CLOSED_BY_OVERRIDE round -> 0 /summary calls!
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Vòng Mốc 4 đã chốt'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Vòng Mốc 4 đã chốt'));
        await tester.pumpAndSettle();
        expect(studentSummaryRequests, 0);
        expect(
          find.byKey(const Key('student-closed-voting-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('student-closed-goto-final-btn')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Quá hạn nộp phiếu sau nhắc nhở 48h'),
          findsOneWidget,
        );

        // 4. Lecturer view: open-milestone4 -> override-close (409 reload + 200) -> 2-column summary + 403 safe card.
        var rounds = <Map<String, dynamic>>[];
        var openM4Calls = 0;
        var overrideCalls = 0;
        String? lastOverrideToken;
        String? lastOverrideReason;
        var summary403 = false;

        final lecturerAuth = await _signedIn((request) async {
          final p = request.url.path;
          if (p == '/api/v1/projects/1/peer-evaluations/rounds' &&
              request.method == 'GET') {
            return json(pageFixture(rounds));
          }
          if (p ==
                  '/api/v1/projects/1/peer-evaluations/rounds/open-milestone4' &&
              request.method == 'POST') {
            openM4Calls++;
            rounds = [
              {
                'id': 3,
                'projectId': 1,
                'title': 'Đánh giá chéo Mốc 4 (Champion Box Voting)',
                'status': 'OPEN',
                'concurrencyToken': 'tok-stale-1',
                'canManage': true,
                'canSubmit': false,
                'opensAt': '2026-12-01T00:00:00Z',
                'closesAt': '2026-12-15T00:00:00Z',
              },
            ];
            return json(rounds.first);
          }
          if (p ==
                  '/api/v1/projects/1/peer-evaluations/rounds/3/override-close' &&
              request.method == 'POST') {
            overrideCalls++;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            lastOverrideToken = body['concurrencyToken'] as String?;
            lastOverrideReason = body['reason'] as String?;
            if (overrideCalls == 1) {
              // Simulate 409 stale concurrency token so UI refreshes to fresh token.
              rounds = [
                {...rounds.first, 'concurrencyToken': 'tok-fresh-2'},
              ];
              return json({'code': 'STALE_CONCURRENCY_TOKEN'}, 409);
            }
            rounds = [
              {
                ...rounds.first,
                'status': 'CLOSED_BY_OVERRIDE',
                'concurrencyToken': 'tok-closed-3',
                'overrideCloseReason': lastOverrideReason,
              },
            ];
            return json(rounds.first);
          }
          if (p == '/api/v1/projects/1/peer-evaluations/rounds/3/summary') {
            if (summary403) return json({'code': 'FORBIDDEN'}, 403);
            return json({
              'roundId': 3,
              'projectId': 1,
              'triggerStage': 'MILESTONE_4',
              'votingMode': 'BOX_CONSTANT_SUM_100',
              'status': rounds.first['status'],
              'submittedCount': 3,
              'activeMemberCount': 3,
              'pendingVoterNames': [],
              'championUserIds': [18],
              'members': [
                {
                  'userId': 18,
                  'fullName': 'Trần Quốc Huy',
                  'majorCode': 'SE',
                  'isWaived': false,
                  'systemMetrics': {
                    'tasksDone': 14,
                    'tasksTotal': 15,
                    'evidenceCount': 12,
                    'weeklyReportsSubmitted': 10,
                    'meetingAttendancePercent': 95,
                  },
                  'boxVoting': {
                    'avgAllocationPoints': 58.0,
                    'championVotesReceived': 2,
                    'avgScheduleScore': 4.8,
                    'avgQualityScore': 4.9,
                    'avgCollabScore': 4.7,
                    'anomalyFlags': ['HIGH_DISCREPANCY'],
                  },
                },
              ],
            });
          }
          return json({}, 404);
        }, account: _primarySupervisorAccount);
        addTearDown(lecturerAuth.dispose);

        await tester.pumpWidget(
          _themed(
            PeerEvaluationScreen(
              key: const ValueKey('lecturer-box-voting'),
              auth: lecturerAuth,
              projectId: 1,
              onChanged: () {},
            ),
            appKey: const ValueKey('lecturer-box-voting-app'),
          ),
        );
        await tester.pumpAndSettle();

        // Empty list shows Mở đợt Box Voting Mốc 4 CTA for Lecturer.
        expect(find.byKey(const Key('box-open-m4-btn')), findsOneWidget);
        await tester.tap(find.byKey(const Key('box-open-m4-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
        await tester.pumpAndSettle();
        expect(openM4Calls, 1);

        // OPEN round with canManage=true exposes Đóng đợt ngoại lệ -> 409 reloads fresh token, retry succeeds!
        expect(
          find.byKey(const Key('box-override-close-btn-3')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('box-override-close-btn-3')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('impact-diff-reason-field')),
          'Quá hạn bỏ phiếu 48 giờ, đã nhắc nhóm',
        );
        await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
        await tester.pumpAndSettle();
        expect(overrideCalls, 1);
        expect(lastOverrideToken, 'tok-stale-1');

        // Retry with refreshed tok-fresh-2 succeeds.
        await tester.tap(find.byKey(const Key('box-override-close-btn-3')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('impact-diff-reason-field')),
          'Quá hạn bỏ phiếu 48 giờ, xác nhận đóng',
        );
        await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
        await tester.pumpAndSettle();
        expect(overrideCalls, 2);
        expect(lastOverrideToken, 'tok-fresh-2');
        expect(lastOverrideReason, contains('Quá hạn bỏ phiếu'));

        // Tap closed round -> Lecturer sees 2-column System vs Box Voting comparison.
        await tester.tap(
          find.text('Đánh giá chéo Mốc 4 (Champion Box Voting)'),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('box-compare-18')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('box-compare-18')), findsOneWidget);
        expect(find.text('Số liệu hệ thống'), findsOneWidget);
        expect(find.text('Box Voting (Ẩn danh)'), findsOneWidget);
        expect(find.text('Lệch pha (1)'), findsOneWidget);

        // 403 Forbidden renders clean access card without crash.
        summary403 = true;
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text('Đánh giá chéo Mốc 4 (Champion Box Voting)'),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('box-summary-forbidden-card')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'FinalLockScreen matches real PreDefenseLockStatusDto without synthetic flags, enforces Mentor MKT & Primary roles, and surfaces real 409/503 errors',
      (tester) async {
        // A. Student OPEN with incomplete Box Voting -> blocked with Box Voting CTA.
        final studentOpenAuth = await _signedIn((request) async {
          if (request.url.path.endsWith('/final-submission/lock-status')) {
            return json({
              'projectId': 1,
              'projectStatus': 'ACTIVE',
              'lockWorkflowStatus': 'OPEN',
              'boxVotingStatus': 'OPEN',
              'draftConcurrencyToken': 'draft-tok-1',
              'draftItems': [],
            });
          }
          return json({'items': []});
        });
        addTearDown(studentOpenAuth.dispose);

        await tester.pumpWidget(
          _themed(FinalLockScreen(auth: studentOpenAuth, projectId: 1)),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('box-voting-gate-card')), findsOneWidget);
        expect(find.byKey(const Key('goto-box-voting-btn')), findsOneWidget);
        expect(find.byKey(const Key('student-request-lock-btn')), findsNothing);

        // B. Mentor MKT (id=51) using EXACT real PreDefenseLockStatusDto (NO synthetic role flags!):
        //    - 409 STALE_CONCURRENCY_TOKEN surfaces real error (no fake BE-pending text)
        //    - 200 APPROVE_MENTOR_CHECK transitions to PENDING_SUPERVISOR_LOCK and Mentor MKT does NOT see Primary Lock button!
        var mentorStatus = 'PENDING_MENTOR_CHECK';
        var mentorDecision = 'PENDING';
        var mentorReturn409 = true;
        String? mentorDecisionSent;
        String? mentorTokenSent;
        final mentorAuth = await _signedIn((request) async {
          if (request.url.path.endsWith('/final-submission/lock-status')) {
            return json({
              'projectId': 1,
              'projectStatus': 'ACTIVE',
              'lockWorkflowStatus': mentorStatus,
              'draftConcurrencyToken': 'draft-tok-1',
              'boxVotingStatus': 'CLOSED',
              'mentorReviews': [
                {
                  'id': 10,
                  'reviewerUserId': 51,
                  'reviewerName': 'ThS. Phạm Lan Hương',
                  'majorId': 2,
                  'majorCode': 'MKT',
                  'decision': mentorDecision,
                  'concurrencyToken': 'rev-live-1',
                },
              ],
              'draftItems': [],
            });
          }
          if (request.url.path.endsWith('/final-submission/mentor-review') &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            mentorDecisionSent = body['decision'] as String?;
            mentorTokenSent = body['concurrencyToken'] as String?;
            if (mentorReturn409) {
              return json({'code': 'STALE_CONCURRENCY_TOKEN'}, 409);
            }
            mentorStatus = 'PENDING_SUPERVISOR_LOCK';
            mentorDecision = 'APPROVE_MENTOR_CHECK';
            return json({'status': 'PENDING_SUPERVISOR_LOCK'});
          }
          return json({}, 404);
        }, account: _mentorMktAccount);
        addTearDown(mentorAuth.dispose);

        await tester.pumpWidget(
          _themed(
            FinalLockScreen(
              key: const ValueKey('mentor-mkt'),
              auth: mentorAuth,
              projectId: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('mentor-mkt-action-card')), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const Key('mentor-approve-mkt-btn')),
        );
        await tester.tap(find.byKey(const Key('mentor-approve-mkt-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
        await tester.pumpAndSettle();
        expect(mentorDecisionSent, 'APPROVE_MENTOR_CHECK');
        expect(mentorTokenSent, 'rev-live-1');
        expect(find.textContaining('Dữ liệu đã thay đổi'), findsOneWidget);

        mentorReturn409 = false;
        await tester.ensureVisible(
          find.byKey(const Key('mentor-approve-mkt-btn')),
        );
        await tester.tap(find.byKey(const Key('mentor-approve-mkt-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Đã xác nhận phần MKT đạt'), findsOneWidget);
        // After approving, Mentor MKT must NOT be treated as Primary Supervisor!
        expect(
          find.byKey(const Key('supervisor-lock-final-btn')),
          findsNothing,
        );

        // C. Primary Supervisor (id=42) on exact real PreDefenseLockStatusDto (NO synthetic flags).
        var workflowStatus = 'PENDING_MENTOR_CHECK';
        String? supervisorDecision;
        final supAuth = await _signedIn((request) async {
          if (request.url.path.endsWith('/final-submission/lock-status')) {
            return json({
              'projectId': 1,
              'projectStatus': 'ACTIVE',
              'lockWorkflowStatus': workflowStatus,
              'draftConcurrencyToken': 'sup-tok-1',
              'boxVotingStatus': 'CLOSED',
              'mentorReviews': [
                {
                  'id': 10,
                  'reviewerUserId': 51,
                  'reviewerName': 'ThS. Phạm Lan Hương',
                  'majorId': 2,
                  'majorCode': 'MKT',
                  'decision': workflowStatus == 'PENDING_MENTOR_CHECK'
                      ? 'PENDING'
                      : 'APPROVE_MENTOR_CHECK',
                  'concurrencyToken': 'rev-live-1',
                },
              ],
              'draftItems': [],
            });
          }
          if (request.url.path.endsWith('/final-submission/supervisor-lock') &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            supervisorDecision = body['decision'] as String?;
            workflowStatus = 'LOCKED';
            return json({'status': 'LOCKED'});
          }
          return json({}, 404);
        }, account: _primarySupervisorAccount);
        addTearDown(supAuth.dispose);

        await tester.pumpWidget(
          _themed(
            FinalLockScreen(
              key: const ValueKey('primary-blocked'),
              auth: supAuth,
              projectId: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final blockedBtn = tester.widget<FilledButton>(
          find.byKey(const Key('supervisor-lock-final-btn')),
        );
        expect(blockedBtn.onPressed, isNull);
        final returnBtn = tester.widget<OutlinedButton>(
          find.byKey(const Key('supervisor-return-open-btn')),
        );
        expect(returnBtn.onPressed, isNotNull);

        workflowStatus = 'PENDING_SUPERVISOR_LOCK';
        await tester.pumpWidget(
          _themed(
            FinalLockScreen(
              key: const ValueKey('primary-ready'),
              auth: supAuth,
              projectId: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('supervisor-lock-final-btn')),
        );
        await tester.tap(find.byKey(const Key('supervisor-lock-final-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
        await tester.pumpAndSettle();
        expect(supervisorDecision, 'LOCK');

        // D. Student LOCKED -> CheckmarkDrawBadge + EduNext CTA + PATCH /edunext-receipt (503 real error & 200).
        var receipt503 = true;
        Map<String, dynamic>? receiptPayload;
        final studentLockedAuth = await _signedIn((request) async {
          if (request.url.path.endsWith('/final-submission/lock-status')) {
            return json({
              'projectId': 1,
              'projectStatus': 'FINAL_SUBMISSION',
              'lockWorkflowStatus': 'LOCKED',
              'coldManifestSha256': 'sha256-v52-demo-abcdef',
              'externalPortals': {
                'flmUrl': 'https://flm.fpt.edu.vn/',
                'eduNextUrl': 'https://fu-edunext.fpt.edu.vn/course/se28',
                'fapUrl': 'https://fap.fpt.edu.vn/',
              },
              'draftItems': [],
            });
          }
          if (request.url.path.endsWith('/final-submission/edunext-receipt') &&
              request.method == 'PATCH') {
            receiptPayload = jsonDecode(request.body) as Map<String, dynamic>;
            if (receipt503) {
              return json({'code': 'SERVICE_UNAVAILABLE'}, 503);
            }
            return json({'saved': true});
          }
          return json({'items': []});
        });
        addTearDown(studentLockedAuth.dispose);

        await tester.pumpWidget(
          _themed(
            FinalLockScreen(
              key: const ValueKey('student-locked'),
              auth: studentLockedAuth,
              projectId: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('final-confirmed-edunext-card')),
          findsOneWidget,
        );
        expect(find.byType(CheckmarkDrawBadge), findsOneWidget);
        expect(find.byKey(const Key('open-edunext-btn')), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('save-edunext-receipt-btn')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const Key('edunext-receipt-code-field')),
          'EDUNEXT-2026-SE28',
        );
        await tester.tap(find.byKey(const Key('save-edunext-receipt-btn')));
        await tester.pumpAndSettle();
        expect(receiptPayload?['receiptCode'], 'EDUNEXT-2026-SE28');
        expect(
          find.textContaining('Dịch vụ tạm thời chưa sẵn sàng'),
          findsOneWidget,
        );

        receipt503 = false;
        await tester.tap(find.byKey(const Key('save-edunext-receipt-btn')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Đã lưu biên nhận nộp bài EduNext'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'GateTimelineScreen renders FLM portal (+404 safe), Online/Offline review sessions & LecturerAssignmentsScreen skips /evaluation-assignments/my',
      (tester) async {
        var flm404 = false;
        final auth = await _signedIn((request) async {
          if (request.url.path == '/api/v1/projects/1/external-portals') {
            if (flm404) return json({'message': 'Not found'}, 404);
            return json({'flmUrl': 'https://flm.fpt.edu.vn/syllabus/sep490'});
          }
          if (request.url.path == '/api/v1/students/me/review-gates/timeline') {
            return json({
              'gates': [
                {
                  'gateCode': 'G1',
                  'gateName': 'Review Gate G1 - Đề cương',
                  'status': 'PASSED',
                  'reviewSession': {
                    'mode': 'ONLINE',
                    'meetingUrl': 'https://meet.google.com/abc-defg-hij',
                    'scheduledStartAt': '2026-10-15T02:00:00Z',
                  },
                },
                {
                  'gateCode': 'G2',
                  'gateName': 'Cổng kiểm duyệt G2 - Kiến trúc',
                  'status': 'UNDER_REVIEW',
                  'reviewSession': {
                    'mode': 'OFFLINE',
                    'roomCode': 'AL-301',
                    'scheduledStartAt': '2026-11-20T02:00:00Z',
                  },
                },
              ],
            });
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(GateTimelineScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('open-flm-portal-btn')), findsOneWidget);
        expect(find.textContaining('Chặng 1'), findsWidgets);
        expect(find.textContaining('AL-301'), findsOneWidget);
        expect(find.textContaining('Review Gate'), findsNothing);
        expect(find.textContaining('Cổng kiểm duyệt'), findsNothing);

        // 404 on /external-portals omits FLM button gracefully without error.
        flm404 = true;
        await tester.pumpWidget(
          _themed(
            GateTimelineScreen(
              key: const ValueKey('flm-404'),
              auth: auth,
              projectId: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('open-flm-portal-btn')), findsNothing);
        expect(find.textContaining('Chặng 1'), findsWidgets);

        // LecturerAssignmentsScreen calls only /reviewers/me/gate-assignments and survives 410.
        var hitDecommissionedEvaluator = false;
        var return410 = false;
        final lecAuth = await _signedIn((request) async {
          if (request.url.path.contains('/evaluation-assignments/my')) {
            hitDecommissionedEvaluator = true;
            return json({'code': 'FEATURE_DECOMMISSIONED_V5'}, 410);
          }
          if (request.url.path == '/api/v1/reviewers/me/gate-assignments') {
            if (return410) {
              return json({'code': 'FEATURE_DECOMMISSIONED_V5'}, 410);
            }
            return json({
              'items': [
                {
                  'id': 7,
                  'projectId': 1,
                  'projectCode': 'SE28',
                  'projectName': 'AI-PMS Liên ngành IT-MKT',
                  'gateCode': 'G2',
                  'status': 'ASSIGNED',
                },
              ],
            });
          }
          return json({}, 404);
        }, account: _primarySupervisorAccount);
        addTearDown(lecAuth.dispose);

        await tester.pumpWidget(
          _themed(LecturerAssignmentsScreen(auth: lecAuth)),
        );
        await tester.pumpAndSettle();
        expect(hitDecommissionedEvaluator, isFalse);
        expect(find.text('Phản biện Chặng'), findsOneWidget);
        expect(find.text('Chặng 2'), findsOneWidget);
        expect(find.text('AI-PMS Liên ngành IT-MKT'), findsOneWidget);

        return410 = true;
        await tester.pumpWidget(
          _themed(
            LecturerAssignmentsScreen(
              key: const ValueKey('stage-review-410'),
              auth: lecAuth,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Chưa có phân công'), findsOneWidget);
      },
    );

    testWidgets(
      'Student Dashboard Journey Strip, Actionable Risk Banner (Dashboard + AI 0-403), Supervisor 6 Chips & DeepLinkRouter V5.2',
      (tester) async {
        var hitForbiddenDigest = false;
        final studentAuth = await _signedIn((request) async {
          if (request.url.path == '/api/v1/dashboards/student') {
            return json({
              'asOfUtc': '2026-12-10T08:00:00Z',
              'context': {
                'selectedSemester': {'name': 'FA26'},
                'currentTeam': {'name': 'Nhóm SE28', 'isLeader': true},
              },
              'project': {
                'id': 1,
                'code': 'SE28',
                'title': 'Đồ án liên ngành IT-MKT',
                'status': 'FINAL_SUBMISSION',
                'edunextSubmitted': false,
                'supervisor': {'name': 'TS. Lê Quốc Bảo'},
                'analysis': {
                  'dataStatus': 'SUFFICIENT',
                  'riskLevel': 'HIGH',
                  'riskSummary': 'Có 2 công việc chậm tiến độ trước Mốc 4.',
                  'progressSummary': {'progressPercentage': 84},
                },
              },
              'unreadNotifications': 1,
              'assignedOpenTasks': 2,
              'assignedOverdueTasks': 2,
              'taskDeadlines': [],
              'milestoneDeadlines': [],
            });
          }
          if (request.url.path == '/api/v1/students/me/next-actions') {
            return json({'items': []});
          }
          if (request.url.path.contains('/ai/digest')) {
            hitForbiddenDigest = true;
            return json({'code': 'FORBIDDEN'}, 403);
          }
          return json({}, 404);
        });
        addTearDown(studentAuth.dispose);

        await tester.pumpWidget(
          _themed(Scaffold(body: DashboardScreen(auth: studentAuth))),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('student-journey-strip')), findsOneWidget);
        expect(
          find.byKey(const Key('student-risk-action-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('student-edunext-reminder-card')),
          findsOneWidget,
        );

        await tester.pumpWidget(_themed(AiHomeScreen(auth: studentAuth)));
        await tester.pumpAndSettle();
        expect(hitForbiddenDigest, isFalse);
        expect(find.byKey(const Key('ai-student-risk-banner')), findsOneWidget);

        // Supervisor 6 1-tap triage filter chips.
        final lecAuth = await _signedIn((request) async {
          if (request.url.path == '/api/v1/dashboards/supervisor') {
            return json({
              'asOfUtc': '2026-12-10T08:00:00Z',
              'workload': {
                'hasProfile': true,
                'isAvailable': true,
                'assignedProjects': 2,
                'profileMaxActiveProjects': 5,
              },
              'pendingProgressReviews': 1,
              'overdueTasks': 1,
              'projects': pageFixture([
                {
                  'id': 1,
                  'code': 'SE28',
                  'title': 'Đồ án liên ngành IT-MKT',
                  'status': 'ACTIVE',
                  'supervisorRole': 'DISCIPLINE_MENTOR',
                },
              ]),
            });
          }
          if (request.url.path == '/api/v1/supervisors/me/triage-queue') {
            return json({
              'totalCount': 2,
              'items': [
                {
                  'id': 10,
                  'projectId': 1,
                  'kind': 'FINAL_MENTOR_CHECK',
                  'title': 'Kiểm tra phần MKT nhóm SE28',
                  'status': 'PENDING_MENTOR_CHECK',
                },
                {
                  'id': 11,
                  'projectId': 1,
                  'kind': 'PROJECT_RISK_ALERT',
                  'title': 'Cảnh báo chậm tiến độ AI',
                  'severity': 'HIGH',
                  'status': 'OPEN',
                },
              ],
            });
          }
          return json({}, 404);
        }, account: _mentorMktAccount);
        addTearDown(lecAuth.dispose);

        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: SupervisorDashboardScreen(
                auth: lecAuth,
                onChanged: () {},
                onOpenProjects: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('lecturer-role/MENTOR_MKT')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('lecturer-role/FINAL_CONFIRM')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('lecturer-role/RISK')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('lecturer-role/MENTOR_MKT')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Kiểm tra phần MKT nhóm SE28'), findsOneWidget);
        expect(find.text('Cảnh báo chậm tiến độ AI'), findsNothing);

        // DeepLinkRouter V5.2 notification types resolve without throwing.
        expect(
          DeepLinkRouter.labelForKind('FINAL_MENTOR_CHECK'),
          contains('Rà soát MKT'),
        );
        expect(
          DeepLinkRouter.labelForKind('EDUNEXT_SUBMISSION_REMINDER'),
          contains('EduNext'),
        );
        expect(
          DeepLinkRouter.labelForKind('PROJECT_RISK_ALERT'),
          contains('rủi ro'),
        );
      },
    );
  });

  group('V5.2 Responsive (360×800@1.3x & 320×667@2.0x) & A11y Tap Targets', () {
    testWidgets(
      'Core V5.2 screens pass zero-overflow at 360×800@1.3x and 320×667@2.0x + WCAG 48dp tap targets',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          final auth = await _signedIn((request) async {
            final p = request.url.path;
            if (p == '/api/v1/projects/1/external-result') {
              return json({
                'provider': 'FAP',
                'connectionStatus': 'NOT_CONNECTED',
                'fapPortalUrl': 'https://fap.fpt.edu.vn/',
                'message': 'Điểm học phần chính thức được Trường công bố trên cổng FAP.',
              });
            }
            if (p == '/api/v1/projects/1/peer-evaluations/rounds') {
              return json(
                pageFixture([
                  {
                    'id': 2,
                    'title': 'Box Voting Mốc 4',
                    'status': 'OPEN',
                    'canSubmit': true,
                    'roster': [
                      {'userId': 17, 'fullName': 'Nguyễn Minh Anh'},
                      {
                        'userId': 18,
                        'fullName': 'Trần Quốc Huy',
                        'majorCode': 'SE',
                      },
                      {
                        'userId': 19,
                        'fullName': 'Lê Thảo Vy',
                        'majorCode': 'MKT',
                      },
                    ],
                  },
                ]),
              );
            }
            if (p == '/api/v1/projects/1/peer-evaluations/mine') {
              return json({
                'status': 'DRAFT',
                'submission': {'concurrencyToken': 'tok-1', 'items': []},
              });
            }
            if (p == '/api/v1/projects/1/final-submission/lock-status') {
              return json({
                'lockWorkflowStatus': 'LOCKED',
                'projectStatus': 'FINAL_SUBMISSION',
                'manifestSha256': 'sha256-responsive-check',
                'externalPortals': {
                  'eduNextUrl': 'https://fu-edunext.fpt.edu.vn/',
                },
                'draftItems': [],
              });
            }
            return json({'items': []});
          });
          addTearDown(auth.dispose);

          // 1. 360x800 @ 1.3x + Android 48dp tap target check on StudentResultScreen & FinalLockScreen & Champion Box Voting.
          await tester.binding.setSurfaceSize(const Size(360, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          tester.platformDispatcher.textScaleFactorTestValue = 1.3;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          await tester.pumpWidget(
            _themed(StudentResultScreen(auth: auth, projectId: 1)),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

          await tester.pumpWidget(
            _themed(FinalLockScreen(auth: auth, projectId: 1)),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

          await tester.pumpWidget(
            _themed(
              PeerEvaluationScreen(auth: auth, projectId: 1, onChanged: () {}),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Box Voting Mốc 4'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

          // 2. Extreme small screen 320x667 @ 2.0x + Reduced Motion -> zero overflow!
          await tester.binding.setSurfaceSize(const Size(320, 667));
          tester.platformDispatcher.textScaleFactorTestValue = 2.0;
          await tester.pumpWidget(
            _themed(
              FinalLockScreen(
                key: const ValueKey('small-320'),
                auth: auth,
                projectId: 1,
              ),
              disableAnimations: true,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('V5.2 End-to-End (E2E) Full App Journeys', () {
    testWidgets(
      'E2E-V52-Student: Login -> Risk Dashboard & Journey Strip -> Box Voting -> Final Handover EduNext -> FAP -> Logout',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        OfflineCacheStore.instance.wipeAll();
        var boxSubmitted = false;
        var receiptSaved = false;
        var loggedOut = false;

        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            final p = request.url.path;
            if (p == '/api/v1/auth/login') {
              return json({
                'accessToken': 'e2e-stu-access',
                'refreshToken': 'e2e-stu-refresh',
                'tokenType': 'Bearer',
                'expiresAtUtc': DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
                'refreshTokenExpiresAtUtc': DateTime.now()
                    .toUtc()
                    .add(const Duration(days: 1))
                    .toIso8601String(),
                'user': _studentAccount,
              });
            }
            if (p == '/api/v1/auth/me') return json(_studentAccount);
            if (p == '/api/v1/auth/logout') {
              loggedOut = true;
              return http.Response('', 204);
            }
            if (p == '/api/v1/dashboards/student') {
              return json({
                'asOfUtc': '2026-12-10T08:00:00Z',
                'context': {
                  'selectedSemester': {'name': 'FA26'},
                  'currentTeam': {'name': 'Nhóm SE28', 'isLeader': true},
                },
                'project': {
                  'id': 1,
                  'code': 'SE28',
                  'title': 'AI-PMS V5.2 FPTU',
                  'status': 'ACTIVE',
                  'boxVotingStatus': boxSubmitted ? 'CLOSED' : 'OPEN',
                  'supervisor': {'name': 'TS. Lê Quốc Bảo'},
                  'analysis': {
                    'dataStatus': 'SUFFICIENT',
                    'riskLevel': 'HIGH',
                    'progressSummary': {'progressPercentage': 80},
                  },
                },
                'unreadNotifications': 0,
                'assignedOpenTasks': 2,
                'assignedOverdueTasks': 1,
                'taskDeadlines': [],
                'milestoneDeadlines': [],
              });
            }
            if (p == '/api/v1/projects/1/peer-evaluations/rounds') {
              return json(
                pageFixture([
                  {
                    'id': 2,
                    'title': 'Champion Box Voting Mốc 4',
                    'status': 'OPEN',
                    'canSubmit': true,
                    'roster': [
                      {'userId': 17, 'fullName': 'Nguyễn Minh Anh'},
                      {'userId': 18, 'fullName': 'Trần Quốc Huy'},
                      {'userId': 19, 'fullName': 'Lê Thảo Vy'},
                    ],
                  },
                ]),
              );
            }
            if (p == '/api/v1/projects/1/peer-evaluations/mine') {
              return json({
                'status': boxSubmitted ? 'SUBMITTED' : 'DRAFT',
                'submission': {'concurrencyToken': 'tok-1', 'items': []},
              });
            }
            if (p == '/api/v1/projects/1/peer-evaluations/rounds/2/mine' &&
                request.method == 'PUT') {
              return json({'concurrencyToken': 'tok-2', 'status': 'DRAFT'});
            }
            if (p ==
                    '/api/v1/projects/1/peer-evaluations/rounds/2/mine/submit' &&
                request.method == 'POST') {
              boxSubmitted = true;
              return json({'status': 'SUBMITTED'});
            }
            if (p == '/api/v1/projects/1') {
              return json({
                'id': 1,
                'code': 'SE28',
                'title': 'AI-PMS V5.2 FPTU',
                'status': 'FINAL_SUBMISSION',
              });
            }
            if (p == '/api/v1/milestones/project/1' ||
                p == '/api/v1/milestones/project/1/progress') {
              return json([]);
            }
            if (p == '/api/v1/projects/1/final-submission/lock-status') {
              return json({
                'lockWorkflowStatus': 'LOCKED',
                'projectStatus': 'FINAL_SUBMISSION',
                'manifestSha256': 'sha256-e2e-final',
                'externalPortals': {
                  'eduNextUrl': 'https://fu-edunext.fpt.edu.vn/se28',
                },
                'draftItems': [],
              });
            }
            if (p == '/api/v1/projects/1/final-submission/edunext-receipt' &&
                request.method == 'PATCH') {
              receiptSaved = true;
              return json({'saved': true});
            }
            if (p == '/api/v1/projects/1/external-result') {
              return json({
                'provider': 'FAP',
                'connectionStatus': 'NOT_CONNECTED',
                'fapPortalUrl': 'https://fap.fpt.edu.vn/',
                'message': 'Tra cứu điểm chính thức trên cổng FAP.',
              });
            }
            return json({'items': [], 'totalCount': 0});
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
          ownsApi: true,
        );
        addTearDown(auth.dispose);
        await auth.restore();

        await tester.pumpWidget(AiPmsApp(auth: auth));
        await tester.pumpAndSettle();

        // 1. Login.
        await tester.enterText(
          find.byKey(const Key('email-field')),
          'sv.v52@fpt.edu.vn',
        );
        await tester.enterText(
          find.byKey(const Key('password-field')),
          'ValidPass123!',
        );
        await tester.ensureVisible(find.byKey(const Key('sign-in-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sign-in-button')));
        await tester.pumpAndSettle();

        // 2. Dashboard shows Journey Strip, High Risk Banner, and Box Voting Priority CTA.
        expect(find.byKey(const Key('student-journey-strip')), findsOneWidget);
        expect(
          find.byKey(const Key('student-risk-action-btn')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('student-box-voting-priority-btn')),
          200,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('student-box-voting-priority-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('student-box-voting-priority-btn')),
        );
        await tester.pumpAndSettle();

        // 3. Complete Champion Box Voting end-to-end.
        await tester.tap(find.text('Champion Box Voting Mốc 4'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('box-champion-18')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('peer-eval-submit-btn')));
        await tester.pumpAndSettle();
        expect(boxSubmitted, isTrue);
        expect(
          find.byKey(const Key('box-voting-submitted-card')),
          findsOneWidget,
        );

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // 4. Open Project tab -> Bàn giao cuối kỳ -> save EduNext receipt -> back -> Kết quả (FAP).
        await tester.tap(find.text('Đồ án'));
        await tester.pumpAndSettle();
        final verticalScroll = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last;
        await tester.scrollUntilVisible(
          find.text('Bàn giao cuối kỳ'),
          200,
          scrollable: verticalScroll,
        );
        await tester.ensureVisible(find.text('Bàn giao cuối kỳ'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bàn giao cuối kỳ'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('save-edunext-receipt-btn')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(
          find.byKey(const Key('edunext-receipt-code-field')),
        );
        await tester.enterText(
          find.byKey(const Key('edunext-receipt-code-field')),
          'EDUNEXT-E2E-01',
        );
        await tester.ensureVisible(
          find.byKey(const Key('save-edunext-receipt-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('save-edunext-receipt-btn')));
        await tester.pumpAndSettle();
        expect(receiptSaved, isTrue);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Kết quả đồ án (FAP)'),
          200,
          scrollable: verticalScroll,
        );
        await tester.ensureVisible(find.text('Kết quả đồ án (FAP)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kết quả đồ án (FAP)'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('fap-waiting-card')), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // 5. Logout cleanly.
        await tester.tap(find.text('Tài khoản'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('sign-out-button')),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.byKey(const Key('sign-out-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sign-out-button')));
        await tester.pumpAndSettle();
        expect(loggedOut, isTrue);
        expect(find.byType(SignInScreen), findsOneWidget);
      },
    );

    testWidgets(
      'E2E-V52-Lecturer: Interdisciplinary IT_MKT Triage -> Mentor MKT Check -> Phản biện Chặng (0 /evaluation-assignments/my)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        OfflineCacheStore.instance.wipeAll();
        var mentorApproved = false;
        var hitDecommissionedEvaluator = false;

        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            final p = request.url.path;
            if (p == '/api/v1/auth/login') {
              return json({
                'accessToken': 'e2e-lec-access',
                'refreshToken': 'e2e-lec-refresh',
                'tokenType': 'Bearer',
                'expiresAtUtc': DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
                'refreshTokenExpiresAtUtc': DateTime.now()
                    .toUtc()
                    .add(const Duration(days: 1))
                    .toIso8601String(),
                'user': _mentorMktAccount,
              });
            }
            if (p == '/api/v1/auth/me') return json(_mentorMktAccount);
            if (p == '/api/v1/auth/logout') return http.Response('', 204);
            if (p.contains('/evaluation-assignments/my')) {
              hitDecommissionedEvaluator = true;
              return json({'code': 'FEATURE_DECOMMISSIONED_V5'}, 410);
            }
            if (p == '/api/v1/dashboards/supervisor') {
              return json({
                'asOfUtc': '2026-12-10T08:00:00Z',
                'workload': {
                  'hasProfile': true,
                  'isAvailable': true,
                  'assignedProjects': 1,
                  'profileMaxActiveProjects': 5,
                },
                'pendingProgressReviews': 0,
                'overdueTasks': 0,
                'projects': pageFixture([
                  {
                    'id': 1,
                    'code': 'SE28',
                    'title': 'AI-PMS Liên ngành IT-MKT',
                    'status': 'ACTIVE',
                    'supervisorRole': 'DISCIPLINE_MENTOR',
                  },
                ]),
              });
            }
            if (p == '/api/v1/supervisors/me/triage-queue') {
              return json({
                'totalCount': 1,
                'items': [
                  {
                    'id': 10,
                    'projectId': 1,
                    'kind': 'FINAL_MENTOR_CHECK',
                    'title': 'Kiểm tra phần MKT nhóm SE28',
                    'status': 'PENDING_MENTOR_CHECK',
                  },
                ],
              });
            }
            if (p == '/api/v1/projects/1/final-submission/lock-status') {
              return json({
                'lockWorkflowStatus': mentorApproved
                    ? 'PENDING_SUPERVISOR_LOCK'
                    : 'PENDING_MENTOR_CHECK',
                'projectStatus': 'ACTIVE',
                'canMentorReview': !mentorApproved,
                'isDisciplineMentor': true,
                'isPrimarySupervisor': false,
                'concurrencyToken': 'mkt-tok-1',
                'mentorReviews': [
                  {
                    'reviewerUserId': 51,
                    'reviewerName': 'ThS. Phạm Lan Hương',
                    'majorCode': 'MKT',
                    'decision': mentorApproved
                        ? 'APPROVE_MENTOR_CHECK'
                        : 'PENDING',
                    'concurrencyToken': 'rev-mkt-1',
                  },
                ],
                'draftItems': [],
              });
            }
            if (p == '/api/v1/projects/1/final-submission/mentor-review' &&
                request.method == 'POST') {
              mentorApproved = true;
              return json({'status': 'PENDING_SUPERVISOR_LOCK'});
            }
            if (p == '/api/v1/reviewers/me/gate-assignments') {
              return json({
                'items': [
                  {
                    'id': 8,
                    'projectId': 2,
                    'projectCode': 'SE30',
                    'projectName': 'Nền tảng học tập số',
                    'gateCode': 'G2',
                    'status': 'ASSIGNED',
                  },
                ],
              });
            }
            return json({'items': [], 'totalCount': 0});
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
          ownsApi: true,
        );
        addTearDown(auth.dispose);
        await auth.restore();

        await tester.pumpWidget(AiPmsApp(auth: auth));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('email-field')),
          'mentor.mkt@fpt.edu.vn',
        );
        await tester.enterText(
          find.byKey(const Key('password-field')),
          'LecturerPass123!',
        );
        await tester.ensureVisible(find.byKey(const Key('sign-in-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sign-in-button')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('lecturer-role/MENTOR_MKT')),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Kiểm tra phần MKT nhóm SE28'),
          200,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .last,
        );
        await tester.ensureVisible(find.text('Kiểm tra phần MKT nhóm SE28'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kiểm tra phần MKT nhóm SE28'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('mentor-approve-mkt-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('mentor-approve-mkt-btn')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('impact-diff-confirm-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
        await tester.pumpAndSettle();
        expect(mentorApproved, isTrue);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('open-lecturer-assignments-chip')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('open-lecturer-assignments-chip')),
        );
        await tester.pumpAndSettle();
        expect(hitDecommissionedEvaluator, isFalse);
        expect(find.text('Chặng 2'), findsOneWidget);
        expect(find.text('Nền tảng học tập số'), findsOneWidget);
      },
    );
    test(
      'TriRibbonWavePainter repaints only when phase or variant changes',
      () {
        const base = TriRibbonWavePainter(
          phase: 0.0,
          variant: TriRibbonVariant.auth,
        );
        expect(
          base.shouldRepaint(
            const TriRibbonWavePainter(
              phase: 0.0,
              variant: TriRibbonVariant.auth,
            ),
          ),
          isFalse,
        );
        expect(
          base.shouldRepaint(
            const TriRibbonWavePainter(
              phase: 1.2,
              variant: TriRibbonVariant.auth,
            ),
          ),
          isTrue,
        );
        expect(
          base.shouldRepaint(
            const TriRibbonWavePainter(
              phase: 0.0,
              variant: TriRibbonVariant.workspace,
            ),
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'TriRibbonWaveBackground flows smoothly across phases when animate=true and freezes in Reduced Motion',
      (tester) async {
        // 1. Animated live wave advances phase smoothly without errors.
        await tester.pumpWidget(
          _themed(
            const TriRibbonWaveBackground(
              variant: TriRibbonVariant.splash,
              animate: true,
              child: Center(child: Text('AI-PMS')),
            ),
          ),
        );
        final firstPainter =
            tester
                    .widget<CustomPaint>(
                      find.byKey(const Key('tri-ribbon-wave-paint')),
                    )
                    .painter!
                as TriRibbonWavePainter;
        await tester.pump(const Duration(seconds: 3));
        final laterPainter =
            tester
                    .widget<CustomPaint>(
                      find.byKey(const Key('tri-ribbon-wave-paint')),
                    )
                    .painter!
                as TriRibbonWavePainter;
        expect(laterPainter.phase, greaterThan(firstPainter.phase));
        expect(tester.takeException(), isNull);

        // 2. Reduced Motion freezes wave statically at phase 0.
        await tester.pumpWidget(
          _themed(
            const TriRibbonWaveBackground(
              key: ValueKey('reduced-wave'),
              variant: TriRibbonVariant.auth,
              animate: true,
              child: Center(child: Text('AI-PMS')),
            ),
            disableAnimations: true,
          ),
        );
        await tester.pump(const Duration(seconds: 3));
        final reducedPainter =
            tester
                    .widget<CustomPaint>(
                      find.byKey(const Key('tri-ribbon-wave-paint')),
                    )
                    .painter!
                as TriRibbonWavePainter;
        expect(reducedPainter.phase, 0.0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SignInScreen applies Proposal #1 Tri-Ribbon wave backdrop with trimmed copy and zero overflow at 320dp@2.0x',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.binding.setSurfaceSize(const Size(320, 667));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          tester.platformDispatcher.textScaleFactorTestValue = 2.0;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final api = ApiClient(
            origin: 'https://api.example.test',
            client: MockClient((_) async => json({})),
          );
          final auth = AuthController(
            api: api,
            storage: MemoryRefreshTokenStore(),
            ownsApi: true,
          );
          addTearDown(auth.dispose);

          await tester.pumpWidget(_themed(SignInScreen(auth: auth)));
          await tester.pumpAndSettle();

          expect(find.byType(TriRibbonWaveBackground), findsOneWidget);
          expect(find.byType(AipmsGoldenToadHero), findsOneWidget);
          expect(
            find.byKey(const Key('login-journey-stepper')),
            findsOneWidget,
          );
          expect(find.text('AI-PMS'), findsOneWidget);
          expect(find.text('Chào mừng bạn!'), findsOneWidget);
          expect(find.text('Cóc Vàng'), findsOneWidget);
          expect(find.text('Chào mừng trở lại'), findsNothing);
          expect(find.textContaining('V5.2'), findsNothing);
          expect(find.textContaining('v1.4'), findsNothing);

          // Interactive Golden Toad mascot tap celebration completes cleanly with zero error.
          await tester.tap(find.byKey(const Key('login-golden-toad-mascot')));
          await tester.pump(const Duration(milliseconds: 220));
          await tester.pumpAndSettle();

          // Redundant marketing copy & badges stripped per user request.
          expect(
            find.textContaining('Quản lý tiến độ đồ án học phần'),
            findsNothing,
          );
          expect(find.textContaining('FPTU Capstone V5.2'), findsNothing);
          expect(find.textContaining('Theo dõi tiến độ'), findsNothing);
          expect(find.textContaining('Đồng bộ Web'), findsNothing);
          expect(
            find.textContaining('Sử dụng tài khoản được trường cấp'),
            findsNothing,
          );
          expect(find.textContaining('Dùng cùng tài khoản'), findsNothing);
          expect(tester.takeException(), isNull);

          // Restore phone portrait and verify Android 48dp tap target compliance.
          await tester.binding.setSurfaceSize(const Size(360, 800));
          tester.platformDispatcher.textScaleFactorTestValue = 1.0;
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'Octo-AI and F-Froggy preserve full interactive bounce, typing dots, moods and online dot effects',
      (tester) async {
        final quips = <String>[];
        var froggyCheers = 0;

        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: TriRibbonWaveBackground(
                variant: TriRibbonVariant.workspace,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OctoAiMascot(
                      key: const Key('octo-interactive-test'),
                      variant: OctoMascotVariant.welcome,
                      mood: OctoMascotMood.celebrate,
                      interactive: true,
                      onQuipChanged: quips.add,
                    ),
                    const SizedBox(height: 12),
                    const OctoAiMascot(
                      key: Key('octo-typing-test'),
                      variant: OctoMascotVariant.typing,
                      mood: OctoMascotMood.thinking,
                    ),
                    const SizedBox(height: 12),
                    FroggyChatMascot(
                      key: const Key('froggy-interactive-test'),
                      variant: FroggyMascotVariant.welcome,
                      interactive: true,
                      online: true,
                      onTapCheer: () => froggyCheers++,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // Step live animation frames for typing bounce & 3 FPT tri-dots.
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(const Key('octo-interactive-test')));
        await tester.pump(const Duration(milliseconds: 260));
        await tester.tap(find.byKey(const Key('froggy-interactive-test')));
        await tester.pump(const Duration(milliseconds: 260));
        await tester.pump(const Duration(milliseconds: 400));

        expect(quips.length, 1);
        expect(quips.first, isNotEmpty);
        expect(froggyCheers, 1);
        expect(find.byKey(const Key('octo-typing-test')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      'V5.2 Live APIs: stage-review-sessions (ONLINE/OFFLINE), read-only ReferenceRubricSheet (0 inputs), Calendar STAGE_REVIEW_SESSION + export.ics, LecturerAvailabilitySheet CRUD & neutral AI Preflight labels',
      (tester) async {
        // 1. GateTimelineScreen + GateDetailScreen merge live GET .../stage-review-sessions & open ReferenceRubricSheet.
        var sessionsRequested = 0;
        var rubricsRequested = 0;
        final stageAuth = await _signedIn((request) async {
          final p = request.url.path;
          if (p == '/api/v1/projects/1/external-portals') {
            return json({
              'flmUrl': 'https://flm.fpt.edu.vn/syllabus/sep490',
              'eduNextUrl': 'https://fu-edunext.fpt.edu.vn/',
              'fapUrl': 'https://fap.fpt.edu.vn/',
            });
          }
          if (p == '/api/v1/students/me/review-gates/timeline' ||
              p == '/api/v1/projects/1/review-gates') {
            return json({
              'gates': [
                {
                  'id': 101,
                  'gateCode': 'G1',
                  'sequence': 1,
                  'gateName': 'Đề cương',
                  'status': 'PASSED',
                },
                {
                  'id': 102,
                  'gateCode': 'G2',
                  'sequence': 2,
                  'gateName': 'Kiến trúc & MKT',
                  'status': 'UNDER_REVIEW',
                },
              ],
            });
          }
          if (p == '/api/v1/projects/1/stage-review-sessions') {
            sessionsRequested++;
            return json([
              {
                'id': 501,
                'gateInstanceId': 101,
                'projectId': 1,
                'gateCode': 'G1',
                'sequence': 1,
                'mode': 'ONLINE',
                'scheduledStartAt': '2026-10-15T02:00:00Z',
                'scheduledEndAt': '2026-10-15T02:30:00Z',
                'meetingUrl': 'https://meet.google.com/v52-stage-1',
                'status': 'PUBLISHED',
                'publishedAt': '2026-10-10T00:00:00Z',
                'concurrencyToken': 's-1',
              },
              {
                'id': 502,
                'gateInstanceId': 102,
                'projectId': 1,
                'gateCode': 'G2',
                'sequence': 2,
                'mode': 'OFFLINE',
                'scheduledStartAt': '2026-11-20T02:00:00Z',
                'scheduledEndAt': '2026-11-20T02:45:00Z',
                'roomCode': 'AL-402',
                'status': 'PUBLISHED',
                'publishedAt': '2026-11-15T00:00:00Z',
                'concurrencyToken': 's-2',
              },
            ]);
          }
          if (p == '/api/v1/rubrics/reference') {
            rubricsRequested++;
            return json([
              {
                'id': 701,
                'name': 'Rubric tham khảo SEP490',
                'description': 'Tiêu chí đánh giá chất lượng đồ án tốt nghiệp.',
                'departmentId': 1,
                'status': 'PUBLISHED',
                'criteria': [
                  {
                    'id': 1,
                    'name': 'Kiến trúc & Tích hợp',
                    'description': 'Đáp ứng yêu cầu hệ thống.',
                    'weightPercent': 40,
                    'maxScore': 10,
                    'sortOrder': 1,
                  },
                  {
                    'id': 2,
                    'name': 'Minh chứng triển khai',
                    'description': 'Có tài liệu & kiểm thử.',
                    'weightPercent': 60,
                    'maxScore': 10,
                    'sortOrder': 2,
                  },
                ],
              },
            ]);
          }
          if (p.endsWith('/anchored-comments')) return json([]);
          if (p.endsWith('/checklist')) return json({'items': []});
          return json({}, 404);
        });
        addTearDown(stageAuth.dispose);

        await tester.pumpWidget(
          _themed(GateTimelineScreen(auth: stageAuth, projectId: 1)),
        );
        await tester.pumpAndSettle();
        expect(sessionsRequested, greaterThanOrEqualTo(1));
        expect(find.text('Trực tuyến'), findsOneWidget);
        expect(find.text('Tham gia phòng phản biện ↗'), findsOneWidget);
        expect(find.text('Trực tiếp'), findsOneWidget);
        expect(find.text('Phòng AL-402'), findsOneWidget);

        // Open GateDetailScreen and trigger read-only ReferenceRubricSheet (strictly 0 TextField inputs!).
        await tester.tap(find.textContaining('Chặng 1'));
        await tester.pumpAndSettle();
        expect(find.byType(GateDetailScreen), findsOneWidget);
        expect(
          find.byKey(const Key('open-reference-rubric-btn')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('open-reference-rubric-btn')));
        await tester.pumpAndSettle();
        expect(rubricsRequested, 1);
        expect(find.text('Rubric tham khảo SEP490'), findsOneWidget);
        expect(
          find.text('Chỉ dùng tham khảo tiêu chí đánh giá của Khoa.'),
          findsOneWidget,
        );
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(TextFormField), findsNothing);

        // 2. CalendarScreen for Student: shows 'Chặng' + 'Review Chặng', hides Lecturer Availability, exports .ics.
        var icsExportHits = 0;
        String? lastSourceTypeQuery;
        final studentCalAuth = await _signedIn((request) async {
          if (request.url.path == '/api/v1/calendar') {
            lastSourceTypeQuery = request.url.queryParameters['sourceType'];
            return json({
              'items': [
                {
                  'sourceType': 'STAGE_REVIEW_SESSION',
                  'sourceId': 501,
                  'projectId': 1,
                  'projectCode': 'SEP490-G28',
                  'title': 'Review Chặng 1 (Online)',
                  'status': 'SCHEDULED',
                  'startAt': '2026-12-15T03:00:00Z',
                },
              ],
              'hasMore': false,
            });
          }
          if (request.url.path == '/api/v1/calendar/export.ics') {
            icsExportHits++;
            return http.Response(
              'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nSUMMARY:Review Chang 1\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n',
              200,
              headers: {'content-type': 'text/calendar; charset=utf-8'},
            );
          }
          return json({}, 404);
        });
        addTearDown(studentCalAuth.dispose);

        await tester.pumpWidget(
          _themed(
            CalendarScreen(
              key: const ValueKey('student-cal'),
              auth: studentCalAuth,
              onChanged: () {},
            ),
            appKey: const ValueKey('student-cal-app'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Chặng'), findsOneWidget);
        expect(find.text('Phản biện Chặng'), findsWidgets);
        expect(find.text('Cổng đánh giá'), findsNothing);
        expect(find.text('Lịch bảo vệ'), findsNothing);
        expect(
          find.byKey(const Key('lecturer-availability-btn')),
          findsNothing,
        );
        expect(
          EntityTarget.supportedTypes.contains('STAGE_REVIEW_SESSION'),
          isTrue,
        );
        expect(
          DeepLinkRouter.labelForKind('STAGE_REVIEW_SESSION'),
          'Phản biện Chặng',
        );

        // Filter by Phản biện Chặng chip (scroll horizontally first) and export .ics.
        await tester.ensureVisible(
          find.widgetWithText(ChoiceChip, 'Phản biện Chặng'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'Phản biện Chặng'));
        await tester.pumpAndSettle();
        expect(lastSourceTypeQuery, 'STAGE_REVIEW_SESSION');

        await tester.tap(find.byKey(const Key('calendar-export-ics-btn')));
        await tester.pumpAndSettle();
        expect(icsExportHits, 1);

        // 3. CalendarScreen for Lecturer: shows Lịch bận GV -> GET / POST / DELETE /api/v1/lecturer/availability-blocks.
        var blocks = <Map<String, dynamic>>[
          {
            'id': 801,
            'lecturerUserId': 42,
            'academicSemesterId': 9,
            'startAt': '2026-12-20T02:00:00Z',
            'endAt': '2026-12-20T04:00:00Z',
            'reason': 'Giảng lớp SE1801',
          },
        ];
        var postBlockCalls = 0;
        var deleteBlockCalls = 0;
        final lecturerCalAuth = await _signedIn((request) async {
          final p = request.url.path;
          if (p == '/api/v1/calendar') {
            return json({'items': [], 'hasMore': false});
          }
          if (p == '/api/v1/academic/semesters') {
            return json(
              pageFixture([
                {
                  'id': 9,
                  'code': 'FA26',
                  'name': 'Fall 2026',
                  'status': 'ACTIVE',
                },
              ]),
            );
          }
          if (p == '/api/v1/lecturer/availability-blocks' &&
              request.method == 'GET') {
            return json(blocks);
          }
          if (p == '/api/v1/lecturer/availability-blocks' &&
              request.method == 'POST') {
            postBlockCalls++;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final created = {
              'id': 802,
              'lecturerUserId': 42,
              'academicSemesterId': body['academicSemesterId'],
              'startAt': body['startAt'],
              'endAt': body['endAt'],
              'reason': body['reason'],
            };
            blocks = [...blocks, created];
            return json(created, 201);
          }
          if (p == '/api/v1/lecturer/availability-blocks/801' &&
              request.method == 'DELETE') {
            deleteBlockCalls++;
            blocks = blocks.where((b) => b['id'] != 801).toList();
            return http.Response('', 204);
          }
          return json({}, 404);
        }, account: _primarySupervisorAccount);
        addTearDown(lecturerCalAuth.dispose);

        await tester.pumpWidget(
          _themed(
            CalendarScreen(
              key: const ValueKey('lecturer-cal'),
              auth: lecturerCalAuth,
              onChanged: () {},
            ),
            appKey: const ValueKey('lecturer-cal-app'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('lecturer-availability-btn')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('lecturer-availability-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('availability-block-801')), findsOneWidget);
        expect(find.text('Giảng lớp SE1801'), findsOneWidget);

        // Add new block (POST).
        await tester.enterText(
          find.byKey(const Key('availability-reason-field')),
          'Họp Hội đồng khoa',
        );
        await tester.tap(find.byKey(const Key('availability-add-btn')));
        await tester.pumpAndSettle();
        expect(postBlockCalls, 1);
        expect(find.byKey(const Key('availability-block-802')), findsOneWidget);

        // Delete existing block (DELETE with confirm dialog).
        await tester.scrollUntilVisible(
          find.byKey(const Key('delete-availability-block-801')),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(
          find.byKey(const Key('delete-availability-block-801')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('confirm-delete-availability-btn')),
        );
        await tester.pumpAndSettle();
        expect(deleteBlockCalls, 1);
        expect(find.byKey(const Key('availability-block-801')), findsNothing);

        // 4. SubmissionPreflightScreen uses V5.2 neutral labels (0 'Sẵn sàng nộp' / 'Đạt').
        final preflightAuth = await _signedIn((request) async {
          if (request.url.path ==
              '/api/v1/ai-suite/projects/1/submissions/preflight') {
            return json({
              'verdict': 'READY',
              'readinessScore': 95,
              'summary': 'Các mục tài liệu chính đã có đầy đủ.',
              'checks': [
                {
                  'item': 'Báo cáo tổng kết',
                  'status': 'COMPLETE_SECTION',
                  'detail': 'Đã có đủ các chương bắt buộc.',
                },
              ],
            });
          }
          return json({}, 404);
        });
        addTearDown(preflightAuth.dispose);

        await tester.pumpWidget(
          _themed(
            SubmissionPreflightScreen(auth: preflightAuth, projectId: 1),
            appKey: const ValueKey('preflight-neutral-app'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('preflight-run-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Đầy đủ mục'), findsWidgets);
        expect(find.text('Sẵn sàng nộp'), findsNothing);
      },
    );
  });

  group('V5.2 Static Source Hygiene Guards', () {
    test('lib/ has ZERO decommissioned V4 APIs, ZERO legacy V4 Vietnamese terms, ZERO BE-V5.2 TODOs, and ZERO flutter/material.dart imports', () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      const forbiddenPatterns = <String>[
        'package:flutter/material.dart',
        '/campus-map',
        '/evaluation-assignments/my',
        '/cold/progress',
        '/result/history',
        '/defense-sessions',
        '/mentor-notes',
        '/appeals',
        'Chấm nguội',
        'Ký khóa',
        'Cổng kiểm duyệt',
        'Cổng đánh giá',
        'DEFENSE_SESSION',
        'TODO(BE-V5.2)',
        '_pendingBackend',
        'pendingBackendIntegration',
        'Sẵn sàng nộp',
        'Review Gate',
        'Bản đồ 3D Campus',
        'Phúc khảo',
      ];

      final violations = <String>[];
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final content = entity.readAsStringSync();
        for (final pattern in forbiddenPatterns) {
          if (content.contains(pattern)) {
            violations.add('${entity.path}: contains "$pattern"');
          }
        }
        // Ensure defenseEligibility uses SECOND_DEFENSE, never DEFERRED.
        if (content.contains("'DEFERRED'") || content.contains('"DEFERRED"')) {
          violations.add(
            '${entity.path}: contains DEFERRED (must use SECOND_DEFENSE)',
          );
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });
  });
}
