import 'dart:convert';

import 'package:ai_pms_mobile/app.dart';
import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/network/offline_cache_store.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/auth/forgot_password_screen.dart';
import 'package:ai_pms_mobile/features/auth/force_change_password_screen.dart';
import 'package:ai_pms_mobile/features/auth/reset_password_screen.dart';
import 'package:ai_pms_mobile/features/auth/sign_in_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object?> _loginPayload(Map<String, Object?> user) => {
  'accessToken': 'android-e2e-access',
  'refreshToken': 'android-e2e-refresh',
  'tokenType': 'Bearer',
  'expiresAtUtc': DateTime.now()
      .toUtc()
      .add(const Duration(hours: 1))
      .toIso8601String(),
  'refreshTokenExpiresAtUtc': DateTime.now()
      .toUtc()
      .add(const Duration(days: 1))
      .toIso8601String(),
  'user': user,
};

const _studentUser = <String, Object?>{
  'id': 17,
  'email': 'sv.e2e@aipms.edu.vn',
  'fullName': 'Nguyễn Minh Anh',
  'roles': ['STUDENT'],
  'mustChangePassword': false,
};

const _firstLoginUser = <String, Object?>{
  'id': 29,
  'email': 'newuser.e2e@aipms.edu.vn',
  'fullName': 'Trần Hoàng Long',
  'roles': ['STUDENT'],
  'mustChangePassword': true,
};

const _dualRoleUser = <String, Object?>{
  'id': 42,
  'email': 'gv.bomon@aipms.edu.vn',
  'fullName': 'TS. Lê Quốc Bảo',
  'roles': ['LECTURER', 'DEPARTMENT_STAFF'],
  'mustChangePassword': false,
};

const _adminUser = <String, Object?>{
  'id': 1,
  'email': 'admin.e2e@aipms.edu.vn',
  'fullName': 'Quản trị viên Hệ thống',
  'roles': ['ADMIN'],
  'mustChangePassword': false,
};

Future<void> _enterTextClean(
  WidgetTester tester,
  Finder finder,
  String text,
) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle(const Duration(milliseconds: 250));
  final editable = find.descendant(
    of: finder,
    matching: find.byType(EditableText),
  );
  final target = editable.evaluate().isNotEmpty ? editable.first : finder;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle(const Duration(milliseconds: 150));
  await tester.tap(target);
  await tester.pumpAndSettle(const Duration(milliseconds: 150));
  await tester.enterText(target, text);
  await tester.pumpAndSettle(const Duration(milliseconds: 150));
}

Future<void> _dismissKeyboardAndTap(WidgetTester tester, Finder finder) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle(const Duration(milliseconds: 200));
  await tester.tap(finder);
  await tester.pumpAndSettle(const Duration(milliseconds: 300));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Android Instrumented E2E Journeys', () {
    testWidgets(
      'E2E-01: Student Auth Validation -> Forgot/Reset -> Dashboard -> Project -> Tasks -> Inbox -> Profile -> Logout',
      (tester) async {
        OfflineCacheStore.instance.wipeAll();
        var loginCalls = 0;
        var forgotCalls = 0;
        var logoutCalls = 0;

        final api = ApiClient(
          origin: 'https://api-staging.khaidz.com',
          client: MockClient((request) async {
            final p = request.url.path;
            if (p == '/api/v1/auth/forgot-password' &&
                request.method == 'POST') {
              forgotCalls++;
              return _json({'accepted': true});
            }
            if (p == '/api/v1/auth/login' && request.method == 'POST') {
              loginCalls++;
              return _json(_loginPayload(_studentUser));
            }
            if (p == '/api/v1/auth/me') {
              return _json(_studentUser);
            }
            if (p == '/api/v1/auth/logout' && request.method == 'POST') {
              logoutCalls++;
              return http.Response('', 204);
            }
            if (p == '/api/v1/dashboards/student') {
              return _json({
                'asOfUtc': DateTime.now().toUtc().toIso8601String(),
                'context': {
                  'selectedSemester': {'name': 'Học kỳ FA26'},
                  'currentTeam': {'name': 'Nhóm SE28', 'isLeader': true},
                },
                'project': {
                  'id': 1,
                  'code': 'SE28',
                  'title': 'Hệ thống quản lý đồ án AI-PMS',
                  'status': 'ACTIVE',
                  'supervisor': {'name': 'TS. Lê Quốc Bảo'},
                  'analysis': {
                    'dataStatus': 'SUFFICIENT',
                    'riskLevel': 'LOW',
                    'progressSummary': {'progressPercentage': 62},
                  },
                },
                'unreadNotifications': 2,
                'assignedOpenTasks': 4,
                'assignedOverdueTasks': 0,
                'taskDeadlines': [
                  {
                    'id': 12,
                    'title': 'Hoàn thiện kiểm thử Android Studio',
                    'status': 'IN_PROGRESS',
                    'dueAtUtc': '2026-12-20T10:00:00Z',
                    'isOverdue': false,
                  },
                ],
                'milestoneDeadlines': [],
              });
            }
            if (p == '/api/v1/projects/1') {
              return _json({
                'id': 1,
                'code': 'SE28',
                'title': 'Hệ thống quản lý đồ án AI-PMS',
                'status': 'ACTIVE',
                'trackType': 'IT_ONLY',
                'semesterName': 'Học kỳ FA26',
                'teamName': 'Nhóm SE28',
                'supervisorName': 'TS. Lê Quốc Bảo',
              });
            }
            if (p == '/api/v1/projects/1/hub' ||
                p == '/api/v1/projects/1/overview') {
              return _json({
                'projectId': 1,
                'openTasks': 4,
                'completedTasks': 8,
                'upcomingMeetings': 1,
              });
            }
            if (p == '/api/v1/projects/1/tasks' || p == '/api/v1/tasks/my') {
              return _json({
                'items': [
                  {
                    'id': 12,
                    'projectId': 1,
                    'title': 'Hoàn thiện kiểm thử Android Studio',
                    'status': 'IN_PROGRESS',
                    'priority': 'HIGH',
                    'dueAt': '2026-12-20T10:00:00Z',
                  },
                ],
                'totalCount': 1,
              });
            }
            if (p == '/api/v1/notifications') {
              return _json({
                'items': [
                  {
                    'id': 901,
                    'title': 'GVHD vừa nhận xét Gate G2',
                    'message': 'Đã duyệt tài liệu kiến trúc.',
                    'isRead': false,
                    'createdAt': DateTime.now().toUtc().toIso8601String(),
                  },
                ],
                'totalCount': 1,
                'unreadCount': 1,
              });
            }
            if (p == '/api/v1/users/me/academic-profile') {
              return _json({
                'studentCode': 'SE180001',
                'majorName': 'Kỹ thuật phần mềm',
                'specializationName': 'Mobile & AI',
                'semesterName': 'Học kỳ FA26',
              });
            }
            if (p == '/api/v1/users/me/avatar/metadata') {
              return _json({'hasAvatar': false});
            }
            if (p == '/api/v1/auth/external-logins') {
              return _json([]);
            }
            return _json({
              'page': 1,
              'totalPages': 1,
              'items': [],
              'totalCount': 0,
            });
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

        // 1. Empty login blocked client-side.
        final signInBtn = find.byKey(const Key('sign-in-button'));
        await tester.ensureVisible(signInBtn);
        await tester.pumpAndSettle();
        await tester.tap(signInBtn);
        await tester.pumpAndSettle();
        expect(find.text('Nhập địa chỉ email hợp lệ.'), findsOneWidget);
        expect(loginCalls, 0);

        // 2. Forgot Password -> Reset Password -> back to Sign In.
        final forgotBtn = find.byKey(const Key('forgot-password-button'));
        await tester.ensureVisible(forgotBtn);
        await tester.pumpAndSettle();
        await tester.tap(forgotBtn);
        await tester.pumpAndSettle();
        expect(find.byType(ForgotPasswordScreen), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('forgot-email-field')),
          'sv.e2e@aipms.edu.vn',
        );
        await _dismissKeyboardAndTap(
          tester,
          find.byKey(const Key('forgot-submit-btn')),
        );
        expect(forgotCalls, 1);

        final openReset = find.byKey(const Key('forgot-open-reset-btn'));
        await _dismissKeyboardAndTap(tester, openReset);
        expect(find.byType(ResetPasswordScreen), findsOneWidget);

        // Pop back to SignInScreen via AppBar BackButton.
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(SignInScreen), findsOneWidget);

        // 3. Sign in as Student.
        await tester.enterText(
          find.byKey(const Key('email-field')),
          'sv.e2e@aipms.edu.vn',
        );
        await tester.enterText(
          find.byKey(const Key('password-field')),
          'ValidPass123!',
        );
        await _dismissKeyboardAndTap(tester, signInBtn);
        expect(loginCalls, 1);

        // 4. Student Dashboard rendered.
        expect(find.text('Hệ thống quản lý đồ án AI-PMS'), findsOneWidget);
        expect(find.text('62%'), findsOneWidget);

        // 5. Navigate across Student bottom tabs: Đồ án -> Công việc -> Hộp thư -> Tài khoản.
        await tester.tap(find.text('Đồ án'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Công việc'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Hộp thư'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Tài khoản'));
        await tester.pumpAndSettle();
        expect(find.text('Nguyễn Minh Anh'), findsOneWidget);

        // 6. Scroll to Logout button & sign out cleanly.
        final logoutBtn = find.text('Đăng xuất');
        await tester.scrollUntilVisible(
          logoutBtn,
          250,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(logoutBtn);
        await tester.pumpAndSettle();

        expect(logoutCalls, 1);
        expect(find.byType(SignInScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'E2E-02: First-login mustChangePassword gate locks workspace until password updated',
      (tester) async {
        var changeCalls = 0;
        final api = ApiClient(
          origin: 'https://api-staging.khaidz.com',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return _json(_loginPayload(_firstLoginUser));
            }
            if (request.url.path == '/api/v1/auth/me') {
              return _json(_firstLoginUser);
            }
            if (request.url.path == '/api/v1/auth/change-password' &&
                request.method == 'POST') {
              changeCalls++;
              return http.Response('', 204);
            }
            if (request.url.path == '/api/v1/auth/logout') {
              return http.Response('', 204);
            }
            return _json({});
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
          'newuser.e2e@aipms.edu.vn',
        );
        await tester.enterText(
          find.byKey(const Key('password-field')),
          'TempPass123!',
        );
        final signInBtn = find.byKey(const Key('sign-in-button'));
        await _dismissKeyboardAndTap(tester, signInBtn);

        // Locked inside ForceChangePasswordScreen.
        expect(find.byType(ForceChangePasswordScreen), findsOneWidget);

        // Mismatched confirm blocked client-side.
        await _enterTextClean(
          tester,
          find.byKey(const Key('force-current-password')),
          'TempPass123!',
        );
        await _enterTextClean(
          tester,
          find.byKey(const Key('force-new-password')),
          'NewStrongPass99!',
        );
        await _enterTextClean(
          tester,
          find.byKey(const Key('force-confirm-password')),
          'MismatchPass99!',
        );
        final submit = find.byKey(const Key('force-change-submit'));
        await _dismissKeyboardAndTap(tester, submit);
        expect(changeCalls, 0);
        expect(find.text('Mật khẩu nhập lại không khớp.'), findsOneWidget);

        // Valid match succeeds -> redirected to SignInScreen with notice banner.
        await _enterTextClean(
          tester,
          find.byKey(const Key('force-confirm-password')),
          'NewStrongPass99!',
        );
        await _dismissKeyboardAndTap(tester, submit);

        expect(
          changeCalls,
          1,
          reason:
              'Visible texts: ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().toList()}',
        );
        expect(find.byType(SignInScreen), findsOneWidget);
        expect(
          find.textContaining('Đã đổi mật khẩu lần đầu thành công'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'E2E-03: Dual-Role Lecturer + Department Staff switches shells cleanly without exceptions',
      (tester) async {
        final api = ApiClient(
          origin: 'https://api-staging.khaidz.com',
          client: MockClient((request) async {
            final p = request.url.path;
            if (p == '/api/v1/auth/login') {
              return _json(_loginPayload(_dualRoleUser));
            }
            if (p == '/api/v1/auth/me') {
              return _json(_dualRoleUser);
            }
            if (p == '/api/v1/dashboards/supervisor') {
              return _json({
                'asOfUtc': DateTime.now().toUtc().toIso8601String(),
                'activeProjectCount': 3,
                'pendingReportCount': 1,
                'atRiskProjectCount': 1,
                'projects': [
                  {
                    'id': 1,
                    'code': 'SE28',
                    'title': 'AI-PMS Mobile Platform',
                    'status': 'ACTIVE',
                    'riskLevel': 'LOW',
                    'progressPercentage': 72,
                  },
                ],
              });
            }
            if (p == '/api/v1/dashboards/portfolio') {
              return _json({
                'asOfUtc': DateTime.now().toUtc().toIso8601String(),
                'totalProjects': 24,
                'activeProjects': 20,
                'atRiskProjects': 2,
                'overdueProjects': 1,
              });
            }
            if (p == '/api/v1/auth/logout') {
              return http.Response('', 204);
            }
            return _json({
              'page': 1,
              'totalPages': 1,
              'items': [],
              'totalCount': 0,
            });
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
          'gv.bomon@aipms.edu.vn',
        );
        await tester.enterText(
          find.byKey(const Key('password-field')),
          'LecturerPass123!',
        );
        final signInBtn = find.byKey(const Key('sign-in-button'));
        await _dismissKeyboardAndTap(tester, signInBtn);

        // Starts in Lecturer shell (4 tabs including Đồ án).
        expect(find.byKey(const Key('dual-role-switch-btn')), findsOneWidget);
        expect(find.text('Đồ án'), findsOneWidget);

        // Toggle to Department/Basic shell (3 tabs, Đồ án tab hidden).
        await tester.tap(find.byKey(const Key('dual-role-switch-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Đồ án'), findsNothing);

        // Toggle back to Lecturer shell (4 tabs restored).
        await tester.tap(find.byKey(const Key('dual-role-switch-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Đồ án'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'E2E-04: Pure Admin 0-403 Dashboard -> Campus Map Decommissioned -> Octo-AI Botchat',
      (tester) async {
        OfflineCacheStore.instance.wipeAll();
        var forbiddenAdminDashboardCalls = 0;
        var decommissionedCampusMapCalls = 0;

        final api = ApiClient(
          origin: 'https://api-staging.khaidz.com',
          client: MockClient((request) async {
            final p = request.url.path;
            if (p == '/api/v1/auth/login') {
              return _json(_loginPayload(_adminUser));
            }
            if (p == '/api/v1/auth/me') {
              return _json(_adminUser);
            }
            if (p == '/api/v1/auth/logout') {
              return http.Response('', 204);
            }
            if (p == '/api/v1/dashboards/admin') {
              forbiddenAdminDashboardCalls++;
              return _json({
                'code': 'ADMIN_NOT_ACADEMIC_AUTHORITY',
                'detail':
                    'Quản trị viên hệ thống không thực hiện nghiệp vụ học vụ.',
              }, 403);
            }
            if (p.contains('/campus-map')) {
              decommissionedCampusMapCalls++;
              return _json({'code': 'FEATURE_DECOMMISSIONED_V5'}, 410);
            }
            if (p == '/api/v1/system') {
              return _json({'status': 'Healthy', 'version': '5.2.0'});
            }
            if (p == '/api/v1/dashboards/me') {
              return _json({'activeUsersCount': 128});
            }
            if (p == '/api/v1/notifications/email-deliveries/summary') {
              return _json({
                'sentCount': 45,
                'pendingCount': 0,
                'failedCount': 0,
              });
            }
            if (p == '/api/v1/security/roles') {
              return _json({
                'items': [
                  {'id': 1, 'name': 'ADMIN'},
                  {'id': 2, 'name': 'LECTURER'},
                  {'id': 3, 'name': 'STUDENT'},
                ],
                'totalCount': 3,
              });
            }
            if (p == '/api/v1/security/audit-logs') {
              return _json({
                'items': [
                  {
                    'id': 10,
                    'action': 'ROLE_SYNC',
                    'actorName': 'Admin',
                    'createdAt': DateTime.now().toUtc().toIso8601String(),
                  },
                ],
                'totalCount': 1,
              });
            }
            return _json({
              'page': 1,
              'totalPages': 1,
              'items': [],
              'totalCount': 0,
            });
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
          'admin.e2e@aipms.edu.vn',
        );
        await tester.enterText(
          find.byKey(const Key('password-field')),
          'AdminPass123!',
        );
        await _dismissKeyboardAndTap(
          tester,
          find.byKey(const Key('sign-in-button')),
        );

        // 1. Admin Platform Overview loaded with ZERO 403 /dashboards/admin and ZERO /campus-map calls.
        expect(forbiddenAdminDashboardCalls, 0);
        expect(decommissionedCampusMapCalls, 0);
        expect(find.byKey(const Key('campus-map-btn')), findsNothing);
        expect(find.text('Trạng thái nền tảng'), findsOneWidget);
        expect(find.text('128 người dùng'), findsOneWidget);

        // 2. Open Octo-AI Assistant cleanly.
        await tester.tap(find.byTooltip('Trợ lý Octo-AI'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'E2E-05: V5.2 Student Journey -> 15-Week Journey Strip & Risk Banner -> Champion Box Voting -> Final Handover EduNext -> FAP Waiting',
      (tester) async {
        OfflineCacheStore.instance.wipeAll();
        var boxSubmitted = false;
        var receiptSaved = false;

        final api = ApiClient(
          origin: 'https://api-staging.khaidz.com',
          client: MockClient((request) async {
            final p = request.url.path;
            if (p == '/api/v1/auth/login') {
              return _json(_loginPayload(_studentUser));
            }
            if (p == '/api/v1/auth/me') return _json(_studentUser);
            if (p == '/api/v1/auth/logout') return http.Response('', 204);
            if (p == '/api/v1/dashboards/student') {
              return _json({
                'asOfUtc': DateTime.now().toUtc().toIso8601String(),
                'context': {
                  'selectedSemester': {'name': 'Học kỳ FA26'},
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
                    'progressSummary': {'progressPercentage': 82},
                  },
                },
                'unreadNotifications': 0,
                'assignedOpenTasks': 2,
                'assignedOverdueTasks': 1,
                'taskDeadlines': [],
                'milestoneDeadlines': [],
              });
            }
            if (p == '/api/v1/projects/1') {
              return _json({
                'id': 1,
                'code': 'SE28',
                'title': 'AI-PMS V5.2 FPTU',
                'status': 'FINAL_SUBMISSION',
              });
            }
            if (p == '/api/v1/milestones/project/1' ||
                p == '/api/v1/milestones/project/1/progress') {
              return _json([]);
            }
            if (p == '/api/v1/projects/1/peer-evaluations/rounds') {
              return _json({
                'page': 1,
                'totalPages': 1,
                'items': [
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
                ],
                'totalCount': 1,
              });
            }
            if (p == '/api/v1/projects/1/peer-evaluations/mine') {
              return _json({
                'status': boxSubmitted ? 'SUBMITTED' : 'DRAFT',
                'submission': {'concurrencyToken': 'tok-1', 'items': []},
              });
            }
            if (p == '/api/v1/projects/1/peer-evaluations/rounds/2/mine' &&
                request.method == 'PUT') {
              return _json({'concurrencyToken': 'tok-2', 'status': 'DRAFT'});
            }
            if (p ==
                    '/api/v1/projects/1/peer-evaluations/rounds/2/mine/submit' &&
                request.method == 'POST') {
              boxSubmitted = true;
              return _json({'status': 'SUBMITTED'});
            }
            if (p == '/api/v1/projects/1/final-submission/lock-status') {
              return _json({
                'lockWorkflowStatus': 'LOCKED',
                'projectStatus': 'FINAL_SUBMISSION',
                'manifestSha256': 'sha256-e2e-v52',
                'externalPortals': {
                  'eduNextUrl': 'https://fu-edunext.fpt.edu.vn/se28',
                },
                'draftItems': [],
              });
            }
            if (p == '/api/v1/projects/1/final-submission/edunext-receipt' &&
                request.method == 'PATCH') {
              receiptSaved = true;
              return _json({'saved': true});
            }
            if (p == '/api/v1/projects/1/external-result') {
              return _json({
                'provider': 'FAP',
                'connectionStatus': 'NOT_CONNECTED',
                'fapPortalUrl': 'https://fap.fpt.edu.vn/',
                'message': 'Điểm học phần chính thức tra cứu trên cổng FAP.',
              });
            }
            return _json({
              'page': 1,
              'totalPages': 1,
              'items': [],
              'totalCount': 0,
            });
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
          'sv.e2e@aipms.edu.vn',
        );
        await tester.enterText(
          find.byKey(const Key('password-field')),
          'ValidPass123!',
        );
        await _dismissKeyboardAndTap(
          tester,
          find.byKey(const Key('sign-in-button')),
        );

        expect(find.byKey(const Key('student-journey-strip')), findsOneWidget);
        expect(
          find.byKey(const Key('student-risk-action-btn')),
          findsOneWidget,
        );

        await _dismissKeyboardAndTap(
          tester,
          find.byKey(const Key('student-box-voting-priority-btn')),
        );
        await tester.tap(find.text('Champion Box Voting Mốc 4'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('box-champion-18')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('peer-eval-submit-btn')));
        await tester.pumpAndSettle();
        expect(boxSubmitted, isTrue);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Đồ án'));
        await tester.pumpAndSettle();
        final projectScroll = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last;
        await tester.scrollUntilVisible(
          find.text('Bàn giao cuối kỳ'),
          200,
          scrollable: projectScroll,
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
        await _enterTextClean(
          tester,
          find.byKey(const Key('edunext-receipt-code-field')),
          'EDUNEXT-2026-E2E',
        );
        await _dismissKeyboardAndTap(
          tester,
          find.byKey(const Key('save-edunext-receipt-btn')),
        );
        expect(receiptSaved, isTrue);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Kết quả đồ án (FAP)'),
          200,
          scrollable: projectScroll,
        );
        await tester.ensureVisible(find.text('Kết quả đồ án (FAP)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kết quả đồ án (FAP)'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('fap-waiting-card')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'E2E-06: V5.2 Interdisciplinary IT_MKT Lecturer -> 6 Triage Chips -> Mentor MKT Check -> Phản biện Chặng (0 /evaluation-assignments/my)',
      (tester) async {
        OfflineCacheStore.instance.wipeAll();
        var mentorApproved = false;
        var hitDecommissionedEvaluator = false;

        final api = ApiClient(
          origin: 'https://api-staging.khaidz.com',
          client: MockClient((request) async {
            final p = request.url.path;
            if (p == '/api/v1/auth/login') {
              return _json(_loginPayload(_dualRoleUser));
            }
            if (p == '/api/v1/auth/me') return _json(_dualRoleUser);
            if (p == '/api/v1/auth/logout') return http.Response('', 204);
            if (p.contains('/evaluation-assignments/my')) {
              hitDecommissionedEvaluator = true;
              return _json({'code': 'FEATURE_DECOMMISSIONED_V5'}, 410);
            }
            if (p == '/api/v1/dashboards/supervisor') {
              return _json({
                'asOfUtc': DateTime.now().toUtc().toIso8601String(),
                'workload': {
                  'hasProfile': true,
                  'isAvailable': true,
                  'assignedProjects': 1,
                  'profileMaxActiveProjects': 5,
                },
                'pendingProgressReviews': 0,
                'overdueTasks': 0,
                'projects': {
                  'page': 1,
                  'totalPages': 1,
                  'items': [
                    {
                      'id': 1,
                      'code': 'SE28',
                      'title': 'AI-PMS Liên ngành IT-MKT',
                      'status': 'ACTIVE',
                      'supervisorRole': 'DISCIPLINE_MENTOR',
                    },
                  ],
                  'totalCount': 1,
                },
              });
            }
            if (p == '/api/v1/supervisors/me/triage-queue') {
              return _json({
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
              return _json({
                'lockWorkflowStatus': mentorApproved
                    ? 'PENDING_SUPERVISOR_LOCK'
                    : 'PENDING_MENTOR_CHECK',
                'projectStatus': 'ACTIVE',
                'canMentorReview': !mentorApproved,
                'isDisciplineMentor': true,
                'isPrimarySupervisor': false,
                'concurrencyToken': 'mkt-e2e-1',
                'mentorReviews': [
                  {
                    'reviewerUserId': 42,
                    'reviewerName': 'TS. Lê Quốc Bảo',
                    'majorCode': 'MKT',
                    'decision': mentorApproved
                        ? 'APPROVE_MENTOR_CHECK'
                        : 'PENDING',
                    'concurrencyToken': 'rev-e2e-1',
                  },
                ],
                'draftItems': [],
              });
            }
            if (p == '/api/v1/projects/1/final-submission/mentor-review' &&
                request.method == 'POST') {
              mentorApproved = true;
              return _json({'status': 'PENDING_SUPERVISOR_LOCK'});
            }
            if (p == '/api/v1/reviewers/me/gate-assignments') {
              return _json({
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
            return _json({
              'page': 1,
              'totalPages': 1,
              'items': [],
              'totalCount': 0,
            });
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
          'gv.bomon@aipms.edu.vn',
        );
        await tester.enterText(
          find.byKey(const Key('password-field')),
          'LecturerPass123!',
        );
        await _dismissKeyboardAndTap(
          tester,
          find.byKey(const Key('sign-in-button')),
        );

        // 1. Filter by Check MKT chip and open Mentor MKT review.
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

        // 2. Open Phản biện Chặng and confirm 0 /evaluation-assignments/my calls.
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
        expect(tester.takeException(), isNull);
      },
    );
  });
}
