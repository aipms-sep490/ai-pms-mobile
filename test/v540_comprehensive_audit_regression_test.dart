import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/auth/project_role_context.dart';
import 'package:ai_pms_mobile/core/network/offline_cache_store.dart';
import 'package:ai_pms_mobile/core/push/push_notification_service.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/core/routing/deep_link_router.dart';
import 'package:ai_pms_mobile/core/update/apk_update_service.dart';
import 'package:ai_pms_mobile/core/upload_policy_helper.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/auth/password_policy.dart';
import 'package:ai_pms_mobile/features/auth/reset_password_screen.dart';
import 'package:ai_pms_mobile/features/chat/chat_screen.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/dashboard/portfolio_dashboard_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/gate_detail_screen.dart';
import 'package:ai_pms_mobile/features/lecturer/lecturer_health_heatmap_screen.dart';
import 'package:ai_pms_mobile/features/meetings/meeting_editor_screen.dart';
import 'package:ai_pms_mobile/features/peer_eval/champion_box_voting_screen.dart';
import 'package:ai_pms_mobile/features/workspace/inbox_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

const _studentLeader = <String, dynamic>{
  'id': 17,
  'email': 'leader.v54@fpt.edu.vn',
  'fullName': 'Nguyễn Văn Trưởng',
  'roles': ['STUDENT'],
  'isActive': true,
};

const _lecturerPrimary = <String, dynamic>{
  'id': 42,
  'email': 'gvhd.v54@fpt.edu.vn',
  'fullName': 'TS. Lê Minh Đức',
  'roles': ['LECTURER'],
  'isActive': true,
};

const _deptStaffLead = <String, dynamic>{
  'id': 88,
  'email': 'staff.se@fpt.edu.vn',
  'fullName': 'ThS. Trần Bộ Môn',
  'roles': ['DEPARTMENT_STAFF'],
  'departmentId': 5,
  'isActive': true,
};

const _adminAccount = <String, dynamic>{
  'id': 1,
  'email': 'admin.v54@fpt.edu.vn',
  'fullName': 'Quản trị AI-PMS',
  'roles': ['ADMIN'],
  'isActive': true,
};

Widget _themed(Widget home, {double textScale = 1.0}) => MaterialApp(
  theme: buildAppTheme(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(textScale),
      disableAnimations: true,
    ),
    child: child!,
  ),
  home: home,
);

Future<AuthController> _signedInAuth(
  Future<http.Response> Function(http.Request) handler, {
  Map<String, dynamic> account = _studentLeader,
}) async {
  OfflineCacheStore.instance.wipeAll();
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((request) async {
      if (request.url.path == '/api/v1/auth/login') {
        return json({...loginFixture(), 'user': account});
      }
      if (request.url.path == '/api/v1/auth/me') {
        return json(account);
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
  addTearDown(auth.dispose);
  await auth.signIn(account['email'] as String, 'StrongPass123!');
  return auth;
}

void main() {
  group(
    'Wave 1 — Push Payloads, Password Policy, Upload Policy, RBAC & ABI',
    () {
      test('P0-W1-1: PushNotificationPayload allows idless top-level types and rejects invalid unknown types', () {
        for (final type in const [
          'INBOX',
          'CHAT_INBOX',
          'CALENDAR',
          'MEETING',
          'STAGE_REVIEW_SESSION',
        ]) {
          final parsed = PushNotificationPayload.fromMap({
            'entityType': type,
            'entityId': 0,
            'title': 'Thông báo $type',
          });
          expect(parsed, isNotNull, reason: '$type with entityId=0 must parse');
          expect(parsed!.entityType, type);
          expect(parsed.entityId, 0);
        }

        expect(
          PushNotificationPayload.fromMap({
            'entityType': 'TASK',
            'entityId': 0,
          }),
          isNull,
        );
        expect(
          PushNotificationPayload.fromMap({'entityType': '', 'entityId': 12}),
          isNull,
        );
      });

      test('P0-W1-2: PasswordPolicy enforces BE 10..128 + upper/lower/digit/special rules', () {
        expect(PasswordPolicy.validateNewPassword('12345678'), isNotNull);
        expect(PasswordPolicy.validateNewPassword('Aa1!56789'), isNotNull);
        expect(PasswordPolicy.validateNewPassword('alllowercase1!'), isNotNull);
        expect(PasswordPolicy.validateNewPassword('ALLUPPERCASE1!'), isNotNull);
        expect(PasswordPolicy.validateNewPassword('NoDigitsHere!'), isNotNull);
        expect(PasswordPolicy.validateNewPassword('NoSpecialChar1'), isNotNull);
        expect(
          PasswordPolicy.validateNewPassword('${'A' * 129}a1!'),
          isNotNull,
        );
        expect(
          PasswordPolicy.validateNewPassword(
            'StrongPass123!',
            currentPassword: 'StrongPass123!',
          ),
          isNotNull,
        );

        expect(PasswordPolicy.validateNewPassword('Aa1!567890'), isNull);
        expect(PasswordPolicy.isStrong('Aa1!${'x' * 124}'), isTrue);
      });

      test('P0-W2-1: UploadPolicyHelper maps canonical BE MIME types and rejects oversized/disallowed files', () {
        final okPdf = UploadPolicyHelper.validateProjectFile(
          'BaoCao_G1.PDF',
          1024,
        );
        expect(okPdf.error, isNull);
        expect(okPdf.mimeType, 'application/pdf');

        final okDocx = UploadPolicyHelper.validateProjectFile('srs.docx', 2048);
        expect(okDocx.error, isNull);
        expect(
          okDocx.mimeType,
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        );

        expect(
          UploadPolicyHelper.validateProjectFile(
            'video.mp4',
            UploadPolicyHelper.maxProjectFileBytes,
          ).error,
          isNull,
        );
        expect(
          UploadPolicyHelper.validateProjectFile(
            'video.mp4',
            UploadPolicyHelper.maxProjectFileBytes + 1,
          ).error,
          contains('20 MB'),
        );

        expect(
          UploadPolicyHelper.validateProjectFile('malware.exe', 100).error,
          isNotNull,
        );
        expect(
          UploadPolicyHelper.validateProjectFile('photo.webp', 100).error,
          isNotNull,
        );
        expect(
          UploadPolicyHelper.validateProjectFile('empty.pdf', 0).error,
          isNotNull,
        );
      });

      test('P1-W1-1: ProjectRoleContext reads nested academicScope.leadDepartmentId and fails closed', () async {
        final authLead = await _signedInAuth(
          (req) async => json({}),
          account: _deptStaffLead,
        );

        final leadCtx = await ProjectRoleContext.resolve(
          authLead,
          101,
          project: {
            'id': 101,
            'academicScope': {'leadDepartmentId': 5},
          },
          team: {'members': const <Object?>[]},
        );
        expect(leadCtx.isLeadDepartmentStaff, isTrue);
        expect(leadCtx.isParticipatingDepartmentStaff, isFalse);
        expect(leadCtx.canOpenMilestone4Voting, isTrue);

        final participatingCtx = await ProjectRoleContext.resolve(
          authLead,
          102,
          project: {
            'id': 102,
            'academicScope': {'leadDepartmentId': 99},
          },
          team: {'members': const <Object?>[]},
        );
        expect(participatingCtx.isLeadDepartmentStaff, isFalse);
        expect(participatingCtx.isParticipatingDepartmentStaff, isTrue);
        expect(participatingCtx.canOpenMilestone4Voting, isFalse);

        final unknownScopeCtx = await ProjectRoleContext.resolve(
          authLead,
          103,
          project: {'id': 103},
          team: {'members': const <Object?>[]},
        );
        expect(unknownScopeCtx.isLeadDepartmentStaff, isFalse);
      });

      test('P1-W1-2: DeepLinkRouter matches WEEKLY_FOCUS before TASK without shadowing', () {
        expect(
          DeepLinkRouter.labelForKind('WEEKLY_FOCUS_TASK'),
          'Trọng tâm tuần',
        );
        expect(DeepLinkRouter.labelForKind('WEEKLY_FOCUS'), 'Trọng tâm tuần');
        expect(DeepLinkRouter.labelForKind('TASK'), 'Công việc');
        expect(
          DeepLinkRouter.iconForKind('WEEKLY_FOCUS_TASK'),
          Icons.star_outline_rounded,
        );
      });

      test('P1-W1-3: ApkUpdateService picks device ABI asset (armeabi-v7a / x86_64) over wrong arm64', () async {
        final releasePayload = {
          'tag_name': 'v9.9.9',
          'html_url': 'https://github.com/org/repo/releases/tag/v9.9.9',
          'assets': [
            {
              'name': 'app-arm64-v8a-release.apk',
              'browser_download_url': 'https://github.com/org/repo/releases/download/v9.9.9/app-arm64-v8a-release.apk',
              'size': 20000000,
            },
            {
              'name': 'app-x86_64-release.apk',
              'browser_download_url': 'https://github.com/org/repo/releases/download/v9.9.9/app-x86_64-release.apk',
              'size': 21000000,
            },
            {
              'name': 'app-armeabi-v7a-release.apk',
              'browser_download_url': 'https://github.com/org/repo/releases/download/v9.9.9/app-armeabi-v7a-release.apk',
              'size': 19000000,
            },
          ],
        };

        final x86Service = ApkUpdateService(
          client: MockClient((_) async => json(releasePayload)),
          releasesApiUrl:
              'https://api.github.com/repos/org/repo/releases/latest',
          currentVersion: '1.4.5+21',
          supportedAbisProvider: () async => const ['x86_64', 'x86'],
        );
        addTearDown(x86Service.dispose);
        final x86Info = await x86Service.checkForUpdate(force: true);
        expect(x86Info, isNotNull);
        expect(x86Info!.assetName, 'app-x86_64-release.apk');

        final arm32Service = ApkUpdateService(
          client: MockClient((_) async => json(releasePayload)),
          releasesApiUrl:
              'https://api.github.com/repos/org/repo/releases/latest',
          currentVersion: '1.4.5+21',
          supportedAbisProvider: () async => const ['armeabi-v7a'],
        );
        addTearDown(arm32Service.dispose);
        final arm32Info = await arm32Service.checkForUpdate(force: true);
        expect(arm32Info!.assetName, 'app-armeabi-v7a-release.apk');
      });

      test('P2-W1-1: OfflineCacheStore enforces UTF-8 byte budget for Vietnamese multi-byte text', () async {
        String? writtenPayload;
        final memPersist = _TestCachePersistence(
          onWrite: (_, data) => writtenPayload = data,
        );
        final store = OfflineCacheStore()..configurePersistence(memPersist);
        final hugeVietnamese = 'Đồ án tốt nghiệp FPTU ' * 10500;
        expect(hugeVietnamese.length, lessThan(store.maxPersistedBytesPerUser));
        expect(
          utf8.encode(hugeVietnamese).length,
          greaterThan(store.maxPersistedBytesPerUser),
        );
        store.save(17, 'student_dashboard', 'huge_vn_entry', {
          'payload': hugeVietnamese,
        });
        await Future<void>.delayed(Duration.zero);
        expect(writtenPayload, isNull);
      });
    },
  );

  group('Wave 2 — Dashboard Empty EduNext Receipt, Overdue Badge & Meeting REMOTE', () {
    testWidgets(
      'P0-W2-4 & P2-2: Non-null empty edunextReceipt keeps EduNext reminder visible and negative due renders Quá hạn',
      (tester) async {
        final view = tester.view;
        view.physicalSize = const Size(412, 1600);
        view.devicePixelRatio = 1.0;
        addTearDown(view.resetPhysicalSize);
        addTearDown(view.resetDevicePixelRatio);

        final now = DateTime.now().toUtc();
        final overdueAt = now
            .subtract(const Duration(minutes: 45))
            .toIso8601String();

        final auth = await _signedInAuth((req) async {
          final path = req.url.path;
          if (path == '/api/v1/dashboards/student') {
            return json({
              'asOfUtc': now.toIso8601String(),
              'context': {
                'selectedSemester': {'id': 1, 'name': 'Fall 2026'},
                'currentTeam': {'id': 3, 'name': 'Nhóm SE-MKT'},
                'academic': {'issues': const <Object?>[]},
              },
              'project': {
                'id': 7,
                'code': 'PRJ-V54',
                'title': 'Hệ thống quản lý đồ án FPTU',
                'status': 'ACTIVE',
                'supervisorName': 'TS. Lê Minh Đức',
                'progressPercentage': 80,
              },
              'unreadNotifications': 0,
              'assignedOpenTasks': 2,
              'assignedOverdueTasks': 1,
              'taskDeadlines': [
                {
                  'id': 99,
                  'title': 'Hoàn thiện báo cáo Mốc 4',
                  'status': 'IN_PROGRESS',
                  'dueAt': overdueAt,
                  'isOverdue': true,
                },
              ],
              'milestoneDeadlines': const <Object?>[],
            });
          }
          if (path == '/api/v1/projects/7/final-submission/lock-status') {
            return json({
              'lockWorkflowStatus': 'CONFIRMED',
              'boxVotingStatus': 'CLOSED',
              // Real BE returns non-null object with all-null fields before submission!
              'edunextReceipt': {
                'submissionUrl': null,
                'note': null,
                'submittedAt': null,
              },
            });
          }
          if (path == '/api/v1/projects/7/peer-evaluations/rounds') {
            return json({'items': const <Object?>[]});
          }
          if (path == '/api/v1/me/action-center') {
            return json({
              'items': [
                {
                  'id': 99,
                  'kind': 'TASK',
                  'entityId': 99,
                  'projectId': 7,
                  'title': 'Hoàn thiện báo cáo Mốc 4',
                  'dueAt': overdueAt,
                  'urgency': 'URGENT',
                },
              ],
              'totalCount': 1,
            });
          }
          return json({'items': const <Object?>[]});
        });

        await tester.pumpWidget(
          _themed(Scaffold(body: DashboardScreen(auth: auth))),
        );
        await tester.pumpAndSettle();

        // Negative due delta renders Quá hạn (not "Còn 0 phút")
        expect(find.textContaining('Quá hạn'), findsWidgets);
        // Non-null empty edunextReceipt keeps EduNext handover reminder visible
        expect(find.textContaining('EduNext'), findsWidgets);
      },
    );

    testWidgets(
      'P0-W2-2: MeetingEditorScreen sends meetingDeliveryMode=REMOTE (not ONLINE) and validates https link',
      (tester) async {
        final view = tester.view;
        view.physicalSize = const Size(412, 1000);
        view.devicePixelRatio = 1.0;
        addTearDown(view.resetPhysicalSize);
        addTearDown(view.resetDevicePixelRatio);

        Map<String, dynamic>? capturedBody;
        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/projects/7/meetings' &&
              req.method == 'POST') {
            capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
            return json({'id': 501, 'title': capturedBody!['title']});
          }
          return json({});
        });

        await tester.pumpWidget(
          _themed(MeetingEditorScreen(auth: auth, projectId: 7)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextFormField).first,
          'Họp chốt kiến trúc tuần 8',
        );

        // Select External Link chip so the URL field becomes visible
        final externalChip = find.text('Liên kết ngoài');
        await tester.ensureVisible(externalChip);
        await tester.tap(externalChip);
        await tester.pumpAndSettle();

        // Enter invalid http:// URL first — must block submit
        final urlFields = find.byType(TextFormField);
        await tester.enterText(urlFields.last, 'http://insecure.meet/room');
        final submitBtn = find.byKey(const Key('meeting-save-btn'));
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(capturedBody, isNull);
        expect(
          find.text('Nhập liên kết https hợp lệ (phải bắt đầu bằng https://).'),
          findsOneWidget,
        );

        // Fix URL to https:// and submit — must send meetingDeliveryMode == 'REMOTE'
        await tester.enterText(
          urlFields.last,
          'https://meet.google.com/abc-defg-hij',
        );
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(capturedBody, isNotNull);
        expect(capturedBody!['meetingDeliveryMode'], 'REMOTE');
        expect(capturedBody!['videoChannel'], 'EXTERNAL_LINK');
      },
    );
  });

  group('Wave 3 — Gate String IDs, 2-Step PDF Token & Box Voting Exact Threshold', () {
    testWidgets(
      'P0-W3-1 & P0-W3-3: GateDetailScreen handles real BE string requirement IDs without crashing',
      (tester) async {
        final summaryCalls = <Uri>[];
        final auth = await _signedInAuth((req) async {
          final p = req.url.path;
          if (p == '/api/v1/projects/1/review-gates') {
            return json({
              'items': [
                {
                  'id': 10,
                  'gateCode': 'G1',
                  'title': 'Chặng 1 — Khởi tạo & SRS',
                  'status': 'SUBMITTED',
                  'requirements': [
                    {
                      // Real BE StudentGateRequirementDto.Id is a string!
                      'id': '401',
                      'requirementCode': 'SRS_DOC',
                      'title': 'Tài liệu đặc tả SRS',
                      'required': true,
                      'latestVersion': {
                        'id': 801,
                        'versionNumber': 1,
                        'fileName': 'SRS_v1.pdf',
                        'contentType': 'application/pdf',
                      },
                    },
                    {
                      'id': '402',
                      'requirementCode': 'DEMO_LINK',
                      'title': 'Liên kết Figma nguyên mẫu',
                      'required': false,
                      'latestVersion': {
                        'id': 802,
                        'versionNumber': 1,
                        'isLinkOnlyArtifact': true,
                        'externalUrl': 'https://figma.com/file/abc',
                        'fileName': 'Figma Prototype',
                      },
                    },
                  ],
                },
              ],
            });
          }
          if (p == '/api/v1/projects/1/review-gates/G1/checklist') {
            return json({'items': const <Object?>[]});
          }
          if (p == '/api/v1/projects/1/document-annotations/summary') {
            summaryCalls.add(req.url);
            return json({'targets': const <Object?>[]});
          }
          if (p == '/api/v1/projects/1/stage-review-sessions') {
            return json({'items': const <Object?>[]});
          }
          if (p == '/api/v1/projects/1/external-portals') {
            return json({'flmUrl': 'https://flm.fpt.edu.vn'});
          }
          if (p == '/api/v1/projects/1') {
            return json({
              'id': 1,
              'status': 'ACTIVE',
              'supervisors': [
                {
                  'userId': 42,
                  'role': 'PRIMARY',
                  'fullName': 'TS. Lê Minh Đức',
                },
              ],
            });
          }
          return json({'items': const <Object?>[]});
        }, account: _lecturerPrimary);

        await tester.pumpWidget(
          _themed(GateDetailScreen(auth: auth, projectId: 1, gateCode: 'G1')),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Tài liệu đặc tả SRS'), findsOneWidget);
        expect(find.text('Liên kết Figma nguyên mẫu'), findsOneWidget);
        expect(summaryCalls, isNotEmpty);
        final gateSummaryCall = summaryCalls.firstWhere(
          (u) => u.queryParameters['targetType'] == 'GATE_EVIDENCE',
        );
        expect(gateSummaryCall.queryParameters['targetIds'], contains('401'));
      },
    );

    testWidgets(
      'P0-E2E-1: GateDetailScreen falls back cleanly to gate requirements when /checklist returns 403 (unpublished draft for student)',
      (tester) async {
        final auth = await _signedInAuth((req) async {
          final p = req.url.path;
          if (p == '/api/v1/projects/1/review-gates') {
            return json({
              'items': [
                {
                  'id': 10,
                  'gateCode': 'G1',
                  'title': 'Chặng 1 — Khởi tạo & SRS',
                  'status': 'PLANNED',
                  'requirements': [
                    {
                      'id': '501',
                      'title': 'Bản đặc tả SRS phiên bản 1',
                      'isMandatory': true,
                    },
                  ],
                },
              ],
            });
          }
          if (p == '/api/v1/projects/1/review-gates/G1/checklist') {
            return json({
              'code': 'SCOPE_ACCESS_DENIED',
              'detail': 'Checklist is not published yet.',
            }, 403);
          }
          if (p == '/api/v1/projects/1/document-annotations/summary') {
            return json({'targets': const <Object?>[]});
          }
          return json({'items': const <Object?>[]});
        });

        await tester.pumpWidget(
          _themed(GateDetailScreen(auth: auth, projectId: 1, gateCode: 'G1')),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Bản đặc tả SRS phiên bản 1'), findsOneWidget);
        expect(find.textContaining('không thuộc phạm vi'), findsNothing);
      },
    );

    testWidgets(
      'P1-W3-1: PeerEvaluationScreen enforces exact integer pts * N < 70 threshold and Admin fail-closed',
      (tester) async {
        var putDraftCalls = 0;
        final auth = await _signedInAuth((req) async {
          final p = req.url.path;
          if (p == '/api/v1/projects/1/peer-evaluations/rounds') {
            return json({
              'items': [
                {
                  'id': 55,
                  'title': 'Đánh giá chéo Mốc 4',
                  'status': 'OPEN',
                  'canSubmit': true,
                  'roster': [
                    {'userId': 17, 'fullName': 'Nguyễn Văn Trưởng'},
                    {'userId': 18, 'fullName': 'SV Một'},
                    {'userId': 19, 'fullName': 'SV Hai'},
                    {'userId': 20, 'fullName': 'SV Ba'},
                  ],
                },
              ],
              'page': 1,
              'totalPages': 1,
              'totalCount': 1,
            });
          }
          if (p == '/api/v1/projects/1/peer-evaluations/mine') {
            if (req.method == 'PUT') {
              putDraftCalls++;
              return json({'ok': true});
            }
            return json({
              'status': 'DRAFT',
              'submission': {
                'concurrencyToken': 'tok-1',
                'items': [
                  {
                    'targetUserId': 18,
                    'allocationPoints': 23, // 23 * 3 = 69 < 70!
                    'comment': 'quá ngắn',
                    'isChampionVote': false,
                  },
                  {
                    'targetUserId': 19,
                    'allocationPoints': 39,
                    'comment': '',
                    'isChampionVote': true,
                  },
                  {
                    'targetUserId': 20,
                    'allocationPoints': 38,
                    'comment': '',
                    'isChampionVote': false,
                  },
                ],
              },
            });
          }
          if (p == '/api/v1/projects/1') {
            return json({'id': 1, 'status': 'ACTIVE'});
          }
          return json({'items': const <Object?>[]});
        });

        await tester.pumpWidget(
          _themed(
            PeerEvaluationScreen(auth: auth, projectId: 1, onChanged: () {}),
          ),
        );
        await tester.pumpAndSettle();

        // Open the OPEN round ballot
        final openBallotBtn = find.text('Đánh giá chéo Mốc 4');
        await tester.ensureVisible(openBallotBtn);
        await tester.tap(openBallotBtn);
        await tester.pumpAndSettle();

        // 23 points on 3 peers (23 * 3 = 69 < 70) must warn and block Lưu nháp
        expect(find.textContaining('30 ký tự'), findsWidgets);
        final saveDraftBtn = find.widgetWithText(OutlinedButton, 'Lưu nháp');
        await tester.ensureVisible(saveDraftBtn);
        await tester.tap(saveDraftBtn);
        await tester.pumpAndSettle();
        expect(putDraftCalls, 0);

        // Admin without supervisor/leader authority must NOT see Open Milestone 4 control
        final adminAuth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/projects/1/peer-evaluations/rounds') {
            return json({
              'items': const <Object?>[],
              'page': 1,
              'totalPages': 1,
              'totalCount': 0,
            });
          }
          if (req.url.path == '/api/v1/projects/1') {
            return json({'id': 1, 'status': 'ACTIVE'});
          }
          return json({'items': const <Object?>[]});
        }, account: _adminAccount);
        await tester.pumpWidget(
          _themed(
            PeerEvaluationScreen(
              auth: adminAuth,
              projectId: 1,
              onChanged: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Mở đợt Đánh giá chéo'), findsNothing);
      },
    );
  });

  group('Wave 4 & 5 — Admin KPIs, Health Heatmap 5 Signals, Chat Whitelist & Inbox Filter', () {
    testWidgets(
      'P0-W4-1 & P1-W4-1: AdminPlatformOverviewSection reads activeAccounts and PortfolioOverviewSection shows CRITICAL filter',
      (tester) async {
        final auth = await _signedInAuth((req) async {
          final p = req.url.path;
          if (p == '/api/v1/system') {
            return json({'status': 'OK', 'version': '5.2.0'});
          }
          if (p == '/api/v1/dashboards/me') {
            return json({
              'activeAccounts': 321,
              'pendingSupervisorRequests': 5,
              'unassignedProjects': 3,
            });
          }
          if (p == '/api/v1/notifications/email-deliveries/summary') {
            return json({'sentCount': 12, 'failedCount': 0});
          }
          if (p == '/api/v1/security/roles') {
            return json({'items': const <Object?>[], 'totalCount': 5});
          }
          if (p == '/api/v1/security/audit-logs') {
            return json({'items': const <Object?>[], 'totalCount': 0});
          }
          if (p == '/api/v1/dashboards/department') {
            return json({
              'summary': {
                'totalProjects': 1,
                'projectStates': [
                  {'status': 'ACTIVE', 'count': 1},
                ],
                'riskLevels': [
                  {'riskLevel': 'CRITICAL', 'count': 1},
                ],
              },
              'projects': {
                'items': [
                  {
                    'id': 10,
                    'code': 'PRJ-CRIT',
                    'title': 'Đồ án rủi ro nghiêm trọng',
                    'status': 'ACTIVE',
                    'analysis': {'riskLevel': 'CRITICAL'},
                  },
                ],
                'page': 1,
                'pageSize': 10,
                'totalPages': 1,
                'totalCount': 1,
              },
            });
          }
          return json({'items': const <Object?>[]});
        }, account: _adminAccount);

        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    AdminPlatformOverviewSection(auth: auth),
                    PortfolioOverviewSection(auth: auth, isAdmin: true),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('321 người dùng'), findsOneWidget);
        expect(find.text('Nghiêm trọng'), findsWidgets);
      },
    );

    testWidgets(
      'P0-W4-2: LecturerHealthHeatmapScreen maps 5 real BE signals and hides zeros on INSUFFICIENT_DATA',
      (tester) async {
        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/projects/9/hub/health-pulse') {
            return json({
              'status': 'AT_RISK',
              'signals': {
                'evidenceReadyPercent': 65,
                'totalMandatoryGateRequirements': 4,
                'blockedOver48hCount': 2,
                'weeklyReportsLast14Days': 1,
                'interdisciplinaryBalanceRatio': 0.35,
              },
            });
          }
          if (req.url.path == '/api/v1/projects/9/hub/contribution-heatmap') {
            return json({'members': const <Object?>[]});
          }
          return json({});
        }, account: _lecturerPrimary);

        await tester.pumpWidget(
          _themed(LecturerHealthHeatmapScreen(auth: auth, projectId: 9)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tỷ lệ minh chứng Chặng sẵn sàng'), findsOneWidget);
        expect(find.text('Công việc bị chặn > 48 giờ'), findsOneWidget);
        expect(find.text('Báo cáo tuần trong 14 ngày qua'), findsOneWidget);
        expect(find.text('Cân bằng đóng góp liên ngành'), findsOneWidget);

        // Verify INSUFFICIENT_DATA hides misleading zero tiles
        final insuffAuth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/projects/10/hub/health-pulse') {
            return json({
              'status': 'INSUFFICIENT_DATA',
              'signals': {
                'evidenceReadyPercent': 0,
                'totalMandatoryGateRequirements': 0,
                'blockedOver48hCount': 0,
                'weeklyReportsLast14Days': 0,
                'interdisciplinaryBalanceRatio': 0.0,
              },
            });
          }
          return json({'members': const <Object?>[]});
        }, account: _lecturerPrimary);
        await tester.pumpWidget(
          _themed(LecturerHealthHeatmapScreen(auth: insuffAuth, projectId: 10)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Tỷ lệ minh chứng Chặng sẵn sàng'), findsNothing);
      },
    );

    testWidgets(
      'P0-W5-4 & P1-W5-2: ChatThreadScreen uses BE 6-emoji whitelist and InboxScreen filters by notificationType',
      (tester) async {
        final auth = await _signedInAuth((req) async {
          final p = req.url.path;
          if (p == '/api/v1/chat/conversations/900') {
            return json({
              'id': '900',
              'kind': 'PROJECT',
              'title': 'Nhóm SE-MKT',
              'projectId': 7,
              'canSend': true,
              'version': 1,
            });
          }
          if (p == '/api/v1/chat/conversations/900/messages') {
            return json({
              'items': [
                {
                  'id': '7001',
                  'sequence': 1,
                  'senderId': 18,
                  'senderName': 'Trần Minh Quân',
                  'body': 'Nhóm nhớ nộp SRS trước 20h nhé',
                  'createdAt': '2026-12-18T08:00:00Z',
                  'canReact': true,
                  'reactions': const <Object?>[],
                },
              ],
              'hasMore': false,
            });
          }
          if (p == '/api/v1/chat/conversations/900/members') {
            return json({'items': const <Object?>[]});
          }
          if (p == '/api/v1/chat/conversations/900/read') {
            return json({'ok': true});
          }
          if (p == '/api/v1/notifications') {
            return json({
              'items': [
                {
                  'id': 1,
                  'notificationId': 1,
                  'title': 'Họp định kỳ tuần 9',
                  'content': 'Họp nhóm lúc 14:00',
                  'notificationType': 'MEETING_REMINDER',
                  'isRead': false,
                  'createdAt': '2026-12-18T07:00:00Z',
                },
              ],
              'page': 1,
              'pageSize': 20,
              'totalPages': 1,
              'totalCount': 1,
            });
          }
          return json({
            'items': const <Object?>[],
            'page': 1,
            'totalPages': 1,
            'totalCount': 0,
          });
        });

        await tester.pumpWidget(
          _themed(ChatThreadScreen(auth: auth, id: '900')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Thao tác tin nhắn').first);
        await tester.pumpAndSettle();

        expect(find.text('👍'), findsOneWidget);
        expect(find.text('😮'), findsOneWidget);
        expect(find.text('😢'), findsOneWidget);
        expect(find.text('🎉'), findsNothing);
        expect(find.text('👀'), findsNothing);

        // Close bottom sheet before mounting InboxScreen
        Navigator.of(tester.element(find.text('👍'))).pop();
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: InboxScreen(auth: auth, onChanged: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Họp định kỳ tuần 9'), findsOneWidget);

        final meetingChip = find.text('Họp & Báo cáo').first;
        await tester.ensureVisible(meetingChip);
        await tester.tap(meetingChip);
        await tester.pumpAndSettle();
        expect(find.text('Họp định kỳ tuần 9'), findsOneWidget);

        final taskChip = find.text('Công việc').first;
        await tester.ensureVisible(taskChip);
        await tester.tap(taskChip);
        await tester.pumpAndSettle();
        expect(find.text('Họp định kỳ tuần 9'), findsNothing);
        expect(find.textContaining('Chưa có thông báo'), findsOneWidget);
      },
    );
  });

  group('Zero-Overflow 320x667 @ 2.0x Accessibility Regression', () {
    testWidgets(
      'ResetPasswordScreen with PasswordCriteriaBadges renders with 0 overflow at 320x667 @ 2.0x',
      (tester) async {
        final view = tester.view;
        view.physicalSize = const Size(320, 667);
        view.devicePixelRatio = 1.0;
        addTearDown(view.resetPhysicalSize);
        addTearDown(view.resetDevicePixelRatio);

        final api = ApiClient(
          origin: 'https://api.example.test',
          client: MockClient((_) async => json({'ok': true})),
        );
        final auth = AuthController(
          api: api,
          storage: MemoryRefreshTokenStore(),
          ownsApi: true,
        );
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(
            ResetPasswordScreen(auth: auth, initialToken: 'tok-12345'),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('10–128 ký tự'), findsOneWidget);
        expect(find.text('Ký tự đặc biệt'), findsOneWidget);
      },
    );
  });
}

class _TestCachePersistence implements OfflineCachePersistence {
  _TestCachePersistence({required this.onWrite});

  final void Function(int userId, String serializedJson) onWrite;

  @override
  Future<void> deleteAll() async {}

  @override
  Future<void> deleteUser(int userId) async {}

  @override
  Future<String?> readUser(int userId) async => null;

  @override
  Future<void> writeUser(int userId, String serializedJson) async {
    onWrite(userId, serializedJson);
  }
}
