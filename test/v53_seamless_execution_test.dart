import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/formatting/vietnamese_humanizer.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/core/routing/deep_link_router.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/broadcasts/supervisor_broadcasts_screen.dart';
import 'package:ai_pms_mobile/features/chat/chat_controller.dart';
import 'package:ai_pms_mobile/features/chat/chat_screen.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/document_annotations_sheet.dart';
import 'package:ai_pms_mobile/features/workspace/activity_screen.dart';
import 'package:ai_pms_mobile/features/workspace/weekly_focus_screen.dart';
import 'package:ai_pms_mobile/features/workspace/workspace_models.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

Widget _app(Widget child, {double textScale = 1.0}) => MaterialApp(
  theme: buildAppTheme(),
  builder: (context, w) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: w!,
  ),
  home: child,
);

const _lecturerUser = <String, dynamic>{
  'id': 9,
  'email': 'lecturer@fpt.edu.vn',
  'fullName': 'TS. Lê Minh Đức',
  'roles': ['LECTURER'],
  'isActive': true,
};

void main() {
  group('V5.3 Seamless Execution — Mappers, Humanizer & DeepLink', () {
    test(
      'maps all 6 V5.3 error codes and unverified student codes cleanly',
      () {
        const codes = [
          'BROADCAST_PROJECT_OUT_OF_SCOPE',
          'ANNOTATION_ALREADY_PUBLISHED',
          'CHAT_MESSAGE_NOT_PROMOTABLE',
          'WEEKLY_FOCUS_LIMIT_EXCEEDED',
          'STREAM_PDF_UNSUPPORTED',
          'OFFICE_PDF_PREVIEW_DISABLED',
        ];
        for (final code in codes) {
          final mapped = V4ErrorMapper.messageForCode(code);
          expect(mapped, isNotNull);
          expect(mapped!, isNotEmpty);
          expect(mapped, isNot(contains(code)));
          final humanized = humanizeBlockerCode(code);
          expect(humanized, isNotEmpty);
          expect(humanized, isNot(contains(code)));
        }
        expect(
          humanizeBlockerCode('ACADEMIC_PROFILE_NOT_VERIFIED'),
          contains('xác minh'),
        );
        expect(
          humanizeBlockerCode('STUDENT_PROFILE_INELIGIBLE'),
          contains('phạm vi'),
        );
      },
    );

    test('statusText covers V5.3 statuses while preserving VERIFIED', () {
      expect(statusText('VERIFIED'), 'Đã xác minh');
      expect(statusText('UNREAD'), 'Chưa đọc');
      expect(statusText('ACKNOWLEDGED'), 'Đã tiếp nhận');
      expect(statusText('NEEDS_REVISION'), 'Cần bổ sung');
      expect(statusText('RESOLVED_BY_STUDENT'), 'SV báo đã sửa');
      expect(statusText('REOPENED'), 'Mở lại');
      expect(statusText('MUST_FIX'), 'Bắt buộc sửa');
      expect(statusText('CLARIFY'), 'Cần làm rõ');
      expect(statusText('SUGGESTION'), 'Gợi ý');
    });

    test(
      'DeepLinkRouter provides Vietnamese labels and icons for V5.3 kinds',
      () {
        const kinds = [
          'WEEKLY_FOCUS_TASK',
          'SUPERVISOR_BROADCAST',
          'SUPERVISOR_BROADCAST_PENDING',
          'BROADCAST_SUBMISSION_REVIEW',
          'DOCUMENT_ANNOTATION',
          'DOCUMENT_ANNOTATION_OPEN',
          'ANNOTATION_REVISION_READY',
          'ACTION_ITEM_OPEN',
        ];
        for (final k in kinds) {
          expect(DeepLinkRouter.labelForKind(k), isNot('Cần xử lý'));
          expect(
            DeepLinkRouter.iconForKind(k),
            isNot(Icons.priority_high_outlined),
          );
        }
      },
    );
  });

  group('V5.3 Unverified Student & Weekly Focus Dashboard Badges', () {
    testWidgets(
      'DashboardScreen shows unverified academic guidance banner when PENDING without team',
      (tester) async {
        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return json(loginFixture());
            }
            if (request.url.path == '/api/v1/auth/me') return json(user);
            if (request.url.path == '/api/v1/dashboards/student') {
              return json({
                'asOfUtc': '2026-12-16T08:00:00Z',
                'context': {
                  'selectedSemester': {'id': 1, 'name': 'Spring 2026'},
                  'currentTeam': null,
                  'academic': {
                    'status': 'PENDING',
                    'issues': ['ACADEMIC_PROFILE_NOT_VERIFIED'],
                  },
                },
                'project': null,
                'unreadNotifications': 0,
                'assignedOpenTasks': 0,
                'assignedOverdueTasks': 0,
                'taskDeadlines': [],
                'milestoneDeadlines': [],
              });
            }
            if (request.url.path == '/api/v1/students/me/next-actions') {
              return json({'items': []});
            }
            return json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        addTearDown(auth.dispose);
        addTearDown(api.close);
        await auth.signIn('student@example.test', 'secret');

        await tester.pumpWidget(
          _app(
            DashboardScreen(auth: auth, onChanged: () {}, onOpenProject: () {}),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('student-unverified-academic-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('xác minh'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DashboardScreen displays Trọng tâm tuần badge on Next Actions with isWeeklyFocus=true',
      (tester) async {
        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return json(loginFixture());
            }
            if (request.url.path == '/api/v1/auth/me') return json(user);
            if (request.url.path == '/api/v1/dashboards/student') {
              return json({
                'asOfUtc': '2026-12-16T08:00:00Z',
                'context': {
                  'selectedSemester': {'id': 1, 'name': 'Spring 2026'},
                  'currentTeam': {'id': 4, 'name': 'Nhóm SE28'},
                  'academic': {'status': 'VERIFIED', 'issues': []},
                },
                'project': {
                  'id': 1,
                  'code': 'SE28-01',
                  'title': 'AI-PMS',
                  'status': 'ACTIVE',
                },
                'unreadNotifications': 1,
                'assignedOpenTasks': 2,
                'assignedOverdueTasks': 0,
                'taskDeadlines': [],
                'milestoneDeadlines': [],
              });
            }
            if (request.url.path == '/api/v1/students/me/next-actions') {
              return json({
                'items': [
                  {
                    'kind': 'TASK',
                    'entityId': 77,
                    'projectId': 1,
                    'title': 'Hoàn thiện API Weekly Focus',
                    'status': 'IN_PROGRESS',
                    'priority': 'HIGH',
                    'isWeeklyFocus': true,
                  },
                ],
              });
            }
            if (request.url.path == '/api/v1/projects/1/gates') {
              return json([]);
            }
            if (request.url.path == '/api/v1/projects/1/risk-alerts') {
              return json({'items': []});
            }
            return json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        addTearDown(auth.dispose);
        addTearDown(api.close);
        await auth.signIn('student@example.test', 'secret');

        await tester.pumpWidget(
          _app(
            DashboardScreen(auth: auth, onChanged: () {}, onOpenProject: () {}),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Hoàn thiện API Weekly Focus'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Hoàn thiện API Weekly Focus'), findsOneWidget);
        expect(find.text('Trọng tâm tuần'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('V5.3 Pillar 4 — Weekly Focus & Report Comparison', () {
    testWidgets(
      'WeeklyFocusScreen enforces role unpin permissions, pins candidate task, and handles 409 limit',
      (tester) async {
        var pinCalls = 0;
        var unpinCalls = 0;
        var hitLimit = false;
        final items = <Map<String, dynamic>>[
          {
            'id': 1,
            'taskId': 10,
            'taskCode': 'TSK-10',
            'title': 'Kiến trúc DB V5.3',
            'status': 'IN_PROGRESS',
            'pinnedByRole': 'SUPERVISOR',
            'pinnedByName': 'TS. Lê Minh Đức',
            'note': 'Ưu tiên cao từ GVHD',
          },
          {
            'id': 2,
            'taskId': 11,
            'taskCode': 'TSK-11',
            'title': 'Viết Unit Test Mobile',
            'status': 'TODO',
            'pinnedByRole': 'STUDENT',
            'pinnedByName': 'Nguyễn Văn A',
          },
        ];

        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return json(loginFixture());
            }
            if (request.url.path == '/api/v1/auth/me') return json(user);
            if (request.url.path == '/api/v1/projects/1/weekly-focus') {
              if (request.method == 'POST') {
                pinCalls++;
                if (hitLimit) {
                  return json({
                    'code': 'WEEKLY_FOCUS_LIMIT_EXCEEDED',
                    'detail': 'Exceeded weekly focus limit',
                  }, 409);
                }
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                items.add({
                  'id': 3,
                  'taskId': body['taskId'],
                  'taskCode': 'TSK-12',
                  'title': 'Tối ưu Cache Offline',
                  'status': 'TODO',
                  'pinnedByRole': 'STUDENT',
                  'pinnedByName': 'Nguyễn Văn A',
                  'note': body['note'],
                });
                return json(items.last, 201);
              }
              return json({
                'weekStartDate': '2026-12-14',
                'weekEndDate': '2026-12-20',
                'studentLimit': 5,
                'totalLimit': 7,
                'studentPinnedCount': items
                    .where((i) => i['pinnedByRole'] == 'STUDENT')
                    .length,
                'supervisorPinnedCount': items
                    .where((i) => i['pinnedByRole'] == 'SUPERVISOR')
                    .length,
                'completedCount': 0,
                'items': items,
              });
            }
            if (request.url.path == '/api/v1/projects/1/weekly-focus/11' &&
                request.method == 'DELETE') {
              unpinCalls++;
              items.removeWhere((i) => i['taskId'] == 11);
              return http.Response('', 204);
            }
            if (request.url.path == '/api/v1/tasks/project/1') {
              return json({
                'items': [
                  {'id': 12, 'title': 'Tối ưu Cache Offline', 'status': 'TODO'},
                  {
                    'id': 13,
                    'title': 'Kiểm thử tải hệ thống',
                    'status': 'TODO',
                  },
                ],
                'page': 1,
                'pageSize': 60,
                'totalPages': 1,
                'totalCount': 1,
              });
            }
            return json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        addTearDown(auth.dispose);
        addTearDown(api.close);
        await auth.signIn('student@example.test', 'secret');

        tester.view.physicalSize = const Size(430, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _app(WeeklyFocusScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();

        // Student cannot unpin SUPERVISOR-pinned item (10), CAN unpin STUDENT-pinned item (11)
        expect(find.byKey(const Key('weekly-focus-unpin-10')), findsNothing);
        expect(find.byKey(const Key('weekly-focus-unpin-11')), findsOneWidget);

        // Unpin task 11
        await tester.ensureVisible(
          find.byKey(const Key('weekly-focus-unpin-11')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('weekly-focus-unpin-11')));
        await tester.pumpAndSettle();
        expect(unpinCalls, 1);

        // Pin task 12
        await tester.tap(find.byKey(const Key('weekly-focus-pin-open-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('weekly-focus-note-field')),
          'Kịp demo thứ 6',
        );
        await tester.tap(find.byKey(const Key('weekly-focus-pin-submit-btn')));
        await tester.pumpAndSettle();
        expect(pinCalls, 1);
        expect(find.text('Tối ưu Cache Offline'), findsOneWidget);

        // Negative 409 limit handling (pins second unpinned candidate task 13)
        hitLimit = true;
        await tester.tap(find.byKey(const Key('weekly-focus-pin-open-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('weekly-focus-pin-submit-btn')));
        await tester.pumpAndSettle();
        expect(pinCalls, 2);
        expect(find.textContaining('giới hạn'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ReportDetailScreen renders WeeklyFocusComparisonSection when weeklyFocusComparison is present',
      (tester) async {
        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return json(loginFixture());
            }
            if (request.url.path == '/api/v1/auth/me') return json(user);
            if (request.url.path == '/api/v1/progress-reports/55') {
              return json({
                'id': 55,
                'projectId': 1,
                'reportType': 'WEEKLY',
                'status': 'SUBMITTED',
                'periodStart': '2026-12-07',
                'periodEnd': '2026-12-13',
                'summary': 'Hoàn thành 3/4 đầu việc trọng tâm.',
                'completedWork': 'Hoàn thành API',
                'weeklyFocusComparison': {
                  'weekStartDate': '2026-12-07',
                  'totalCommitted': 2,
                  'completedCount': 1,
                  'carryOverCount': 1,
                  'items': [
                    {
                      'taskId': 10,
                      'taskCode': 'TSK-10',
                      'title': 'API Broadcast',
                      'statusAtSnapshot': 'DONE',
                      'isCompleted': true,
                      'evidenceCount': 2,
                      'pinnedByRole': 'STUDENT',
                      'pinnedByName': 'Nguyễn Văn A',
                    },
                    {
                      'taskId': 11,
                      'taskCode': 'TSK-11',
                      'title': 'Test E2E',
                      'statusAtSnapshot': 'IN_PROGRESS',
                      'isCompleted': false,
                      'evidenceCount': 0,
                      'pinnedByRole': 'SUPERVISOR',
                      'pinnedByName': 'TS. Lê Minh Đức',
                    },
                  ],
                },
                'files': [],
                'feedbacks': [],
              });
            }
            return json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        addTearDown(auth.dispose);
        addTearDown(api.close);
        await auth.signIn('student@example.test', 'secret');

        await tester.pumpWidget(
          _app(ReportDetailScreen(auth: auth, id: 55, onChanged: () {})),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('weekly-focus-comparison-section')),
          findsOneWidget,
        );
        expect(find.textContaining('API Broadcast'), findsOneWidget);
        expect(find.textContaining('Test E2E'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('V5.3 Pillar 3 — Supervisor Broadcasts (Lecturer & Student)', () {
    testWidgets(
      'LecturerBroadcastsScreen creates broadcast, approves target with concurrencyToken, and handles 429 remind cooldown',
      (tester) async {
        var createCalls = 0;
        var verifyCalls = 0;
        var remindCalls = 0;
        final broadcasts = <Map<String, dynamic>>[
          {
            'id': 200,
            'lecturerUserId': 9,
            'lecturerName': 'TS. Lê Minh Đức',
            'senderRole': 'PRIMARY',
            'title': 'Kiểm tra bản nháp Chặng 2',
            'instructions': 'Nộp file SRS cập nhật và sơ đồ kiến trúc.',
            'requireAttachment': true,
            'dueAt': '2026-12-20T16:00:00Z',
            'createdAt': '2026-12-15T08:00:00Z',
            'totalTargets': 2,
            'unreadCount': 1,
            'acknowledgedCount': 0,
            'submittedCount': 1,
            'verifiedCount': 0,
            'needsRevisionCount': 0,
            'overdueCount': 0,
            'targets': [
              {
                'id': 301,
                'broadcastId': 200,
                'projectId': 1,
                'projectCode': 'SE28-01',
                'projectTitle': 'AI-PMS',
                'teamName': 'Nhóm SE28',
                'status': 'SUBMITTED',
                'responseNote': 'Nhóm đã nộp file SRS v2.',
                'evidenceFileId': 88,
                'evidenceFileName': 'SRS_v2.pdf',
                'concurrencyToken': 'tok-301',
              },
              {
                'id': 302,
                'broadcastId': 200,
                'projectId': 2,
                'projectCode': 'SE28-02',
                'projectTitle': 'Smart Campus',
                'teamName': 'Nhóm Campus',
                'status': 'UNREAD',
                'concurrencyToken': 'tok-302',
              },
            ],
          },
        ];

        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return json(loginFixture());
            }
            if (request.url.path == '/api/v1/auth/me') {
              return json(_lecturerUser);
            }
            if (request.url.path == '/api/v1/lecturer/broadcasts') {
              if (request.method == 'POST') {
                createCalls++;
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                expect(body['projectIds'], [1]);
                return json(broadcasts.first, 201);
              }
              return json(broadcasts);
            }
            if (request.url.path == '/api/v1/dashboards/supervisor') {
              return json({
                'projects': {
                  'items': [
                    {
                      'id': 1,
                      'projectCode': 'SE28-01',
                      'title': 'AI-PMS',
                      'teamName': 'Nhóm SE28',
                      'status': 'ACTIVE',
                    },
                  ],
                  'page': 1,
                  'pageSize': 30,
                  'totalPages': 1,
                  'totalCount': 1,
                },
              });
            }
            if (request.url.path ==
                    '/api/v1/lecturer/broadcasts/200/targets/301/verify' &&
                request.method == 'POST') {
              verifyCalls++;
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['decision'], 'VERIFIED');
              expect(body['concurrencyToken'], 'tok-301');
              (broadcasts.first['targets'] as List)[0]['status'] = 'VERIFIED';
              return json((broadcasts.first['targets'] as List)[0]);
            }
            if (request.url.path ==
                    '/api/v1/lecturer/broadcasts/200/targets/302/remind' &&
                request.method == 'POST') {
              remindCalls++;
              return json({
                'code': 'RATE_LIMITED',
                'detail': 'Đã gửi nhắc nhở trong vòng 12 giờ qua.',
              }, 429);
            }
            return json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        addTearDown(auth.dispose);
        addTearDown(api.close);
        await auth.signIn('lecturer@fpt.edu.vn', 'secret');

        tester.view.physicalSize = const Size(430, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(_app(LecturerBroadcastsScreen(auth: auth)));
        await tester.pumpAndSettle();

        expect(find.text('Kiểm tra bản nháp Chặng 2'), findsOneWidget);

        // Create new broadcast
        await tester.tap(find.byKey(const Key('create-broadcast-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('broadcast-title-field')),
          'Kiểm tra Slide Chặng 3',
        );
        await tester.enterText(
          find.byKey(const Key('broadcast-instructions-field')),
          'Chuẩn bị bản demo và slide trước thứ 6.',
        );
        await tester.tap(find.byKey(const Key('create-broadcast-submit-btn')));
        await tester.pumpAndSettle();
        expect(createCalls, 1);

        // Verify submitted target 301
        await tester.ensureVisible(
          find.byKey(const Key('broadcast-approve-301')),
        );
        await tester.tap(find.byKey(const Key('broadcast-approve-301')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('broadcast-verify-submit-btn')));
        await tester.pumpAndSettle();
        expect(verifyCalls, 1);

        // Remind target 302 -> 429 handled cleanly
        await tester.ensureVisible(
          find.byKey(const Key('broadcast-remind-302')),
        );
        await tester.tap(find.byKey(const Key('broadcast-remind-302')));
        await tester.pumpAndSettle();
        expect(remindCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ProjectBroadcastsScreen supports Student acknowledge (createTask+pinWeeklyFocus) and respond with project file + 409 reload',
      (tester) async {
        var ackCalls = 0;
        var respondCalls = 0;
        var triggerConflict = false;
        final item = <String, dynamic>{
          'targetId': 401,
          'broadcastId': 200,
          'projectId': 1,
          'lecturerUserId': 9,
          'lecturerName': 'TS. Lê Minh Đức',
          'senderRole': 'PRIMARY',
          'title': 'Rà soát tài liệu đặc tả',
          'instructions': 'Kiểm tra lại mục 3 và đính kèm file PDF.',
          'requireAttachment': false,
          'status': 'UNREAD',
          'concurrencyToken': 'tok-401',
        };

        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return json(loginFixture());
            }
            if (request.url.path == '/api/v1/auth/me') return json(user);
            if (request.url.path == '/api/v1/projects/1/broadcasts') {
              return json([item]);
            }
            if (request.url.path == '/api/v1/projects/1/milestones') {
              return json([
                {'id': 5, 'title': 'Mốc 2 - Đặc tả'},
              ]);
            }
            if (request.url.path == '/api/v1/projects/1/files') {
              return json({
                'items': [
                  {'id': 88, 'fileName': 'SRS_v2.pdf'},
                ],
                'page': 1,
                'pageSize': 40,
                'totalPages': 1,
                'totalCount': 1,
              });
            }
            if (request.url.path ==
                    '/api/v1/projects/1/broadcasts/401/acknowledge' &&
                request.method == 'POST') {
              ackCalls++;
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['createTask'], isTrue);
              expect(body['pinWeeklyFocus'], isTrue);
              item['status'] = 'ACKNOWLEDGED';
              item['linkedTaskId'] = 99;
              return json(item);
            }
            if (request.url.path ==
                    '/api/v1/projects/1/broadcasts/401/respond' &&
                request.method == 'POST') {
              respondCalls++;
              if (triggerConflict) {
                return json({'code': 'STALE_CONCURRENCY_TOKEN'}, 409);
              }
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['concurrencyToken'], 'tok-401');
              item['status'] = 'SUBMITTED';
              item['responseNote'] = body['responseNote'];
              return json(item);
            }
            return json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        addTearDown(auth.dispose);
        addTearDown(api.close);
        await auth.signIn('student@example.test', 'secret');

        await tester.pumpWidget(
          _app(ProjectBroadcastsScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();

        // Acknowledge
        await tester.tap(find.byKey(const Key('broadcast-ack-401')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('broadcast-ack-submit-btn')));
        await tester.pumpAndSettle();
        expect(ackCalls, 1);

        // Respond -> first simulate 409 conflict
        triggerConflict = true;
        await tester.tap(find.byKey(const Key('broadcast-respond-401')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('broadcast-respond-note-field')),
          'Nhóm đã kiểm tra và bổ sung mục 3.',
        );
        await tester.tap(find.byKey(const Key('broadcast-respond-submit-btn')));
        await tester.pumpAndSettle();
        expect(respondCalls, 1);
        expect(find.textContaining('vừa được cập nhật'), findsWidgets);

        // Retry respond -> succeeds
        triggerConflict = false;
        await tester.tap(find.byKey(const Key('broadcast-respond-401')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('broadcast-respond-note-field')),
          'Nhóm đã hoàn tất phản hồi.',
        );
        await tester.tap(find.byKey(const Key('broadcast-respond-submit-btn')));
        await tester.pumpAndSettle();
        expect(respondCalls, 2);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('V5.3 Pillar 2 — Chat-to-Action & SignalR MessageLinksChanged', () {
    test(
      'ChatController.applyMessageLinkUpdate patches link status in-place',
      () {
        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((_) async => json({})),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        final ctrl = ChatController(auth, '10');
        ctrl.messages = [
          {
            'id': '9001',
            'sequence': '1',
            'body': 'Chốt API V5.3',
            'links': [
              {
                'id': 501,
                'linkType': 'TASK',
                'targetId': 77,
                'targetCode': 'TSK-77',
                'targetLabel': 'Build V5.3',
                'liveStatus': 'TODO',
              },
            ],
          },
        ];

        final updated = ctrl.applyMessageLinkUpdate({
          'conversationId': '10',
          'messageId': '9001',
          'linkId': 501,
          'linkType': 'TASK',
          'targetId': 77,
          'targetCode': 'TSK-77',
          'targetLabel': 'Build V5.3',
          'liveStatus': 'DONE',
        });

        expect(updated, isTrue);
        final links = recordsOf(ctrl.messages.first['links']);
        expect(links, hasLength(1));
        expect(links.first['liveStatus'], 'DONE');

        // Append second link (DECISION)
        ctrl.applyMessageLinkUpdate({
          'conversationId': '10',
          'messageId': '9001',
          'linkId': 502,
          'linkType': 'DECISION',
          'targetId': 31,
          'targetLabel': 'Chốt Flutter 3.50',
        });
        expect(recordsOf(ctrl.messages.first['links']), hasLength(2));

        ctrl.dispose();
        auth.dispose();
        api.close();
      },
    );

    testWidgets(
      'ChatThreadScreen promotes PROJECT chat (string projectId) to Task and hides promotion on DIRECT chat',
      (tester) async {
        var promoteTaskCalls = 0;
        var conversationKind = 'PROJECT';
        String? conversationProjectId = '12';

        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return json(loginFixture());
            }
            if (request.url.path == '/api/v1/auth/me') return json(user);
            if (request.url.path == '/api/v1/chat/conversations/10') {
              return json({
                'id': '10',
                'kind': conversationKind,
                'title': conversationKind == 'PROJECT'
                    ? 'Nhóm AI-PMS'
                    : 'Tin nhắn riêng',
                'projectId': conversationProjectId,
                'canSend': true,
                'version': '1',
              });
            }
            if (request.url.path == '/api/v1/chat/conversations/10/messages') {
              return json({
                'items': [
                  {
                    'id': '9001',
                    'sequence': '1',
                    'senderId': '17',
                    'senderName': 'Nguyễn Văn A',
                    'body': 'Triển khai Inline Document Annotations',
                    'createdAt': '2026-12-16T08:00:00Z',
                    'attachments': [
                      {
                        'id': 'att-1',
                        'fileName': 'spec.pdf',
                        'contentType': 'application/pdf',
                        'sizeBytes': 1024,
                      },
                    ],
                  },
                ],
                'hasMore': false,
              });
            }
            if (request.url.path == '/api/v1/chat/conversations/10/read') {
              return http.Response('', 204);
            }
            if (request.url.path == '/api/v1/projects/12/milestones') {
              return json([
                {'id': 5, 'title': 'Mốc 3 - Hoàn thiện'},
              ]);
            }
            if (request.url.path ==
                    '/api/v1/chat/conversations/10/messages/9001/promote-task' &&
                request.method == 'POST') {
              promoteTaskCalls++;
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['milestoneId'], 5);
              expect(body['pinWeeklyFocus'], isTrue);
              return json({
                'id': 501,
                'linkType': 'TASK',
                'targetId': 77,
                'targetCode': 'TSK-77',
                'targetLabel': body['title'],
                'liveStatus': 'TODO',
              }, 201);
            }
            return json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        addTearDown(auth.dispose);
        addTearDown(api.close);
        await auth.signIn('student@example.test', 'secret');

        // 1. PROJECT conversation -> shows V5.3 promotion options and renders live link pill
        await tester.pumpWidget(_app(ChatThreadScreen(auth: auth, id: '10')));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Thao tác tin nhắn'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('chat-promote-task-btn')), findsOneWidget);
        expect(
          find.byKey(const Key('chat-promote-decision-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('chat-promote-evidence-btn')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('chat-promote-task-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('promote-task-submit-btn')));
        await tester.pumpAndSettle();

        expect(promoteTaskCalls, 1);
        expect(find.byKey(const Key('chat-link-501')), findsOneWidget);

        // 2. DIRECT conversation -> hides ALL promotion options strictly
        conversationKind = 'DIRECT';
        conversationProjectId = null;
        await tester.pumpWidget(
          _app(
            ChatThreadScreen(key: const ValueKey('dm'), auth: auth, id: '10'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Thao tác tin nhắn'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('chat-promote-task-btn')), findsNothing);
        expect(
          find.byKey(const Key('chat-promote-decision-btn')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('chat-promote-evidence-btn')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('V5.3 Pillar 1 — Inline Document Annotations', () {
    testWidgets(
      'Lecturer creates DRAFT, publishes batch, and verifies RESOLVED_BY_STUDENT',
      (tester) async {
        var createCalls = 0;
        var publishCalls = 0;
        var verifyCalls = 0;
        final items = <Map<String, dynamic>>[
          {
            'id': 701,
            'projectId': 1,
            'targetType': 'GATE_EVIDENCE',
            'targetId': 42,
            'fileVersion': 1,
            'authorUserId': 9,
            'authorName': 'TS. Lê Minh Đức',
            'authorRole': 'PRIMARY',
            'pageNumber': 4,
            'anchorType': 'AREA_BOX',
            'rects': [
              {'x': 0.1, 'y': 0.1, 'w': 0.8, 'h': 0.1},
            ],
            'quoteText': 'Mục 2.1 Kiến trúc',
            'severity': 'MUST_FIX',
            'commentBody': 'Bổ sung luồng bảo mật JWT.',
            'visibility': 'PUBLISHED',
            'status': 'RESOLVED_BY_STUDENT',
            'resolutionNote': 'Đã bổ sung sơ đồ JWT ở trang 4 v2.',
            'concurrencyToken': 'tok-701',
            'replies': [],
          },
        ];

        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return json(loginFixture());
            }
            if (request.url.path == '/api/v1/auth/me') {
              return json(_lecturerUser);
            }
            if (request.url.path == '/api/v1/projects/1/document-annotations') {
              if (request.method == 'POST') {
                createCalls++;
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                items.add({
                  'id': 702,
                  'projectId': 1,
                  'targetType': body['targetType'],
                  'targetId': body['targetId'],
                  'fileVersion': body['fileVersion'],
                  'authorUserId': 9,
                  'authorName': 'TS. Lê Minh Đức',
                  'authorRole': 'PRIMARY',
                  'pageNumber': body['pageNumber'],
                  'anchorType': body['anchorType'],
                  'rects': body['rects'],
                  'severity': body['severity'],
                  'commentBody': body['commentBody'],
                  'visibility': 'DRAFT',
                  'status': 'OPEN',
                  'concurrencyToken': 'tok-702',
                  'replies': [],
                });
                return json(items.last, 201);
              }
              return json({
                'draftCount': items
                    .where((i) => i['visibility'] == 'DRAFT')
                    .length,
                'openCount': items
                    .where(
                      (i) =>
                          i['visibility'] == 'PUBLISHED' &&
                          i['status'] == 'OPEN',
                    )
                    .length,
                'resolvedCount': items
                    .where((i) => i['status'] == 'RESOLVED_BY_STUDENT')
                    .length,
                'verifiedCount': items
                    .where((i) => i['status'] == 'VERIFIED')
                    .length,
                'reopenedCount': 0,
                'items': items,
              });
            }
            if (request.url.path ==
                    '/api/v1/projects/1/document-annotations/publish-batch' &&
                request.method == 'POST') {
              publishCalls++;
              for (final it in items) {
                if (it['visibility'] == 'DRAFT') it['visibility'] = 'PUBLISHED';
              }
              return json({
                'publishedCount': 1,
                'createdActionItemsCount': 1,
                'items': items,
              });
            }
            if (request.url.path ==
                    '/api/v1/projects/1/document-annotations/701' &&
                request.method == 'PATCH') {
              verifyCalls++;
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['status'], 'VERIFIED');
              expect(body['concurrencyToken'], 'tok-701');
              items.first['status'] = 'VERIFIED';
              return json(items.first);
            }
            return json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        addTearDown(auth.dispose);
        addTearDown(api.close);
        await auth.signIn('lecturer@fpt.edu.vn', 'secret');

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: DocumentAnnotationsSheet(
                auth: auth,
                projectId: 1,
                targetType: 'GATE_EVIDENCE',
                targetId: 42,
                documentTitle: 'SRS_Final.pdf',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Create draft annotation
        await tester.tap(find.byKey(const Key('annotation-add-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('annotation-body-field')),
          'Cần bổ sung mục kiểm thử hiệu năng.',
        );
        await tester.tap(find.byKey(const Key('annotation-create-submit-btn')));
        await tester.pumpAndSettle();
        expect(createCalls, 1);

        // Publish batch
        await tester.tap(find.byKey(const Key('annotation-publish-batch-btn')));
        await tester.pumpAndSettle();
        expect(publishCalls, 1);

        // Verify resolved annotation 701
        await tester.ensureVisible(
          find.byKey(const Key('annotation-verify-701')),
        );
        await tester.tap(find.byKey(const Key('annotation-verify-701')));
        await tester.pumpAndSettle();
        expect(verifyCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Student validates resolutionNote >=5 chars, resolves annotation, and converts to Task',
      (tester) async {
        var resolveCalls = 0;
        var convertCalls = 0;
        final items = <Map<String, dynamic>>[
          {
            'id': 801,
            'projectId': 1,
            'targetType': 'PROJECT_FILE',
            'targetId': 99,
            'fileVersion': 1,
            'authorUserId': 9,
            'authorName': 'TS. Lê Minh Đức',
            'authorRole': 'PRIMARY',
            'pageNumber': 7,
            'anchorType': 'AREA_BOX',
            'rects': [
              {'x': 0.1, 'y': 0.1, 'w': 0.8, 'h': 0.1},
            ],
            'severity': 'MUST_FIX',
            'commentBody': 'Sửa lại bảng phân tích rủi ro.',
            'visibility': 'PUBLISHED',
            'status': 'OPEN',
            'concurrencyToken': 'tok-801',
            'replies': [],
          },
        ];

        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return json(loginFixture());
            }
            if (request.url.path == '/api/v1/auth/me') return json(user);
            if (request.url.path == '/api/v1/projects/1/document-annotations') {
              return json({
                'draftCount': 0,
                'openCount': items.where((i) => i['status'] == 'OPEN').length,
                'resolvedCount': items
                    .where((i) => i['status'] == 'RESOLVED_BY_STUDENT')
                    .length,
                'verifiedCount': 0,
                'reopenedCount': 0,
                'items': items,
              });
            }
            if (request.url.path == '/api/v1/projects/1/milestones') {
              return json([
                {'id': 5, 'title': 'Mốc 3'},
              ]);
            }
            if (request.url.path ==
                    '/api/v1/projects/1/document-annotations/801' &&
                request.method == 'PATCH') {
              resolveCalls++;
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              expect(body['status'], 'RESOLVED_BY_STUDENT');
              expect(
                (body['resolutionNote'] as String).length,
                greaterThanOrEqualTo(5),
              );
              items.first['status'] = 'RESOLVED_BY_STUDENT';
              items.first['resolutionNote'] = body['resolutionNote'];
              return json(items.first);
            }
            if (request.url.path ==
                    '/api/v1/projects/1/document-annotations/801/convert-to-task' &&
                request.method == 'POST') {
              convertCalls++;
              items.first['linkedTaskId'] = 123;
              return json({
                'annotationId': 801,
                'taskId': 123,
                'taskCode': 'TSK-123',
                'pinnedToWeeklyFocus': true,
                'annotation': items.first,
              }, 201);
            }
            return json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        addTearDown(auth.dispose);
        addTearDown(api.close);
        await auth.signIn('student@example.test', 'secret');

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: DocumentAnnotationsSheet(
                auth: auth,
                projectId: 1,
                targetType: 'PROJECT_FILE',
                targetId: 99,
                documentTitle: 'Risk_Matrix.pdf',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Student must NOT see Lecturer's add-draft button
        expect(find.byKey(const Key('annotation-add-btn')), findsNothing);

        // Convert to task
        await tester.tap(find.byKey(const Key('annotation-convert-801')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('annotation-convert-submit-btn')),
        );
        await tester.pumpAndSettle();
        expect(convertCalls, 1);

        // Resolve: short note (<5 chars) blocked client-side before API call
        await tester.tap(find.byKey(const Key('annotation-resolve-801')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('annotation-resolution-field')),
          'ok',
        );
        await tester.tap(find.byKey(const Key('annotation-status-submit-btn')));
        await tester.pumpAndSettle();
        expect(resolveCalls, 0);
        expect(find.textContaining('5 đến 1000'), findsOneWidget);

        // Valid note >=5 chars succeeds
        await tester.enterText(
          find.byKey(const Key('annotation-resolution-field')),
          'Đã cập nhật đầy đủ bảng phân tích rủi ro ở bản mới.',
        );
        await tester.tap(find.byKey(const Key('annotation-status-submit-btn')));
        await tester.pumpAndSettle();
        expect(resolveCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('V5.3 Responsive 320x667 @ 2.0x Text Scale Zero-Overflow', () {
    testWidgets('All new V5.3 screens render with zero overflow at 320dp@2.0x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return json(loginFixture());
          }
          if (request.url.path == '/api/v1/auth/me') return json(_lecturerUser);
          if (request.url.path == '/api/v1/projects/1/weekly-focus') {
            return json({
              'weekStartDate': '2026-12-14',
              'weekEndDate': '2026-12-20',
              'studentLimit': 5,
              'totalLimit': 7,
              'studentPinnedCount': 1,
              'supervisorPinnedCount': 0,
              'completedCount': 0,
              'items': [
                {
                  'id': 1,
                  'taskId': 10,
                  'taskCode': 'TSK-10',
                  'taskTitle':
                      'Công việc dài cần kiểm tra wrap trên màn hình nhỏ 320dp',
                  'taskStatus': 'IN_PROGRESS',
                  'pinnedByRole': 'STUDENT',
                },
              ],
            });
          }
          if (request.url.path == '/api/v1/lecturer/broadcasts') {
            return json([
              {
                'id': 200,
                'senderRole': 'PRIMARY',
                'title':
                    'Mốc kiểm tra chung tiêu đề rất dài cho màn hình nhỏ 320dp',
                'instructions': 'Hướng dẫn chi tiết cho tất cả nhóm.',
                'requireAttachment': true,
                'totalTargets': 1,
                'submittedCount': 1,
                'verifiedCount': 0,
                'needsRevisionCount': 0,
                'overdueCount': 0,
                'targets': [
                  {
                    'id': 301,
                    'projectId': 1,
                    'projectCode': 'SE28-01',
                    'teamName': 'Nhóm SE28 FPTU',
                    'status': 'SUBMITTED',
                    'concurrencyToken': 't1',
                  },
                ],
              },
            ]);
          }
          if (request.url.path == '/api/v1/projects/1/document-annotations') {
            return json({
              'draftCount': 1,
              'openCount': 1,
              'resolvedCount': 0,
              'verifiedCount': 0,
              'reopenedCount': 0,
              'items': [
                {
                  'id': 701,
                  'authorUserId': 9,
                  'authorName': 'TS. Lê Minh Đức',
                  'authorRole': 'PRIMARY',
                  'pageNumber': 2,
                  'severity': 'MUST_FIX',
                  'commentBody':
                      'Nội dung nhận xét rất dài kiểm tra responsive 2.0x.',
                  'visibility': 'DRAFT',
                  'status': 'OPEN',
                  'concurrencyToken': 'tok',
                  'replies': [],
                },
              ],
            });
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      addTearDown(auth.dispose);
      addTearDown(api.close);
      await auth.signIn('lecturer@fpt.edu.vn', 'secret');

      await tester.pumpWidget(
        _app(
          WeeklyFocusScreen(
            key: const ValueKey('wf-resp'),
            auth: auth,
            projectId: 1,
          ),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        _app(
          LecturerBroadcastsScreen(key: const ValueKey('lb-resp'), auth: auth),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        _app(
          Scaffold(
            body: DocumentAnnotationsSheet(
              key: const ValueKey('da-resp'),
              auth: auth,
              projectId: 1,
              targetType: 'PROJECT_FILE',
              targetId: 1,
              documentTitle: 'Tài liệu dài cần kiểm tra không tràn chữ.pdf',
            ),
          ),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
