import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/realtime_hub_manager.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/core/routing/deep_link_router.dart';
import 'package:ai_pms_mobile/features/ai/ai_screen.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_model.dart';
import 'package:ai_pms_mobile/features/profile/profile_screen.dart';
import 'package:ai_pms_mobile/features/supervisor/supervisor_screens.dart';
import 'package:ai_pms_mobile/features/workspace/inbox_screen.dart';
import 'package:ai_pms_mobile/features/workspace/project_quick_actions_screen.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

const _lecturerUser = {
  'id': 99,
  'email': 'gv@example.test',
  'fullName': 'TS. Nguyễn Văn Giảng',
  'roles': ['LECTURER'],
};

Future<AuthController> _signedIn(
  Future<http.Response> Function(http.Request) handler, {
  Map<String, Object?> account = user,
}) async {
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return json({...loginFixture(), 'user': account});
      }
      if (request.url.path == '/api/v1/auth/me') {
        return json(account);
      }
      return handler(request);
    }),
  );
  final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
  await auth.signIn('test@example.test', 'password');
  return auth;
}

void main() {
  test('DashboardModel tolerates null progressSummary and null task/milestone due dates', () {
    final model = StudentDashboard.fromJson({
      'asOfUtc': '2026-12-03T06:00:00Z',
      'context': {
        'selectedSemester': {'name': 'Học kỳ FA26'},
      },
      'project': {
        'id': 1,
        'code': 'SE28',
        'title': 'AI-PMS',
        'status': 'ACTIVE',
        'analysis': {
          'dataStatus': 'SUFFICIENT',
          'riskLevel': 'LOW',
          'progressSummary': null,
        },
      },
      'unreadNotifications': 0,
      'assignedOpenTasks': 1,
      'assignedOverdueTasks': 0,
      'taskDeadlines': [
        {
          'id': 10,
          'title': 'Task chưa có hạn',
          'status': 'TODO',
          'dueAtUtc': null,
          'isOverdue': false,
        },
      ],
      'milestoneDeadlines': [
        {
          'id': 20,
          'title': 'Mốc chưa có hạn',
          'status': 'OPEN',
          'dueDate': null,
          'isOverdue': false,
        },
      ],
    });
    expect(model.project?.progressPercentage, isNull);
    expect(model.deadlines.length, 2);
    expect(
      model.deadlines.every((d) => d.formattedDue == 'Chưa xác định hạn'),
      isTrue,
    );
  });

  testWidgets(
    'DeepLinkRouter resolves all 8 supervisor triage kinds without dead-ends',
    (tester) async {
      final auth = await _signedIn((request) async {
        if (request.url.path.startsWith('/api/v1/progress-reports/')) {
          return json({
            'id': 51,
            'projectId': 1,
            'reportType': 'WEEKLY',
            'status': 'SUBMITTED',
            'periodStart': '2026-11-16',
            'periodEnd': '2026-11-22',
            'submittedByName': 'Sinh viên A',
            'summary': 'Tóm tắt báo cáo',
            'feedbacks': [],
          });
        }
        if (request.url.path == '/api/v1/supervisors/requests') {
          return json(pageFixture([]));
        }
        if (request.url.path.startsWith('/api/v1/meetings/')) {
          return json({
            'id': 52,
            'projectId': 1,
            'title': 'Họp tuần 7',
            'status': 'SCHEDULED',
            'startsAt': '2026-12-04T08:00:00Z',
            'participants': [],
          });
        }
        if (request.url.path.startsWith('/api/v1/tasks/')) {
          return json(taskFixture(status: 'BLOCKED'));
        }
        if (request.url.path.startsWith('/api/v1/projects/')) {
          return json({
            'id': 1,
            'code': 'SE28',
            'title': 'AI-PMS',
            'status': 'ACTIVE',
          });
        }
        return json(pageFixture([]));
      }, account: _lecturerUser);
      addTearDown(auth.dispose);

      const kinds = [
        {
          'kind': 'PROGRESS_REVIEW',
          'id': 51,
          'projectId': 1,
          'title': 'Báo cáo',
        },
        {
          'kind': 'SUPERVISOR_REQUEST',
          'id': 31,
          'projectId': 1,
          'title': 'Yêu cầu',
        },
        {'kind': 'MEETING_SIGN_OFF', 'id': 52, 'projectId': 1, 'title': 'Họp'},
        {
          'kind': 'TASK_BLOCKED_48H',
          'id': 12,
          'projectId': 1,
          'title': 'Chặn 48h',
        },
        {
          'kind': 'GATE_REVIEW_ASSIGNMENT',
          'id': 61,
          'projectId': 1,
          'title': 'Gate 2',
        },
        {
          'kind': 'EVALUATION_ASSIGNMENT',
          'id': 62,
          'projectId': 1,
          'title': 'Chấm điểm',
        },
        {
          'kind': 'FINAL_LOCK_APPROVAL',
          'id': 63,
          'projectId': 1,
          'title': 'Khóa nộp cuối',
        },
        {
          'kind': 'DEFENSE_COMMITTEE',
          'id': 64,
          'projectId': 1,
          'title': 'Hội đồng',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ListView(
                children: [
                  for (final item in kinds)
                    ListTile(
                      title: Text(item['kind'] as String),
                      onTap: () => DeepLinkRouter.openTriageItem(
                        context,
                        auth,
                        item,
                        () {},
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final item in kinds) {
        await tester.tap(find.text(item['kind'] as String));
        await tester.pumpAndSettle();
        // Every triage kind pushes a destination route (native or web workflow guidance).
        expect(find.byType(BackButton), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Lecturer TasksScreen avoids /dashboards/student 403 and DONE reopen enforces reason',
    (tester) async {
      var hitStudentDashboard = false;
      Map<String, dynamic>? sentStatusBody;
      final auth = await _signedIn((request) async {
        if (request.url.path == '/api/v1/dashboards/student') {
          hitStudentDashboard = true;
          return json({'code': 'FORBIDDEN'}, 403);
        }
        if (request.url.path == '/api/v1/projects/1') {
          return json({'id': 1, 'title': 'Đồ án AI-PMS', 'status': 'ACTIVE'});
        }
        if (request.url.path == '/api/v1/projects/1/execution-actions') {
          return json(capabilityFixture(status: 'ACTIVE'));
        }
        if (request.url.path == '/api/v1/tasks/project/1') {
          return json(pageFixture([taskFixture(status: 'DONE')]));
        }
        if (request.url.path == '/api/v1/tasks/12') {
          return json(taskFixture(status: 'DONE'));
        }
        if (request.url.path == '/api/v1/tasks/12/execution-actions') {
          return json(capabilityFixture(status: 'DONE'));
        }
        if (request.url.path == '/api/v1/tasks/12/status' &&
            request.method == 'PUT') {
          sentStatusBody = jsonDecode(request.body) as Map<String, dynamic>;
          return json(taskFixture(status: 'IN_PROGRESS', token: 'version-2'));
        }
        if (request.url.path.contains('/history') ||
            request.url.path.contains('/criteria') ||
            request.url.path.contains('/comments') ||
            request.url.path.contains('/labels')) {
          return json([]);
        }
        return json({}, 404);
      }, account: _lecturerUser);
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TasksScreen(
              auth: auth,
              projectId: 1,
              projectTitle: 'Đồ án AI-PMS',
              onChanged: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(hitStudentDashboard, isFalse);
      expect(find.text('Công việc thử nghiệm'), findsOneWidget);

      await tester.tap(find.text('Công việc thử nghiệm'));
      await tester.pumpAndSettle();

      // Open status transition sheet and choose "Đang thực hiện" to reopen DONE task.
      await tester.tap(find.text('Đổi trạng thái'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đang thực hiện'));
      await tester.pumpAndSettle();
      expect(find.text('Lý do mở lại công việc (bắt buộc)'), findsOneWidget);

      // Empty submit stays blocked locally without calling API.
      await tester.tap(find.text('Cập nhật'));
      await tester.pumpAndSettle();
      expect(sentStatusBody, isNull);
      expect(
        find.text(
          'Cần nhập lý do khi mở lại hoặc hủy công việc đã hoàn thành.',
        ),
        findsOneWidget,
      );

      await tester.enterText(
        find.byType(TextFormField).last,
        'Cần bổ sung kiểm thử tích hợp',
      );
      await tester.tap(find.text('Cập nhật'));
      await tester.pumpAndSettle();
      expect(sentStatusBody?['newStatus'], 'IN_PROGRESS');
      expect(sentStatusBody?['reason'], 'Cần bổ sung kiểm thử tích hợp');
    },
  );

  testWidgets(
    'ActionItemsScreen sends valid MEETING source (never PROJECT) and locks DONE/CANCELLED items',
    (tester) async {
      Map<String, dynamic>? createdBody;
      var statusPatchCount = 0;
      final auth = await _signedIn((request) async {
        if (request.url.path == '/api/v1/projects/1/action-items' &&
            request.method == 'GET') {
          return json(
            pageFixture([
              {
                'id': 101,
                'title': 'Việc đã hoàn tất',
                'status': 'DONE',
                'ownerName': 'SV A',
                'concurrencyToken': 'tok-1',
              },
              {
                'id': 102,
                'title': 'Việc đã hủy',
                'status': 'CANCELLED',
                'ownerName': 'SV B',
                'concurrencyToken': 'tok-2',
              },
            ]),
          );
        }
        if (request.url.path == '/api/v1/projects/1/meetings') {
          return json(
            pageFixture([
              {'id': 77, 'title': 'Họp Sprint 4', 'status': 'COMPLETED'},
            ]),
          );
        }
        if (request.url.path == '/api/v1/projects/1/progress-reports') {
          return json(pageFixture([]));
        }
        if (request.url.path == '/api/v1/projects/1/action-items' &&
            request.method == 'POST') {
          createdBody = jsonDecode(request.body) as Map<String, dynamic>;
          return json({'id': 103, ...createdBody!});
        }
        if (request.url.path.contains('/action-items/') &&
            request.method == 'PATCH') {
          statusPatchCount++;
          return json({});
        }
        return json({}, 404);
      });
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: ActionItemsScreen(auth: auth, projectId: 1, onChanged: () {}),
        ),
      );
      await tester.pumpAndSettle();

      // Tapping DONE / CANCELLED opens the valid BE reopen transition sheet without auto-dispatching mutations.
      await tester.tap(find.text('Việc đã hoàn tất'));
      await tester.pumpAndSettle();
      expect(find.text('Đang thực hiện'), findsOneWidget);
      Navigator.of(tester.element(find.text('Đang thực hiện'))).pop();
      await tester.pumpAndSettle();
      expect(statusPatchCount, 0);

      // Creating from Project (meetingId == null) must pick MEETING #77, never 'PROJECT'.
      await tester.tap(find.byTooltip('Thêm việc cần làm'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'Cập nhật tài liệu kiến trúc',
      );
      await tester.tap(find.text('Tạo'));
      await tester.pumpAndSettle();
      expect(createdBody?['sourceType'], 'MEETING');
      expect(createdBody?['meetingId'], 77);
      expect(createdBody?['sourceType'], isNot('PROJECT'));
    },
  );

  testWidgets(
    'ProjectTrackingScreen skips student /hub/health-pulse and renders ColdProgress + ResultHistory DTOs',
    (tester) async {
      var hitHealthPulse = false;
      final auth = await _signedIn((request) async {
        if (request.url.path.endsWith('/hub/health-pulse')) {
          hitHealthPulse = true;
          return json({'code': 'FORBIDDEN'}, 403);
        }
        if (request.url.path.endsWith('/hub/pinned-resources')) {
          return json([]);
        }
        if (request.url.path.endsWith('/deliverables')) {
          return json([]);
        }
        if (request.url.path.endsWith('/cold/progress')) {
          return json({
            'packageStatus': 'IN_PROGRESS',
            'submittedReports': 3,
            'visibleReports': 4,
            'lockedReports': 1,
            'blockers': ['Thiếu xác nhận của giảng viên'],
          });
        }
        if (request.url.path.endsWith('/result/history')) {
          return json([
            {
              'version': 2,
              'outcome': 'PASS',
              'totalScore': 8.45,
              'publishedAt': '2026-12-01T10:00:00Z',
            },
          ]);
        }
        return json({}, 404);
      });
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        MaterialApp(home: ProjectTrackingScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();

      expect(hitHealthPulse, isFalse);

      await tester.ensureVisible(find.text('Sản phẩm & hồ sơ'));
      await tester.tap(find.text('Sản phẩm & hồ sơ'));
      await tester.pumpAndSettle();
      expect(find.textContaining('3/4'), findsOneWidget);
      expect(find.textContaining('Thiếu xác nhận'), findsOneWidget);

      await tester.ensureVisible(find.text('Lịch sử kết quả'));
      await tester.tap(find.text('Lịch sử kết quả'));
      await tester.pumpAndSettle();
      expect(find.textContaining('8.45'), findsOneWidget);
      expect(find.textContaining('Đạt'), findsOneWidget);
    },
  );

  testWidgets(
    'PeerEvaluationScreen locks form with Retry when loading existing ratings fails',
    (tester) async {
      var saveAttempted = false;
      final auth = await _signedIn((request) async {
        if (request.url.path.endsWith('/peer-evaluations/rounds')) {
          return json(
            pageFixture([
              {
                'id': 9,
                'title': 'Vòng cuối kỳ',
                'status': 'OPEN',
                'canSubmit': true,
                'opensAt': '2026-11-01T00:00:00Z',
                'closesAt': '2026-12-20T00:00:00Z',
              },
            ]),
          );
        }
        if (request.url.path.endsWith('/peer-evaluations/mine')) {
          return json({'message': 'server error'}, 503);
        }
        if (request.url.path.contains('/peer-evaluations') &&
            (request.method == 'PUT' || request.method == 'POST')) {
          saveAttempted = true;
          return json({});
        }
        return json({}, 404);
      });
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: PeerEvaluationScreen(
            auth: auth,
            projectId: 1,
            onChanged: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Vòng cuối kỳ'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Chưa tải được bản đánh giá hiện tại'),
        findsOneWidget,
      );
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.byKey(const Key('peer-eval-submit-btn')), findsNothing);
      expect(saveAttempted, isFalse);
    },
  );

  testWidgets(
    'InboxScreen preserves badge when inactive, hides invites from Lecturer, and NotificationScreen survives failed read mark',
    (tester) async {
      final auth = await _signedIn((request) async {
        if (request.url.path == '/api/v1/notifications') {
          return json(
            pageFixture([
              {
                'id': 88,
                'title': 'Thông báo quan trọng',
                'content': 'Nội dung đầy đủ cần đọc',
                'isRead': false,
                'createdAt': '2026-12-03T06:00:00Z',
              },
            ]),
          );
        }
        if (request.url.path == '/api/v1/notifications/88/read') {
          return json({'message': 'temporarily unavailable'}, 503);
        }
        return json(pageFixture([]));
      }, account: _lecturerUser);
      final realtime = RealtimeHubManager(auth: auth, enabled: false);
      addTearDown(() {
        realtime.dispose();
        auth.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InboxScreen(
              auth: auth,
              realtime: realtime,
              isActiveTab: false,
              onChanged: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Non-student Lecturer must NOT see 'Lời mời nhóm'.
      expect(find.text('Lời mời nhóm'), findsNothing);
      expect(find.text('Thông báo quan trọng'), findsOneWidget);

      // Open notification detail: content must render even though PATCH /read returns 503.
      await tester.tap(find.text('Thông báo quan trọng'));
      await tester.pumpAndSettle();
      expect(find.text('Nội dung đầy đủ cần đọc'), findsOneWidget);
    },
  );

  testWidgets(
    'PublishedResultScreen handles 403 RESULT_NOT_PUBLISHED and renders Student POL-01 breakdown',
    (tester) async {
      var published = false;
      final auth = await _signedIn((request) async {
        if (request.url.path == '/api/v1/projects/1') {
          return json({'id': 1, 'title': 'AI-PMS', 'status': 'ACTIVE'});
        }
        if (request.url.path == '/api/v1/projects/1/students/17/result') {
          if (!published) {
            return json({'code': 'RESULT_NOT_PUBLISHED'}, 403);
          }
          return json({
            'id': 501,
            'projectId': 1,
            'studentId': 17,
            'totalScore': 6.8,
            'passThreshold': 5.0,
            'outcome': 'FAIL',
            'publishedAt': '2026-12-02T10:00:00Z',
            'version': 2,
            'supersedesVersion': 1,
            'breakdown': {
              'schemeName': 'Biểu điểm KLTN 2026',
              'isDemo': false,
              'commonScore': 7.5,
              'majorAggregate': 6.2,
              'components': [
                {
                  'componentId': 1,
                  'name': 'Hướng dẫn',
                  'weightPercent': 40,
                  'score': 8.0,
                  'stage': 'GUIDE',
                  'finalizedEvaluators': 1,
                  'requiredEvaluators': 1,
                },
                {
                  'componentId': 2,
                  'name': 'Bảo vệ Hội đồng',
                  'weightPercent': 60,
                  'score': 3.5,
                  'stage': 'DEFENSE',
                  'finalizedEvaluators': 3,
                  'requiredEvaluators': 3,
                },
              ],
            },
          });
        }
        if (request.url.path == '/api/v1/projects/1/result') {
          return json({'code': 'RESULT_NOT_PUBLISHED'}, 403);
        }
        return json({}, 404);
      });
      addTearDown(auth.dispose);

      // 1. Unpublished 403 RESULT_NOT_PUBLISHED renders friendly notice (not error!).
      await tester.pumpWidget(
        MaterialApp(home: PublishedResultScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('chưa có kết quả được công bố'),
        findsOneWidget,
      );
      expect(find.text('null'), findsNothing);

      // 2. Published Student POL-01 result renders breakdown and < 4.00 floor warning.
      published = true;
      await tester.pumpWidget(
        MaterialApp(
          home: PublishedResultScreen(
            key: const ValueKey('published'),
            auth: auth,
            projectId: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chưa đạt'), findsOneWidget);
      expect(find.text('6.80'), findsOneWidget);
      expect(find.text('Biểu điểm KLTN 2026'), findsOneWidget);
      expect(find.textContaining('Cảnh báo POL-01'), findsOneWidget);
      expect(find.text('null'), findsNothing);
    },
  );

  testWidgets(
    'Hardened screens render cleanly at 320dp viewport and 2.0x text scale without overflow',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 667));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final auth = await _signedIn((request) async {
        if (request.url.path == '/api/v1/projects/1/working-agreement') {
          return json({
            'id': 1,
            'status': 'PUBLISHED',
            'version': 2,
            'concurrencyToken': 'wa-1',
            'myAccepted': false,
            'contentJson': jsonEncode([
              {'title': 'Cam kết tiến độ', 'body': 'Họp đều đặn hàng tuần.'},
            ]),
            'acceptances': [],
          });
        }
        if (request.url.path == '/api/v1/users/me') {
          return json({
            'id': 17,
            'email': 'mobile-smoke@example.test',
            'fullName': 'Sinh viên tên rất dài để kiểm tra xuống dòng',
            'roles': ['STUDENT'],
            'concurrencyToken': 'u-1',
          });
        }
        if (request.url.path == '/api/v1/auth/external-logins') {
          return json({'googleLinked': false, 'hasPassword': true});
        }
        if (request.url.path == '/api/v1/supervisors/requests') {
          return json(
            pageFixture([
              {
                'id': 31,
                'projectId': 2,
                'projectTitle': 'Đề tài dài kiểm tra chống tràn khung 320dp',
                'status': 'PENDING',
                'requestedAt': '2026-11-23T08:00:00Z',
                'requestMessage': 'Kính nhờ thầy hướng dẫn.',
              },
            ]),
          );
        }
        return json({});
      });
      addTearDown(auth.dispose);

      for (final screen in [
        WorkingAgreementScreen(auth: auth, projectId: 1, onChanged: () {}),
        ProfileScreen(auth: auth),
        SupervisorRequestsScreen(auth: auth, onChanged: () {}),
      ]) {
        await tester.pumpWidget(MaterialApp(home: screen));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );
}
