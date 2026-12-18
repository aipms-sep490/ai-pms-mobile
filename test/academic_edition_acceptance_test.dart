import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/network/offline_cache_store.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/ai/ai_screen.dart';
import 'package:ai_pms_mobile/features/ai/ai_suite_screens.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/auth/forgot_password_screen.dart';
import 'package:ai_pms_mobile/features/auth/reset_password_screen.dart';
import 'package:ai_pms_mobile/features/auth/sign_in_screen.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/dashboard/portfolio_dashboard_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/final_lock_screen.dart';
import 'package:ai_pms_mobile/features/meetings/meeting_editor_screen.dart';
import 'package:ai_pms_mobile/features/peer_eval/champion_box_voting_screen.dart';
import 'package:ai_pms_mobile/features/results/student_result_screen.dart';
import 'package:ai_pms_mobile/features/supervisor/supervisor_screens.dart';
import 'package:ai_pms_mobile/features/workspace/activity_screen.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/safe_document_preview_sheet.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _loginResp(Map<String, dynamic> user) => {
  'accessToken': 'tok-academic-02',
  'refreshToken': 'ref-academic-02',
  'tokenType': 'Bearer',
  'expiresAtUtc': '2099-01-01T00:00:00Z',
  'refreshTokenExpiresAtUtc': '2099-01-02T00:00:00Z',
  'user': user,
};

Map<String, dynamic> _studentUser() => {
  'id': 11,
  'email': 'sv.it@fpt.edu.vn',
  'fullName': 'Trần Minh Khôi',
  'roles': ['STUDENT'],
  'mustChangePassword': false,
};

Map<String, dynamic> _lecturerUser() => {
  'id': 22,
  'email': 'gvhd@fpt.edu.vn',
  'fullName': 'TS. Nguyễn Quang Hải',
  'roles': ['LECTURER'],
  'mustChangePassword': false,
};

Map<String, dynamic> _adminUser() => {
  'id': 1,
  'email': 'admin@fpt.edu.vn',
  'fullName': 'Quản trị Hệ thống',
  'roles': ['ADMIN'],
  'mustChangePassword': false,
};

Future<AuthController> _authed(
  Map<String, dynamic> user,
  Future<http.Response> Function(http.Request) handler,
) async {
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return _json(_loginResp(user));
      }
      if (request.url.path == '/api/v1/auth/me') return _json(user);
      return handler(request);
    }),
  );
  final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
  await auth.signIn(user['email'] as String, 'Password123!');
  return auth;
}

Widget _app(
  Widget child, {
  double textScale = 1.0,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) => MaterialApp(
  theme: buildAppTheme(),
  builder: (context, home) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(textScale),
      viewInsets: viewInsets,
      disableAnimations: true,
    ),
    child: home!,
  ),
  home: child,
);

void main() {
  setUp(() {
    OfflineCacheStore.instance.wipeAll();
  });

  group('FPT Academic 02 — Acceptance Suite (A01–A30 & P0-1..P0-6)', () {
    testWidgets(
      'A01: SignIn consumes pending notice once, ForgotPassword & ResetPassword render criteria',
      (tester) async {
        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/auth/login') {
              return _json(_loginResp(_studentUser()));
            }
            if (request.url.path == '/api/v1/auth/me') {
              return _json(_studentUser());
            }
            if (request.url.path == '/api/v1/auth/logout') {
              return _json({'ok': true});
            }
            if (request.url.path == '/api/v1/auth/forgot-password') {
              return _json({'message': 'Đã gửi mã đặt lại.'});
            }
            return _json({}, 404);
          }),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
        );
        addTearDown(auth.dispose);

        await auth.signIn('sv.it@fpt.edu.vn', 'Password123!');
        await auth.completePasswordChangeLogout(
          'Mật khẩu đã được cập nhật. Đăng nhập lại.',
        );

        await tester.pumpWidget(_app(SignInScreen(auth: auth)));
        await tester.pumpAndSettle();

        expect(
          find.text('Mật khẩu đã được cập nhật. Đăng nhập lại.'),
          findsOneWidget,
        );
        expect(auth.consumePendingSignInNotice(), isNull);
        expect(find.textContaining('sinhvien@fpt.edu.vn'), findsWidgets);

        // ForgotPassword screen submits cleanly with zero leaked timers.
        await tester.pumpWidget(_app(ForgotPasswordScreen(auth: auth)));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('forgot-email-field')),
          'khoi@fpt.edu.vn',
        );
        await tester.tap(find.byKey(const Key('forgot-submit-btn')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Nếu email tồn tại'), findsOneWidget);

        // ResetPassword screen shows clipboard paste and strong password criteria.
        await tester.pumpWidget(_app(ResetPasswordScreen(auth: auth)));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('reset-paste-token-btn')), findsOneWidget);
        expect(find.text('10–128 ký tự'), findsOneWidget);
        expect(find.text('Chữ hoa (A–Z)'), findsOneWidget);
        expect(find.text('Ký tự đặc biệt'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'A04 / P0-4: Student 5-step Journey lights up Xác nhận (index 3) and blocks future step with sheet',
      (tester) async {
        final auth = await _authed(_studentUser(), (request) async {
          if (request.url.path == '/api/v1/dashboards/student') {
            return _json({
              'asOfUtc': '2026-12-10T08:00:00Z',
              'context': {
                'selectedSemester': {
                  'id': 1,
                  'code': 'SU26',
                  'name': 'Summer 2026',
                },
                'currentTeam': {
                  'id': 5,
                  'name': 'Nhóm DN24',
                  'code': 'DN24',
                  'isLeader': true,
                },
              },
              'project': {
                'id': 42,
                'code': 'SEP490-G24',
                'title': 'Hệ thống AI-PMS Liên ngành',
                'status': 'ACTIVE',
                'lockWorkflowStatus': 'PENDING_SUPERVISOR_CONFIRM',
                'supervisor': {'name': 'TS. Nguyễn Quang Hải'},
                'majors': [
                  {'code': 'SE', 'name': 'Kỹ thuật phần mềm'},
                  {'code': 'MKT', 'name': 'Digital Marketing'},
                ],
                'analysis': {
                  'dataStatus': 'SUFFICIENT',
                  'riskLevel': 'LOW',
                  'progressSummary': {'progressPercentage': 88},
                },
              },
              'unreadNotifications': 0,
              'assignedOpenTasks': 6,
              'assignedOverdueTasks': 1,
              'taskDeadlines': const [],
              'milestoneDeadlines': const [],
            });
          }
          if (request.url.path == '/api/v1/students/me/next-actions') {
            return _json({'items': const []});
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: DashboardScreen(
                auth: auth,
                onOpenProject: () {},
                onChanged: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('student-journey-strip')), findsOneWidget);
        expect(find.byKey(const Key('journey-step-3')), findsOneWidget);
        // Step 4 (Nộp EduNext / FAP) is locked while waiting for supervisor confirmation.
        await tester.ensureVisible(find.byKey(const Key('journey-step-4')));
        await tester.tap(find.byKey(const Key('journey-step-4')));
        await tester.pumpAndSettle();
        expect(find.textContaining('chưa mở'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'A06 / A09 / P0-5: TaskDetail checks code approve_task, loads Evidence tab, and ReportDetail previews evidence',
      (tester) async {
        final auth = await _authed(_studentUser(), (request) async {
          final p = request.url.path;
          if (p == '/api/v1/tasks/501') {
            return _json({
              'id': 501,
              'projectId': 42,
              'milestoneId': 1,
              'title': 'Viết tài liệu đặc tả SRS',
              'status': 'IN_REVIEW',
              'priority': 'HIGH',
              'isCoreGateTask': true,
              'concurrencyToken': 'tok-501',
              'assignees': [
                {'userId': 11, 'fullName': 'Trần Minh Khôi'},
              ],
              'dependencies': const [],
            });
          }
          if (p == '/api/v1/tasks/501/execution-actions') {
            return _json({
              'resourceType': 'TASK',
              'resourceId': 501,
              'projectId': 42,
              'resourceStatus': 'IN_REVIEW',
              'concurrencyToken': 'tok-501',
              'actions': [
                {'code': 'change_task_status', 'allowed': true},
                {'code': 'approve_task', 'allowed': false},
                {'code': 'update_task', 'allowed': true},
              ],
            });
          }
          if (p == '/api/v1/tasks/501/history') return _json(const []);
          if (p == '/api/v1/tasks/501/evidence') {
            return _json({
              'items': [
                {
                  'id': 88,
                  'fileName': 'SRS_Chặng2_v1.pdf',
                  'contentType': 'application/pdf',
                  'sizeBytes': 524288,
                  'scanStatus': 'READY',
                },
              ],
            });
          }
          if (p == '/api/v1/files/88/safe-preview') {
            return _json({
              'paragraphs': ['Nội dung đặc tả SRS Chặng 2 đã quét an toàn.'],
            });
          }
          if (p == '/api/v1/progress-reports/701') {
            return _json({
              'id': 701,
              'projectId': 42,
              'reportType': 'WEEKLY',
              'status': 'SUBMITTED',
              'periodStart': '2026-11-01T00:00:00Z',
              'periodEnd': '2026-11-07T00:00:00Z',
              'submittedByName': 'Trần Minh Khôi',
              'summary': 'Đã hoàn tất kiểm thử module xác thực.',
              'feedbacks': const [],
            });
          }
          if (p == '/api/v1/progress-reports/701/evidence') {
            return _json({
              'files': [
                {
                  'id': 88,
                  'fileName': 'SRS_Chặng2_v1.pdf',
                  'contentType': 'application/pdf',
                  'sizeBytes': 524288,
                  'scanStatus': 'READY',
                },
              ],
            });
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(TaskDetailScreen(auth: auth, id: 501, onChanged: () {})),
        );
        await tester.pumpAndSettle();

        // Two-level approval guard checks `code == 'approve_task'`.
        await tester.tap(find.text('Đổi trạng thái'));
        await tester.pumpAndSettle();
        expect(find.text('Quy trình phê duyệt 2 cấp'), findsOneWidget);
        await tester.tap(find.text('Đóng'));
        await tester.pumpAndSettle();

        // Switch to Minh chứng tab -> shows attached PDF & opens Safe Preview.
        await tester.tap(find.text('Minh chứng (1)'));
        await tester.pumpAndSettle();
        expect(find.text('SRS_Chặng2_v1.pdf'), findsOneWidget);
        expect(find.text('PDF'), findsOneWidget);
        expect(find.text('Đã quét an toàn'), findsOneWidget);
        await tester.tap(find.text('SRS_Chặng2_v1.pdf'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Nội dung đặc tả SRS Chặng 2'),
          findsOneWidget,
        );
        await tester.tap(find.byIcon(Icons.close).last);
        await tester.pumpAndSettle();

        // ReportDetailScreen also displays attached report evidence.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _app(ReportDetailScreen(auth: auth, id: 701, onChanged: () {})),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('report-detail-evidence-section')),
          findsOneWidget,
        );
        expect(find.text('SRS_Chặng2_v1.pdf'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'A16 / A17 / A18 / P0-6: FinalLock groups IT_MKT files, displays full 64-char SHA-256 & disables confirm while waiting Mentor MKT',
      (tester) async {
        const fullSha =
            'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
        final auth = await _authed(_lecturerUser(), (request) async {
          final p = request.url.path;
          if (p == '/api/v1/projects/42/final-submission/lock-status') {
            return _json({
              'status': 'PENDING_MENTOR_CHECK',
              'lockWorkflowStatus': 'PENDING_MENTOR_CHECK',
              'isPrimarySupervisor': true,
              'canSupervisorLock': false,
              'waitingForMentorReview': true,
              'manifestSha256': fullSha,
              'draftItems': [
                {
                  'deliverableId': 1,
                  'title': 'Báo cáo Tổng hợp Liên ngành',
                  'scope': 'COMMON',
                  'versionNumber': 2,
                  'versionStatus': 'SUBMITTED',
                  'wasRequired': true,
                  'files': [
                    {
                      'id': 301,
                      'fileName': 'TongHop_Chung.pdf',
                      'contentType': 'application/pdf',
                      'scanStatus': 'READY',
                    },
                  ],
                },
                {
                  'deliverableId': 2,
                  'title': 'Kế hoạch Chiến dịch Marketing',
                  'scope': 'MKT',
                  'versionNumber': 1,
                  'versionStatus': 'SUBMITTED',
                  'wasRequired': true,
                  'files': [
                    {
                      'id': 302,
                      'fileName': 'MKT_Campaign.docx',
                      'contentType': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                      'scanStatus': 'READY',
                    },
                  ],
                },
                {
                  'deliverableId': 3,
                  'title': 'Kiến trúc Hệ thống & SRS',
                  'scope': 'IT',
                  'versionNumber': 3,
                  'versionStatus': 'SUBMITTED',
                  'wasRequired': true,
                  'files': [
                    {
                      'id': 303,
                      'fileName': 'IT_Architecture.pdf',
                      'contentType': 'application/pdf',
                      'scanStatus': 'READY',
                    },
                  ],
                },
              ],
              'blockers': const [],
              'mentorReviews': [
                {
                  'reviewerUserId': 99,
                  'reviewerName': 'ThS. Phạm Lan Anh',
                  'majorCode': 'MKT',
                  'decision': 'PENDING',
                },
              ],
            });
          }
          if (p == '/api/v1/projects/42') {
            return _json({
              'id': 42,
              'status': 'ACTIVE',
              'title': 'Đồ án IT_MKT',
            });
          }
          if (p == '/api/v1/projects/42/deliverables') return _json(const []);
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _app(FinalLockScreen(auth: auth, projectId: 42)),
        );
        await tester.pumpAndSettle();

        // Full 64-char SHA-256 and copy button present.
        expect(find.text(fullSha), findsOneWidget);
        expect(find.byKey(const Key('copy-sha256-btn')), findsOneWidget);

        // Primary supervisor confirm button is disabled while waiting Mentor MKT.
        final lockBtn = tester.widget<FilledButton>(
          find.byKey(const Key('supervisor-lock-final-btn')),
        );
        expect(lockBtn.onPressed, isNull);
        expect(
          find.textContaining('Đang chờ Mentor MKT xác nhận'),
          findsWidgets,
        );

        // All 3 interdisciplinary sections render cleanly.
        await tester.scrollUntilVisible(
          find.text('Phần Kỹ thuật (IT)'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Chung & Tích hợp'), findsOneWidget);
        expect(find.text('Phần Marketing (MKT)'), findsOneWidget);
        expect(find.text('Phần Kỹ thuật (IT)'), findsOneWidget);
        expect(find.text('DOCX'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'A11 / A12 / A29: Champion Box Voting keeps 1..5 rating axis on 1 single row at 320dp & 360dp',
      (tester) async {
        final auth = await _authed(_studentUser(), (request) async {
          final p = request.url.path;
          if (p == '/api/v1/projects/42/peer-evaluations/rounds') {
            return _json({
              'page': 1,
              'totalPages': 1,
              'totalCount': 1,
              'items': [
                {
                  'id': 7,
                  'projectId': 42,
                  'title': 'Đánh giá chéo Mốc 4',
                  'status': 'OPEN',
                  'canSubmit': true,
                  'mySubmissionStatus': 'DRAFT',
                  'roster': [
                    {
                      'userId': 12,
                      'fullName': 'Nguyễn Mai Anh',
                      'majorCode': 'MKT',
                    },
                    {
                      'userId': 13,
                      'fullName': 'Lê Quốc Nam',
                      'majorCode': 'SE',
                    },
                  ],
                },
              ],
            });
          }
          if (p == '/api/v1/projects/42/peer-evaluations/mine') {
            return _json({
              'roundId': 7,
              'status': 'DRAFT',
              'submission': {
                'concurrencyToken': 'tok-pe-7',
                'items': [
                  {
                    'targetUserId': 12,
                    'fullName': 'Nguyễn Mai Anh',
                    'majorCode': 'MKT',
                    'allocationPoints': 50,
                    'isChampionVote': true,
                    'scheduleScore': 4,
                    'qualityScore': 5,
                    'collabScore': 4,
                  },
                  {
                    'targetUserId': 13,
                    'fullName': 'Lê Quốc Nam',
                    'majorCode': 'SE',
                    'allocationPoints': 50,
                    'isChampionVote': false,
                    'scheduleScore': 4,
                    'qualityScore': 4,
                    'collabScore': 4,
                  },
                ],
              },
            });
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        for (final size in const [Size(320, 667), Size(360, 800)]) {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.binding.setSurfaceSize(size);
          await tester.pumpWidget(
            _app(
              PeerEvaluationScreen(
                key: ValueKey('peer-${size.width}'),
                auth: auth,
                projectId: 42,
                onChanged: () {},
              ),
              textScale: size.width == 360 ? 1.3 : 1.0,
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Đánh giá chéo Mốc 4'));
          await tester.pumpAndSettle();

          final b1 = find.byKey(const Key('box-axis-12-schedule-1'));
          final b5 = find.byKey(const Key('box-axis-12-schedule-5'));
          await tester.ensureVisible(b1);
          await tester.pumpAndSettle();
          final y1 = tester.getCenter(b1).dy;
          final y5 = tester.getCenter(b5).dy;
          expect(
            (y1 - y5).abs(),
            lessThan(2.0),
            reason:
                '1..5 axis buttons must stay on 1 single row at ${size.width}dp',
          );
          expect(tester.takeException(), isNull);
        }
        addTearDown(() => tester.binding.setSurfaceSize(null));
      },
    );

    testWidgets(
      'A19: StudentResultScreen shows 4-item readiness checklist & keeps FAP link accessible on 503',
      (tester) async {
        var failFap = false;
        final auth = await _authed(_studentUser(), (request) async {
          final p = request.url.path;
          if (p == '/api/v1/projects/42/external-result') {
            if (failFap) return _json({'message': 'FAP tạm gián đoạn'}, 503);
            return _json({
              'provider': 'FAP',
              'connectionStatus': 'NOT_CONNECTED',
              'fapPortalUrl': 'https://fap.fpt.edu.vn',
              'message': 'Tra cứu điểm học phần trực tiếp trên FAP.',
            });
          }
          if (p == '/api/v1/projects/42/final-submission/lock-status') {
            return _json({
              'lockWorkflowStatus': 'LOCKED',
              'status': 'LOCKED',
              'isLocked': true,
              'boxVotingStatus': 'CLOSED',
              'edunextReceipt': {
                'receiptCode': 'EDU-2026-24',
                'submittedAt': '2026-12-10T08:00:00Z',
              },
            });
          }
          if (p == '/api/v1/projects/42/review-gates') {
            return _json({
              'gates': [
                {'gateCode': 'G3', 'sequence': 3, 'status': 'PASSED'},
              ],
            });
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(StudentResultScreen(auth: auth, projectId: 42)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('fap-readiness-checklist')),
          findsOneWidget,
        );
        expect(find.text('Chặng 3 Đạt'), findsOneWidget);
        expect(find.text('Hoàn tất Box Voting'), findsOneWidget);
        expect(find.text('GVHD Xác nhận phiên bản cuối'), findsOneWidget);
        expect(find.text('Biên nhận nộp bài EduNext'), findsOneWidget);

        // When /final-submission/lock-status fails, never show fake unchecked lock rows.
        final partialAuth = await _authed(_studentUser(), (request) async {
          final p = request.url.path;
          if (p == '/api/v1/projects/42/external-result') {
            return _json({
              'provider': 'FAP',
              'connectionStatus': 'NOT_CONNECTED',
              'fapPortalUrl': 'https://fap.fpt.edu.vn',
            });
          }
          if (p == '/api/v1/projects/42/final-submission/lock-status') {
            return _json({'message': 'Unavailable'}, 503);
          }
          if (p == '/api/v1/projects/42/review-gates') {
            return _json({
              'gates': [
                {'gateCode': 'G3', 'sequence': 3, 'status': 'PASSED'},
              ],
            });
          }
          return _json({}, 404);
        });
        addTearDown(partialAuth.dispose);
        await tester.pumpWidget(
          _app(
            StudentResultScreen(
              auth: partialAuth,
              projectId: 42,
              key: const ValueKey('fap-no-fake-lock'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Chặng 3 Đạt'), findsOneWidget);
        expect(find.text('GVHD Xác nhận phiên bản cuối'), findsNothing);
        expect(find.text('Biên nhận nộp bài EduNext'), findsNothing);

        // On 503 error, direct FAP portal button remains available.
        failFap = true;
        await tester.pumpWidget(
          _app(
            StudentResultScreen(
              auth: auth,
              projectId: 42,
              key: const ValueKey('fap-503'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('open-fap-portal-offline-btn')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'A24 / P0-1 / P0-2: Octo-AI matches PDF/DOCX/TXT/MD copy without images & DefenseMock uses non-grading practice copy',
      (tester) async {
        final auth = await _authed(_studentUser(), (request) async {
          if (request.url.path.contains('/ai/conversations')) {
            return _json({'items': const []});
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(_app(AiHomeScreen(auth: auth, projectId: 42)));
        await tester.pumpAndSettle();
        expect(find.text('Kết quả đồ án (FAP)'), findsNothing);
        expect(find.textContaining('hình ảnh'), findsNothing);

        await tester.pumpWidget(
          _app(DefenseMockScreen(auth: auth, projectId: 42)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('không phải điểm chính thức'), findsWidgets);
        expect(find.textContaining('chấm trả lời'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'A25: SafeDocumentPreviewSheet blocks PENDING/SCANNING/QUARANTINED/FAILED BEFORE fetching bytes and hides raw MIME',
      (tester) async {
        var previewFetches = 0;
        var downloadFetches = 0;
        final auth = await _authed(_studentUser(), (request) async {
          if (request.url.path.endsWith('/safe-preview')) {
            previewFetches++;
            return _json({
              'previewMode': 'TEXT',
              'text': 'Nội dung báo cáo đã được xác nhận an toàn.',
            });
          }
          if (request.url.path.endsWith('/download')) {
            downloadFetches++;
            return http.Response.bytes(Uint8List.fromList([1, 2, 3]), 200);
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        for (final blockedStatus in const [
          'PENDING',
          'SCANNING',
          'QUARANTINED',
          'INFECTED',
          'FAILED',
        ]) {
          await tester.pumpWidget(
            _app(
              Scaffold(
                body: Builder(
                  builder: (context) => FilledButton(
                    key: ValueKey('open-$blockedStatus'),
                    onPressed: () => showSafeDocumentPreviewSheet(
                      context,
                      auth: auth,
                      fileName: 'BaoCao.docx',
                      contentType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                      scanStatus: blockedStatus,
                      safePreviewPath: '/api/v1/files/99/safe-preview',
                      binaryDownloadPath: '/api/v1/files/99/download',
                    ),
                    child: const Text('Mở'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.byKey(ValueKey('open-$blockedStatus')));
          await tester.pumpAndSettle();
          expect(
            previewFetches,
            0,
            reason: 'Must not fetch /safe-preview for $blockedStatus',
          );
          expect(
            downloadFetches,
            0,
            reason: 'Must not fetch /download for $blockedStatus',
          );
          expect(
            find.textContaining('application/vnd.openxmlformats'),
            findsNothing,
          );
          expect(find.text('DOCX'), findsWidgets);
          await tester.tap(find.byIcon(Icons.close).last);
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'A26 / A23: AdminPlatformOverviewSection NEVER shows fake 0 when /dashboards/me or email summary fails',
      (tester) async {
        final auth = await _authed(_adminUser(), (request) async {
          final p = request.url.path;
          if (p == '/api/v1/system') {
            return _json({'status': 'HEALTHY', 'version': '5.2.0'});
          }
          if (p == '/api/v1/dashboards/me') {
            return _json({'message': 'Service unavailable'}, 503);
          }
          if (p == '/api/v1/notifications/email-deliveries/summary') {
            return _json({'message': 'SMTP queue timeout'}, 503);
          }
          if (p == '/api/v1/security/roles') {
            return _json({'items': const [], 'totalCount': 6});
          }
          if (p == '/api/v1/security/audit-logs') {
            return _json({'items': const []});
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: AdminPlatformOverviewSection(auth: auth),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('0 người dùng'), findsNothing);
        expect(find.text('0 đã gửi · 0 chờ'), findsNothing);
        expect(find.text('Lỗi tải dữ liệu'), findsNWidgets(2));
        expect(find.textContaining('Không hiển thị số 0 giả'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'A29: 4-Viewport Matrix (390×844, 360×800@1.3x, 320×667@2.0x, 812×375 + 244dp keyboard) zero overflow',
      (tester) async {
        final auth = await _authed(_lecturerUser(), (request) async {
          if (request.url.path == '/api/v1/dashboards/supervisor') {
            return _json({
              'workload': {
                'assignedProjects': 3,
                'profileMaxActiveProjects': 5,
                'hasProfile': true,
                'isAvailable': true,
              },
              'pendingProgressReviews': 2,
              'overdueTasks': 1,
              'projects': {
                'items': const [],
                'page': 1,
                'totalPages': 1,
                'totalCount': 0,
              },
            });
          }
          if (request.url.path == '/api/v1/supervisors/me/triage-queue') {
            return _json({
              'totalCount': 1,
              'items': [
                {
                  'id': 1,
                  'kind': 'FINAL_MENTOR_CHECK',
                  'title': 'Kiểm tra phần MKT · Nhóm DN24',
                  'status': 'PENDING',
                  'severity': 'HIGH',
                  'projectId': 42,
                },
              ],
            });
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        final matrix = <(Size, double, EdgeInsets)>[
          (const Size(390, 844), 1.0, EdgeInsets.zero),
          (const Size(360, 800), 1.3, EdgeInsets.zero),
          (const Size(320, 667), 2.0, EdgeInsets.zero),
          (const Size(812, 375), 1.0, const EdgeInsets.only(bottom: 244)),
        ];

        for (final (size, scale, insets) in matrix) {
          await tester.binding.setSurfaceSize(size);
          await tester.pumpWidget(
            _app(
              Scaffold(
                body: SupervisorDashboardScreen(
                  auth: auth,
                  onChanged: () {},
                  onOpenProjects: () {},
                ),
              ),
              textScale: scale,
              viewInsets: insets,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'SupervisorDashboard overflowed at $size @ ${scale}x',
          );
        }

        // Landscape keyboard sheet test (812×375 + 244dp keyboard) on MeetingNotesSheet.
        await tester.binding.setSurfaceSize(const Size(812, 375));
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  key: const Key('open-notes-sheet'),
                  onPressed: () => showMeetingNotesSheet(
                    context,
                    initialNotes: 'Ghi chú tuần 8',
                    initialMinutes: 'Biên bản chi tiết',
                    initialDecisions: 'Chốt giao diện Academic 02',
                    initialBlockers: '',
                  ),
                  child: const Text('Mở biên bản'),
                ),
              ),
            ),
            viewInsets: const EdgeInsets.only(bottom: 244),
          ),
        );
        await tester.tap(find.byKey(const Key('open-notes-sheet')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('meeting-notes-save-btn')), findsOneWidget);
        expect(tester.takeException(), isNull);

        addTearDown(() => tester.binding.setSurfaceSize(null));
      },
    );
  });
}
