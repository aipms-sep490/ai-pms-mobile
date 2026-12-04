import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/formatting/vietnamese_humanizer.dart';
import 'package:ai_pms_mobile/core/network/v4_error_mapper.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/ai/ai_screen.dart';
import 'package:ai_pms_mobile/features/ai/ai_suite_screens.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/campus_map/campus_map_screen.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/mobile_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

Widget _app(Widget home) => MaterialApp(theme: buildAppTheme(), home: home);

const _student = <String, dynamic>{
  'id': 11,
  'email': 'sv@aipms.local',
  'fullName': 'Nguyễn Minh Khoa',
  'roles': ['STUDENT'],
};

const _lecturer = <String, dynamic>{
  'id': 22,
  'email': 'gv@aipms.local',
  'fullName': 'TS. Trần Minh Tuấn',
  'roles': ['LECTURER'],
};

const _admin = <String, dynamic>{
  'id': 1,
  'email': 'admin@aipms.local',
  'fullName': 'Khai Test Admin',
  'roles': ['ADMIN'],
};

Future<AuthController> _authed(
  Map<String, dynamic> user,
  Future<http.Response> Function(http.Request) handler,
) async {
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((req) async {
      if (req.url.path == '/api/v1/auth/login') {
        return json({...loginFixture(), 'user': user});
      }
      if (req.url.path == '/api/v1/auth/me') return json(user);
      if (req.url.path == '/api/v1/auth/logout') return http.Response('', 204);
      return handler(req);
    }),
  );
  final auth = AuthController(
    api: api,
    storage: MemoryRefreshTokenStore(),
    ownsApi: true,
  );
  await auth.signIn('${user['email']}', 'Aipms@123');
  return auth;
}

void main() {
  group('v1.3.0 Humanizer, Role Isolation, Mascots & 3D Map', () {
    test('TC-V130-01: vietnamese_humanizer eliminates all raw Final Lock, Dependency, Pre-flight & Notification codes', () {
      for (final code in const [
        'GATE_3_NOT_PASSED',
        'FINAL_SUBMISSION_PERIOD_REQUIRED',
        'DRAFT_REQUIRED',
        'REQUIREMENTS_NOT_CONFIGURED',
        'EMPTY_PACKAGE',
        'REQUIRED_DELIVERABLE_MISSING:42',
        'COLD_REPORT_REQUIRED:9',
        'UNKNOWN_CUSTOM_BLOCKER_CODE',
      ]) {
        final translated = humanizeBlockerCode(code);
        expect(translated, isNotEmpty);
        expect(translated, isNot(contains('_')));
      }

      expect(
        humanizeDependencyType('FINISH_TO_START'),
        'Hoàn thành trước khi bắt đầu',
      );
      expect(
        humanizeDisplayText(
          'Điều kiện Cổng G3 (GATE_3_NOT_PASSED) đang ở trạng thái PLANNED (hasDraft=false, missingCount = 1)',
        ),
        allOf(
          isNot(contains('GATE_3_NOT_PASSED')),
          isNot(contains('PLANNED')),
          isNot(contains('hasDraft')),
          isNot(contains('missingCount')),
          contains('số mục còn thiếu: 1'),
        ),
      );
      expect(
        humanizeNotificationText(
          'Có 3 công việc chờ phê duyệt 2 cấp (IN_REVIEW) (PRJ-8E5AA4CA)',
          stripProjectCodeTag: true,
        ),
        'Có 3 công việc chờ phê duyệt 2 cấp',
      );
      expect(
        mapV4ErrorCode('TASK_APPROVAL_MANAGER_REQUIRED'),
        contains('Chờ nghiệm thu'),
      );
      expect(
        mapV4ErrorCode('TASK_CRITERIA_INCOMPLETE'),
        contains('tiêu chí nghiệm thu'),
      );
    });

    testWidgets(
      'TC-V130-02: Pure ADMIN dashboard calls authorized platform endpoints only and never calls /dashboards/admin',
      (tester) async {
        var forbiddenAdminDashboardCalls = 0;
        final auth = await _authed(_admin, (req) async {
          if (req.url.path == '/api/v1/dashboards/admin') {
            forbiddenAdminDashboardCalls++;
            return json({
              'code': 'ADMIN_NOT_ACADEMIC_AUTHORITY',
              'detail': 'Forbidden',
            }, 403);
          }
          if (req.url.path == '/api/v1/system') {
            return json({'name': 'AIPMS', 'version': '4.2.0', 'status': 'OK'});
          }
          if (req.url.path == '/api/v1/dashboards/me') {
            return json({'activeUsersCount': 48, 'unreadNotifications': 3});
          }
          if (req.url.path ==
              '/api/v1/notifications/email-deliveries/summary') {
            return json({
              'sentCount': 120,
              'pendingCount': 0,
              'failedCount': 0,
            });
          }
          if (req.url.path == '/api/v1/security/roles') {
            return json({'totalCount': 5, 'items': []});
          }
          if (req.url.path == '/api/v1/security/audit-logs') {
            return json({
              'items': [
                {
                  'action': 'LOGIN_SUCCESS',
                  'actorName': 'Khai Test Admin',
                  'outcome': 'SUCCESS',
                  'createdAt': '2026-12-04T10:00:00Z',
                },
              ],
            });
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(420, 1400);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _app(Scaffold(body: DashboardScreen(auth: auth))),
        );
        await tester.pumpAndSettle();

        expect(forbiddenAdminDashboardCalls, 0);
        expect(
          find.text('Quản trị viên hệ thống không thực hiện nghiệp vụ học vụ.'),
          findsNothing,
        );
        expect(find.text('Trạng thái nền tảng'), findsOneWidget);
        expect(find.text('48 người dùng'), findsOneWidget);
        expect(find.text('5 vai trò'), findsOneWidget);
        expect(find.text('Bản đồ 3D Campus'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TC-V130-03: AiHomeScreen hides 403 risk/digest tools from STUDENT and shows them to LECTURER',
      (tester) async {
        final svAuth = await _authed(_student, (req) async {
          if (req.url.path == '/api/v1/dashboards/student') {
            return json(dashboard());
          }
          return json({}, 404);
        });
        addTearDown(svAuth.dispose);

        await tester.pumpWidget(_app(AiHomeScreen(auth: svAuth)));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ai-tool-risk-digest')), findsNothing);
        expect(
          find.byKey(const Key('ai-tool-new-progress-analysis')),
          findsNothing,
        );
        expect(find.byKey(const Key('ai-tool-guidance')), findsOneWidget);
        expect(find.byKey(const Key('ai-tool-preflight')), findsOneWidget);
        expect(find.byKey(const Key('ai-tool-defense')), findsOneWidget);
        expect(find.byKey(const Key('ai-tool-fairness')), findsOneWidget);

        final gvAuth = await _authed(_lecturer, (req) async {
          if (req.url.path == '/api/v1/dashboards/supervisor') {
            return json({
              'projects': {
                'items': [
                  {'id': 77, 'code': 'SE28', 'title': 'AI-PMS'},
                ],
              },
            });
          }
          return json({}, 404);
        });
        addTearDown(gvAuth.dispose);

        await tester.pumpWidget(_app(AiHomeScreen(auth: gvAuth)));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ai-tool-risk-digest')), findsOneWidget);
        expect(
          find.byKey(const Key('ai-tool-new-progress-analysis')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TC-V130-04: SubmissionPreflightScreen fixes white-on-white Navy button & strips raw technical codes',
      (tester) async {
        final auth = await _authed(_student, (req) async {
          if (req.url.path ==
              '/api/v1/ai-suite/projects/1/submissions/preflight') {
            return json({
              'verdict': 'BLOCKING_ISSUES',
              'readinessScore': 35,
              'summary': 'Cổng G3 đang ở trạng thái PLANNED (hasDraft=false) cần hoàn tất.',
              'priorityFixes': [
                'Đạt PASSED tại Gate 3 (GATE_3_NOT_PASSED).',
                'Kiểm tra missingCount = 1 với INTEGRATION.',
              ],
              'checks': [
                {
                  'item': 'Điều kiện Cổng G3 (GATE_3_NOT_PASSED)',
                  'status': 'FAIL',
                  'detail': 'Cổng G3 đang PLANNED.',
                  'fixSuggestion': 'Đạt trạng thái PASSED tại Gate 3.',
                },
              ],
            });
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(SubmissionPreflightScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();
        expect(find.text('PRE-FLIGHT CHECKER'), findsNothing);

        await tester.tap(find.byKey(const Key('preflight-run-btn')));
        await tester.pumpAndSettle();

        final rerunBtn = tester.widget<OutlinedButton>(
          find.byKey(const Key('preflight-rerun-btn')),
        );
        final resolvedBg = rerunBtn.style?.backgroundColor?.resolve({});
        expect(resolvedBg, isNotNull);
        expect(resolvedBg, isNot(equals(AppColors.surface)));
        expect(find.textContaining('GATE_3_NOT_PASSED'), findsNothing);
        expect(find.textContaining('hasDraft'), findsNothing);
        expect(find.textContaining('missingCount'), findsNothing);
        expect(find.text('Chạy lại kiểm tra'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TC-V130-05: Student Dashboard deduplicates overlapping tasks between next-actions and deadlines',
      (tester) async {
        final auth = await _authed(_student, (req) async {
          if (req.url.path == '/api/v1/dashboards/student') {
            return json({
              ...dashboard(),
              'taskDeadlines': [
                {
                  'id': 501,
                  'title': 'Thiết kế Tracking INT-01',
                  'dueAtUtc': '2026-12-06T10:00:00Z',
                  'status': 'IN_REVIEW',
                  'isOverdue': false,
                },
              ],
              'milestoneDeadlines': [
                {
                  'id': 88,
                  'title': 'Mốc 2: Triển khai cốt lõi',
                  'dueDate': '2026-12-15',
                  'status': 'IN_PROGRESS',
                  'isOverdue': false,
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/students/me/next-actions') {
            return json({
              'items': [
                {
                  'kind': 'TASK',
                  'entityId': 501,
                  'title': 'Thiết kế Tracking INT-01',
                  'dueAt': '2026-12-06T10:00:00Z',
                  'status': 'IN_REVIEW',
                },
              ],
            });
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(420, 1400);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _app(Scaffold(body: DashboardScreen(auth: auth))),
        );
        await tester.pumpAndSettle();

        // Overlapping task #501 renders ONCE (not duplicated into Hạn cần theo dõi)
        expect(find.text('Thiết kế Tracking INT-01'), findsOneWidget);
        expect(find.text('Mốc 2: Triển khai cốt lõi'), findsOneWidget);
        expect(find.text('Bản đồ 3D Campus'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TC-V130-06: TaskDetailScreen humanizes PR_OPENED, FINISH_TO_START, resolved dependency title & initial history',
      (tester) async {
        final auth = await _authed(_student, (req) async {
          if (req.url.path == '/api/v1/tasks/60061') {
            return json({
              'id': 60061,
              'projectId': 1,
              'taskCode': 'TASK-60061',
              'title': 'Thiết kế Tracking INT-01',
              'status': 'IN_REVIEW',
              'priority': 'CRITICAL',
              'storyPoints': 8,
              'isCoreGateTask': true,
              'taskCategory': 'Event & Tracking Spec',
              'disciplineSubStatus': 'PR_OPENED',
              'handoffFlag': 'WAITING_FOR_MKT',
              'assignees': [],
              'dependencies': [
                {
                  'id': 1,
                  'taskId': 60061,
                  'dependsOnTaskId': 60060,
                  'dependencyType': 'FINISH_TO_START',
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/tasks/60060') {
            return json({
              'id': 60060,
              'taskCode': 'TASK-60060',
              'title': 'Hoàn thiện cấu trúc dữ liệu sự kiện',
              'status': 'DONE',
            });
          }
          if (req.url.path == '/api/v1/tasks/60061/execution-actions') {
            return json({
              'resourceType': 'TASK',
              'resourceId': 60061,
              'projectId': 1,
              'actions': [
                {'action': 'change_task_status', 'allowed': true},
                {'action': 'approve_task', 'allowed': false},
              ],
            });
          }
          if (req.url.path == '/api/v1/tasks/60061/history') {
            return json([
              {
                'oldStatus': null,
                'newStatus': 'TODO',
                'changedByFullName': 'Nguyễn Minh Khoa',
                'changedAt': '2026-12-01T04:04:00Z',
                'reason': 'Khởi tạo qua trợ lý thiết lập đồ án AI',
              },
            ]);
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(TaskDetailScreen(auth: auth, id: 60061, onChanged: () {})),
        );
        await tester.pumpAndSettle();

        expect(find.text('PR_OPENED'), findsNothing);
        expect(find.text('FINISH_TO_START'), findsNothing);
        expect(find.textContaining('— →'), findsNothing);
        expect(find.text('Đã mở PR (IT)'), findsOneWidget);
        expect(find.text('Hoàn thành trước khi bắt đầu'), findsOneWidget);
        expect(
          find.text('Hoàn thiện cấu trúc dữ liệu sự kiện'),
          findsOneWidget,
        );
        expect(find.text('Khởi tạo · Cần thực hiện'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TC-V130-07: Tri-Mascot widgets & 3D CampusMap view modes render cleanly with zero exceptions',
      (tester) async {
        String? lastQuip;
        var froggyTapped = false;
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: _app(
              Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      const AipmsFoxLoader(variant: FoxLoaderVariant.inline),
                      OctoAiMascot(
                        variant: OctoMascotVariant.welcome,
                        interactive: true,
                        onQuipChanged: (q) => lastQuip = q,
                      ),
                      FroggyChatMascot(
                        variant: FroggyMascotVariant.welcome,
                        interactive: true,
                        online: true,
                        onTapCheer: () => froggyTapped = true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(OctoAiMascot));
        await tester.tap(find.byType(FroggyChatMascot));
        await tester.pumpAndSettle();
        expect(lastQuip, isNotNull);
        expect(froggyTapped, isTrue);

        // Verify CampusMapScreen 3D Nổi khối / Tách tầng 3D / Sơ đồ 2D switching
        final auth = await _authed(_student, (req) async {
          if (req.url.path == '/api/v1/campus-map/buildings') {
            return json([
              {
                'id': 'bldg-alpha',
                'code': 'ALPHA',
                'name': 'Tòa nhà Alpha',
                'designFloorCount': 5,
                'totalRooms': 10,
                'myAssignedRoomCount': 1,
              },
            ]);
          }
          if (req.url.path ==
              '/api/v1/campus-map/buildings/bldg-alpha/floors') {
            return json([
              {
                'id': 'floor-alpha-03',
                'buildingId': 'bldg-alpha',
                'buildingCode': 'ALPHA',
                'floorNumber': 3,
                'name': 'Tầng 3',
                'slabW': 30.0,
                'slabD': 29.0,
                'hasAtrium': true,
                'roomCount': 1,
                'myAssignedCount': 1,
              },
            ]);
          }
          if (req.url.path ==
              '/api/v1/campus-map/floors/floor-alpha-03/rooms') {
            return json([
              {
                'id': 'r1',
                'code': 'AL-301',
                'name': 'Phòng AL-301',
                'floorId': 'floor-alpha-03',
                'buildingId': 'bldg-alpha',
                'buildingCode': 'ALPHA',
                'floorNumber': 3,
                'roomType': 'defense_room',
                'capacity': 25,
                'position': [-8.0, 0.0, -4.0],
                'dimensions': [5.4, 3.1, 5.8],
                'status': {
                  'operationalState': 'ACTIVE',
                  'scheduleState': 'UPCOMING',
                  'assignmentState': 'ASSIGNED_TO_ME',
                },
              },
            ]);
          }
          if (req.url.path == '/api/v1/campus-map/my-assignments') {
            return json({'userState': 'NO_ASSIGNED_ROOM', 'assignments': []});
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(_app(CampusMapScreen(auth: auth)));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sơ đồ & Phòng'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('campus-view-3d')), findsOneWidget);
        await tester.tap(find.byKey(const Key('campus-view-exploded')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('campus-view-2d')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
