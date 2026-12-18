import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_pms_mobile/app.dart';
import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/network/offline_cache_store.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/auth/force_change_password_screen.dart';
import 'package:ai_pms_mobile/features/auth/reset_password_screen.dart';
import 'package:ai_pms_mobile/features/calendar/calendar_screen.dart';
import 'package:ai_pms_mobile/features/dashboard/portfolio_dashboard_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/anchored_comments_sheet.dart';
import 'package:ai_pms_mobile/features/profile/change_password_sheet.dart';
import 'package:ai_pms_mobile/features/workspace/project_quick_actions_screen.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/safe_document_preview_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

class _InMemoryCachePersistence implements OfflineCachePersistence {
  final Map<int, String> store = {};

  @override
  Future<void> deleteAll() async => store.clear();

  @override
  Future<void> deleteUser(int userId) async => store.remove(userId);

  @override
  Future<String?> readUser(int userId) async => store[userId];

  @override
  Future<void> writeUser(int userId, String serializedJson) async {
    store[userId] = serializedJson;
  }
}

Future<AuthController> _signedIn(
  Map<String, dynamic> user,
  Future<http.Response> Function(http.Request request) handler,
) async {
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return json({...loginFixture(), 'user': user});
      }
      if (request.url.path == '/api/v1/auth/me') {
        return json(user);
      }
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
  await auth.signIn('${user['email']}', 'secret');
  return auth;
}

Widget _app(Widget home) => MaterialApp(theme: buildAppTheme(), home: home);

void main() {
  group('Phase 1-4 Auth, Security & Role Shell Contracts', () {
    testWidgets(
      'ChangePasswordSheet: 401 wrong current password preserves session; 204 triggers clean logout notice',
      (tester) async {
        var refreshCalls = 0;
        var allowSuccess = false;
        final auth = await _signedIn(
          {
            'id': 17,
            'email': 'student@example.test',
            'fullName': 'Nguyễn Văn A',
            'roles': ['STUDENT'],
          },
          (request) async {
            if (request.url.path == '/api/v1/auth/refresh') {
              refreshCalls++;
              return json({}, 401);
            }
            if (request.url.path == '/api/v1/auth/change-password' &&
                request.method == 'POST') {
              if (!allowSuccess) {
                return json({
                  'status': 401,
                  'errorCode': 'INVALID_CREDENTIALS',
                  'detail': 'Current password is incorrect.',
                }, 401);
              }
              return http.Response('', 204);
            }
            return json({}, 404);
          },
        );
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  key: const Key('open-sheet'),
                  onPressed: () => showChangePasswordSheet(context, auth),
                  child: const Text('Đổi MK'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('open-sheet')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('current-password-field')),
          'wrong-old',
        );
        await tester.enterText(
          find.byKey(const Key('new-password-field')),
          'NewPass@2026',
        );
        await tester.enterText(
          find.byKey(const Key('confirm-password-field')),
          'NewPass@2026',
        );
        await tester.ensureVisible(
          find.byKey(const Key('submit-change-password-btn')),
        );
        await tester.tap(find.byKey(const Key('submit-change-password-btn')));
        await tester.pumpAndSettle();

        // Wrong current password must NEVER trigger refresh or sign-out.
        expect(refreshCalls, 0);
        expect(auth.status, SessionStatus.authenticated);

        // Now allow success -> triggers completePasswordChangeLogout + notice.
        allowSuccess = true;
        await tester.ensureVisible(
          find.byKey(const Key('submit-change-password-btn')),
        );
        await tester.tap(find.byKey(const Key('submit-change-password-btn')));
        await tester.pumpAndSettle();

        expect(auth.status, SessionStatus.anonymous);
        expect(auth.consumePendingSignInNotice(), isNotNull);
      },
    );

    testWidgets(
      'ForceChangePasswordScreen gates mustChangePassword users inside AiPmsApp',
      (tester) async {
        final auth = await _signedIn({
          'id': 19,
          'email': 'firstlogin@example.test',
          'fullName': 'Sinh viên mới',
          'roles': ['STUDENT'],
          'mustChangePassword': true,
        }, (request) async => json({}, 404));
        addTearDown(auth.dispose);

        await tester.pumpWidget(AiPmsApp(auth: auth, enableRealtime: false));
        await tester.pumpAndSettle();

        expect(find.byType(ForceChangePasswordScreen), findsOneWidget);
        expect(find.text('Đổi mật khẩu bắt buộc'), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
      },
    );

    testWidgets(
      'ResetPasswordScreen validates inputs and posts {token, newPassword}',
      (tester) async {
        Map<String, dynamic>? sentPayload;
        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/reset-password' &&
                request.method == 'POST') {
              sentPayload = jsonDecode(request.body) as Map<String, dynamic>;
              return http.Response('', 204);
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

        await tester.pumpWidget(_app(ResetPasswordScreen(auth: auth)));
        await tester.pumpAndSettle();

        // Empty submit fails validation without calling API.
        await tester.ensureVisible(find.byKey(const Key('reset-submit-btn')));
        await tester.tap(find.byKey(const Key('reset-submit-btn')));
        await tester.pumpAndSettle();
        expect(sentPayload, isNull);

        await tester.enterText(
          find.byKey(const Key('reset-token-field')),
          'TOKEN-XYZ-2026',
        );
        await tester.enterText(
          find.byKey(const Key('reset-new-password-field')),
          'StrongPass1!',
        );
        await tester.enterText(
          find.byKey(const Key('reset-confirm-password-field')),
          'StrongPass1!',
        );
        await tester.ensureVisible(find.byKey(const Key('reset-submit-btn')));
        await tester.tap(find.byKey(const Key('reset-submit-btn')));
        await tester.pumpAndSettle();

        expect(sentPayload, {
          'token': 'TOKEN-XYZ-2026',
          'newPassword': 'StrongPass1!',
        });
      },
    );

    testWidgets(
      'Dual-Role Switcher switches LECTURER + DEPARTMENT_STAFF workspace and Pure Admin hides Chat',
      (tester) async {
        final dualAuth = await _signedIn(
          {
            'id': 42,
            'email': 'dual@example.test',
            'fullName': 'TS. Trần Minh',
            'roles': ['LECTURER', 'DEPARTMENT_STAFF'],
          },
          (request) async {
            if (request.url.path == '/api/v1/dashboards/supervisor') {
              return json({
                'kpi': {
                  'activeProjects': 2,
                  'pendingRequests': 0,
                  'overdueItems': 0,
                },
                'projects': pageFixture([]),
                'workload': {
                  'hasProfile': true,
                  'currentLoad': 2,
                  'maxLoad': 5,
                },
              });
            }
            if (request.url.path == '/api/v1/dashboards/department') {
              return json({
                'summary': {'totalProjects': 10, 'activeProjects': 8},
                'projects': [],
              });
            }
            if (request.url.path == '/api/v1/notifications/unread-count') {
              return json({'unreadCount': 0});
            }
            return json(pageFixture([]));
          },
        );
        addTearDown(dualAuth.dispose);

        await tester.pumpWidget(
          AiPmsApp(auth: dualAuth, enableRealtime: false),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('dual-role-switch-btn')), findsOneWidget);
        await tester.tap(find.byKey(const Key('dual-role-switch-btn')));
        await tester.pumpAndSettle();
        // Switched into Department Staff mode cleanly.
        expect(tester.takeException(), isNull);

        // Pure Admin (without DEPARTMENT_STAFF) has no Chat tab.
        final adminAuth = await _signedIn(
          {
            'id': 1,
            'email': 'admin@example.test',
            'fullName': 'Quản trị hệ thống',
            'roles': ['ADMIN'],
          },
          (request) async {
            if (request.url.path == '/api/v1/dashboards/admin') {
              return json({
                'summary': {'totalProjects': 24, 'activeProjects': 18},
                'projects': [],
              });
            }
            if (request.url.path == '/api/v1/notifications/unread-count') {
              return json({'unreadCount': 0});
            }
            return json(pageFixture([]));
          },
        );
        addTearDown(adminAuth.dispose);

        await tester.pumpWidget(
          AiPmsApp(auth: adminAuth, enableRealtime: false),
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('Trò chuyện'), findsNothing);
        expect(find.text('Tóm tắt điều hành AI (Bộ môn)'), findsNothing);
      },
    );
  });

  group('Phase 1B-4 Backend Contract Parity', () {
    testWidgets(
      'WorkingAgreementScreen uses ACTIVE status and actions[accept_working_agreement]',
      (tester) async {
        var acceptCalls = 0;
        final auth = await _signedIn(
          {
            'id': 17,
            'email': 'student@example.test',
            'fullName': 'Nguyễn Văn A',
            'roles': ['STUDENT'],
          },
          (request) async {
            if (request.url.path == '/api/v1/projects/5/working-agreement') {
              return json({
                'id': 91,
                'projectId': 5,
                'version': 2,
                'status': 'ACTIVE',
                'content': 'Họp định kỳ thứ 2 và thứ 5 hằng tuần.',
                'concurrencyToken': 'tok-wa-1',
                'acceptances': [
                  {
                    'userId': 18,
                    'fullName': 'Trần B',
                    'acceptedAt': '2026-11-15T07:00:00Z',
                  },
                ],
                'actions': [
                  {'code': 'accept_working_agreement', 'allowed': true},
                ],
              });
            }
            if (request.url.path ==
                    '/api/v1/projects/5/working-agreement/acceptances' &&
                request.method == 'POST') {
              acceptCalls++;
              return json({'accepted': true});
            }
            return json({}, 404);
          },
        );
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(
            WorkingAgreementScreen(auth: auth, projectId: 5, onChanged: () {}),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('accept-agreement-button')),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const Key('accept-agreement-button')),
        );
        await tester.tap(find.byKey(const Key('accept-agreement-button')));
        await tester.pumpAndSettle();
        expect(acceptCalls, 1);
      },
    );

    testWidgets(
      'PeerEvaluationScreen excludes self, requires 100pt budget + 1 Champion, and sends V5.2 Box Voting contract',
      (tester) async {
        Map<String, dynamic>? submittedBody;
        final auth = await _signedIn(
          {
            'id': 17,
            'email': 'student@example.test',
            'fullName': 'Nguyễn Văn A',
            'roles': ['STUDENT'],
          },
          (request) async {
            if (request.url.path ==
                '/api/v1/projects/5/peer-evaluations/rounds') {
              return json(
                pageFixture([
                  {
                    'id': 33,
                    'title': 'Champion Box Voting Mốc 4',
                    'status': 'OPEN',
                    'canSubmit': true,
                    'closesAt': '2026-12-20T10:00:00Z',
                    'roster': [
                      {'userId': 17, 'fullName': 'Nguyễn Văn A'},
                      {'userId': 18, 'fullName': 'Trần Thị B'},
                      {'userId': 19, 'fullName': 'Lê Văn C'},
                    ],
                  },
                ]),
              );
            }
            if (request.url.path ==
                '/api/v1/projects/5/peer-evaluations/mine') {
              return json({
                'status': 'DRAFT',
                'submission': {'concurrencyToken': 'tok-pe-1', 'items': []},
              });
            }
            if (request.url.path ==
                    '/api/v1/projects/5/peer-evaluations/rounds/33/mine' &&
                request.method == 'PUT') {
              submittedBody = jsonDecode(request.body) as Map<String, dynamic>;
              return json({'concurrencyToken': 'tok-pe-2', 'status': 'DRAFT'});
            }
            if (request.url.path ==
                    '/api/v1/projects/5/peer-evaluations/rounds/33/mine/submit' &&
                request.method == 'POST') {
              return json({'status': 'SUBMITTED'});
            }
            return json({}, 404);
          },
        );
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(
            PeerEvaluationScreen(auth: auth, projectId: 5, onChanged: () {}),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Champion Box Voting Mốc 4'));
        await tester.pumpAndSettle();

        // Self is excluded; 2 teammates are shown with equal 50/50 split.
        final listScroll = find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first;
        expect(find.text('Nguyễn Văn A'), findsNothing);
        expect(find.text('Trần Thị B'), findsOneWidget);
        expect(find.text('Đã chia 100/100 điểm'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Lê Văn C'),
          200,
          scrollable: listScroll,
        );
        expect(find.text('Lê Văn C'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const Key('box-champion-18')),
          -200,
          scrollable: listScroll,
        );

        // Missing Champion -> blocked client-side before PUT.
        await tester.tap(find.byKey(const Key('peer-eval-submit-btn')));
        await tester.pumpAndSettle();
        expect(submittedBody, isNull);
        expect(find.textContaining('Champion'), findsWidgets);

        // Elect user 18 as Champion and adjust scheduleScore to 5.
        await tester.ensureVisible(find.byKey(const Key('box-champion-18')));
        await tester.tap(find.byKey(const Key('box-champion-18')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('box-axis-18-schedule-5')),
        );
        await tester.tap(find.byKey(const Key('box-axis-18-schedule-5')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('peer-eval-submit-btn')));
        await tester.pumpAndSettle();

        expect(submittedBody, isNotNull);
        final items = submittedBody!['items'] as List;
        expect(items.length, 2);
        final first =
            items.firstWhere((e) => (e as Map)['targetUserId'] == 18) as Map;
        expect(first['allocationPoints'], 50);
        expect(first['isChampionVote'], isTrue);
        expect(first['scheduleScore'], 5);
        expect(first['qualityScore'], 4);
        expect(first['collabScore'], 4);
      },
    );

    testWidgets(
      'CalendarScreen freezes (from, to) across pagination so cursor hash never shifts',
      (tester) async {
        final queries = <Map<String, String>>[];
        final auth = await _signedIn(
          {
            'id': 17,
            'email': 'student@example.test',
            'fullName': 'Nguyễn Văn A',
            'roles': ['STUDENT'],
          },
          (request) async {
            if (request.url.path == '/api/v1/calendar') {
              queries.add(Map<String, String>.of(request.url.queryParameters));
              final hasCursor = request.url.queryParameters.containsKey(
                'cursor',
              );
              return json({
                'items': [
                  {
                    'id': hasCursor ? '2' : '1',
                    'sourceType': 'TASK',
                    'entityId': hasCursor ? 202 : 201,
                    'title': hasCursor ? 'Task trang 2' : 'Task trang 1',
                    'dueAt': '2026-11-20T09:00:00Z',
                  },
                ],
                'hasMore': !hasCursor,
                'nextCursor': hasCursor ? null : 'cur-page-2',
              });
            }
            return json({}, 404);
          },
        );
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(CalendarScreen(auth: auth, onChanged: () {})),
        );
        await tester.pumpAndSettle();
        expect(find.text('Task trang 1'), findsOneWidget);

        await tester.tap(find.text('Tải thêm lịch'));
        await tester.pumpAndSettle();
        expect(find.text('Task trang 2'), findsOneWidget);

        expect(queries.length, greaterThanOrEqualTo(2));
        expect(queries[0]['from'], queries[1]['from']);
        expect(queries[0]['to'], queries[1]['to']);
        expect(queries[1]['cursor'], 'cur-page-2');
      },
    );

    testWidgets(
      'TaskDetailScreen hides self-assign for lecturers and hides CANCELLED on core gate task',
      (tester) async {
        final auth = await _signedIn(
          {
            'id': 88,
            'email': 'lecturer@example.test',
            'fullName': 'GVHD Chính',
            'roles': ['LECTURER'],
          },
          (request) async {
            if (request.url.path == '/api/v1/tasks/9') {
              return json({
                ...taskFixture(),
                'id': 9,
                'status': 'TODO',
                'isCoreGateTask': true,
                'concurrencyToken': 'tok-t9',
                'assignees': [],
              });
            }
            if (request.url.path == '/api/v1/tasks/9/execution-actions') {
              return json({
                'resourceType': 'TASK',
                'resourceId': 9,
                'resourceStatus': 'TODO',
                'projectId': 1,
                'projectStatus': 'ACTIVE',
                'concurrencyToken': 'tok-t9',
                'actions': [
                  {'code': 'change_task_status', 'allowed': true},
                  {'code': 'assign_task', 'allowed': true},
                  {'code': 'update_task', 'allowed': true},
                ],
              });
            }
            if (request.url.path.endsWith('/history')) return json([]);
            if (request.url.path.endsWith('/criteria')) {
              return json({
                'items': [],
                'canToggle': false,
                'canManage': false,
              });
            }
            if (request.url.path.endsWith('/comments')) {
              return json(pageFixture([]));
            }
            if (request.url.path.endsWith('/labels')) return json([]);
            return json({}, 404);
          },
        );
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(TaskDetailScreen(auth: auth, id: 9, onChanged: () {})),
        );
        await tester.pumpAndSettle();

        // Lecturer must NOT see student self-assign button.
        expect(find.byKey(const Key('task-self-assign-btn')), findsNothing);

        // Core gate task must NOT allow transitioning to CANCELLED.
        await tester.tap(find.text('Đổi trạng thái'));
        await tester.pumpAndSettle();
        expect(find.text('Đang thực hiện'), findsOneWidget);
        expect(find.text('Đã hủy'), findsNothing);
      },
    );

    testWidgets(
      'AnchoredCommentsSheet hides Resolve on CRITICAL comment for students',
      (tester) async {
        final auth = await _signedIn(
          {
            'id': 17,
            'email': 'student@example.test',
            'fullName': 'Nguyễn Văn A',
            'roles': ['STUDENT'],
          },
          (request) async {
            if (request.url.path.endsWith('/anchored-comments')) {
              return json([
                {
                  'id': 301,
                  'anchorRef': 'SRS trang 14',
                  'severity': 'CRITICAL',
                  'content': 'Thiếu sơ đồ phân quyền D17.',
                  'createdAt': '2026-11-15T08:00:00Z',
                  'resolvedAt': null,
                },
              ]);
            }
            return json({}, 404);
          },
        );
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  key: const Key('open-comments'),
                  onPressed: () => showAnchoredCommentsSheet(
                    context,
                    auth: auth,
                    projectId: 1,
                    gateCode: 'G2',
                  ),
                  child: const Text('Mở nhận xét'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('open-comments')));
        await tester.pumpAndSettle();

        expect(find.text('Thiếu sơ đồ phân quyền D17.'), findsOneWidget);
        expect(find.text('Đánh dấu đã giải quyết'), findsNothing);
        expect(find.textContaining('Nghiêm trọng'), findsWidgets);
      },
    );

    testWidgets(
      'PortfolioOverviewSection reads progressSummary.progressPercentage without duplicate "0% 0%"',
      (tester) async {
        final auth = await _signedIn(
          {
            'id': 30,
            'email': 'dept@example.test',
            'fullName': 'Cán bộ Bộ môn',
            'roles': ['DEPARTMENT_STAFF'],
          },
          (request) async {
            if (request.url.path == '/api/v1/dashboards/department') {
              return json({
                'summary': {'totalProjects': 1, 'activeProjects': 1},
                'projects': pageFixture([
                  {
                    'id': 11,
                    'code': 'PRJ-11',
                    'title': 'Hệ thống AI-PMS',
                    'status': 'ACTIVE',
                    'analysis': {
                      'progressSummary': {'progressPercentage': 72.5},
                    },
                  },
                ]),
              });
            }
            return json({}, 404);
          },
        );
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: ListView(
                children: [
                  PortfolioOverviewSection(auth: auth, isAdmin: false),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PRJ-11 · Hệ thống AI-PMS'), findsOneWidget);
        expect(find.text('Tiến độ'), findsOneWidget);
        expect(find.text('73%'), findsOneWidget);
      },
    );
  });

  group(
    'Phase 4 Safe Preview, Department Docs, Defense POL-06 & Offline Cache',
    () {
      testWidgets(
        'SafeDocumentPreviewSheet renders paragraphs/sheets/zip and blocks FILE_QUARANTINED',
        (tester) async {
          var quarantined = false;
          final auth = await _signedIn(
            {
              'id': 17,
              'email': 'student@example.test',
              'fullName': 'Nguyễn Văn A',
              'roles': ['STUDENT'],
            },
            (request) async {
              if (request.url.path == '/api/v1/files/55/safe-preview') {
                if (quarantined) {
                  return json({
                    'status': 409,
                    'errorCode': 'FILE_QUARANTINED',
                    'detail': 'File is quarantined.',
                  }, 409);
                }
                return json({
                  'kind': 'DOCX',
                  'paragraphs': ['Tóm tắt kiến trúc hệ thống AI-PMS V4.'],
                  'sheets': [
                    {
                      'name': 'Tiến độ',
                      'rows': [
                        ['Cổng', 'Trạng thái'],
                        ['G1', 'Đạt'],
                      ],
                    },
                  ],
                  'zipEntries': [
                    {
                      'path': 'docs/SRS.pdf',
                      'sizeBytes': 4096,
                      'compressedBytes': 2048,
                      'isDirectory': false,
                    },
                  ],
                  'truncated': true,
                });
              }
              return json({}, 404);
            },
          );
          addTearDown(auth.dispose);

          await tester.pumpWidget(
            _app(
              Scaffold(
                body: SafeDocumentPreviewSheet(
                  auth: auth,
                  fileName: 'SRS_V4.docx',
                  contentType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                  scanStatus: 'READY',
                  safePreviewPath: '/api/v1/files/55/safe-preview',
                  binaryDownloadPath: '/api/v1/files/55/download',
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('safe-preview-paragraphs')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('safe-preview-sheet')), findsOneWidget);
          expect(find.byKey(const Key('safe-preview-zip')), findsOneWidget);
          expect(
            find.byKey(const Key('safe-preview-download-btn')),
            findsOneWidget,
          );

          // Now verify 409 FILE_QUARANTINED blocks preview and hides download.
          quarantined = true;
          await tester.pumpWidget(
            _app(
              Scaffold(
                body: SafeDocumentPreviewSheet(
                  key: const ValueKey('quarantined-view'),
                  auth: auth,
                  fileName: 'infected.zip',
                  safePreviewPath: '/api/v1/files/55/safe-preview',
                  binaryDownloadPath: '/api/v1/files/55/download',
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('safe-preview-quarantined')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('safe-preview-download-btn')),
            findsNothing,
          );
        },
      );

      testWidgets(
        'ProjectTrackingScreen renders Department Docs (CL-05) and Project Files (CL-06) without V4 Cold/Defense endpoints',
        (tester) async {
          var hitLegacyEndpoint = false;
          final auth = await _signedIn(
            {
              'id': 17,
              'email': 'student@example.test',
              'fullName': 'Nguyễn Văn A',
              'roles': ['STUDENT'],
            },
            (request) async {
              final path = request.url.path;
              if (path == '/api/v1/projects/1/hub/pinned-resources') {
                return json([]);
              }
              if (path == '/api/v1/projects/1/deliverables') return json([]);
              if (path == '/api/v1/projects/1/cold/progress' ||
                  path == '/api/v1/projects/1/result/history' ||
                  path == '/api/v1/projects/1/defense-sessions') {
                hitLegacyEndpoint = true;
                return json({'code': 'FEATURE_DECOMMISSIONED_V5'}, 410);
              }
              if (path == '/api/v1/projects/1/files') {
                return json(
                  pageFixture([
                    {
                      'id': 88,
                      'fileName': 'Final_Report.pdf',
                      'contentType': 'application/pdf',
                      'scanStatus': 'READY',
                      'uploadedAt': '2026-11-16T08:00:00Z',
                    },
                  ]),
                );
              }
              if (path == '/api/v1/projects/1') {
                return json({
                  'id': 1,
                  'title': 'Đồ án AI-PMS',
                  'majors': [
                    {'majorId': 3, 'majorName': 'Kỹ thuật phần mềm'},
                  ],
                });
              }
              if (path == '/api/v1/academic/department-documents') {
                return json([
                  {
                    'id': 12,
                    'code': 'BM-SRS-01',
                    'title': 'Biểu mẫu đặc tả SRS 2026',
                    'version': 2,
                    'status': 'PUBLISHED',
                    'fileName': 'Template_SRS.docx',
                    'contentType': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                  },
                ]);
              }
              return json({}, 404);
            },
          );
          addTearDown(auth.dispose);

          await tester.pumpWidget(
            _app(ProjectTrackingScreen(auth: auth, projectId: 1)),
          );
          await tester.pumpAndSettle();

          // Deliverables tab shows both Project Files and Department Documents.
          await tester.tap(find.text('Sản phẩm & Tài liệu'));
          await tester.pumpAndSettle();
          expect(find.text('Final_Report.pdf'), findsOneWidget);
          expect(find.text('Đã quét an toàn'), findsOneWidget);
          expect(find.text('Biểu mẫu đặc tả SRS 2026'), findsOneWidget);

          // V5.2 removes Cold Grading & Result History tab completely.
          expect(find.text('Lịch sử kết quả'), findsNothing);
          expect(hitLegacyEndpoint, isFalse);
        },
      );

      test('OfflineCacheStore enforces persistence hydration, TTL expiry, LRU cap, wipeUser, and isNetworkOfflineError', () async {
        final persistence = _InMemoryCachePersistence();
        final store = OfflineCacheStore(
          maxAge: const Duration(hours: 24),
          maxEntriesPerUser: 2,
        )..configurePersistence(persistence);

        store.save(17, 'tasks', 'k1', {'n': 1});
        store.save(17, 'tasks', 'k2', {'n': 2});
        store.save(17, 'tasks', 'k3', {'n': 3});

        // LRU cap keeps at most 2 entries.
        final present = [
          store.read(17, 'tasks', 'k1'),
          store.read(17, 'tasks', 'k2'),
          store.read(17, 'tasks', 'k3'),
        ].whereType<OfflineCacheEntry>().length;
        expect(present, 2);
        expect(persistence.store.containsKey(17), isTrue);

        // Fresh store hydrates from persistence cleanly.
        final hydrated = OfflineCacheStore()..configurePersistence(persistence);
        await hydrated.hydrateUser(17);
        expect(hydrated.read(17, 'tasks', 'k3')?.data, {'n': 3});

        // Disallowed scopes are never stored.
        store.save(17, 'unpublished_scores', 's1', {'score': 9});
        expect(store.read(17, 'unpublished_scores', 's1'), isNull);

        // Wipe clears RAM & persistence.
        hydrated.wipeUser(17);
        expect(hydrated.read(17, 'tasks', 'k3'), isNull);
        expect(persistence.store.containsKey(17), isFalse);

        // Network offline detection honors ApiException.isNetworkError.
        expect(
          OfflineCacheStore.isNetworkOfflineError(
            const ApiException(
              'Offline',
              statusCode: 503,
              isNetworkError: true,
            ),
          ),
          isTrue,
        );
        expect(
          OfflineCacheStore.isNetworkOfflineError(
            const ApiException('Forbidden', statusCode: 403),
          ),
          isFalse,
        );
      });

      test(
        'V4ErrorMapper maps all HTTP & V4 error codes deterministically',
        () {
          const cases = [
            (400, 'VALIDATION_ERROR', 'Dữ liệu'),
            (401, 'UNAUTHORIZED', 'Phiên'),
            (403, 'FORBIDDEN', 'quyền'),
            (404, 'NOT_FOUND', 'không tồn tại'),
            (409, 'FILE_QUARANTINED', 'cách ly'),
            (409, 'PROJECT_NOT_ACTIVE', 'kích hoạt'),
            (409, 'EVALUATOR_ROLE_CONFLICT', 'xung đột'),
            (409, 'STALE_CONCURRENCY_TOKEN', 'cập nhật'),
            (413, 'PAYLOAD_TOO_LARGE', 'dung lượng'),
            (415, 'UNSUPPORTED_MEDIA_TYPE', 'định dạng'),
            (422, 'LOW_RATING_COMMENT_REQUIRED', '30'),
            (429, 'RATE_LIMITED', 'thao tác'),
            (503, 'SERVICE_UNAVAILABLE', 'tạm'),
          ];
          for (final (status, code, _) in cases) {
            final bytes = Uint8List.fromList(
              utf8.encode(
                jsonEncode({
                  'status': status,
                  'errorCode': code,
                  'title': code,
                  'blockingRequirements': ['Thiếu minh chứng G2'],
                }),
              ),
            );
            final mapped = V4ErrorMapper.fromResponse(status, bytes);
            expect(
              mapped.message.trim().isNotEmpty,
              isTrue,
              reason: 'Expected non-empty Vietnamese message for $status/$code',
            );
            expect(mapped.errorCode, code);
            expect(mapped.blockingRequirements.map((b) => b.message).toList(), [
              'Thiếu minh chứng G2',
            ]);
          }
        },
      );
    },
  );
}
