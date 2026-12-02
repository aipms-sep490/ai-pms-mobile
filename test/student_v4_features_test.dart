import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/auth/forgot_password_screen.dart';
import 'package:ai_pms_mobile/features/collaboration/project_channels_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/final_lock_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/gate_timeline_screen.dart';
import 'package:ai_pms_mobile/features/profile/academic_profile_sheet.dart';
import 'package:ai_pms_mobile/features/results/appeals_tracking_screen.dart';
import 'package:ai_pms_mobile/features/results/student_result_screen.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

void main() {
  testWidgets(
    'M-05: AcademicProfileCard locks VERIFIED profile, edits PENDING profile, and ForgotPassword works anonymously',
    (tester) async {
      var profileStatus = 'PENDING';
      Map<String, dynamic>? savedProfile;
      String? forgotEmail;

      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/forgot-password') {
            forgotEmail =
                (jsonDecode(request.body) as Map<String, dynamic>)['email']
                    as String?;
            return json({'message': 'accepted'}, 202);
          }
          if (request.url.path == '/api/v1/auth/login') {
            return json(loginFixture());
          }
          if (request.url.path == '/api/v1/auth/me') return json(user);
          if (request.url.path == '/api/v1/users/me/academic-profile') {
            if (request.method == 'PUT') {
              savedProfile = jsonDecode(request.body) as Map<String, dynamic>;
              profileStatus = 'VERIFIED';
              return json({'status': 'VERIFIED'});
            }
            return json({
              'userId': 17,
              'studentCode': 'SE180123',
              'departmentId': 1,
              'departmentName': 'CNTT',
              'majorId': 2,
              'majorName': 'Kỹ thuật phần mềm',
              'classCode': 'SE1801',
              'status': profileStatus,
            });
          }
          if (request.url.path == '/api/v1/departments/specializations') {
            return json([
              {
                'id': 5,
                'code': 'AI',
                'name': 'Trí tuệ nhân tạo',
                'isActive': true,
              },
            ]);
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      addTearDown(auth.dispose);
      addTearDown(api.close);

      // Anonymous forgot password
      await tester.pumpWidget(
        MaterialApp(home: ForgotPasswordScreen(auth: auth)),
      );
      await tester.enterText(
        find.byKey(const Key('forgot-email-field')),
        'sv@fpt.edu.vn',
      );
      await tester.tap(find.byKey(const Key('forgot-submit-btn')));
      await tester.pumpAndSettle();
      expect(forgotEmail, 'sv@fpt.edu.vn');
      expect(find.textContaining('Nếu email tồn tại'), findsOneWidget);

      // Authenticated academic profile edit -> transitions to VERIFIED locked
      await auth.signIn('student@example.test', 'secret');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(children: [AcademicProfileCard(auth: auth)]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('edit-academic-profile-btn')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('edit-academic-profile-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('academic-class-code-field')),
        'SE1802',
      );
      await tester.tap(find.byKey(const Key('save-academic-profile-btn')));
      await tester.pumpAndSettle();

      expect(savedProfile?['classCode'], 'SE1802');
      expect(find.byKey(const Key('edit-academic-profile-btn')), findsNothing);
      expect(find.textContaining('khóa cố định'), findsOneWidget);
    },
  );

  testWidgets(
    'M-06: TaskDetailScreen enforces reopen reason from DONE, shows 5-axis badges, and supports 1-tap self-assign',
    (tester) async {
      List<dynamic>? assignedIds;
      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return json(loginFixture());
          }
          if (request.url.path == '/api/v1/auth/me') return json(user);
          if (request.url.path == '/api/v1/tasks/12') {
            return json({
              ...taskFixture(status: 'DONE'),
              'assignees': [
                {'userId': 99, 'userFullName': 'Bạn khác'},
              ],
              'taskCode': 'SE-101',
              'storyPoints': 5,
              'isCoreGateTask': true,
              'taskCategory': 'FEATURE',
              'handoffFlag': 'WAITING_FOR_MKT',
              'handoffFlaggedAt': DateTime.now()
                  .toUtc()
                  .subtract(const Duration(hours: 60))
                  .toIso8601String(),
            });
          }
          if (request.url.path == '/api/v1/tasks/12/execution-actions') {
            return json({
              ...capabilityFixture(status: 'DONE'),
              'actions': [
                {'code': 'change_task_status', 'allowed': true, 'reasons': []},
                {'code': 'update_task', 'allowed': true, 'reasons': []},
                {'code': 'assign_task', 'allowed': true, 'reasons': []},
              ],
            });
          }
          if (request.url.path == '/api/v1/tasks/12/history') return json([]);
          if (request.url.path == '/api/v1/tasks/12/criteria') return json([]);
          if (request.url.path == '/api/v1/tasks/12/comments') return json([]);
          if (request.url.path == '/api/v1/tasks/12/evidences') return json([]);
          if (request.url.path == '/api/v1/tasks/12/assignees' &&
              request.method == 'POST') {
            assignedIds = jsonDecode(request.body) as List<dynamic>;
            return json(taskFixture());
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      addTearDown(auth.dispose);
      addTearDown(api.close);
      await auth.signIn('student@example.test', 'secret');

      await tester.pumpWidget(
        MaterialApp(
          home: TaskDetailScreen(auth: auth, id: 12, onChanged: () {}),
        ),
      );
      await tester.pumpAndSettle();

      // 5-axis badges + >48h handoff warning visible
      expect(find.text('SE-101'), findsOneWidget);
      expect(find.text('5 SP'), findsOneWidget);
      expect(find.text('Cốt lõi Gate'), findsOneWidget);
      expect(find.textContaining('trên 48 giờ'), findsOneWidget);

      // Reopening DONE -> IN_PROGRESS requires a reason
      await tester.tap(find.text('Đổi trạng thái'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đang thực hiện').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cập nhật'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Cần nhập lý do khi mở lại hoặc hủy công việc đã hoàn thành.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();

      // Self-assign is hidden on DONE (BE TASK_ASSIGNEES_LOCKED guard)
      expect(find.byKey(const Key('task-self-assign-btn')), findsNothing);
      expect(assignedIds, isNull);
    },
  );

  testWidgets(
    'M-07: ProjectChannelsScreen clears buffer on 403 SCOPE_ACCESS_DENIED and supports Chat-to-Decision',
    (tester) async {
      var decisionCalls = 0;
      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return json(loginFixture());
          }
          if (request.url.path == '/api/v1/auth/me') return json(user);
          if (request.url.path == '/api/v1/projects/1/hub/channels/GENERAL') {
            return json({
              'conversationId': '100',
              'projectId': 1,
              'channelScope': 'GENERAL',
              'messages': [
                {
                  'id': '9001',
                  'senderId': 17,
                  'body': 'Chốt kiến trúc API V4',
                  'createdAt': '2026-12-01T10:00:00Z',
                },
              ],
            });
          }
          if (request.url.path == '/api/v1/projects/1/hub/channels/MKT') {
            return json({'code': 'SCOPE_ACCESS_DENIED'}, 403);
          }
          if (request.url.path ==
              '/api/v1/projects/1/hub/chat/messages/9001/to-decision') {
            decisionCalls++;
            return json({'decisionId': 5, 'alreadyExisted': decisionCalls > 1});
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      addTearDown(auth.dispose);
      addTearDown(api.close);
      await auth.signIn('student@example.test', 'secret');

      await tester.pumpWidget(
        MaterialApp(home: ProjectChannelsScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chốt kiến trúc API V4'), findsOneWidget);

      // Chat-to-Decision
      await tester.tap(find.text('Chốt kiến trúc API V4'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thành Quyết định họp'));
      await tester.pumpAndSettle();
      expect(decisionCalls, 1);

      // Switch to forbidden MKT channel -> previous GENERAL message cleared immediately!
      await tester.tap(find.byKey(const Key('channel/MKT')));
      await tester.pumpAndSettle();
      expect(find.text('Chốt kiến trúc API V4'), findsNothing);
      expect(find.textContaining('phạm vi chuyên ngành'), findsWidgets);
    },
  );

  testWidgets(
    'M-08, M-09 & M-10: Gate timeline, POL-01 unpublished/published + floor <4.00, Appeal withdraw, and Final Lock blockers',
    (tester) async {
      var published = false;
      var withdrawCalls = 0;
      var requestLockCalls = 0;

      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          final p = request.url.path;
          if (p == '/api/v1/auth/login') return json(loginFixture());
          if (p == '/api/v1/auth/me') return json(user);
          if (p == '/api/v1/students/me/review-gates/timeline') {
            return json({
              'projectId': '1',
              'gates': [
                {
                  'gateInstanceId': '10',
                  'gateCode': 'G1',
                  'gateName': 'Cổng Khởi tạo',
                  'status': 'PASSED',
                  'isRequired': true,
                },
              ],
            });
          }
          if (p == '/api/v1/projects/1/students/17/result') {
            if (!published) {
              return json({'code': 'RESULT_NOT_PUBLISHED'}, 403);
            }
            return json({
              'outcome': 'FAIL',
              'finalScore': 6.2,
              'passThreshold': 5.0,
              'processScore': 8.0,
              'coldScore': 3.5,
              'defenseScore': 6.8,
              'version': 2,
              'publishedAt': '2026-12-01T12:00:00Z',
            });
          }
          if (p == '/api/v1/projects/1/students/17/result/history') {
            return json(pageFixture([]));
          }
          if (p == '/api/v1/projects/1/result/appeal-windows') {
            return json(pageFixture([]));
          }
          if (p == '/api/v1/projects/1/result/correction-requests') {
            return json(
              pageFixture([
                {
                  'id': 31,
                  'category': 'COLD_SCORE',
                  'status': withdrawCalls > 0 ? 'WITHDRAWN' : 'PENDING',
                  'reason': 'Đề nghị phúc khảo điểm Cold',
                  'concurrencyToken': 'tok-31',
                  'createdAt': '2026-12-01T13:00:00Z',
                },
              ]),
            );
          }
          if (p ==
              '/api/v1/projects/1/result/correction-requests/31/withdraw') {
            withdrawCalls++;
            return json({'status': 'WITHDRAWN'});
          }
          if (p == '/api/v1/projects/1/final-submission/lock-status') {
            return json({
              'status': 'OPEN',
              'draftItems': [],
              'blockers': [],
              'draftConcurrencyToken': 'lock-tok-1',
            });
          }
          if (p == '/api/v1/projects/1/final-submission/checklist') {
            return json({'items': [], 'canRequestLock': true});
          }
          if (p == '/api/v1/projects/1/final-submission/request-lock') {
            requestLockCalls++;
            return json({
              'code': 'GATE_3_NOT_PASSED',
              'blockingRequirements': [
                {'code': 'GATE_3_NOT_PASSED', 'message': 'Cần đạt Gate 3'},
              ],
            }, 409);
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      addTearDown(auth.dispose);
      addTearDown(api.close);
      await auth.signIn('student@example.test', 'secret');

      // M-08 Gate Timeline with string IDs
      await tester.pumpWidget(
        MaterialApp(home: GateTimelineScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      expect(find.text('G1 · Cổng Khởi tạo'), findsOneWidget);

      // M-09 Unpublished 403 -> zero scores leaked
      await tester.pumpWidget(
        MaterialApp(home: StudentResultScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chưa công bố kết quả chính thức'), findsOneWidget);
      expect(find.text('3.50'), findsNothing);

      // M-09 Published with Cold < 4.00 red floor warning
      published = true;
      await tester.pumpWidget(
        MaterialApp(
          home: StudentResultScreen(
            key: const ValueKey('pub'),
            auth: auth,
            projectId: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dưới điểm liệt 4.00'), findsOneWidget);
      expect(find.text('3.50'), findsOneWidget);

      // M-09 Withdraw PENDING appeal
      await tester.pumpWidget(
        MaterialApp(home: AppealsTrackingScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('withdraw-appeal-31')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
      await tester.pumpAndSettle();
      expect(withdrawCalls, 1);

      // M-10 Final Lock request rejected with GATE_3_NOT_PASSED blocker
      await tester.pumpWidget(
        MaterialApp(home: FinalLockScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('student-request-lock-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('impact-diff-confirm-btn')));
      await tester.pumpAndSettle();
      expect(requestLockCalls, 1);
      expect(find.textContaining('Gate 3'), findsWidgets);
    },
  );
}
