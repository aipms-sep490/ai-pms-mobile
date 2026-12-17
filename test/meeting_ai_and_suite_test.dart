import 'dart:convert';

import 'package:ai_pms_mobile/app.dart';
import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/ai/ai_suite_screens.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/chat/chat_screen.dart';
import 'package:ai_pms_mobile/features/meetings/meeting_ai_copilot_screen.dart';
import 'package:ai_pms_mobile/features/meetings/meeting_editor_screen.dart';
import 'package:ai_pms_mobile/features/workspace/pinned_resources_screen.dart';
import 'package:ai_pms_mobile/features/workspace/report_editor_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

Future<AuthController> _signedInAuth(
  Future<http.Response> Function(http.Request) handle, {
  Map<String, dynamic>? account,
}) async {
  final effectiveUser = account ?? user;
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((request) async {
      switch (request.url.path) {
        case '/api/v1/auth/login':
          return json({...loginFixture(), 'user': effectiveUser});
        case '/api/v1/auth/me':
          return json(effectiveUser);
        case '/api/v1/auth/logout':
          return http.Response('', 204);
        default:
          return handle(request);
      }
    }),
  );
  final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
  await auth.signIn(effectiveUser['email'] as String, 'fixture-password');
  return auth;
}

Widget _wrap(Widget child) => MaterialApp(theme: buildAppTheme(), home: child);

void main() {
  testWidgets(
    'MeetingAiCopilotScreen integrates transcript, summarize, action item bridge, ask, and lecturer coach',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final lecturer = {
        ...user,
        'id': 42,
        'fullName': 'TS. Trần Thị B',
        'roles': ['LECTURER'],
      };
      var appendedNote = false;
      var createdActionSource = '';
      String? appliedDraft;

      final auth = await _signedInAuth((request) async {
        final path = request.url.path;
        if (path == '/api/v1/meetings/55/video/ai/workspace') {
          return json({
            'meetingId': 55,
            'totalSegments': 1,
            'lastSegmentId': 10,
            'segments': [
              {
                'id': 10,
                'meetingId': 55,
                'speakerName': 'Nguyễn Văn A',
                'language': 'vi-VN',
                'source': 'WEB_SPEECH',
                'content': 'Nhóm đã hoàn tất API đăng nhập Google.',
                'isHighlighted': false,
                'spokenAt': '2026-11-16T07:00:00Z',
                'createdBy': 17,
              },
            ],
            'speakerStats': [
              {
                'speakerName': 'Nguyễn Văn A',
                'segmentCount': 1,
                'wordCount': 9,
                'highlightCount': 0,
                'sharePercent': 100,
              },
            ],
            'latestInsight': null,
            'aiAvailable': true,
            'audioSttConfigured': false,
          });
        }
        if (path == '/api/v1/meetings/55/video/ai/insights') {
          return json([]);
        }
        if (path == '/api/v1/meetings/55/video/ai/transcript' &&
            request.method == 'POST') {
          appendedNote = true;
          final body = jsonDecode(request.body) as Map;
          expect(body['source'], 'MANUAL_NOTE');
          return json({
            'id': 11,
            'meetingId': 55,
            'speakerName': 'TS. Trần Thị B',
            'language': 'vi-VN',
            'source': 'MANUAL_NOTE',
            'content': body['content'],
            'isHighlighted': body['isHighlighted'] == true,
            'spokenAt': '2026-11-16T07:05:00Z',
            'createdBy': 42,
          });
        }
        if (path == '/api/v1/meetings/55/video/ai/summarize' &&
            request.method == 'POST') {
          final body = jsonDecode(request.body) as Map;
          expect(body['mode'], 'FULL_MINUTES');
          return json({
            'id': 90,
            'meetingId': 55,
            'insightType': 'FULL_MINUTES',
            'status': 'COMPLETED',
            'transcriptSegmentCount': 2,
            'executiveSummary': 'Nhóm đạt tiến độ tốt, cần bổ sung test.',
            'formattedMinutes': '# Biên bản họp\n- Hoàn tất Google Sign-In',
            'decisions': ['Chốt thiết kế API V4'],
            'actionItems': [
              {
                'title': 'Bổ sung unit test cho Google Auth',
                'description': 'Bao phủ case 409',
                'ownerName': 'Nguyễn Văn A',
                'priority': 'HIGH',
              },
            ],
            'blockersAndRisks': ['Chưa kiểm thử trên iOS thật'],
            'openQuestions': [],
            'agendaCoverage': [],
            'createdAt': '2026-11-16T07:10:00Z',
          });
        }
        if (path == '/api/v1/projects/1/action-items' &&
            request.method == 'POST') {
          final body = jsonDecode(request.body) as Map;
          createdActionSource = body['sourceType'] as String;
          expect(body['meetingId'], 55);
          return json({'id': 301}, 201);
        }
        if (path == '/api/v1/meetings/55/video/ai/ask' &&
            request.method == 'POST') {
          return json({
            'meetingId': 55,
            'question': 'GVHD vừa góp ý hoặc yêu cầu sửa gì?',
            'answer': 'GVHD yêu cầu bổ sung unit test cho Google Auth.',
            'citations': [
              {
                'segmentId': 11,
                'speakerName': 'TS. Trần Thị B',
                'spokenAt': '2026-11-16T07:05:00Z',
                'excerpt': 'Cần viết thêm unit test',
              },
            ],
            'followUpQuestions': [],
            'status': 'COMPLETED',
            'generatedAt': '2026-11-16T07:12:00Z',
          });
        }
        if (path == '/api/v1/meetings/55/video/ai/coach' &&
            request.method == 'POST') {
          final body = jsonDecode(request.body) as Map;
          expect(body['mode'], 'SUPERVISOR_FEEDBACK_DRAFT');
          return json({
            'meetingId': 55,
            'mode': 'SUPERVISOR_FEEDBACK_DRAFT',
            'headline': 'Nháp nhận xét chuyên môn',
            'summary': 'Tổng hợp từ transcript cuộc họp.',
            'findings': [],
            'suggestedPrompts': [],
            'draftText':
                'Nhóm làm tốt phần auth, cần hoàn tất test trước thứ 6.',
            'status': 'COMPLETED',
            'generatedAt': '2026-11-16T07:15:00Z',
          });
        }
        return json({}, 404);
      }, account: lecturer);
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        _wrap(
          MeetingAiCopilotScreen(
            auth: auth,
            meetingId: 55,
            projectId: 1,
            meetingTitle: 'Họp tuần 7',
            concurrencyToken: 'tok-1',
            onApplySupervisorFeedback: (draft) => appliedDraft = draft,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Summary tab: generate FULL_MINUTES and create Action Item
      await tester.tap(find.byKey(const Key('meeting-ai-full-minutes-btn')));
      await tester.pumpAndSettle();
      expect(
        find.text('Nhóm đạt tiến độ tốt, cần bổ sung test.'),
        findsOneWidget,
      );

      final createActionBtn = find.byKey(
        const Key('meeting-ai-create-action-0'),
      );
      await tester.scrollUntilVisible(
        createActionBtn,
        240,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(createActionBtn);
      await tester.pumpAndSettle();
      expect(createdActionSource, 'MEETING');

      // Transcript tab: add manual note
      await tester.tap(find.text('Lời thoại (1)'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('meeting-ai-note-input')),
        'Cần viết thêm unit test',
      );
      await tester.tap(find.byKey(const Key('meeting-ai-note-submit')));
      await tester.pumpAndSettle();
      expect(appendedNote, isTrue);

      // Ask tab
      await tester.ensureVisible(find.text('Hỏi AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hỏi AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('GVHD vừa góp ý hoặc yêu cầu sửa gì?'));
      await tester.pumpAndSettle();
      expect(
        find.text('GVHD yêu cầu bổ sung unit test cho Google Auth.'),
        findsOneWidget,
      );

      // Coach tab: generate lecturer feedback draft & apply
      await tester.ensureVisible(find.text('Cố vấn AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cố vấn AI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nháp nhận xét GVHD'));
      await tester.pumpAndSettle();
      expect(
        find.text('Nhóm làm tốt phần auth, cần hoàn tất test trước thứ 6.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('meeting-ai-apply-feedback-btn')));
      await tester.pumpAndSettle();
      expect(
        appliedDraft,
        'Nhóm làm tốt phần auth, cần hoàn tất test trước thứ 6.',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('MeetingEditorScreen schedules an in-app video meeting cleanly', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Map<String, dynamic>? postedBody;
    final auth = await _signedInAuth((request) async {
      if (request.url.path == '/api/v1/projects/1/meetings' &&
          request.method == 'POST') {
        postedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return json({'id': 88, 'title': postedBody!['title']}, 201);
      }
      return json({}, 404);
    });
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      _wrap(MeetingEditorScreen(auth: auth, projectId: 1)),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('meeting-title-field')),
      'Họp rà soát sprint 4',
    );
    await tester.tap(find.byKey(const Key('meeting-save-btn')));
    await tester.pumpAndSettle();

    expect(postedBody, isNotNull);
    expect(postedBody!['title'], 'Họp rà soát sprint 4');
    expect(postedBody!['meetingDeliveryMode'], 'ONLINE');
    expect(postedBody!['videoChannel'], 'IN_APP_VIDEO');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'DefenseMockScreen handles 204 latest, generates questions, and evaluates student answers',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final auth = await _signedInAuth((request) async {
        final path = request.url.path;
        if (path ==
            '/api/v1/ai-suite/projects/1/defense/mock-questions/latest') {
          return http.Response('', 204);
        }
        if (path == '/api/v1/ai-suite/projects/1/defense/mock-questions' &&
            request.method == 'POST') {
          return json({
            'projectId': 1,
            'headline': 'Sẵn sàng mức khá cho bảo vệ thử',
            'readinessAssessment': 'Nhóm nắm chắc luồng xác thực.',
            'weakSpots': ['Cần dẫn chứng thêm benchmark'],
            'questions': [
              {
                'id': 'q-1',
                'committeeRole': 'REVIEWER',
                'difficulty': 'HARD',
                'category': 'Kiến trúc',
                'question':
                    'Làm sao tránh xung đột khi hai người cập nhật cùng lúc?',
                'whyAsked': 'Kiểm tra hiểu biết concurrency',
                'suggestedAnswerOutline': 'Dùng ConcurrencyToken và HTTP 409.',
                'keyPointsToMention': [
                  'Optimistic concurrency',
                  '409 Conflict',
                ],
              },
            ],
          });
        }
        if (path == '/api/v1/ai-suite/projects/1/defense/evaluate-answer' &&
            request.method == 'POST') {
          return json({
            'projectId': 1,
            'score': 88,
            'verdict': 'STRONG',
            'feedback': 'Trả lời rõ cơ chế ConcurrencyToken và reload an toàn.',
            'strengths': ['Nêu đúng HTTP 409'],
            'missingPoints': [],
            'improvedAnswerSample': 'Bổ sung ví dụ thực tế ở màn TaskDetail.',
            'followUpProbe': 'Nếu retry bị mất mạng giữa chừng thì sao?',
          });
        }
        return json({}, 404);
      });
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        _wrap(DefenseMockScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chưa có bộ câu hỏi luyện bảo vệ.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('defense-mock-generate-btn')));
      await tester.pumpAndSettle();
      final questionFinder = find.text(
        'Làm sao tránh xung đột khi hai người cập nhật cùng lúc?',
      );
      await tester.scrollUntilVisible(
        questionFinder,
        260,
        scrollable: find.byType(Scrollable).first,
      );
      expect(questionFinder, findsOneWidget);

      final answerField = find.byKey(const Key('defense-answer-input-0'));
      await tester.scrollUntilVisible(
        answerField,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        answerField,
        'Hệ thống gửi ConcurrencyToken, nếu stale BE trả 409 để tải lại.',
      );
      final evalBtn = find.byKey(const Key('defense-eval-btn-0'));
      await tester.scrollUntilVisible(
        evalBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(evalBtn);
      await tester.pumpAndSettle();

      final feedbackFinder = find.text(
        'Trả lời rõ cơ chế ConcurrencyToken và reload an toàn.',
      );
      await tester.scrollUntilVisible(
        feedbackFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(feedbackFinder, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('ReportEditorScreen fills fields from AI Suite report draft', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final auth = await _signedInAuth((request) async {
      final path = request.url.path;
      if (path == '/api/v1/projects/1/progress-reports/prefill') {
        return json({
          'reportType': 'WEEKLY',
          'periodStart': '2026-11-09',
          'periodEnd': '2026-11-15',
          'suggested': {'summary': ''},
        });
      }
      if (path == '/api/v1/ai-suite/projects/1/progress-reports/draft' &&
          request.method == 'POST') {
        return json({
          'projectId': 1,
          'reportType': 'WEEKLY',
          'periodStart': '2026-11-09',
          'periodEnd': '2026-11-15',
          'summary': 'AI tóm tắt: hoàn thành 90% sprint 4.',
          'completedWork': 'Hoàn tất Meeting AI Copilot.',
          'inProgressWork': 'Viết widget test.',
          'plannedWork': 'Nghiệm thu staging.',
          'issuesAndRisks': 'Chưa có thiết bị iOS thật.',
          'evidence': [
            {'sourceType': 'TASK', 'title': 'MOB-AI-01', 'detail': 'Done'},
          ],
        });
      }
      return json({}, 404);
    });
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      _wrap(ReportEditorScreen(auth: auth, projectId: 1)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('report-ai-draft-btn')));
    await tester.pumpAndSettle();

    expect(find.text('AI tóm tắt: hoàn thành 90% sprint 4.'), findsOneWidget);
    expect(find.text('Hoàn tất Meeting AI Copilot.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'SubmissionPreflightScreen and ContributionFairnessScreen render cleanly at 320dp 200%',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 667));
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(() {
        tester.binding.setSurfaceSize(null);
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });

      final auth = await _signedInAuth((request) async {
        final path = request.url.path;
        if (path == '/api/v1/ai-suite/projects/1/submissions/preflight') {
          return json({
            'projectId': 1,
            'target': 'FINAL_SUBMISSION',
            'readinessScore': 76,
            'verdict': 'WARNING',
            'summary': 'Còn 1 minh chứng cần bổ sung.',
            'checks': [
              {
                'item': 'Báo cáo tổng kết PDF',
                'status': 'PASS',
                'detail': 'Đã tải lên bản mới nhất.',
              },
              {
                'item': 'Video demo sản phẩm',
                'status': 'FAIL',
                'detail': 'Chưa đính kèm liên kết video.',
                'fixSuggestion': 'Ghim link video demo trước hạn.',
              },
            ],
            'priorityFixes': ['Bổ sung link video demo'],
          });
        }
        if (path ==
            '/api/v1/ai-suite/projects/1/contributions/fairness/latest') {
          return json({
            'projectId': 1,
            'balanceScore': 82,
            'headline': 'Phân bổ công việc tương đối đồng đều',
            'executiveSummary': 'Các thành viên đều có đóng góp ổn định.',
            'members': [
              {
                'userId': 17,
                'fullName': 'Nguyễn Văn A',
                'role': 'LEADER',
                'tasksAssigned': 5,
                'tasksCompleted': 4,
                'tasksOverdue': 0,
                'meetingsAttended': 4,
                'signal': 'BALANCED',
                'assessment': 'Hoàn thành đúng hạn.',
                'evidenceBullets': ['4/5 việc hoàn thành'],
              },
            ],
            'rebalanceRecommendations': [],
            'supervisorVerificationQuestions': [],
          });
        }
        if (path == '/api/v1/projects/1/hub/contribution-heatmap') {
          return json({
            'projectId': 1,
            'weeks': 4,
            'members': [
              {
                'userId': 17,
                'fullName': 'Nguyễn Văn A',
                'weeklyCounts': [3, 5, 4, 6],
                'totalActions': 18,
                'daysSinceLastActivity': 1,
                'isSilentMember': false,
              },
              {
                'userId': 18,
                'fullName': 'Lê Văn C',
                'weeklyCounts': [1, 0, 0, 0],
                'totalActions': 1,
                'daysSinceLastActivity': 20,
                'isSilentMember': true,
              },
            ],
            'silentMemberIds': [18],
          });
        }
        return json({}, 404);
      });
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        _wrap(SubmissionPreflightScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      // Opening SubmissionPreflightScreen must not auto-POST before explicit user trigger.
      await tester.scrollUntilVisible(
        find.byKey(const Key('preflight-run-btn')),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('preflight-run-btn')));
      await tester.pumpAndSettle();
      expect(find.text('76/100'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Video demo sản phẩm'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Video demo sản phẩm'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _wrap(ContributionFairnessScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      expect(find.text('82/100'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Ít tương tác'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Ít tương tác'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Department Staff sees live Portfolio Dashboard and generates AI Executive Brief',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final deptUser = {
        ...user,
        'id': 90,
        'fullName': 'ThS. Phạm Trưởng BM',
        'roles': ['HEAD_OF_DEPARTMENT'],
      };
      final auth = await _signedInAuth((request) async {
        final path = request.url.path;
        if (path == '/api/v1/dashboards/department') {
          return json({
            'asOfUtc': '2026-11-16T07:00:00Z',
            'departmentId': 3,
            'summary': {
              'totalProjects': 24,
              'projectStates': [
                {'status': 'ACTIVE', 'count': 20},
                {'status': 'AT_RISK', 'count': 4},
              ],
              'majors': [],
              'supervisors': [],
              'riskLevels': [
                {'status': 'HIGH', 'count': 4},
              ],
            },
            'projects': pageFixture([
              {
                'id': 501,
                'code': 'SEP490-G12',
                'title': 'Hệ thống AI PMS',
                'status': 'ACTIVE',
                'pendingProgressReviews': 2,
                'supervisor': {'userId': 42, 'name': 'TS. Trần Thị B'},
                'analysis': {'progressPercentage': 64, 'riskLevel': 'HIGH'},
              },
            ]),
          });
        }
        if (path == '/api/v1/ai-suite/department/executive-brief/latest') {
          return http.Response('', 204);
        }
        if (path == '/api/v1/ai-suite/department/executive-brief' &&
            request.method == 'POST') {
          return json({
            'departmentId': 3,
            'scopeName': 'Bộ môn Kỹ thuật Phần mềm',
            'totalActiveProjects': 24,
            'atRiskProjectCount': 4,
            'silentTeamCount': 2,
            'pendingAppealsCount': 1,
            'headline': '4 đồ án cần rà soát tiến độ trong tuần 8',
            'executiveSummary': 'Nhìn chung ổn định, có 2 nhóm ít họp.',
            'topRiskProjects': [
              {
                'projectId': 501,
                'projectCode': 'SEP490-G12',
                'projectTitle': 'Hệ thống AI PMS',
                'riskLevel': 'HIGH',
                'overdueTaskCount': 3,
                'blockedTaskCount': 1,
                'daysSinceLastMeeting': 12,
                'reason': 'Quá hạn 3 task mốc 2',
                'recommendedAction': 'Nhắc GVHD họp kiểm tra sớm',
              },
            ],
            'supervisorAlerts': [],
            'weeklyPriorityActions': ['Đôn đốc 2 nhóm ít họp'],
          });
        }
        return json({}, 404);
      }, account: deptUser);
      addTearDown(auth.dispose);

      await tester.pumpWidget(AiPmsApp(auth: auth));
      await tester.pumpAndSettle();

      expect(find.text('KHÔNG GIAN BỘ MÔN'), findsOneWidget);
      expect(find.text('24 đồ án'), findsOneWidget);
      expect(find.text('SEP490-G12 · Hệ thống AI PMS'), findsOneWidget);

      await tester.tap(find.text('Bản tin AI Bộ môn'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dept-brief-generate-btn')));
      await tester.pumpAndSettle();

      expect(
        find.text('4 đồ án cần rà soát tiến độ trong tuần 8'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PinnedResourcesScreen CRUD and ChatThreadScreen convert message to decision',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final resources = <Map<String, dynamic>>[];
      var convertedDecision = false;

      final auth = await _signedInAuth((request) async {
        final path = request.url.path;
        if (path == '/api/v1/projects/1/hub/pinned-resources') {
          if (request.method == 'POST') {
            final body = jsonDecode(request.body) as Map;
            resources.add({
              'id': 77,
              'projectId': 1,
              'resourceType': body['resourceType'],
              'title': body['title'],
              'url': body['url'],
              'createdBy': 17,
              'createdAt': '2026-11-16T07:00:00Z',
            });
            return json(resources.last, 201);
          }
          return json(resources);
        }
        if (path == '/api/v1/chat/conversations/c1') {
          return json({
            'id': 'c1',
            'title': 'Nhóm SE28',
            'projectId': 1,
            'canSend': true,
          });
        }
        if (path == '/api/v1/chat/conversations/c1/messages') {
          return json({
            'items': [
              {
                'id': '9001',
                'sequence': 1,
                'senderId': '17',
                'senderName': 'Nguyễn Văn A',
                'body': 'Chốt dùng Flutter cho app mobile.',
                'createdAt': '2026-11-16T07:00:00Z',
              },
            ],
            'hasMore': false,
          });
        }
        if (path == '/api/v1/chat/conversations/c1/read') {
          return http.Response('', 204);
        }
        if (path == '/api/v1/projects/1/hub/chat/messages/9001/to-decision' &&
            request.method == 'POST') {
          convertedDecision = true;
          final body = jsonDecode(request.body) as Map;
          expect(body['content'], 'Chốt dùng Flutter cho app mobile.');
          return json({
            'decisionId': 401,
            'meetingId': 12,
            'sourceMessageId': 9001,
            'content': body['content'],
            'alreadyExisted': false,
          });
        }
        return json({}, 404);
      });
      addTearDown(auth.dispose);

      // Pinned resources add flow
      await tester.pumpWidget(
        _wrap(PinnedResourcesScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pinned-resource-add-btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('pinned-title-input')),
        'Figma UI Kit',
      );
      await tester.enterText(
        find.byKey(const Key('pinned-url-input')),
        'https://figma.com/file/abc',
      );
      await tester.tap(find.byKey(const Key('pinned-save-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Figma UI Kit'), findsOneWidget);

      // Chat message -> Decision flow
      await tester.pumpWidget(_wrap(ChatThreadScreen(auth: auth, id: 'c1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Thao tác tin nhắn'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu thành Quyết định họp'));
      await tester.pumpAndSettle();
      expect(convertedDecision, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
