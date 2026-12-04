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
            return _json({'items': [], 'totalCount': 0});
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
            return _json({'items': [], 'totalCount': 0});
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
      'E2E-04: v1.3.0 Pure Admin 0-403 Dashboard -> 3D Campus Map (3D/Exploded/2D) -> Octo-AI Botchat',
      (tester) async {
        OfflineCacheStore.instance.wipeAll();
        var forbiddenAdminDashboardCalls = 0;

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
            if (p == '/api/v1/system') {
              return _json({'status': 'Healthy', 'version': '4.2.0'});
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
            if (p == '/api/v1/campus-map/buildings') {
              return _json([
                {
                  'id': 'bldg-alpha',
                  'code': 'ALPHA',
                  'name': 'Tòa nhà Alpha',
                  'description': 'Tòa Alpha 13 tầng',
                  'designFloorCount': 13,
                  'totalRooms': 72,
                  'myAssignedRoomCount': 0,
                  'conflictRoomCount': 0,
                },
              ]);
            }
            if (p == '/api/v1/campus-map/buildings/bldg-alpha/floors') {
              return _json([
                {
                  'id': 'floor-alpha-03',
                  'buildingId': 'bldg-alpha',
                  'buildingCode': 'ALPHA',
                  'floorNumber': 3,
                  'name': 'Tầng 3 — Hội đồng Bảo vệ',
                  'slabW': 30.0,
                  'slabD': 29.0,
                  'hasAtrium': true,
                  'roomCount': 1,
                  'myAssignedCount': 0,
                },
              ]);
            }
            if (p == '/api/v1/campus-map/floors/floor-alpha-03/rooms') {
              return _json([
                {
                  'id': 'db-1',
                  'code': 'AL-301',
                  'name': 'Phòng IT (AL-301)',
                  'floorId': 'floor-alpha-03',
                  'buildingId': 'bldg-alpha',
                  'buildingCode': 'ALPHA',
                  'floorNumber': 3,
                  'roomType': 'defense_room',
                  'capacity': 25,
                  'position': [-10.8, 0.0, -5.2],
                  'dimensions': [5.4, 3.1, 5.8],
                  'status': {
                    'operationalState': 'ACTIVE',
                    'scheduleState': 'AVAILABLE',
                    'assignmentState': 'NONE',
                    'hasConflict': false,
                    'conflictCount': 0,
                    'activeScheduleCount': 0,
                  },
                },
              ]);
            }
            if (p == '/api/v1/campus-map/my-assignments') {
              return _json({
                'userState': 'NO_ASSIGNED_ROOM',
                'roomSchedulingEnabled': false,
                'assignments': [],
              });
            }
            return _json({'items': [], 'totalCount': 0});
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

        // 1. Admin Platform Overview loaded with ZERO 403 /dashboards/admin calls.
        expect(forbiddenAdminDashboardCalls, 0);
        expect(find.text('Trạng thái nền tảng'), findsOneWidget);
        expect(find.text('128 người dùng'), findsOneWidget);

        // 2. Open 3D Campus Map and toggle 3D -> Exploded 3D -> 2D cleanly.
        await tester.tap(find.byKey(const Key('campus-map-btn')));
        await tester.pumpAndSettle();
        expect(find.text('Bản đồ 3D Campus FPT'), findsOneWidget);

        final explodedBtn = find.byKey(const Key('campus-view-exploded'));
        await tester.ensureVisible(explodedBtn);
        await tester.tap(explodedBtn);
        await tester.pumpAndSettle();

        final view2dBtn = find.byKey(const Key('campus-view-2d'));
        await tester.ensureVisible(view2dBtn);
        await tester.tap(view2dBtn);
        await tester.pumpAndSettle();

        final view3dBtn = find.byKey(const Key('campus-view-3d'));
        await tester.ensureVisible(view3dBtn);
        await tester.tap(view3dBtn);
        await tester.pumpAndSettle();

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // 3. Open Octo-AI Assistant cleanly.
        await tester.tap(find.byTooltip('Trợ lý Octo-AI'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
