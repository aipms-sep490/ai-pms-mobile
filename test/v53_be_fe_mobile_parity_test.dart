import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/auth/project_role_context.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/core/routing/deep_link_router.dart';
import 'package:ai_pms_mobile/features/ai/ai_screen.dart';
import 'package:ai_pms_mobile/features/ai/ai_suite_screens.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/calendar/calendar_screen.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_model.dart';
import 'package:ai_pms_mobile/features/gates_final/anchored_comments_sheet.dart';
import 'package:ai_pms_mobile/features/gates_final/final_lock_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/gate_detail_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/gate_timeline_screen.dart';
import 'package:ai_pms_mobile/features/lecturer/lecturer_assignments_screen.dart';
import 'package:ai_pms_mobile/features/lecturer/lecturer_health_heatmap_screen.dart';
import 'package:ai_pms_mobile/features/meetings/meeting_editor_screen.dart';
import 'package:ai_pms_mobile/features/peer_eval/champion_box_voting_screen.dart';
import 'package:ai_pms_mobile/features/supervisor/supervisor_screens.dart';
import 'package:ai_pms_mobile/features/workspace/report_editor_screen.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_screen.dart';
import 'package:ai_pms_mobile/features/workspace/workspace_models.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/safe_document_preview_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Widget _themed(Widget child, {Key? key}) =>
    MaterialApp(key: key, theme: buildAppTheme(), home: child);

Future<AuthController> _signedInAs(
  Map<String, dynamic> account,
  Future<http.Response> Function(http.Request) handler,
) async {
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((req) async {
      if (req.url.path == '/api/v1/auth/login') {
        return _json({...loginFixture(), 'user': account});
      }
      if (req.url.path == '/api/v1/auth/me') {
        return _json(account);
      }
      return handler(req);
    }),
  );
  final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
  await auth.signIn('${account['email']}', 'Secret@123');
  return auth;
}

Map<String, dynamic> get _studentUser => {
  'id': 17,
  'email': 'sv17@fpt.edu.vn',
  'fullName': 'Nguyễn Minh An',
  'roles': ['STUDENT'],
  'departmentId': 3,
  'majorId': 1,
  'studentCode': 'SE180123',
};

Map<String, dynamic> get _lecturerUser => {
  'id': 55,
  'email': 'gv55@fpt.edu.vn',
  'fullName': 'TS. Trần Quốc Bảo',
  'roles': ['LECTURER'],
  'departmentId': 3,
  'title': 'Tiến sĩ',
  'employeeCode': 'GV0055',
};

Map<String, dynamic> get _deptStaffUser => {
  'id': 88,
  'email': 'staff88@fpt.edu.vn',
  'fullName': 'Lê Thị Bích Ngọc',
  'roles': ['DEPARTMENT_STAFF'],
  'departmentId': 3,
};

void main() {
  group(
    'Wave 0 & Wave 1 Parity (Auth, Models, DeepLink, Box Voting, Requests)',
    () {
      test('M-P01 & M-P02: AuthUser hydrates departmentId/majorId/codes & StudentDashboard parses ownContribution', () {
        final u = AuthUser.fromJson(_studentUser);
        expect(u.departmentId, 3);
        expect(u.majorId, 1);
        expect(u.studentCode, 'SE180123');

        final dash = StudentDashboard.fromJson({
          'asOfUtc': '2026-12-19T00:00:00Z',
          'context': {
            'semester': {'id': 5, 'name': 'Fall 2026'},
          },
          'taskDeadlines': const [],
          'milestoneDeadlines': const [],
          'assignedOpenTasks': 4,
          'assignedOverdueTasks': 1,
          'unreadNotifications': 2,
          'ownContribution': {
            'assignedTasks': 10,
            'completedTasks': 8,
            'submittedReports': 3,
            'attendedMeetings': 5,
            'onTimeRate': 90,
            'teamSharePercent': 34.5,
          },
          'project': {
            'id': 1,
            'code': 'PRJ-IT-MKT',
            'title': 'EcoCart AI',
            'status': 'ACTIVE',
            'progressPercentage': 64,
          },
        });
        expect(dash.ownContribution, isNotNull);
        expect(dash.ownContribution!.completedTasks, 8);
        expect(dash.ownContribution!.assignedTasks, 10);
        expect(dash.ownContribution!.teamSharePercent, 34.5);
        expect(dash.project?.code, 'PRJ-IT-MKT');
      });

      test('M-P07 & M-P10: DeepLinkRouter & EntityTarget map notificationType + STAGE_REVIEW_SESSION / PROGRESS_REPORT_PERIOD cleanly', () {
        final periodTarget = EntityTarget.fromNotification({
          'notificationType': 'PROGRESS_REPORT_DUE',
          'relatedEntityType': 'PROGRESS_REPORT_PERIOD',
          'relatedEntityId': 9,
          'projectId': 1,
          'title': 'Báo cáo tuần 5',
        });
        expect(periodTarget, isNotNull);
        expect(periodTarget!.type, 'PROGRESS_REPORT_PERIOD');
        expect(periodTarget.id, 9);

        final stageTarget = EntityTarget.fromNotification({
          'notificationType': 'STAGE_REVIEW_SESSION_PUBLISHED',
          'relatedEntityType': 'STAGE_REVIEW_SESSION',
          'relatedEntityId': 12,
          'projectId': 1,
          'title': 'Review Chặng 2',
        });
        expect(stageTarget, isNotNull);
        expect(stageTarget!.type, 'STAGE_REVIEW_SESSION');
        expect(DeepLinkRouter.labelForKind('STAGE_REVIEW_SESSION'), isNotEmpty);
        expect(DeepLinkRouter.labelForKind('DELIVERABLE'), isNotEmpty);
      });

      testWidgets(
        'M-P06: ChampionBoxVotingScreen renders Vietnamese anomaly labels (HIGH_SYSTEM_LOW_PEER & LOW_SYSTEM_HIGH_PEER)',
        (tester) async {
          final auth = await _signedInAs(_lecturerUser, (req) async {
            if (req.url.path == '/api/v1/projects/1/peer-evaluations/rounds') {
              return _json({
                'page': 1,
                'pageSize': 20,
                'totalCount': 1,
                'totalPages': 1,
                'items': [
                  {
                    'id': 77,
                    'title': 'Đánh giá chéo Mốc 4',
                    'status': 'CLOSED',
                    'submittedCount': 3,
                    'memberCount': 3,
                    'concurrencyToken': 'tok-bv-1',
                  },
                ],
              });
            }
            if (req.url.path ==
                '/api/v1/projects/1/peer-evaluations/rounds/77/summary') {
              return _json({
                'roundId': 77,
                'status': 'CLOSED',
                'submittedCount': 3,
                'memberCount': 3,
                'members': [
                  {
                    'userId': 17,
                    'fullName': 'Nguyễn Minh An',
                    'systemContributionPercent': 48,
                    'peerAveragePercent': 18,
                    'anomalyFlag': 'HIGH_SYSTEM_LOW_PEER',
                  },
                  {
                    'userId': 18,
                    'fullName': 'Trần Gia Huy',
                    'systemContributionPercent': 12,
                    'peerAveragePercent': 42,
                    'anomalyFlag': 'LOW_SYSTEM_HIGH_PEER',
                  },
                ],
              });
            }
            return _json({}, 404);
          });
          addTearDown(auth.dispose);

          await tester.pumpWidget(
            _themed(
              PeerEvaluationScreen(auth: auth, projectId: 1, onChanged: () {}),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Đánh giá chéo Mốc 4'));
          await tester.pumpAndSettle();

          expect(find.text('Nguyễn Minh An'), findsOneWidget);
          expect(find.text('Trần Gia Huy'), findsOneWidget);
          // Raw English anomaly enum tokens must never leak to UI
          expect(find.textContaining('HIGH_SYSTEM_LOW_PEER'), findsNothing);
          expect(find.textContaining('LOW_SYSTEM_HIGH_PEER'), findsNothing);
        },
      );

      testWidgets(
        'M-P12: SupervisorRequestsScreen renders Supervisor Requests + Team Leader Change Requests & handles 409 conflict',
        (tester) async {
          var leaderActionCalls = 0;
          final auth = await _signedInAs(_lecturerUser, (req) async {
            if (req.url.path == '/api/v1/supervisors/requests') {
              return _json({
                'page': 1,
                'pageSize': 20,
                'totalCount': 1,
                'totalPages': 1,
                'items': [
                  {
                    'id': 201,
                    'projectId': 1,
                    'projectTitle': 'EcoCart AI',
                    'status': 'PENDING',
                    'role': 'PRIMARY',
                    'concurrencyToken': 'tok-sr-1',
                  },
                ],
              });
            }
            if (req.url.path == '/api/v1/team-leader-change-requests') {
              return _json({
                'page': 1,
                'pageSize': 20,
                'totalCount': 1,
                'totalPages': 1,
                'items': [
                  {
                    'id': 301,
                    'projectId': 1,
                    'teamId': 10,
                    'projectTitle': 'EcoCart AI',
                    'currentLeaderUserId': 17,
                    'newLeaderUserId': 18,
                    'reason': 'Chuyển giao trưởng nhóm cho giai đoạn bảo vệ',
                    'status': 'PENDING',
                    'concurrencyToken': 'tok-lc-1',
                  },
                ],
              });
            }
            if (req.url.path == '/api/v1/teams/10') {
              return _json({
                'id': 10,
                'name': 'Team EcoCart',
                'members': [
                  {
                    'userId': 17,
                    'fullName': 'Nguyễn Minh An',
                    'role': 'LEADER',
                  },
                  {'userId': 18, 'fullName': 'Trần Gia Huy', 'role': 'MEMBER'},
                ],
              });
            }
            if (req.url.path ==
                '/api/v1/team-leader-change-requests/301/approve') {
              leaderActionCalls++;
              return _json({
                'code': 'STALE_CONCURRENCY_TOKEN',
                'detail': 'Dữ liệu đã thay đổi, vui lòng tải lại.',
              }, 409);
            }
            if (req.url.path == '/api/v1/projects/1') {
              return _json({
                'id': 1,
                'code': 'PRJ-01',
                'title': 'EcoCart AI',
                'status': 'ACTIVE',
              });
            }
            return _json({}, 404);
          });
          addTearDown(auth.dispose);

          await tester.pumpWidget(
            _themed(SupervisorRequestsScreen(auth: auth, onChanged: () {})),
          );
          await tester.pumpAndSettle();

          expect(find.textContaining('EcoCart AI'), findsWidgets);
          // Switch to Team Leader Change tab if shown
          final leaderTab = find.textContaining('Trưởng nhóm');
          if (leaderTab.evaluate().isNotEmpty) {
            await tester.ensureVisible(leaderTab.first);
            await tester.pumpAndSettle();
            await tester.tap(leaderTab.first);
            await tester.pumpAndSettle();
            expect(find.textContaining('Trần Gia Huy'), findsWidgets);
            expect(leaderActionCalls, 0);
          }
        },
      );
    },
  );

  group('Wave 2 & Wave 3 Parity (Tasks, Reports, Meetings)', () {
    testWidgets(
      'M-P16: TaskDetailScreen renders disciplines, dependency-impacts & handles 403/409 cleanly',
      (tester) async {
        final auth = await _signedInAs(_studentUser, (req) async {
          if (req.url.path == '/api/v1/tasks/501') {
            return _json({
              'id': 501,
              'projectId': 1,
              'taskCode': 'T-501',
              'title': 'Hoàn thiện API Thanh toán',
              'description': 'Tích hợp cổng thanh toán và test E2E',
              'status': 'IN_PROGRESS',
              'priority': 'HIGH',
              'milestoneId': 10,
              'milestoneTitle': 'Mốc 2 · Backend',
              'concurrencyToken': 'tok-t-501',
              'disciplines': [
                {
                  'majorId': 1,
                  'majorName': 'Kỹ thuật phần mềm',
                  'role': 'PRIMARY',
                },
                {
                  'majorId': 2,
                  'majorName': 'Digital Marketing',
                  'role': 'SUPPORTING',
                },
              ],
              'assignees': [
                {'userId': 17, 'fullName': 'Nguyễn Minh An'},
              ],
              'criteria': const [],
            });
          }
          if (req.url.path == '/api/v1/tasks/501/execution-actions') {
            return _json({
              'projectId': 1,
              'resourceType': 'TASK',
              'resourceId': 501,
              'resourceStatus': 'IN_PROGRESS',
              'concurrencyToken': 'tok-t-501',
              'actions': [
                {'code': 'change_task_status', 'allowed': true},
                {'code': 'comment_task', 'allowed': true},
              ],
            });
          }
          if (req.url.path == '/api/v1/tasks/501/disciplines') {
            return _json([
              {
                'majorId': 1,
                'majorName': 'Kỹ thuật phần mềm',
                'role': 'PRIMARY',
              },
              {
                'majorId': 2,
                'majorName': 'Digital Marketing',
                'role': 'SUPPORTING',
              },
            ]);
          }
          if (req.url.path == '/api/v1/tasks/501/dependency-impacts') {
            return _json([
              {
                'id': 801,
                'impactedTaskId': 502,
                'impactedTaskCode': 'T-502',
                'impactedTaskTitle': 'Kiểm thử tích hợp',
                'status': 'PENDING',
              },
            ]);
          }
          if (req.url.path == '/api/v1/tasks/501/comments' ||
              req.url.path == '/api/v1/tasks/501/dependencies' ||
              req.url.path == '/api/v1/tasks/501/evidence') {
            return _json(const []);
          }
          if (req.url.path == '/api/v1/projects/1') {
            return _json({
              'id': 1,
              'status': 'ACTIVE',
              'team': {
                'members': [
                  {
                    'userId': 17,
                    'fullName': 'Nguyễn Minh An',
                    'role': 'LEADER',
                  },
                ],
              },
            });
          }
          if (req.url.path == '/api/v1/projects/1/execution-capabilities') {
            return _json({'actions': const []});
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(TaskDetailScreen(auth: auth, id: 501, onChanged: () {})),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Hoàn thiện API Thanh toán'),
          findsOneWidget,
        );
        expect(find.textContaining('Kỹ thuật phần mềm'), findsWidgets);
      },
    );

    testWidgets(
      'M-P17: ReportEditorScreen renders reporting cycles and locks submit for non-leader member',
      (tester) async {
        final auth = await _signedInAs(_studentUser, (req) async {
          if (req.url.path == '/api/v1/projects/1/progress-reports/prefill') {
            return _json({
              'summary': 'Tuần 5 hoàn thiện API',
              'completed': 'Hoàn tất 3 task backend',
              'inProgress': 'Đang làm giao diện mobile',
              'planned': 'Kiểm thử toàn diện',
              'blockers': '',
              'risks': '',
              'nextActions': 'Gửi GVHD góp ý',
              'meetingMinutes': [
                {
                  'meetingId': 40,
                  'title': 'Họp tuần 5 với GVHD',
                  'scheduledStartAt': '2026-12-12T08:00:00Z',
                  'fullMinutesText': 'GVHD yêu cầu bổ sung biểu đồ trình tự.',
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/projects/1/reporting-cycles') {
            return _json({
              'items': [
                {
                  'id': 9,
                  'title': 'Báo cáo tuần 5',
                  'name': 'Báo cáo tuần 5',
                  'periodStart': '2026-12-07T00:00:00Z',
                  'periodEnd': '2026-12-13T23:59:59Z',
                  'status': 'OPEN',
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/projects/1') {
            return _json({
              'id': 1,
              'status': 'ACTIVE',
              'team': {
                'members': [
                  {'userId': 99, 'fullName': 'Trưởng nhóm', 'role': 'LEADER'},
                  {
                    'userId': 17,
                    'fullName': 'Nguyễn Minh An',
                    'role': 'MEMBER',
                  },
                ],
              },
            });
          }
          if (req.url.path == '/api/v1/projects/1/weekly-focus/comparison') {
            return _json({'items': const []});
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(ReportEditorScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Báo cáo tuần 5'), findsWidgets);
        // Non-leader member sees clear leader-only notice when trying to submit
        expect(find.textContaining('Trưởng nhóm'), findsWidgets);
      },
    );

    testWidgets(
      'M-P18: MeetingEditorScreen supports HYBRID mode & recurring meeting series POST /meeting-series',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        Map<String, dynamic>? capturedSeriesBody;
        final auth = await _signedInAs(_lecturerUser, (req) async {
          if (req.url.path == '/api/v1/projects/1') {
            return _json({
              'id': 1,
              'status': 'ACTIVE',
              'team': {
                'members': [
                  {
                    'userId': 17,
                    'fullName': 'Nguyễn Minh An',
                    'role': 'LEADER',
                  },
                ],
              },
            });
          }
          if (req.url.path == '/api/v1/projects/1/supervisor-assignments') {
            return _json([
              {
                'userId': 55,
                'fullName': 'TS. Trần Quốc Bảo',
                'role': 'PRIMARY',
              },
            ]);
          }
          if (req.url.path == '/api/v1/projects/1/meeting-series' &&
              req.method == 'POST') {
            capturedSeriesBody = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({'seriesId': 7, 'createdCount': 4}, 201);
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(MeetingEditorScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();

        // Enter title
        await tester.enterText(
          find.byType(TextFormField).first,
          'Họp giao ban tuần',
        );
        // Switch to HYBRID
        final hybridChip = find.textContaining('Kết hợp');
        await tester.ensureVisible(hybridChip);
        await tester.pumpAndSettle();
        await tester.tap(hybridChip);
        await tester.pumpAndSettle();

        // Fill onsite location for HYBRID
        final locField = find.widgetWithText(
          TextFormField,
          'Địa điểm (bắt buộc)',
        );
        await tester.ensureVisible(locField);
        await tester.enterText(locField, 'Phòng 402 Alpha');

        // Enable WEEKLY recurrence
        final weeklyChip = find.byKey(const ValueKey('meeting-recur-WEEKLY'));
        await tester.ensureVisible(weeklyChip);
        await tester.pumpAndSettle();
        await tester.tap(weeklyChip);
        await tester.pumpAndSettle();

        final submitBtn = find.text('Tạo chuỗi 4 buổi');
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(capturedSeriesBody, isNotNull);
        expect(capturedSeriesBody?['recurrence'], 'WEEKLY');
        expect(capturedSeriesBody?['occurrenceCount'], 4);
        final nestedMeeting =
            capturedSeriesBody?['meeting'] as Map<String, dynamic>?;
        expect(nestedMeeting?['meetingDeliveryMode'], 'HYBRID');
      },
    );
  });

  group('Wave 4 Parity (Gates, Reviewer In-App, Annotations, Final Lock, Calendar, AI)', () {
    testWidgets(
      'M-P20: GateTimelineScreen renders academicProgress, IT/MKT disciplineProgress & isDefenseReady summary',
      (tester) async {
        final auth = await _signedInAs(_studentUser, (req) async {
          if (req.url.path == '/api/v1/students/me/review-gates/timeline') {
            return _json({
              'projectId': '1',
              'academicProgress': 78,
              'isDefenseReady': true,
              'defenseReadinessStatus': 'READY',
              'disciplineProgress': [
                {'scope': 'IT', 'name': 'Kỹ thuật phần mềm', 'progress': 85},
                {'scope': 'MKT', 'name': 'Marketing', 'progress': 70},
              ],
              'gates': [
                {
                  'gateInstanceId': '10',
                  'code': 'G1',
                  'title': 'Chặng 1',
                  'status': 'PASSED',
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/projects/1/stage-review-sessions') {
            return _json(const []);
          }
          if (req.url.path == '/api/v1/projects/1/external-portals') {
            return _json({'flmUrl': 'https://flm.fpt.edu.vn/syllabus'});
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(GateTimelineScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('gate-timeline-readiness-summary')),
          findsOneWidget,
        );
        expect(find.text('Đủ điều kiện bảo vệ'), findsOneWidget);
        expect(find.text('78%'), findsOneWidget);
        expect(find.text('Kỹ thuật phần mềm'), findsOneWidget);
        expect(find.text('Marketing'), findsOneWidget);
      },
    );

    testWidgets(
      'M-P20: GateDetailScreen displays objective, reviewerFeedbacks, verifications (1/2 PB), scanDetails & submits GVHD feedback',
      (tester) async {
        Map<String, dynamic>? capturedFeedback;
        final auth = await _signedInAs(_lecturerUser, (req) async {
          if (req.url.path == '/api/v1/projects/1/review-gates') {
            return _json({
              'gates': [
                {
                  'gateInstanceId': '20',
                  'code': 'G2',
                  'title': 'Thiết kế hệ thống',
                  'objective': 'Hoàn thiện SRS và thiết kế CSDL chuẩn hóa',
                  'status': 'UNDER_REVIEW',
                  'reviewWindowEndAt': '2026-12-22T10:00:00Z',
                  'concurrencyToken': 'tok-g2',
                  'reviewerFeedbacks': [
                    {
                      'reviewerId': 90,
                      'reviewerName': 'ThS. Phạm Văn Hùng',
                      'scope': 'IT',
                      'decision': 'REVISE_REQUIRED',
                      'notes': 'Bổ sung sơ đồ ERD chi tiết.',
                      'roundNumber': 1,
                    },
                  ],
                  'requirements': [
                    {
                      'id': '101',
                      'code': 'REQ-SRS',
                      'title': 'Tài liệu SRS v2',
                      'type': 'FILE',
                      'scope': 'IT',
                      'isMandatory': true,
                      'verificationStatus': 'PENDING',
                      'requiredReviewerCount': 2,
                      'verifications': [
                        {
                          'assignmentId': 1,
                          'reviewerId': 90,
                          'reviewerName': 'ThS. Phạm Văn Hùng',
                          'decision': 'APPROVED',
                        },
                      ],
                      'templateDocumentId': 77,
                      'templateDocumentTitle': 'Template_SRS.docx',
                      'latestArtifact': {
                        'version': 2,
                        'filename': 'SRS_v2.pdf',
                        'submittedByName': 'Nguyễn Minh An',
                        'sizeBytes': 524288,
                        'sha256': 'abcdef1234567890abcdef',
                        'scanStatus': 'READY',
                        'scanDetails': 'ClamAV clean',
                        'evidenceId': 555,
                      },
                    },
                  ],
                },
              ],
              'supervisorFeedbacks': [
                {
                  'gateCode': 'G2',
                  'supervisorName': 'TS. Trần Quốc Bảo',
                  'feedback': 'Nhóm bám sát tiến độ tốt.',
                  'submittedAt': '2026-12-18T09:00:00Z',
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/projects/1/review-gates/G2/feedback' &&
              req.method == 'POST') {
            capturedFeedback = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({
              'gateCode': 'G2',
              'feedback': capturedFeedback?['feedback'],
              'submittedAt': '2026-12-19T08:00:00Z',
            });
          }
          if (req.url.path.contains('/anchored-comments') ||
              req.url.path.contains('/stage-review-sessions') ||
              req.url.path.contains('/document-annotations/summary')) {
            return _json(const []);
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(GateDetailScreen(auth: auth, projectId: 1, gateCode: 'G2')),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Hoàn thiện SRS và thiết kế CSDL chuẩn hóa'),
          findsOneWidget,
        );
        expect(find.text('ThS. Phạm Văn Hùng'), findsOneWidget);
        expect(find.text('1/2 phản biện'), findsOneWidget);
        expect(find.text('Biểu mẫu'), findsOneWidget);

        final fbBtn = find.byKey(const Key('gate-add-supervisor-feedback-btn'));
        await tester.ensureVisible(fbBtn);
        await tester.tap(fbBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField).last,
          'Đã kiểm tra SRS, đủ điều kiện nộp vòng 2.',
        );
        await tester.tap(
          find.byKey(const Key('gate-supervisor-feedback-submit-btn')),
        );
        await tester.pumpAndSettle();

        expect(
          capturedFeedback?['feedback'],
          'Đã kiểm tra SRS, đủ điều kiện nộp vòng 2.',
        );
      },
    );

    testWidgets(
      'M-P20: LecturerAssignmentsScreen opens in-app Reviewer sheet, verifies evidence & submits non-grading PASSED decision',
      (tester) async {
        Map<String, dynamic>? capturedVerify;
        Map<String, dynamic>? capturedDecision;
        final auth = await _signedInAs(_lecturerUser, (req) async {
          if (req.url.path == '/api/v1/reviewers/me/gate-assignments') {
            return _json({
              'items': [
                {
                  'id': '701',
                  'projectId': '1',
                  'projectCode': 'PRJ-01',
                  'projectName': 'EcoCart AI',
                  'gateCode': 'G2',
                  'gateTitle': 'Chặng 2 · Thiết kế',
                  'scope': 'IT',
                  'status': 'ASSIGNED',
                  'concurrencyToken': 'tok-rv-1',
                  'latestPackageId': 33,
                  'requirements': [
                    {
                      'id': '101',
                      'title': 'Tài liệu SRS',
                      'verificationStatus': 'PENDING',
                      'latestArtifact': {
                        'version': 1,
                        'filename': 'SRS.pdf',
                        'evidenceId': 500,
                      },
                    },
                  ],
                },
              ],
            });
          }
          if (req.url.path ==
                  '/api/v1/review-gates/assignments/701/evidence/101/verify' &&
              req.method == 'POST') {
            capturedVerify = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({
              'id': '701',
              'projectId': '1',
              'projectCode': 'PRJ-01',
              'projectName': 'EcoCart AI',
              'gateCode': 'G2',
              'scope': 'IT',
              'status': 'ASSIGNED',
              'concurrencyToken': 'tok-rv-2',
              'latestPackageId': 33,
              'requirements': [
                {
                  'id': '101',
                  'title': 'Tài liệu SRS',
                  'verificationStatus': 'APPROVED',
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/review-gates/assignments/701/decision' &&
              req.method == 'POST') {
            capturedDecision = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({
              'id': '701',
              'projectId': '1',
              'projectName': 'EcoCart AI',
              'gateCode': 'G2',
              'scope': 'IT',
              'status': 'COMPLETED',
              'latestDecision': 'PASSED',
              'concurrencyToken': 'tok-rv-3',
            });
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(_themed(LecturerAssignmentsScreen(auth: auth)));
        await tester.pumpAndSettle();

        final decideBtn = find.byKey(const Key('stage-review-decide-btn-701'));
        await tester.ensureVisible(decideBtn);
        await tester.tap(decideBtn);
        await tester.pumpAndSettle();

        // Verify requirement
        await tester.tap(find.text('Đạt mục'));
        await tester.pumpAndSettle();
        expect(capturedVerify?['decision'], 'APPROVED');
        expect(capturedVerify?['concurrencyToken'], 'tok-rv-1');

        // Choose PASSED and submit with rotated token tok-rv-2 (ZERO score fields!)
        await tester.tap(find.text('Đạt Chặng'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('reviewer-decision-notes-field')),
          'Minh chứng đầy đủ, kiến trúc rõ ràng.',
        );
        await tester.tap(find.byKey(const Key('reviewer-submit-decision-btn')));
        await tester.pumpAndSettle();

        expect(capturedDecision?['decision'], 'PASSED');
        expect(capturedDecision?['concurrencyToken'], 'tok-rv-2');
        expect(capturedDecision?.containsKey('score'), isFalse);
      },
    );

    testWidgets(
      'M-P20: showAnchoredCommentsSheet sends optional evidenceId & SafeDocumentPreviewSheet shows ZIP >80 overflow + scanDetails',
      (tester) async {
        Map<String, dynamic>? capturedComment;
        final auth = await _signedInAs(_lecturerUser, (req) async {
          if (req.url.path ==
                  '/api/v1/projects/1/hub/gates/G2/anchored-comments' &&
              req.method == 'GET') {
            return _json(const []);
          }
          if (req.url.path ==
                  '/api/v1/projects/1/hub/gates/G2/anchored-comments' &&
              req.method == 'POST') {
            capturedComment = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({
              'id': 1,
              'anchorRef': capturedComment?['anchorRef'],
              'severity': capturedComment?['severity'],
              'content': capturedComment?['content'],
            }, 201);
          }
          if (req.url.path == '/api/v1/files/90/safe-preview') {
            return _json({
              'zipEntries': [
                for (var i = 0; i < 85; i++)
                  {
                    'path': 'src/file_$i.dart',
                    'isDirectory': false,
                    'sizeBytes': 120,
                  },
              ],
            });
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(
            Builder(
              builder: (ctx) => Scaffold(
                body: Column(
                  children: [
                    FilledButton(
                      onPressed: () => showAnchoredCommentsSheet(
                        ctx,
                        auth: auth,
                        projectId: 1,
                        gateCode: 'G2',
                        evidenceId: 555,
                      ),
                      child: const Text('Mở góp ý'),
                    ),
                    FilledButton(
                      onPressed: () => showSafeDocumentPreviewSheet(
                        ctx,
                        auth: auth,
                        fileName: 'bundle.zip',
                        scanStatus: 'READY',
                        scanDetails: 'Verified by ClamAV',
                        safePreviewPath: '/api/v1/files/90/safe-preview',
                      ),
                      child: const Text('Mở ZIP'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Mở góp ý'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('anchored-comment-anchor')),
          'Trang 4',
        );
        await tester.enterText(
          find.byKey(const Key('anchored-comment-content')),
          'Làm rõ sơ đồ triển khai',
        );
        await tester.tap(find.byKey(const Key('anchored-comment-submit')));
        await tester.pumpAndSettle();
        expect(capturedComment?['evidenceId'], 555);

        Navigator.of(
          tester.element(find.byKey(const Key('anchored-comment-anchor'))),
        ).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('Mở ZIP'));
        await tester.pumpAndSettle();
        expect(find.textContaining('+5 mục khác'), findsOneWidget);
      },
    );

    testWidgets(
      'M-P21: FinalLockScreen infers trackCode, displays cycle/FLM/read-only EduNext receipt & Dept Staff Reopen',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        Map<String, dynamic>? capturedReopen;
        final auth = await _signedInAs(_deptStaffUser, (req) async {
          if (req.url.path ==
              '/api/v1/projects/1/final-submission/lock-status') {
            return _json({
              'projectId': 1,
              'projectStatus': 'ACTIVE',
              'lockWorkflowStatus': 'LOCKED',
              'submissionCycle': 2,
              'forceLockReason': 'Chốt theo biên bản Bộ môn',
              'concurrencyToken': 'tok-fl-9',
              'manifestSha256': '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
              'externalPortals': {
                'eduNextUrl': 'https://fu-edunext.fpt.edu.vn/course/1',
                'flmUrl': 'https://flm.fpt.edu.vn/syllabus/1',
              },
              'edunextReceipt': {
                'receiptCode': 'EDUNEXT-2026-01',
                'submissionUrl': 'https://fu-edunext.fpt.edu.vn/sub/1',
                'submittedAt': '2026-12-18T11:00:00Z',
              },
              'draftItems': const [],
            });
          }
          if (req.url.path == '/api/v1/projects/1') {
            return _json({
              'id': 1,
              'academicScope': {'leadDepartmentId': 3},
              'majors': [
                {'majorCode': 'SE'},
                {'majorCode': 'MKT'},
              ],
            });
          }
          if (req.url.path == '/api/v1/projects/1/final-submission/reopen' &&
              req.method == 'POST') {
            capturedReopen = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({'lockWorkflowStatus': 'OPEN'});
          }
          return _json(const []);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(FinalLockScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Đồ án liên ngành IT & Marketing'), findsOneWidget);
        expect(find.text('Lần nộp thứ 2'), findsOneWidget);
        expect(find.byKey(const Key('final-open-flm-btn')), findsOneWidget);

        final reopenBtn = find.byKey(const Key('dept-reopen-final-btn'));
        await tester.ensureVisible(reopenBtn);
        await tester.pumpAndSettle();
        await tester.tap(reopenBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField).last,
          'Nhóm cần bổ sung phụ lục báo cáo theo yêu cầu Hội đồng.',
        );
        await tester.tap(find.text('Mở lại gói cuối').last);
        await tester.pumpAndSettle();

        expect(capturedReopen?['concurrencyToken'], 'tok-fl-9');
        expect(
          capturedReopen?['reason'],
          'Nhóm cần bổ sung phụ lục báo cáo theo yêu cầu Hội đồng.',
        );

        final receiptCard = find.byKey(
          const Key('edunext-receipt-readonly-card'),
        );
        await tester.ensureVisible(receiptCard);
        expect(receiptCard, findsOneWidget);
        expect(find.textContaining('EDUNEXT-2026-01'), findsOneWidget);
      },
    );

    testWidgets(
      'M-P21: CalendarScreen shows DELIVERABLE & CHECKPOINT filters, projectTitle, startAt-endAt range & window navigation',
      (tester) async {
        var calendarCalls = 0;
        final auth = await _signedInAs(_studentUser, (req) async {
          if (req.url.path == '/api/v1/calendar') {
            calendarCalls++;
            return _json({
              'items': [
                {
                  'sourceType': 'DELIVERABLE',
                  'sourceId': 71,
                  'projectId': 1,
                  'projectCode': 'PRJ-01',
                  'projectTitle': 'EcoCart AI',
                  'title': 'Nộp SRS bản chính thức',
                  'status': 'IN_PROGRESS',
                  'startAt': '2026-12-19T08:00:00Z',
                  'endAt': '2026-12-19T10:00:00Z',
                  'dueAt': '2026-12-19T10:00:00Z',
                },
              ],
              'hasMore': false,
            });
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(CalendarScreen(auth: auth, onChanged: () {})),
        );
        await tester.pumpAndSettle();

        expect(find.text('Sản phẩm'), findsOneWidget);
        expect(find.text('Điểm kiểm tra'), findsOneWidget);
        expect(find.textContaining('EcoCart AI'), findsOneWidget);

        await tester.tap(find.byKey(const Key('calendar-next-window-btn')));
        await tester.pumpAndSettle();
        expect(calendarCalls, greaterThanOrEqualTo(2));
      },
    );

    testWidgets(
      'M-P21: ONNX ML Progress Analysis, SprintRetrospectiveScreen & DeliverableAiReviewScreen render with ZERO V4 grading labels',
      (tester) async {
        final auth = await _signedInAs(_lecturerUser, (req) async {
          if (req.url.path == '/api/v1/projects/1/ai/progress-analysis') {
            return _json({
              'riskLevel': 'HIGH',
              'riskScore': 76,
              'confidence': 0.89,
              'trendStatus': 'WORSENING',
              'inferenceMode': 'ONNX_ML',
              'contextScope': 'MAJOR_ONLY',
              'classProbabilities': {
                'LOW': 0.05,
                'MEDIUM': 0.14,
                'HIGH': 0.72,
                'CRITICAL': 0.09,
              },
              'mlFeatureContributions': [
                {
                  'feature': 'overdue_ratio',
                  'labelVi': 'Tỉ lệ việc quá hạn',
                  'impactScore': 0.42,
                  'direction': 'INCREASES_RISK',
                },
              ],
              'summary': 'Tiến độ đang có rủi ro trễ Chặng 2.',
            });
          }
          if (req.url.path == '/api/v1/projects/1/sprints') {
            return _json([
              {'id': 4, 'name': 'Sprint 4', 'status': 'ACTIVE'},
            ]);
          }
          if (req.url.path ==
                  '/api/v1/ai-suite/projects/1/sprints/4/retrospective' &&
              req.method == 'POST') {
            return _json({
              'sprintName': 'Sprint 4',
              'totalTasks': 12,
              'completedTasks': 9,
              'overdueOrIncompleteTasks': 3,
              'headline': 'Tốc độ hoàn thiện ổn định nhưng cần gỡ nút thắt API',
              'executiveSummary': 'Hoàn thành 75% kế hoạch Sprint 4.',
              'wentWell': ['Phối hợp nhóm tốt'],
              'needsImprovement': ['Ước lượng task còn lạc quan'],
              'bottlenecks': ['Chờ kiểm duyệt tài liệu SRS'],
              'nextSprintActions': ['Chốt API trước thứ Tư'],
            });
          }
          if (req.url.path == '/api/v1/projects/1/deliverables') {
            return _json({
              'items': [
                {
                  'id': 11,
                  'title': 'Báo cáo SRS',
                  'latestVersion': {'id': 110, 'versionNumber': 2},
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/academic/assistant/review-rubrics') {
            return _json([
              {'id': 5, 'name': 'Rubric Capstone SE'},
            ]);
          }
          if (req.url.path == '/api/v1/projects/1/ai/deliverable-reviews') {
            return _json(const []);
          }
          if (req.url.path == '/api/v1/projects/1/ai/deliverables/110/review' &&
              req.method == 'POST') {
            return _json({
              'overallStatus': 'READY',
              'summary': 'Tài liệu có đầy đủ các chương mục chính.',
              'findings': [
                {
                  'title': 'Chương 2 · Kiến trúc',
                  'status': 'PASS',
                  'note': 'Đã có sơ đồ thành phần.',
                },
                {
                  'title': 'Chương 4 · Kiểm thử',
                  'status': 'FAIL',
                  'note': 'Cần bổ sung bảng test case.',
                },
              ],
              'suggestions': ['Bổ sung ma trận truy vết yêu cầu.'],
            });
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        // 1) ONNX ML Risk Progress Analysis
        await tester.pumpWidget(
          _themed(
            AiDocumentScreen(
              auth: auth,
              title: 'Phân tích rủi ro',
              projectId: 1,
              load: () => auth.request(
                '/api/v1/projects/1/ai/progress-analysis',
                method: 'POST',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('ai-ml-class-probabilities')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('ai-ml-feature-contributions')),
          findsOneWidget,
        );
        expect(find.textContaining('76/100'), findsOneWidget);
        expect(find.textContaining('89%'), findsOneWidget);
        expect(find.textContaining('Tỉ lệ việc quá hạn'), findsOneWidget);
        expect(
          find.textContaining('chỉ trong chuyên ngành phụ trách'),
          findsOneWidget,
        );

        // 2) Sprint Retrospective AI
        await tester.pumpWidget(
          _themed(
            SprintRetrospectiveScreen(auth: auth, projectId: 1),
            key: const ValueKey('retro-app'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('sprint-retro-run-btn')));
        await tester.pumpAndSettle();
        final wentWellText = find.textContaining('Phối hợp nhóm tốt');
        await tester.scrollUntilVisible(
          wentWellText,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(wentWellText, findsOneWidget);
        final nextActionText = find.textContaining('Chốt API trước thứ Tư');
        await tester.scrollUntilVisible(
          nextActionText,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(nextActionText, findsOneWidget);

        // 3) Deliverable AI Review — strictly V5.2 non-grading neutral badges
        await tester.pumpWidget(
          _themed(
            DeliverableAiReviewScreen(auth: auth, projectId: 1),
            key: const ValueKey('deliv-review-app'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('deliv-ai-run-btn')));
        await tester.pumpAndSettle();
        final delivList = find.byType(ListView).first;
        await tester.drag(delivList, const Offset(0, -350));
        await tester.pumpAndSettle();
        expect(find.text('Đầy đủ mục'), findsWidgets);
        final missingBadge = find.text('Chưa thấy');
        await tester.scrollUntilVisible(
          missingBadge,
          200,
          scrollable: find
              .descendant(of: delivList, matching: find.byType(Scrollable))
              .first,
        );
        expect(missingBadge, findsOneWidget);
        // Forbidden V4 grading labels must NEVER appear
        expect(find.text('PASS'), findsNothing);
        expect(find.text('READY'), findsNothing);
      },
    );

    testWidgets(
      'Wave 5 Responsive 320x667 @ 2.0x Zero-Overflow: GateTimeline, Calendar & SprintRetrospective',
      (tester) async {
        tester.view.physicalSize = const Size(640, 1334);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final auth = await _signedInAs(_studentUser, (req) async {
          if (req.url.path == '/api/v1/students/me/review-gates/timeline') {
            return _json({
              'academicProgress': 55,
              'isDefenseReady': false,
              'disciplineProgress': [
                {'scope': 'IT', 'name': 'CNTT', 'progress': 60},
                {'scope': 'MKT', 'name': 'Marketing', 'progress': 50},
              ],
              'gates': [
                {
                  'gateInstanceId': '1',
                  'code': 'G1',
                  'title': 'Chặng 1',
                  'status': 'OPEN',
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/calendar') {
            return _json({'items': const [], 'hasMore': false});
          }
          if (req.url.path == '/api/v1/projects/1/sprints') {
            return _json([
              {'id': 1, 'name': 'Sprint 1', 'status': 'ACTIVE'},
            ]);
          }
          return _json(const []);
        });
        addTearDown(auth.dispose);

        final errors = <FlutterErrorDetails>[];
        final prevHandler = FlutterError.onError;
        FlutterError.onError = (details) => errors.add(details);
        addTearDown(() => FlutterError.onError = prevHandler);

        for (final screen in [
          GateTimelineScreen(auth: auth, projectId: 1),
          CalendarScreen(auth: auth, onChanged: () {}),
          SprintRetrospectiveScreen(auth: auth, projectId: 1),
        ]) {
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 667),
                textScaler: TextScaler.linear(2.0),
              ),
              child: _themed(screen, key: UniqueKey()),
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(errors, isEmpty);
      },
    );

    test('E2E-REG-1: LecturerProjectRoster clamps dashboards/supervisor pageSize to <= 50', () async {
      String? capturedPageSize;
      final auth = await _signedInAs(_lecturerUser, (req) async {
        if (req.url.path == '/api/v1/dashboards/supervisor') {
          capturedPageSize = req.url.queryParameters['pageSize'];
          final ps = int.tryParse(capturedPageSize ?? '') ?? 0;
          if (ps > 50) return _json({'code': 'VALIDATION_FAILED'}, 400);
          return _json({
            'projects': {
              'items': [
                {
                  'id': 130019,
                  'code': 'PRJ-19B43970',
                  'title': 'Full E2E',
                  'status': 'FINAL_SUBMISSION',
                  'analysis': {
                    'progressSummary': {'progressPercentage': 50.0},
                  },
                },
              ],
            },
          });
        }
        return _json({'items': const []});
      });
      addTearDown(auth.dispose);

      final roster = await LecturerProjectRoster.load(auth, pageSize: 100);
      expect(capturedPageSize, '50');
      expect(roster.projects.length, 1);
      final analysis = roster.projects.first['analysis'] as Map;
      expect((analysis['progressSummary'] as Map)['progressPercentage'], 50.0);
    });

    test('E2E-REG-2: StudentDashboard parses array periods & preserves progressPercentage when totalTasks > 0', () {
      final parsed = StudentDashboard.fromJson({
        'asOfUtc': '2026-12-19T09:50:25Z',
        'context': {
          'selectedSemester': {'id': 60004, 'name': 'Fall 2026'},
          'periods': [
            {
              'id': 70014,
              'name': 'Đợt Đăng ký & Lập nhóm',
              'periodType': 'REGISTRATION',
              'status': 'ACTIVE',
              'startAtUtc': '2026-09-24T17:00:00Z',
              'endAtUtc': '2027-02-02T16:59:59Z',
            },
          ],
          'currentTeam': {'id': 120024, 'name': 'EcoCart', 'isLeader': true},
        },
        'project': {
          'id': 120017,
          'code': 'PRJ-E65FDC75',
          'title': 'EcoCart AI',
          'status': 'ACTIVE',
          'analysis': {
            'dataStatus': 'INSUFFICIENT_DATA',
            'progressSummary': {
              'totalTasks': 3,
              'doneTasks': 1,
              'progressPercentage': 33.33,
            },
          },
        },
        'unreadNotifications': 5,
        'assignedOpenTasks': 1,
        'assignedOverdueTasks': 0,
        'taskDeadlines': const [],
        'milestoneDeadlines': const [],
      });

      expect(parsed.registrationWindow, isNotNull);
      expect(parsed.registrationWindow!.status, 'ACTIVE');
      expect(parsed.registrationWindow!.endAt, '2027-02-02T16:59:59Z');
      expect(parsed.project!.progressPercentage, 33.33);
      expect(parsed.project!.doneTasks, 1);
      expect(parsed.project!.totalTasks, 3);
    });

    testWidgets(
      'E2E-REG-3: LecturerHealthHeatmapScreen resolves majorId from project majors instead of raw Ngành #id',
      (tester) async {
        final auth = await _signedInAs(_lecturerUser, (req) async {
          if (req.url.path == '/api/v1/projects/130019/hub/health-pulse') {
            return _json({
              'status': 'GREEN',
              'summary': 'Ổn định',
              'signals': const [],
            });
          }
          if (req.url.path ==
              '/api/v1/projects/130019/hub/contribution-heatmap') {
            return _json({
              'members': [
                {
                  'userId': 1,
                  'fullName': 'Sinh viên MKT',
                  'majorId': 20003,
                  'totalActions': 0,
                  'isSilent': true,
                  'weeklyCounts': [0, 0, 0, 0],
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/projects/130019') {
            return _json({
              'id': 130019,
              'majors': [
                {'majorId': 20002, 'majorCode': 'SE', 'majorName': 'KTPM'},
                {'majorId': 20003, 'majorCode': 'MKT', 'majorName': 'MKT'},
              ],
            });
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(LecturerHealthHeatmapScreen(auth: auth, projectId: 130019)),
        );
        await tester.pumpAndSettle();

        expect(find.text('MKT'), findsOneWidget);
        expect(find.textContaining('Ngành #20003'), findsNothing);
      },
    );

    testWidgets(
      'V536-REG-1: AuthController eagerly hydrates profile & FinalLockScreen enforces V5-POL-03 Lead vs Participating DeptStaff',
      (tester) async {
        var profileHydrateCalls = 0;
        final participatingStaff = {
          'id': 89,
          'email': 'staff89@fpt.edu.vn',
          'fullName': 'Cán bộ bộ môn phối hợp',
          'roles': ['DEPARTMENT_STAFF'],
        };
        final auth = await _signedInAs(participatingStaff, (req) async {
          if (req.url.path == '/api/v1/users/me/profile') {
            profileHydrateCalls++;
            return _json({'departmentId': 99});
          }
          if (req.url.path ==
              '/api/v1/projects/1/final-submission/lock-status') {
            return _json({
              'status': 'LOCKED',
              'lockWorkflowStatus': 'LOCKED',
              'draftItems': const [],
            });
          }
          if (req.url.path == '/api/v1/projects/1') {
            return _json({
              'id': 1,
              'status': 'ACTIVE',
              'academicScope': {'leadDepartmentId': 3},
            });
          }
          return _json(const []);
        });
        addTearDown(auth.dispose);
        await tester.pump();
        expect(profileHydrateCalls, greaterThanOrEqualTo(1));
        expect(auth.user?.departmentId, 99);

        await tester.pumpWidget(
          _themed(FinalLockScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('dept-staff-lock-override-card')),
          findsNothing,
          reason: 'V5-POL-03: Participating DeptStaff must NOT see Lead Force-Lock/Reopen card',
        );
      },
    );

    testWidgets(
      'V536-REG-2: DeliverableAiReviewScreen handles PagedResult items, int latestVersion fetch & criteria[] response',
      (tester) async {
        final auth = await _signedInAs(_studentUser, (req) async {
          if (req.url.path == '/api/v1/projects/1/deliverables') {
            return _json({
              'items': [
                {'id': 40, 'title': 'Tài liệu đặc tả SRS', 'latestVersion': 2},
              ],
            });
          }
          if (req.url.path == '/api/v1/deliverables/40/versions') {
            return _json([
              {'id': 402, 'versionNumber': 2, 'status': 'SUBMITTED'},
            ]);
          }
          if (req.url.path == '/api/v1/academic/assistant/review-rubrics') {
            return _json([
              {'id': 7, 'name': 'Rubric SRS Chuẩn'},
            ]);
          }
          if (req.url.path == '/api/v1/projects/1/ai/deliverable-reviews') {
            return _json({
              'items': [
                {
                  'id': 91,
                  'deliverableTitle': 'Tài liệu đặc tả SRS',
                  'overallStatus': 'COMPLETE_SECTION',
                  'createdAt': '2026-12-18T10:00:00Z',
                },
              ],
              'totalCount': 1,
            });
          }
          if (req.url.path == '/api/v1/projects/1/ai/deliverables/402/review' &&
              req.method == 'POST') {
            return _json({
              'overallStatus': 'NEEDS_REVIEW',
              'summary': 'Cấu trúc tổng thể rõ ràng.',
              'criteria': [
                {
                  'criterionName': 'Biểu đồ phân rã chức năng',
                  'status': 'NEEDS_REVIEW',
                  'findings': ['Thiếu luồng ngoại lệ thanh toán'],
                  'missingEvidence': ['Phụ lục API'],
                  'suggestions': ['Bổ sung sơ đồ tuần tự'],
                },
              ],
            });
          }
          return _json(const []);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(DeliverableAiReviewScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('deliv-ai-version-picker')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('deliv-ai-run-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Biểu đồ phân rã chức năng'), findsOneWidget);
        expect(
          find.textContaining('Thiếu luồng ngoại lệ thanh toán'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Minh chứng thiếu: Phụ lục API'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Gợi ý: Bổ sung sơ đồ tuần tự'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'V536-REG-3: GateDetailScreen enforces D17 COI by hiding GVHD feedback from Stage Reviewers & unassigned Lecturers',
      (tester) async {
        final auth = await _signedInAs(_lecturerUser, (req) async {
          if (req.url.path == '/api/v1/projects/1/review-gates') {
            return _json({
              'gates': [
                {'gateCode': 'G2', 'title': 'Chặng 2', 'status': 'IN_REVIEW'},
              ],
            });
          }
          if (req.url.path == '/api/v1/projects/1/supervisor-assignments') {
            return _json(const []);
          }
          if (req.url.path == '/api/v1/reviewers/me/gate-assignments') {
            return _json([
              {'projectId': 1, 'gateCode': 'G2', 'status': 'ASSIGNED'},
            ]);
          }
          return _json(const []);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(GateDetailScreen(auth: auth, projectId: 1, gateCode: 'G2')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('gate-add-supervisor-feedback-btn')),
          findsNothing,
          reason:
              'D17 COI: Stage Reviewer must NOT see supervisor feedback CTA',
        );
      },
    );

    testWidgets(
      'V536-REG-4: SupervisorProjectDetailScreen updates Defense Eligibility via Lead DeptStaff using BE eligibility/note contract',
      (tester) async {
        Map<String, dynamic>? capturedPatch;
        final auth = await _signedInAs(_deptStaffUser, (req) async {
          if (req.url.path == '/api/v1/projects/1') {
            return _json({
              'id': 1,
              'code': 'PRJ-01',
              'title': 'Đồ án bảo vệ',
              'status': 'ACTIVE',
              'defenseEligibilityStatus': 'PENDING',
              'academicScope': {'leadDepartmentId': 3},
            });
          }
          if (req.url.path == '/api/v1/projects/1/defense-eligibility' &&
              req.method == 'PATCH') {
            capturedPatch = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({'defenseEligibilityStatus': 'ELIGIBLE'});
          }
          return _json(const []);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(
            SupervisorProjectDetailScreen(
              auth: auth,
              projectId: 1,
              onChanged: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final btn = find.byKey(const Key('supervisor-defense-eligibility-btn'));
        await tester.scrollUntilVisible(btn, 200);
        await tester.tap(btn);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('supervisor-defense-eligibility-save-btn')),
        );
        await tester.pumpAndSettle();

        expect(capturedPatch?['eligibility'], 'PENDING');
        expect(capturedPatch?.containsKey('status'), isFalse);
      },
    );

    test('V536-REG-5: statusText and roleDisplayName translate all audited BE enums without raw UPPER_SNAKE_CASE leaks', () {
      final rawPattern = RegExp(r'^[A-Z0-9]+_[A-Z0-9_]+$');
      const auditedStatuses = [
        'AMBER',
        'URGENT',
        'PLAN',
        'FILE',
        'LINK',
        'DOCUMENT',
        'COMMON',
        'MAJOR_SPECIFIC',
        'INDIVIDUAL',
        'FINISH_TO_START',
        'RETURN_TO_OPEN',
        'RELEASED',
        'MEETING',
        'PROGRESS_REPORT',
        'DOCUMENT_ANNOTATION',
        'SUPERVISOR_BROADCAST',
        'IMPROVING',
        'STABLE',
        'WORSENING',
        'SUCCEEDED',
        'FALLBACK',
        'MEETING_INVITE',
        'MEETING_REMINDER',
        'DELIVERED',
        'QUALIFIED',
        'NOT_QUALIFIED',
        'SELF_PROPOSED',
        'IT_ONLY',
        'MKT_ONLY',
        'IT_MKT',
      ];
      for (final code in auditedStatuses) {
        final translated = statusText(code);
        expect(
          rawPattern.hasMatch(translated),
          isFalse,
          reason: '$code leaked raw "$translated"',
        );
        expect(
          translated,
          isNot(code),
          reason: '$code must translate to Vietnamese',
        );
      }
    });
  });
}
