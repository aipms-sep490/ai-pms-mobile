import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/auth/force_change_password_screen.dart';
import 'package:ai_pms_mobile/features/auth/forgot_password_screen.dart';
import 'package:ai_pms_mobile/features/auth/reset_password_screen.dart';
import 'package:ai_pms_mobile/features/auth/sign_in_screen.dart';
import 'package:ai_pms_mobile/features/chat/chat_screen.dart';
import 'package:ai_pms_mobile/features/collaboration/project_channels_screen.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/gate_detail_screen.dart';
import 'package:ai_pms_mobile/features/meetings/meeting_editor_screen.dart';
import 'package:ai_pms_mobile/features/meetings/video_meeting_screen.dart';
import 'package:ai_pms_mobile/features/profile/profile_screen.dart';
import 'package:ai_pms_mobile/features/results/student_result_screen.dart';
import 'package:ai_pms_mobile/features/supervisor/supervisor_screens.dart';
import 'package:ai_pms_mobile/features/workspace/project_quick_actions_screen.dart';
import 'package:ai_pms_mobile/features/workspace/project_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/safe_document_preview_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

/// Certifies zero RenderFlex overflows and zero layout exceptions across two
/// extreme responsive viewports:
/// 1. Compact accessibility phone: `320 x 667` @ `textScale = 2.0`
/// 2. Landscape phone with soft keyboard open: `812 x 375` with `viewInsets.bottom = 244`
Future<void> _pumpAndCertifyZeroOverlap(
  WidgetTester tester,
  Widget screen, {
  required String label,
}) async {
  final viewports = [
    (
      name: '320dp@2.0x',
      size: const Size(320, 667),
      textScale: 2.0,
      imeBottom: 0.0,
    ),
    (
      name: '812x375+IME',
      size: const Size(812, 375),
      textScale: 1.0,
      imeBottom: 244.0,
    ),
  ];

  final errors = <FlutterErrorDetails>[];
  final previousOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    errors.add(details);
  };
  try {
    for (final vp in viewports) {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = vp.size;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(vp.textScale),
              viewInsets: EdgeInsets.only(bottom: vp.imeBottom),
            ),
            child: child!,
          ),
          home: screen,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      final uncaught = tester.takeException();
      expect(
        uncaught,
        isNull,
        reason: '$label threw uncaught exception at ${vp.name}: $uncaught',
      );
      expect(
        errors,
        isEmpty,
        reason:
            '$label triggered FlutterError/overflow at ${vp.name}: ${errors.map((e) => e.exceptionAsString()).join('\n')}',
      );
    }
  } finally {
    FlutterError.onError = previousOnError;
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }
}

Future<AuthController> _mockAuth(
  Map<String, dynamic> user,
  Future<http.Response> Function(http.Request) handler,
) async {
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return json({...loginFixture(), 'user': user});
      }
      if (request.url.path == '/api/v1/auth/me') return json(user);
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

void main() {
  testWidgets(
    'Zero-Overlap Matrix Part 1: Auth screens & Student/Supervisor Dashboards',
    (tester) async {
      final anonApi = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((_) async => json({}, 404)),
      );
      final anonAuth = AuthController(
        api: anonApi,
        storage: MemoryRefreshTokenStore(),
        ownsApi: true,
      );
      addTearDown(anonAuth.dispose);

      await _pumpAndCertifyZeroOverlap(
        tester,
        SignInScreen(auth: anonAuth),
        label: 'SignInScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        ForgotPasswordScreen(auth: anonAuth),
        label: 'ForgotPasswordScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        ResetPasswordScreen(auth: anonAuth),
        label: 'ResetPasswordScreen',
      );

      final studentAuth = await _mockAuth(
        {
          'id': 17,
          'email': 'student@example.test',
          'fullName': 'Nguyễn Hoàng Long Minh',
          'roles': ['STUDENT'],
        },
        (request) async {
          if (request.url.path == '/api/v1/dashboards/student') {
            return json({
              'semester': {'id': 1, 'code': 'FA26', 'name': 'Fall 2026'},
              'project': null,
              'teamId': null,
              'nextActions': [],
            });
          }
          return json(pageFixture([]));
        },
      );
      addTearDown(studentAuth.dispose);

      await _pumpAndCertifyZeroOverlap(
        tester,
        ForceChangePasswordScreen(auth: studentAuth),
        label: 'ForceChangePasswordScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        Scaffold(
          body: DashboardScreen(auth: studentAuth, onChanged: () {}),
        ),
        label: 'DashboardScreen (Student P09 onboarding)',
      );
    },
  );

  testWidgets(
    'Zero-Overlap Matrix Part 2: Project Bento, Supervisor Detail, Results & Gates',
    (tester) async {
      final auth = await _mockAuth(
        {
          'id': 88,
          'email': 'sup@example.test',
          'fullName': 'TS. Phạm Thị Hương Giang',
          'roles': ['LECTURER'],
        },
        (request) async {
          final p = request.url.path;
          if (p == '/api/v1/projects/1') {
            return json({
              'id': 1,
              'code': 'SEP490-G28',
              'title': 'Hệ thống quản lý đồ án liên ngành AI-PMS',
              'status': 'ACTIVE',
              'teamId': 4,
              'majors': [
                {'majorId': 1, 'majorName': 'Kỹ thuật phần mềm'},
                {'majorId': 2, 'majorName': 'Digital Marketing'},
              ],
            });
          }
          if (p == '/api/v1/milestones/project/1') {
            return json([
              {
                'id': 10,
                'projectId': 1,
                'title': 'Mốc G2 — Kiểm duyệt giữa kỳ',
                'status': 'IN_PROGRESS',
                'dueDate': '2026-12-01',
                'progressPercent': 65,
              },
            ]);
          }
          if (p == '/api/v1/projects/1/result') {
            return json({
              'isPublished': true,
              'schemeName': 'Liên ngành IT + MKT 2026',
              'outcome': 'FAIL',
              'totalScore': 5.85,
              'commonScore': 6.40,
              'majorAggregate': 3.75,
              'weights': {'process': 0.2, 'cold': 0.3, 'defense': 0.5},
              'warnings': [
                'Điểm thành phần chuyên ngành dưới ngưỡng 4.00 theo POL-01.',
              ],
              'publishedFeedback': [
                {
                  'authorName': 'Hội đồng SE-01',
                  'content': 'Cần hoàn thiện kiểm thử tích hợp.',
                },
              ],
            });
          }
          if (p == '/api/v1/projects/1/review-gates/G2/checklist') {
            return json({
              'gateCode': 'G2',
              'gateName': 'Cổng thẩm định G2',
              'status': 'REVISE_REQUIRED',
              'blockers': ['Còn 1 nhận xét CRITICAL chưa xử lý'],
              'items': [
                {
                  'id': 1,
                  'title': 'Đặc tả SRS & ERD hoàn chỉnh',
                  'isRequired': true,
                  'status': 'PENDING',
                  'latestFileId': 55,
                  'latestFileName': 'SRS_v3.pdf',
                  'scanStatus': 'READY',
                },
              ],
            });
          }
          if (p == '/api/v1/projects/1/hub/gates/G2/anchored-comments') {
            return json([]);
          }
          if (p == '/api/v1/projects/1/hub/pinned-resources' ||
              p == '/api/v1/projects/1/deliverables' ||
              p == '/api/v1/projects/1/result/history' ||
              p == '/api/v1/projects/1/defense-sessions' ||
              p == '/api/v1/academic/department-documents') {
            return json([]);
          }
          if (p == '/api/v1/projects/1/cold/progress') {
            return json({
              'ready': false,
              'submittedReports': 1,
              'visibleReports': 3,
            });
          }
          if (p == '/api/v1/projects/1/files') {
            return json(pageFixture([]));
          }
          return json(pageFixture([]));
        },
      );
      addTearDown(auth.dispose);

      await _pumpAndCertifyZeroOverlap(
        tester,
        ProjectScreen(auth: auth, id: 1, onChanged: () {}),
        label: 'ProjectScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        SupervisorProjectDetailScreen(
          auth: auth,
          projectId: 1,
          onChanged: () {},
        ),
        label: 'SupervisorProjectDetailScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        StudentResultScreen(auth: auth, projectId: 1),
        label: 'StudentResultScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        GateDetailScreen(auth: auth, projectId: 1, gateCode: 'G2'),
        label: 'GateDetailScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        ProjectTrackingScreen(auth: auth, projectId: 1),
        label: 'ProjectTrackingScreen',
      );
    },
  );

  testWidgets(
    'Zero-Overlap Matrix Part 3: Meetings, Video Lobby, Chat, Channels, Profile & Safe Preview',
    (tester) async {
      final auth = await _mockAuth(
        {
          'id': 17,
          'email': 'student@example.test',
          'fullName': 'Nguyễn Văn A',
          'roles': ['STUDENT'],
        },
        (request) async {
          final p = request.url.path;
          if (p == '/api/v1/meetings/5/video/session') {
            return json({
              'session': {'status': 'CREATED'},
              'capabilities': {
                'canJoin': false,
                'canStart': true,
                'canEnd': false,
              },
              'denialReasons': ['VIDEO_SESSION_NOT_STARTED'],
            });
          }
          if (p == '/api/v1/chat/conversations') {
            return json({
              'items': [
                {
                  'id': '101',
                  'title': 'Nhóm Đồ án Liên ngành AI-PMS',
                  'type': 'PROJECT',
                  'unreadCount': 3,
                  'updatedAt': '2026-11-16T08:00:00Z',
                  'lastMessage': {
                    'body': 'Nhớ nộp SRS trước 23:59 tối nay nhé mọi người!',
                  },
                },
              ],
              'hasMore': false,
            });
          }
          if (p == '/api/v1/chat/conversations/101') {
            return json({
              'id': '101',
              'title': 'Nhóm Đồ án Liên ngành AI-PMS',
              'projectId': 1,
              'canSend': true,
              'version': 1,
            });
          }
          if (p == '/api/v1/chat/conversations/101/messages') {
            return json({
              'items': [
                {
                  'id': '901',
                  'sequence': '1',
                  'senderId': '18',
                  'senderName': 'Trần Thị B',
                  'body': 'Nhớ kiểm tra bản xem trước an toàn trước khi khóa.',
                  'createdAt': '2026-11-16T08:00:00Z',
                },
              ],
              'hasMore': false,
            });
          }
          if (p == '/api/v1/chat/conversations/101/read') {
            return http.Response('', 204);
          }
          if (p == '/api/v1/projects/1/hub/channels/GENERAL') {
            return json({
              'messages': [
                {
                  'id': 1,
                  'senderId': 18,
                  'senderFullName': 'Trần Thị B',
                  'body': 'Đã cập nhật API thiết kế và kiểm thử xong.',
                  'createdAt': '2026-11-16T08:00:00Z',
                },
              ],
            });
          }
          if (p == '/api/v1/users/me/avatar/metadata') {
            return json({'hasAvatar': false});
          }
          if (p == '/api/v1/auth/external-logins') return json([]);
          if (p == '/api/v1/users/me/academic-profile') {
            return json({
              'studentCode': 'SE180123',
              'departmentName': 'Kỹ thuật phần mềm',
              'majorName': 'Software Engineering',
              'classCode': 'SE1801',
              'status': 'PENDING',
            });
          }
          if (p == '/api/v1/files/55/safe-preview') {
            return json({
              'kind': 'DOCX',
              'paragraphs': [
                'Nội dung tài liệu kiểm thử an toàn trên màn hình hẹp 320dp.',
              ],
              'sheets': [],
              'truncated': false,
            });
          }
          return json({}, 404);
        },
      );
      addTearDown(auth.dispose);

      await _pumpAndCertifyZeroOverlap(
        tester,
        MeetingEditorScreen(auth: auth, projectId: 1),
        label: 'MeetingEditorScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        VideoMeetingScreen(auth: auth, meetingId: 5),
        label: 'VideoMeetingScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        ChatInboxScreen(auth: auth),
        label: 'ChatInboxScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        ChatThreadScreen(auth: auth, id: '101'),
        label: 'ChatThreadScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        ProjectChannelsScreen(auth: auth, projectId: 1, projectTitle: 'AI-PMS'),
        label: 'ProjectChannelsScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        Scaffold(body: ProfileScreen(auth: auth)),
        label: 'ProfileScreen',
      );
      await _pumpAndCertifyZeroOverlap(
        tester,
        Scaffold(
          body: SafeDocumentPreviewSheet(
            auth: auth,
            fileName: 'BaoCao_G2_2026.docx',
            scanStatus: 'READY',
            safePreviewPath: '/api/v1/files/55/safe-preview',
            binaryDownloadPath: '/api/v1/files/55/download',
          ),
        ),
        label: 'SafeDocumentPreviewSheet',
      );
    },
  );

  testWidgets(
    'WCAG 2.1 AA Automated Guidelines: tap targets, labels and text contrast on upgraded screens',
    (tester) async {
      final anonApi = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((_) async => json({}, 404)),
      );
      final anonAuth = AuthController(
        api: anonApi,
        storage: MemoryRefreshTokenStore(),
        ownsApi: true,
      );
      addTearDown(anonAuth.dispose);

      for (final screen in [
        SignInScreen(auth: anonAuth),
        ResetPasswordScreen(auth: anonAuth),
      ]) {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(theme: buildAppTheme(), home: screen),
          );
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        } finally {
          handle.dispose();
        }
      }
    },
  );
}
