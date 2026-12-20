import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/core/routing/deep_link_router.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/document_annotations_sheet.dart';
import 'package:ai_pms_mobile/features/workspace/activity_screen.dart';
import 'package:ai_pms_mobile/features/workspace/project_decisions_screen.dart';
import 'package:ai_pms_mobile/features/workspace/project_quick_actions_screen.dart';
import 'package:ai_pms_mobile/features/workspace/task_editor_screen.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_kanban_view.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_screen.dart';
import 'package:ai_pms_mobile/features/workspace/workspace_models.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/fptu_portal_sheet.dart';
import 'package:ai_pms_mobile/ui/mobile_components.dart';
import 'package:ai_pms_mobile/ui/safe_document_preview_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

Widget _app(Widget child, {double textScale = 1.0}) => MaterialApp(
  theme: buildAppTheme(),
  builder: (context, w) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: w!,
  ),
  home: child,
);

const _lecturerUser = <String, dynamic>{
  'id': 9,
  'email': 'lecturer@fpt.edu.vn',
  'fullName': 'TS. Lê Minh Đức',
  'roles': ['LECTURER'],
  'isActive': true,
};

Future<AuthController> _signedInAuth(
  Future<http.Response> Function(http.Request) handler, {
  Map<String, dynamic> userJson = user,
}) async {
  final client = MockClient((req) async {
    if (req.url.path == '/api/v1/auth/login') {
      return json({...loginFixture(), 'user': userJson});
    }
    if (req.url.path == '/api/v1/auth/me') {
      return json(userJson);
    }
    return handler(req);
  });
  final api = ApiClient(origin: 'https://api.example.test', client: client);
  final auth = AuthController(
    api: api,
    storage: MemoryRefreshTokenStore(),
    ownsApi: true,
  );
  addTearDown(auth.dispose);
  await auth.signIn('mobile-smoke@example.test', 'fixture-password');
  return auth;
}

void main() {
  group('V5.3.1 DeepLink & Annotation Summary Badges (BE 571f366)', () {
    test('maps DOCUMENT_ANNOTATION_VERIFIED & REOPENED kinds', () {
      for (final kind in const [
        'DOCUMENT_ANNOTATION_VERIFIED',
        'DOCUMENT_ANNOTATION_REOPENED',
      ]) {
        expect(DeepLinkRouter.labelForKind(kind), isNot('Cần xử lý'));
        expect(
          DeepLinkRouter.iconForKind(kind),
          isNot(Icons.priority_high_outlined),
        );
      }
    });

    test('fetchDocumentAnnotationSummary parses targets and builds semantic badges', () async {
      final auth = await _signedInAuth((req) async {
        if (req.url.path == '/api/v1/projects/1/document-annotations/summary') {
          expect(req.url.queryParameters['targetType'], 'PROJECT_FILE');
          expect(req.url.queryParameters['targetIds'], '10,11,12');
          return json({
            'targets': [
              {
                'targetId': 10,
                'totalCount': 3,
                'openCount': 2,
                'mustFixOpenCount': 1,
                'verifiedCount': 1,
              },
              {
                'targetId': 11,
                'totalCount': 2,
                'openCount': 2,
                'mustFixOpenCount': 0,
                'verifiedCount': 0,
              },
              {
                'targetId': 12,
                'totalCount': 2,
                'openCount': 0,
                'mustFixOpenCount': 0,
                'verifiedCount': 2,
              },
            ],
          });
        }
        return json({});
      });

      final summaries = await fetchDocumentAnnotationSummary(
        auth,
        1,
        targetType: 'PROJECT_FILE',
        targetIds: const [10, 11, 12],
      );
      expect(summaries.keys, containsAll(const [10, 11, 12]));
      final b10 = buildAnnotationSummaryBadge(summaries[10]) as StatusBadge?;
      final b11 = buildAnnotationSummaryBadge(summaries[11]) as StatusBadge?;
      final b12 = buildAnnotationSummaryBadge(summaries[12]) as StatusBadge?;
      expect(b10?.label, contains('1 bắt buộc sửa'));
      expect(b10?.tone, StatusTone.danger);
      expect(b11?.label, contains('2 góp ý mở'));
      expect(b11?.tone, StatusTone.warning);
      expect(b12?.label, contains('2 đã xác nhận'));
      expect(b12?.tone, StatusTone.success);
      expect(buildAnnotationSummaryBadge(null), isNull);
    });
  });

  group('V5.3.1 Mobile Kanban Board & Task Creation', () {
    testWidgets(
      'TasksScreen switches to Kanban, enforces BLOCKED reason, moves card via PUT /status (newStatus/reason), and protects Core Gate CANCELLED',
      (tester) async {
        String? capturedListQuery;
        Map<String, dynamic>? capturedPutBody;
        var taskStatus = 'TODO';

        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/projects/1' && req.method == 'GET') {
            return json({'id': 1, 'title': 'Đồ án SE28', 'status': 'ACTIVE'});
          }
          if (req.url.path == '/api/v1/projects/1/execution-actions') {
            return json({
              'resourceType': 'PROJECT',
              'resourceId': 1,
              'projectId': 1,
              'projectStatus': 'ACTIVE',
              'actions': [
                {'code': 'create_task', 'allowed': true},
              ],
            });
          }
          if (req.url.path == '/api/v1/tasks/project/1' &&
              req.method == 'GET') {
            capturedListQuery = req.url.query;
            return json({
              'items': [
                {
                  'id': 101,
                  'title': 'Thiết kế ERD hệ thống',
                  'status': taskStatus,
                  'priority': 'HIGH',
                  'isCoreGateTask': true,
                  'dueAt': '2026-12-25T10:00:00Z',
                  'assignees': [
                    {'userId': 17, 'userFullName': 'Sinh viên kiểm thử'},
                  ],
                  'labels': ['SRS'],
                },
                {
                  'id': 102,
                  'title': 'Viết tài liệu API',
                  'status': 'IN_PROGRESS',
                  'priority': 'MEDIUM',
                },
                {
                  'id': 103,
                  'title': 'Nhiệm vụ đã hủy không được vào Cần làm',
                  'status': 'CANCELLED',
                  'priority': 'LOW',
                },
              ],
              'page': 1,
              'totalPages': 1,
              'totalCount': 3,
            });
          }
          if (req.url.path == '/api/v1/tasks/101' && req.method == 'GET') {
            return json({
              ...taskFixture(status: taskStatus, token: 'tok-101'),
              'id': 101,
              'title': 'Thiết kế ERD hệ thống',
              'isCoreGateTask': true,
            });
          }
          if (req.url.path == '/api/v1/tasks/101/execution-actions') {
            return json({
              'resourceType': 'TASK',
              'resourceId': 101,
              'projectId': 1,
              'projectStatus': 'ACTIVE',
              'resourceStatus': taskStatus,
              'concurrencyToken': 'tok-101',
              'actions': [
                {'code': 'change_task_status', 'allowed': true},
                {'code': 'update_task', 'allowed': true},
              ],
            });
          }
          if (req.url.path == '/api/v1/tasks/101/status' &&
              req.method == 'PUT') {
            capturedPutBody = jsonDecode(req.body) as Map<String, dynamic>;
            taskStatus = capturedPutBody!['newStatus'] as String;
            return json({
              'id': 101,
              'status': taskStatus,
              'concurrencyToken': 'tok-102',
            });
          }
          return json({});
        });

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: TasksScreen(
                auth: auth,
                projectId: 1,
                projectTitle: 'Đồ án SE28',
                onChanged: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Kanban mode
        await tester.tap(find.byKey(const Key('tasks-view-kanban-chip')));
        await tester.pumpAndSettle();

        expect(capturedListQuery, contains('pageSize=60'));
        expect(find.byKey(const Key('kanban-col-TODO')), findsOneWidget);
        expect(find.byKey(const Key('kanban-col-IN_PROGRESS')), findsOneWidget);
        expect(find.byKey(const Key('kanban-col-CANCELLED')), findsOneWidget);
        expect(find.byKey(const Key('kanban-card-101')), findsOneWidget);
        expect(find.byKey(const Key('kanban-card-103')), findsNothing);

        // Open 1-tap Chuyển cột sheet
        await tester.tap(find.byKey(const Key('kanban-move-101')));
        await tester.pumpAndSettle();

        // Core Gate task must NOT allow CANCELLED transition
        expect(find.byKey(const Key('kanban-target-CANCELLED')), findsNothing);

        // Select BLOCKED without reason -> blocked by client validation
        await tester.tap(find.byKey(const Key('kanban-target-BLOCKED')));
        await tester.pumpAndSettle();
        final confirmBtnText = 'Chuyển sang ${statusText('BLOCKED')}';
        await tester.tap(find.text(confirmBtnText));
        await tester.pumpAndSettle();
        expect(find.textContaining('lý do'), findsOneWidget);
        expect(capturedPutBody, isNull);

        // Enter blocked reason and submit
        await tester.enterText(
          find.byType(TextField).last,
          'Chờ phê duyệt lược đồ dữ liệu',
        );
        await tester.tap(find.text(confirmBtnText));
        await tester.pumpAndSettle();

        expect(capturedPutBody?['newStatus'], 'BLOCKED');
        expect(capturedPutBody?['reason'], 'Chờ phê duyệt lược đồ dữ liệu');
        expect(capturedPutBody?['concurrencyToken'], 'tok-101');
      },
    );

    testWidgets(
      'TasksKanbanView handles 409 STALE_CONCURRENCY_TOKEN conflict by reloading and showing notice',
      (tester) async {
        var mutatedCount = 0;
        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/tasks/101' && req.method == 'GET') {
            return json({
              ...taskFixture(status: 'TODO', token: 'stale-tok'),
              'id': 101,
              'title': 'Công việc xung đột phiên bản',
            });
          }
          if (req.url.path == '/api/v1/tasks/101/execution-actions') {
            return json({
              'resourceType': 'TASK',
              'resourceId': 101,
              'projectId': 1,
              'projectStatus': 'ACTIVE',
              'resourceStatus': 'TODO',
              'concurrencyToken': 'stale-tok',
              'actions': [
                {'code': 'change_task_status', 'allowed': true},
              ],
            });
          }
          if (req.url.path == '/api/v1/tasks/101/status' &&
              req.method == 'PUT') {
            return json({
              'code': 'STALE_CONCURRENCY_TOKEN',
              'detail': 'Dữ liệu đã thay đổi ở nơi khác.',
            }, 409);
          }
          return json({});
        });

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TasksKanbanView(
                    auth: auth,
                    projectId: 1,
                    asOfUtc: DateTime.utc(2026, 12, 17, 10, 0),
                    tasks: const [
                      {
                        'id': 101,
                        'title': 'Công việc xung đột phiên bản',
                        'status': 'TODO',
                        'priority': 'HIGH',
                      },
                    ],
                    onOpenTask: (_) async {},
                    onMutated: () async => mutatedCount++,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('kanban-move-101')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('kanban-target-IN_PROGRESS')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chuyển sang ${statusText('IN_PROGRESS')}'));
        await tester.pumpAndSettle();

        expect(mutatedCount, 1);
        expect(
          find.textContaining('cập nhật bởi thành viên khác'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'TaskEditorScreen creates task with labels and optionally pins to weekly focus',
      (tester) async {
        Map<String, dynamic>? createdTaskBody;
        Map<String, dynamic>? pinnedFocusBody;

        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/milestones/project/1') {
            return json([
              {
                'id': 5,
                'projectId': 1,
                'title': 'Mốc 1 · Khởi tạo',
                'sortOrder': 1,
              },
            ]);
          }
          if (req.url.path == '/api/v1/projects/1/major-requirements') {
            return json({
              'requirements': [
                {'majorId': 1},
              ],
            });
          }
          if (req.url.path == '/api/v1/projects/1/sprints') {
            return json({'items': const <Object>[]});
          }
          if (req.url.path == '/api/v1/projects/1') {
            return json({
              'id': 1,
              'teamId': 20,
              'status': 'ACTIVE',
              'academicScopeProvenance': 'FROZEN_REGISTRATION_SNAPSHOT',
              'academicScope': {
                'projectMode': 'SINGLE_MAJOR',
                'requirements': [
                  {'majorId': 1},
                ],
              },
              'majors': [
                {'majorId': 1, 'majorName': 'Kỹ thuật phần mềm'},
              ],
            });
          }
          if (req.url.path == '/api/v1/projects/1/execution-actions') {
            return json({
              'resourceType': 'PROJECT',
              'resourceId': 1,
              'projectId': 1,
              'projectStatus': 'ACTIVE',
              'actions': [
                {'code': 'create_task', 'allowed': true},
              ],
            });
          }
          if (req.url.path == '/api/v1/teams/20') {
            return json({
              'id': 20,
              'members': [
                {'userId': 17, 'fullName': 'Sinh viên kiểm thử'},
              ],
            });
          }
          if (req.url.path == '/api/v1/tasks' && req.method == 'POST') {
            createdTaskBody = jsonDecode(req.body) as Map<String, dynamic>;
            return json({'id': 777, ...createdTaskBody!}, 201);
          }
          if (req.url.path == '/api/v1/projects/1/weekly-focus' &&
              req.method == 'POST') {
            pinnedFocusBody = jsonDecode(req.body) as Map<String, dynamic>;
            return json({'id': 1, 'taskId': 777}, 201);
          }
          return json({});
        });

        await tester.pumpWidget(
          _app(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => TaskEditorScreen(
                          auth: auth,
                          projectId: 1,
                          milestoneId: 5,
                        ),
                      ),
                    ),
                    child: const Text('Mở tạo task'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Mở tạo task'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextFormField).first,
          'Hoàn thiện đặc tả SRS v2',
        );
        final advTile = find.text('Tùy chọn nâng cao');
        await tester.ensureVisible(advTile);
        await tester.tap(advTile);
        await tester.pumpAndSettle();

        final labelsField = find.byKey(const Key('task-editor-labels-field'));
        await tester.ensureVisible(labelsField);
        await tester.enterText(labelsField, 'SRS, Backend, SRS');

        final pinSwitch = find.byKey(const Key('task-editor-pin-focus-switch'));
        await tester.ensureVisible(pinSwitch);
        await tester.tap(pinSwitch);
        await tester.pumpAndSettle();

        final submitBtn = find.widgetWithText(FilledButton, 'Tạo công việc');
        expect(submitBtn, findsOneWidget);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(createdTaskBody?['title'], 'Hoàn thiện đặc tả SRS v2');
        expect(createdTaskBody?['labels'], ['srs', 'backend']);
        expect(pinnedFocusBody?['taskId'], 777);
      },
    );
  });

  group('V5.3.1 SafeDocumentPreviewSheet stream-pdf (2-step signed token)', () {
    testWidgets(
      'hides stream-pdf when QUARANTINED and handles 422 STREAM_PDF_UNSUPPORTED cleanly',
      (tester) async {
        var previewTokenCalls = 0;
        var streamPdfUrl = '';
        var failWith422 = false;

        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/files/88/safe-preview') {
            return json({
              'status': 'READY',
              'previewText': 'Nội dung trích xuất tài liệu SRS.',
              'pageCount': 12,
            });
          }
          if (req.url.path == '/api/v1/files/88/preview-token' &&
              req.method == 'POST') {
            previewTokenCalls++;
            return json({'token': 'signed-tok-88'});
          }
          if (req.url.path == '/api/v1/files/88/stream-pdf') {
            streamPdfUrl = req.url.toString();
            if (failWith422) {
              return json({
                'code': 'STREAM_PDF_UNSUPPORTED',
                'detail': 'Unsupported file type',
              }, 422);
            }
            return http.Response.bytes(
              Uint8List.fromList(utf8.encode('%PDF-1.7\n')),
              200,
              headers: {'content-type': 'application/pdf'},
            );
          }
          return json({});
        });

        await tester.pumpWidget(
          _app(
            Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    FilledButton(
                      onPressed: () => showSafeDocumentPreviewSheet(
                        context,
                        auth: auth,
                        fileName: 'BaoCao_SRS.docx',
                        contentType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                        scanStatus: 'READY',
                        safePreviewPath: '/api/v1/files/88/safe-preview',
                        binaryDownloadPath: '/api/v1/files/88/download',
                        streamPdfFileId: 88,
                      ),
                      child: const Text('Mở Ready'),
                    ),
                    FilledButton(
                      onPressed: () => showSafeDocumentPreviewSheet(
                        context,
                        auth: auth,
                        fileName: 'Suspicious.pdf',
                        contentType: 'application/pdf',
                        scanStatus: 'QUARANTINED',
                        safePreviewPath: '/api/v1/files/88/safe-preview',
                        binaryDownloadPath: '/api/v1/files/88/download',
                        streamPdfFileId: 88,
                      ),
                      child: const Text('Mở Quarantined'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        // Quarantined file must NOT show stream-pdf button
        await tester.tap(find.text('Mở Quarantined'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('safe-preview-stream-pdf-btn')),
          findsNothing,
        );
        Navigator.of(tester.element(find.text('Suspicious.pdf'))).pop();
        await tester.pumpAndSettle();

        // Ready DOCX shows stream-pdf button & handles 422 gracefully
        failWith422 = true;
        await tester.tap(find.text('Mở Ready'));
        await tester.pumpAndSettle();
        final pdfBtn = find.byKey(const Key('safe-preview-stream-pdf-btn'));
        expect(pdfBtn, findsOneWidget);
        await tester.ensureVisible(pdfBtn);
        await tester.tap(pdfBtn);
        await tester.pumpAndSettle();

        expect(previewTokenCalls, 1);
        expect(streamPdfUrl, contains('token=signed-tok-88'));
        expect(find.textContaining('STREAM_PDF_UNSUPPORTED'), findsNothing);
      },
    );
  });

  group('V5.3.1 DocumentAnnotationsSheet (571f366 & da6932e)', () {
    testWidgets(
      'renders revision-checklist for v2, supports lecturer PATCH edit draft, and locks boundMilestoneId with PRIMARY/SUPPORTING disciplines + labels on convert-to-task',
      (tester) async {
        Map<String, dynamic>? capturedPatchBody;
        Map<String, dynamic>? capturedConvertBody;

        Future<http.Response> route(http.Request req) async {
          if (req.url.path == '/api/v1/projects/1/document-annotations' &&
              req.method == 'GET') {
            return json({
              'boundMilestoneId': 42,
              'boundMilestoneTitle': 'Mốc 2 · Thiết kế hệ thống',
              'items': [
                {
                  'id': 501,
                  'visibility': 'DRAFT',
                  'status': 'OPEN',
                  'severity': 'MUST_FIX',
                  'quoteText': 'Mục 2.1 chưa có sơ đồ tuần tự',
                  'commentBody': 'Bổ sung sequence diagram cho luồng đăng nhập',
                  'authorUserId': 9,
                  'authorName': 'TS. Lê Minh Đức',
                  'concurrencyToken': 'ann-tok-1',
                  'boundMilestoneId': 42,
                  'boundMilestoneTitle': 'Mốc 2 · Thiết kế hệ thống',
                },
                {
                  'id': 502,
                  'visibility': 'PUBLISHED',
                  'status': 'OPEN',
                  'severity': 'MUST_FIX',
                  'quoteText': 'Mục 3.2 thiếu bảng phân quyền',
                  'commentBody': 'Bổ sung ma trận RBAC 4 vai trò',
                  'authorUserId': 9,
                  'authorName': 'TS. Lê Minh Đức',
                  'concurrencyToken': 'ann-tok-2',
                  'boundMilestoneId': 42,
                  'boundMilestoneTitle': 'Mốc 2 · Thiết kế hệ thống',
                },
              ],
            });
          }
          if (req.url.path ==
              '/api/v1/projects/1/document-annotations/revision-checklist') {
            return json({
              'previousVersion': 1,
              'totalItems': 3,
              'resolvedOrVerifiedCount': 2,
              'stillOpenCount': 1,
              'verifiedCount': 2,
              'items': [
                {'id': 502, 'status': 'OPEN'},
              ],
            });
          }
          if (req.url.path == '/api/v1/projects/1/document-annotations/501' &&
              req.method == 'PATCH') {
            capturedPatchBody = jsonDecode(req.body) as Map<String, dynamic>;
            return json({'id': 501, 'status': 'DRAFT'});
          }
          if (req.url.path == '/api/v1/milestones/project/1') {
            return json([
              {'id': 42, 'title': 'Mốc 2 · Thiết kế hệ thống'},
              {'id': 43, 'title': 'Mốc 3 · Triển khai'},
            ]);
          }
          if (req.url.path == '/api/v1/projects/1') {
            return json({
              'id': 1,
              'teamId': 20,
              'majors': [
                {'majorId': 1, 'code': 'SE', 'name': 'Kỹ thuật phần mềm'},
                {'majorId': 2, 'code': 'MKT', 'name': 'Digital Marketing'},
              ],
            });
          }
          if (req.url.path == '/api/v1/teams/20') {
            return json({
              'id': 20,
              'members': [
                {'userId': 17, 'fullName': 'Sinh viên kiểm thử'},
              ],
            });
          }
          if (req.url.path ==
                  '/api/v1/projects/1/document-annotations/502/convert-to-task' &&
              req.method == 'POST') {
            capturedConvertBody = jsonDecode(req.body) as Map<String, dynamic>;
            return json({'taskId': 900}, 201);
          }
          return json({});
        }

        // 1) Lecturer opens v2 annotations -> sees revision checklist + edits draft
        String? jumpedQuote;
        final lecturerAuth = await _signedInAuth(
          route,
          userJson: _lecturerUser,
        );
        await tester.pumpWidget(
          _app(
            Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () => showDocumentAnnotationsSheet(
                    context,
                    auth: lecturerAuth,
                    onJump: (page, quote) => jumpedQuote = quote,
                    projectId: 1,
                    targetType: 'PROJECT_FILE',
                    targetId: 88,
                    documentTitle: 'SRS_v2.pdf',
                    fileVersion: 2,
                  ),
                  child: const Text('Mở GV'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Mở GV'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('annotation-revision-checklist-card')),
          findsOneWidget,
        );
        final editBtn = find.byKey(const Key('annotation-edit-501'));
        await tester.ensureVisible(editBtn);
        await tester.tap(editBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('annotation-edit-body-field')),
          'Bổ sung cả sequence diagram cho làm mới token',
        );
        await tester.tap(find.byKey(const Key('annotation-edit-submit-btn')));
        await tester.pumpAndSettle();

        expect(capturedPatchBody?['concurrencyToken'], 'ann-tok-1');
        expect(
          capturedPatchBody?['commentBody'],
          'Bổ sung cả sequence diagram cho làm mới token',
        );

        final jump = find.textContaining('Xem vị trí').first;
        await tester.ensureVisible(jump);
        await tester.pumpAndSettle();
        await tester.tap(jump);
        await tester.pumpAndSettle();
        expect(jumpedQuote, isNotEmpty);

        // 2) Student opens annotations -> converts #502 to task with locked milestone + disciplines + labels
        final studentAuth = await _signedInAuth(route, userJson: user);
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('student-annotations-app'),
            theme: buildAppTheme(),
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () => showDocumentAnnotationsSheet(
                    context,
                    auth: studentAuth,
                    projectId: 1,
                    targetType: 'PROJECT_FILE',
                    targetId: 88,
                    documentTitle: 'SRS_v2.pdf',
                    fileVersion: 2,
                  ),
                  child: const Text('Mở SV'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Mở SV'));
        await tester.pumpAndSettle();

        final convertBtn = find.byKey(const Key('annotation-convert-502'));
        await tester.ensureVisible(convertBtn);
        await tester.tap(convertBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('annotation-bound-milestone-lock')),
          findsOneWidget,
        );
        // Select both SE (PRIMARY) and MKT (SUPPORTING) disciplines + enter labels
        final seChip = find.text('Kỹ thuật phần mềm');
        await tester.ensureVisible(seChip);
        await tester.tap(seChip);
        await tester.pumpAndSettle();
        final mktChip = find.text('Digital Marketing');
        await tester.ensureVisible(mktChip);
        await tester.tap(mktChip);
        await tester.pumpAndSettle();
        final labelsInput = find.byType(TextField).last;
        await tester.ensureVisible(labelsInput);
        await tester.enterText(labelsInput, 'RBAC, Security');
        await tester.tap(find.text('Tạo Công việc').last);
        await tester.pumpAndSettle();

        expect(capturedConvertBody?['milestoneId'], 42);
        expect(capturedConvertBody?['disciplines'], [
          {'majorId': 1, 'role': 'PRIMARY'},
          {'majorId': 2, 'role': 'SUPPORTING'},
        ]);
        expect(capturedConvertBody?['labels'], ['RBAC', 'Security']);
      },
    );
  });

  group('V5.3.1 BE 294fe28 DRAFT Report Filter, Decisions, ActionItems & FPTU Portal', () {
    testWidgets(
      'ActivityScreen hides DRAFT report filter chip for Lecturer and shows it for Student',
      (tester) async {
        Future<http.Response> route(http.Request req) async {
          if (req.url.path.contains('/progress-reports')) {
            return json({
              'items': const <Object>[],
              'page': 1,
              'totalPages': 1,
              'totalCount': 0,
            });
          }
          return json({});
        }

        final lecturerAuth = await _signedInAuth(
          route,
          userJson: _lecturerUser,
        );
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: ActivityScreen(
                auth: lecturerAuth,
                projectId: 1,
                meetings: false,
                onChanged: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Bản nháp'), findsNothing);
        expect(find.text('Đã nộp'), findsOneWidget);

        final studentAuth = await _signedInAuth(route, userJson: user);
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: ActivityScreen(
                auth: studentAuth,
                projectId: 1,
                meetings: false,
                onChanged: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Bản nháp'), findsOneWidget);
      },
    );

    testWidgets(
      'ProjectDecisionsScreen filters by CHAT/MEETING/MANUAL & ActionItemsScreen renders V5.3 sourceType badges',
      (tester) async {
        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/projects/1/decisions') {
            return json([
              {
                'id': 1,
                'sourceType': 'CHAT',
                'sourceConversationId': 7,
                'title': 'Chốt kiến trúc Clean Architecture',
                'content': 'Áp dụng tách lớp Application / Infrastructure',
                'decidedByName': 'TS. Lê Minh Đức',
                'decidedAt': '2026-12-10T09:00:00Z',
              },
              {
                'id': 2,
                'sourceType': 'MEETING',
                'meetingId': 15,
                'title': 'Thống nhất phạm vi MKT tuần 6',
                'content': 'Hoàn thiện bộ khảo sát khách hàng',
                'decidedByName': 'ThS. Phạm Lan Anh',
                'decidedAt': '2026-12-12T14:00:00Z',
              },
            ]);
          }
          if (req.url.path == '/api/v1/projects/1/action-items') {
            return json({
              'items': [
                {
                  'id': 31,
                  'title': 'Sửa lỗi sơ đồ luồng theo nhận xét tài liệu',
                  'status': 'TODO',
                  'sourceType': 'DOCUMENT_ANNOTATION',
                  'concurrencyToken': 'ai-1',
                },
                {
                  'id': 32,
                  'title': 'Nộp slide Chặng 2 theo mốc kiểm tra chung',
                  'status': 'IN_PROGRESS',
                  'sourceType': 'SUPERVISOR_BROADCAST',
                  'concurrencyToken': 'ai-2',
                },
              ],
              'page': 1,
              'totalPages': 1,
              'totalCount': 2,
            });
          }
          return json({});
        });

        await tester.pumpWidget(
          _app(ProjectDecisionsScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Chốt kiến trúc Clean Architecture'), findsOneWidget);
        expect(find.text('Thống nhất phạm vi MKT tuần 6'), findsOneWidget);

        await tester.tap(find.byKey(const Key('decision-filter-CHAT')));
        await tester.pumpAndSettle();
        expect(find.text('Chốt kiến trúc Clean Architecture'), findsOneWidget);
        expect(find.text('Thống nhất phạm vi MKT tuần 6'), findsNothing);

        await tester.pumpWidget(
          _app(ActionItemsScreen(auth: auth, projectId: 1, onChanged: () {})),
        );
        await tester.pumpAndSettle();
        expect(find.text('Từ Nhận xét tài liệu'), findsOneWidget);
        expect(find.text('Từ Mốc kiểm tra chung'), findsOneWidget);
      },
    );

    testWidgets('DashboardScreen opens Cổng FPTU quick sheet cleanly', (
      tester,
    ) async {
      final auth = await _signedInAuth((req) async {
        if (req.url.path == '/api/v1/dashboards/student') {
          return json(dashboard());
        }
        if (req.url.path == '/api/v1/students/me/next-actions') {
          return json({'items': const <Object>[]});
        }
        return json({});
      });

      await tester.pumpWidget(
        _app(Scaffold(body: DashboardScreen(auth: auth))),
      );
      await tester.pumpAndSettle();

      final portalBtn = find.byKey(const Key('dashboard-fptu-portal-btn'));
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      await tester.ensureVisible(portalBtn);
      await tester.pumpAndSettle();
      await tester.tap(portalBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fptu-portal-sheet')), findsOneWidget);
      expect(find.byKey(const Key('fptu-portal-flm-tile')), findsOneWidget);
      expect(find.byKey(const Key('fptu-portal-edunext-tile')), findsOneWidget);
      expect(find.byKey(const Key('fptu-portal-fap-tile')), findsOneWidget);
    });
  });

  group('V5.3.1 Responsive 320x667 @ 2.0x Zero-Overflow Matrix', () {
    testWidgets(
      'TasksKanbanView, ProjectDecisionsScreen, color-coded AcademicFileRow & FptuPortalSheet have zero overflow at 320x667 @ 2.0x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 667);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final auth = await _signedInAuth((req) async {
          if (req.url.path == '/api/v1/projects/1/decisions') {
            return json([
              {
                'id': 1,
                'sourceType': 'CHAT',
                'title': 'Quyết định kiến trúc phân tán rất dài để kiểm tra tự xuống dòng trên màn hình nhỏ',
                'content':
                    'Chi tiết đầy đủ cho toàn bộ nhóm liên ngành IT-MKT.',
                'decidedByName': 'TS. Lê Minh Đức',
                'decidedAt': '2026-12-10T09:00:00Z',
              },
            ]);
          }
          return json({});
        });

        // 1) TasksKanbanView
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TasksKanbanView(
                    auth: auth,
                    projectId: 1,
                    asOfUtc: DateTime.utc(2026, 12, 17, 10, 0),
                    tasks: const [
                      {
                        'id': 1,
                        'title': 'Hoàn thiện đặc tả kiến trúc & sơ đồ luồng xử lý toàn diện',
                        'status': 'TODO',
                        'priority': 'HIGH',
                        'dueAt': '2026-12-20T00:00:00Z',
                        'assignees': [
                          {'userFullName': 'Nguyễn Văn A'},
                        ],
                      },
                    ],
                    onOpenTask: (_) async {},
                    onMutated: () async {},
                  ),
                  const SizedBox(height: 12),
                  AcademicHeroCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AcademicFileRow(
                          fileName: 'BaoCao_DoAn_TotNghiep_SE28_Final_v2.pdf',
                          contentType: 'application/pdf',
                          sizeBytes: 2457600,
                          scanStatus: 'READY',
                          annotationBadge: buildAnnotationSummaryBadge(const {
                            'totalCount': 3,
                            'openCount': 2,
                            'mustFixOpenCount': 1,
                          }),
                          onTap: () {},
                        ),
                        AcademicFileRow(
                          fileName: 'KeHoach_TruyenThong_MKT.xlsx',
                          contentType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                          sizeBytes: 512000,
                          scanStatus: 'READY',
                          onTap: () {},
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 2) ProjectDecisionsScreen
        await tester.pumpWidget(
          _app(
            ProjectDecisionsScreen(auth: auth, projectId: 1),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 3) FptuPortalSheet
        await tester.pumpWidget(
          _app(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () =>
                        showFptuPortalSheet(context, onOpenFap: () {}),
                    child: const Text('Mở cổng'),
                  ),
                ),
              ),
            ),
            textScale: 2.0,
          ),
        );
        await tester.tap(find.text('Mở cổng'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('fptu-portal-sheet')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
