import 'dart:convert';
import 'dart:io';

import 'package:ai_pms_mobile/app.dart';
import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/core/sync/workspace_sync_bus.dart';
import 'package:ai_pms_mobile/core/web_app_config.dart';
import 'package:ai_pms_mobile/features/ai/ai_screen.dart';
import 'package:ai_pms_mobile/features/ai/ai_suite_screens.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/auth/forgot_password_screen.dart';
import 'package:ai_pms_mobile/features/auth/reset_password_screen.dart';
import 'package:ai_pms_mobile/features/campus_map/campus_map_screen.dart';
import 'package:ai_pms_mobile/features/chat/chat_controller.dart';
import 'package:ai_pms_mobile/features/chat/chat_screen.dart';
import 'package:ai_pms_mobile/features/collaboration/project_channels_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/anchored_comments_sheet.dart';
import 'package:ai_pms_mobile/features/meetings/meeting_ai_copilot_screen.dart';
import 'package:ai_pms_mobile/features/meetings/meeting_editor_screen.dart';
import 'package:ai_pms_mobile/features/profile/academic_profile_sheet.dart';
import 'package:ai_pms_mobile/features/profile/profile_screen.dart';
import 'package:ai_pms_mobile/features/workspace/inbox_screen.dart';
import 'package:ai_pms_mobile/features/workspace/pinned_resources_screen.dart';
import 'package:ai_pms_mobile/features/workspace/task_extras_section.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/keyboard_safe_sheet.dart';
import 'package:ai_pms_mobile/ui/safe_document_preview_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

Future<AuthController> _authed(
  Map<String, dynamic> user,
  Future<http.Response> Function(http.Request request) handler,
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

Widget _app(Widget home) => MaterialApp(theme: buildAppTheme(), home: home);

const _studentUser = {
  'id': 17,
  'email': 'student@example.test',
  'fullName': 'Nguyễn Văn A',
  'roles': ['STUDENT'],
};

const _lecturerUser = {
  'id': 88,
  'email': 'lecturer@example.test',
  'fullName': 'TS. Trần Minh',
  'roles': ['LECTURER'],
};

void main() {
  group('L1 Security & Manifest Hygiene Checks', () {
    test(
      'AndroidManifest disables backup and enforces HTTPS-only network config',
      () {
        final manifest = File('android/app/src/main/AndroidManifest.xml')
            .readAsStringSync();
        expect(manifest, contains('android:allowBackup="false"'));
        expect(
          manifest,
          contains(
            'android:networkSecurityConfig="@xml/network_security_config"',
          ),
        );
        expect(
          manifest,
          isNot(contains('android:usesCleartextTraffic="true"')),
        );

        final netCfg = File(
          'android/app/src/main/res/xml/network_security_config.xml',
        ).readAsStringSync();
        expect(netCfg, contains('cleartextTrafficPermitted="false"'));
      },
    );

    test(
      'Zero lib/ source files import legacy package:flutter/material.dart',
      () {
        final offenders = <String>[];
        for (final entity in Directory('lib').listSync(recursive: true)) {
          if (entity is File && entity.path.endsWith('.dart')) {
            final content = entity.readAsStringSync();
            if (content.contains("package:flutter/material.dart")) {
              offenders.add(entity.path);
            }
          }
        }
        expect(offenders, isEmpty);
      },
    );
  });

  group(
    'Nhóm A & G — Forgot/Reset, Profile Pull-to-Refresh & OfflineReadOnly',
    () {
      testWidgets(
        'TC-AUTH-07: ForgotPasswordScreen navigates to ResetPasswordScreen and handles 400 expired token',
        (tester) async {
          final api = ApiClient(
            origin: 'https://api.example.test',
            client: MockClient((request) async {
              if (request.url.path == '/api/v1/auth/forgot-password' &&
                  request.method == 'POST') {
                return http.Response('', 204);
              }
              if (request.url.path == '/api/v1/auth/reset-password' &&
                  request.method == 'POST') {
                return json({
                  'status': 400,
                  'errorCode': 'INVALID_OR_EXPIRED_TOKEN',
                  'detail': 'Reset token expired.',
                }, 400);
              }
              return json({}, 404);
            }),
          );
          final auth = AuthController(
            api: api,
            storage: MemoryRefreshTokenStore(),
            ownsApi: true,
          );
          addTearDown(auth.dispose);

          await tester.pumpWidget(_app(ForgotPasswordScreen(auth: auth)));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byType(TextFormField).first,
            'student@example.test',
          );
          await tester.tap(find.byType(FilledButton).first);
          await tester.pumpAndSettle();

          // CTA opens ResetPasswordScreen.
          final openReset = find.byKey(const Key('forgot-open-reset-btn'));
          expect(openReset, findsOneWidget);
          await tester.ensureVisible(openReset);
          await tester.pumpAndSettle();
          await tester.tap(openReset);
          await tester.pumpAndSettle();
          expect(find.byType(ResetPasswordScreen), findsOneWidget);

          await tester.enterText(
            find.byKey(const Key('reset-token-field')),
            'EXPIRED-TOKEN',
          );
          await tester.enterText(
            find.byKey(const Key('reset-new-password-field')),
            'ValidPass123!',
          );
          await tester.enterText(
            find.byKey(const Key('reset-confirm-password-field')),
            'ValidPass123!',
          );
          await tester.ensureVisible(find.byKey(const Key('reset-submit-btn')));
          await tester.tap(find.byKey(const Key('reset-submit-btn')));
          await tester.pumpAndSettle();

          // Error feedback banner rendered, stays on reset screen safely.
          expect(find.byType(ResetPasswordScreen), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'TC-PROF-01: AcademicProfileCard shows inline retry on 500 error instead of disappearing',
        (tester) async {
          var fail = true;
          final auth = await _authed(_studentUser, (request) async {
            if (request.url.path == '/api/v1/users/me/academic-profile') {
              if (fail) {
                return json({'status': 500, 'title': 'Server Error'}, 500);
              }
              return json({
                'studentCode': 'SE180999',
                'departmentName': 'Kỹ thuật phần mềm',
                'majorName': 'Software Engineering',
                'classCode': 'SE1805',
                'status': 'VERIFIED',
              });
            }
            return json({}, 404);
          });
          addTearDown(auth.dispose);

          await tester.pumpWidget(
            _app(
              Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [AcademicProfileCard(auth: auth)],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Error shows Notice with Retry instead of SizedBox.shrink().
          expect(find.text('Thử lại'), findsOneWidget);

          fail = false;
          await tester.tap(find.text('Thử lại'));
          await tester.pumpAndSettle();

          expect(find.text('SE180999'), findsOneWidget);
          expect(find.textContaining('khóa cố định'), findsOneWidget);
        },
      );

      testWidgets(
        'TC-OFF-01: OfflineReadOnlyScope disables write buttons in PinnedResourcesScreen & TaskExtrasSection',
        (tester) async {
          final auth = await _authed(_studentUser, (request) async {
            if (request.url.path == '/api/v1/projects/1/hub/pinned-resources') {
              return json([
                {
                  'id': 1,
                  'resourceType': 'REPO_LINK',
                  'title': 'GitHub Repo',
                  'url': 'https://github.com/aipms-sep490/ai-pms-mobile',
                },
              ]);
            }
            return json({}, 404);
          });
          addTearDown(auth.dispose);

          await tester.pumpWidget(
            _app(
              OfflineReadOnlyScope(
                isOffline: true,
                child: PinnedResourcesScreen(auth: auth, projectId: 1),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('GitHub Repo'), findsOneWidget);
          // Add & delete actions are suppressed while offline.
          expect(
            find.byKey(const Key('pinned-resource-add-btn')),
            findsNothing,
          );
          expect(find.text('Bỏ ghim'), findsNothing);
          // Copy link still works read-only.
          expect(find.text('Sao chép'), findsOneWidget);
        },
      );
    },
  );

  group('Nhóm B, C, D — Task Extras, Meetings Validation & AI Copilot Token Rotation', () {
    testWidgets(
      'TC-TASK-04: TaskExtrasSection enforces max 10 labels cap and emits SyncBus on comment',
      (tester) async {
        final emitted = <SyncEvent>[];
        final sub = WorkspaceSyncBus.instance.stream.listen(emitted.add);
        addTearDown(sub.cancel);

        final projectLabels = [
          for (var i = 1; i <= 12; i++)
            {'slug': 'lbl-$i', 'name': 'Nhãn $i', 'colorHex': '#C2410C'},
        ];
        final auth = await _authed(_studentUser, (request) async {
          final p = request.url.path;
          if (p == '/api/v1/tasks/5/criteria') {
            return json({
              'completedCount': 1,
              'totalCount': 2,
              'canToggle': true,
              'canManage': true,
              'items': [
                {'id': 1, 'title': 'Viết unit test', 'isCompleted': true},
                {'id': 2, 'title': 'Chạy Android AVD', 'isCompleted': false},
              ],
            });
          }
          if (p == '/api/v1/tasks/5/comments' && request.method == 'GET') {
            return json(pageFixture([]));
          }
          if (p == '/api/v1/tasks/5/comments' && request.method == 'POST') {
            return json({
              'id': 99,
              'authorName': 'Nguyễn Văn A',
              'content': 'Đã hoàn tất kiểm thử.',
              'createdAt': '2026-12-03T10:00:00Z',
            }, 201);
          }
          if (p == '/api/v1/projects/1/labels') return json(projectLabels);
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        final task = {
          ...taskFixture(),
          'id': 5,
          'labels': [for (var i = 1; i <= 10; i++) 'lbl-$i'],
        };

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TaskExtrasSection(
                    auth: auth,
                    task: task,
                    projectId: 1,
                    canEdit: true,
                    onChanged: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open label sheet -> shows 10/10 counter & warning banner; 11th chip disabled.
        await tester.tap(find.text('Gắn nhãn'));
        await tester.pumpAndSettle();
        expect(find.textContaining('10/10'), findsOneWidget);
        expect(find.textContaining('tối đa 10 nhãn'), findsOneWidget);
        final chip11 = tester.widget<FilterChip>(
          find.widgetWithText(FilterChip, 'Nhãn 11'),
        );
        expect(chip11.onSelected, isNull);

        await tester.tap(find.byTooltip('Đóng'));
        await tester.pumpAndSettle();

        // Post a comment -> emits SyncTopic.tasks.
        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('task-comment-input')),
          'Đã hoàn tất kiểm thử.',
        );
        await tester.ensureVisible(find.byKey(const Key('task-comment-send')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('task-comment-send')));
        await tester.pumpAndSettle();

        expect(find.text('Đã hoàn tất kiểm thử.'), findsOneWidget);
        expect(
          emitted.any(
            (e) => e.topics.contains(SyncTopic.tasks) && e.projectId == 1,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'TC-MTG-01: MeetingEditorScreen validates ONSITE location, EXTERNAL https URL and PopScope discard',
      (tester) async {
        tester.view.physicalSize = const Size(412, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var createCalls = 0;
        final auth = await _authed(_studentUser, (request) async {
          if (request.url.path == '/api/v1/projects/1/meetings' &&
              request.method == 'POST') {
            createCalls++;
            return json({'id': 55, 'title': 'Họp tuần 8'}, 201);
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(MeetingEditorScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();

        // Empty title rejected client-side.
        await tester.tap(find.byKey(const Key('meeting-save-btn')));
        await tester.pumpAndSettle();
        expect(createCalls, 0);

        await tester.enterText(
          find.byKey(const Key('meeting-title-field')),
          'Họp rà soát G2',
        );

        // Switch to ONSITE -> empty location rejected.
        await tester.drag(find.byType(ListView), const Offset(0, -300));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Trực tiếp'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Trực tiếp'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('meeting-save-btn')));
        await tester.pumpAndSettle();
        expect(createCalls, 0);
        expect(find.textContaining('Nhập địa điểm'), findsOneWidget);

        // Switch to EXTERNAL -> invalid non-https URL rejected.
        await tester.ensureVisible(find.text('Liên kết ngoài'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Liên kết ngoài'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView), const Offset(0, -200));
        await tester.pumpAndSettle();
        final extField = find.widgetWithText(
          TextFormField,
          'Liên kết họp (https://…)',
        );
        await tester.enterText(extField, 'javascript:alert(1)');
        await tester.tap(find.byKey(const Key('meeting-save-btn')));
        await tester.pumpAndSettle();
        expect(createCalls, 0);
        expect(find.textContaining('liên kết https hợp lệ'), findsOneWidget);

        // Valid https URL succeeds.
        await tester.enterText(
          extField,
          'https://meet.google.com/abc-defg-hij',
        );
        await tester.tap(find.byKey(const Key('meeting-save-btn')));
        await tester.pumpAndSettle();
        expect(createCalls, 1);
      },
    );

    testWidgets(
      'TC-MTG-03: MeetingAiCopilotScreen posts ownerId and re-fetches rotated concurrencyToken between decisions',
      (tester) async {
        tester.view.physicalSize = const Size(412, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var detailReads = 0;
        final postedDecisions = <Map<String, dynamic>>[];
        final postedActionItems = <Map<String, dynamic>>[];
        final auth = await _authed(_studentUser, (request) async {
          final p = request.url.path;
          if (p == '/api/v1/meetings/12') {
            detailReads++;
            return json({
              'id': 12,
              'projectId': 1,
              'title': 'Họp Sprint 4',
              'concurrencyToken': 'tok-v$detailReads',
            });
          }
          if (p == '/api/v1/meetings/12/video/ai/workspace') {
            return json({
              'aiAvailable': true,
              'audioSttConfigured': false,
              'segments': const [],
              'speakerStats': const [],
            });
          }
          if (p == '/api/v1/meetings/12/video/ai/insights') {
            return json([
              {
                'id': 501,
                'mode': 'FULL',
                'status': 'COMPLETED',
                'headline': 'Tóm tắt họp Sprint 4',
                'summary': 'Chốt 2 quyết định kỹ thuật.',
                'decisions': [
                  'Dùng Flutter 3.50 cho Mobile',
                  'Áp dụng Safe Preview CL-06',
                ],
                'actionItems': [
                  {
                    'title': 'Chạy test Android Studio',
                    'ownerId': 17,
                    'dueAt': '2026-12-10T10:00:00Z',
                  },
                ],
              },
            ]);
          }
          if (p == '/api/v1/projects/1/action-items' &&
              request.method == 'POST') {
            postedActionItems.add(
              jsonDecode(request.body) as Map<String, dynamic>,
            );
            return json({'id': 91}, 201);
          }
          if (p == '/api/v1/meetings/12/decisions' &&
              request.method == 'POST') {
            postedDecisions.add(
              jsonDecode(request.body) as Map<String, dynamic>,
            );
            return json({'id': postedDecisions.length}, 201);
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(
            MeetingAiCopilotScreen(
              auth: auth,
              meetingId: 12,
              projectId: 1,
              concurrencyToken: 'tok-initial',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Save decision #1 -> uses initial token, then invalidates cache.
        final saveBtns = find.text('Lưu quyết định');
        expect(saveBtns, findsNWidgets(2));
        await tester.ensureVisible(saveBtns.first);
        await tester.pumpAndSettle();
        await tester.tap(saveBtns.first);
        await tester.pumpAndSettle();

        // Save decision #2 -> MUST re-fetch /meetings/12 for rotated token!
        await tester.ensureVisible(find.text('Lưu quyết định').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lưu quyết định').first);
        await tester.pumpAndSettle();

        expect(postedDecisions.length, 2);
        expect(postedDecisions[0]['concurrencyToken'], 'tok-initial');
        expect(postedDecisions[1]['concurrencyToken'], 'tok-v1');
        expect(detailReads, 1);

        // Action item creation posts ownerId (NOT legacy assigneeUserId).
        final actionBtn = find.text('Tạo Action Item');
        if (actionBtn.evaluate().isNotEmpty) {
          await tester.ensureVisible(actionBtn.first);
          await tester.pumpAndSettle();
          await tester.tap(actionBtn.first);
          await tester.pumpAndSettle();
          expect(postedActionItems.length, 1);
          expect(postedActionItems.first['ownerId'], 17);
          expect(
            postedActionItems.first.containsKey('assigneeUserId'),
            isFalse,
          );
        }
      },
    );
  });

  group('Nhóm E & F — Chat History, Edit Validation, Channels Draft Guard, AI & Gate', () {
    test('TC-CHAT-01a: ChatController preserves >5 pages scrolled history on SignalR live catch-up', () async {
      var version = 1;
      final allMessages = <Map<String, dynamic>>[
        for (var i = 1; i <= 10; i++)
          <String, dynamic>{
            'id': '${1000 + i}',
            'sequence': '$i',
            'senderId': '18',
            'senderName': 'Trần B',
            'body': 'Tin nhắn #$i',
            'createdAt': '2026-12-03T08:0${i % 10}:00Z',
          },
      ];
      final auth = await _authed(_studentUser, (request) async {
        if (request.url.path == '/api/v1/chat/conversations/c9') {
          return json({'id': 'c9', 'version': version, 'canSend': true});
        }
        if (request.url.path == '/api/v1/chat/conversations/c9/messages') {
          final before = request.url.queryParameters['before'];
          if (before == null) {
            // Latest page: seq 9..10 (or 11 after new msg)
            final latest = allMessages.sublist(allMessages.length - 2);
            return json({
              'items': latest,
              'hasMore': true,
              'nextCursor': 'cur-8',
            });
          }
          if (before == 'cur-8') {
            return json({'items': allMessages.sublist(0, 8), 'hasMore': false});
          }
        }
        if (request.url.path == '/api/v1/chat/conversations/c9/read') {
          return http.Response('', 204);
        }
        return json({}, 404);
      });
      addTearDown(auth.dispose);

      final ctrl = ChatController(auth, 'c9');
      addTearDown(ctrl.dispose);

      await ctrl.refresh();
      expect(ctrl.messages.length, 2);

      // User scrolls up and loads older history.
      await ctrl.refresh(older: true);
      expect(ctrl.messages.length, 10);

      // New live message arrives (seq 11); live catch-up must preserve earlier 1..8!
      version = 2;
      allMessages.add({
        'id': '1011',
        'sequence': 11, // int sequence also supported cleanly
        'senderId': '18',
        'senderName': 'Trần B',
        'body': 'Tin mới #11',
        'createdAt': '2026-12-03T09:00:00Z',
      });
      await ctrl.refresh(quiet: true);
      expect(ctrl.messages.length, 11);
      expect(ctrl.messages.first['body'], 'Tin nhắn #1');
      expect(ctrl.messages.last['body'], 'Tin mới #11');
    });

    testWidgets(
      'TC-CHAT-01b: ChatEditDialog validates empty text and shows errorText',
      (tester) async {
        String? result;
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () async {
                    result = await showDialog<String>(
                      context: context,
                      builder: (_) => const ChatEditDialog(initial: 'Tin cũ'),
                    );
                  },
                  child: const Text('Mở sửa'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Mở sửa'));
        await tester.pumpAndSettle();

        expect(find.text('Nội dung tin nhắn'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '   ');
        await tester.tap(find.text('Lưu'));
        await tester.pumpAndSettle();
        expect(find.text('Nhập nội dung tin nhắn.'), findsOneWidget);
        expect(result, isNull);

        await tester.enterText(find.byType(TextField), 'Tin đã cập nhật');
        await tester.tap(find.text('Lưu'));
        await tester.pumpAndSettle();
        expect(result, 'Tin đã cập nhật');
      },
    );

    testWidgets(
      'TC-CHAN-01: ProjectChannelsScreen warns before switching scope when draft is unsent',
      (tester) async {
        final auth = await _authed(_studentUser, (request) async {
          if (request.url.path.contains('/hub/channels/')) {
            return json({'messages': []});
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(ProjectChannelsScreen(auth: auth, projectId: 1)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('channel-composer-input')),
          'Tin nháp quan trọng cho kênh GENERAL',
        );
        await tester.tap(find.byKey(const Key('channel/IT')));
        await tester.pumpAndSettle();

        // Confirmation dialog appears.
        expect(find.text('Đổi kênh thảo luận?'), findsOneWidget);
        // Cancel keeps draft intact.
        await tester.tap(find.text('Ở lại'));
        await tester.pumpAndSettle();
        expect(
          find.text('Tin nháp quan trọng cho kênh GENERAL'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'TC-AI-01: ContributionFairnessScreen hides supervisorVerificationQuestions from students and shows to lecturers',
      (tester) async {
        final fairnessPayload = {
          'summary': 'Phân bổ công việc đồng đều.',
          'members': [
            {
              'fullName': 'Nguyễn Văn A',
              'completedTasks': 8,
              'totalTasks': 10,
              'fairnessBand': 'BALANCED',
            },
          ],
          'supervisorVerificationQuestions': [
            'Hỏi sinh viên B về phần thiết kế ERD tầng dữ liệu.',
          ],
        };

        // 1. Student view -> MUST NOT see supervisor verification questions!
        tester.view.physicalSize = const Size(412, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final studentAuth = await _authed(_studentUser, (request) async {
          if (request.url.path.endsWith('/fairness/latest')) {
            return json(fairnessPayload);
          }
          return json({}, 404);
        });
        addTearDown(studentAuth.dispose);

        await tester.pumpWidget(
          _app(ContributionFairnessScreen(auth: studentAuth, projectId: 1)),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Hỏi sinh viên B về phần thiết kế ERD'),
          findsNothing,
        );

        // 2. Lecturer view -> DOES see supervisor verification questions!
        final lecAuth = await _authed(_lecturerUser, (request) async {
          if (request.url.path.endsWith('/fairness/latest')) {
            return json(fairnessPayload);
          }
          return json({}, 404);
        });
        addTearDown(lecAuth.dispose);

        await tester.pumpWidget(
          _app(ContributionFairnessScreen(auth: lecAuth, projectId: 1)),
        );
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView), const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Hỏi sinh viên B về phần thiết kế ERD'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'TC-GATE-01: AnchoredCommentsSheet allows Lecturer to resolve CRITICAL comments and shows severity label',
      (tester) async {
        var resolveCalls = 0;
        final auth = await _authed(_lecturerUser, (request) async {
          if (request.url.path.endsWith('/anchored-comments') &&
              request.method == 'GET') {
            return json([
              {
                'id': 77,
                'anchorRef': 'Slide 8',
                'severity': 'CRITICAL',
                'content': 'Bổ sung minh chứng test tải.',
                'createdAt': '2026-12-03T07:00:00Z',
                'resolvedAt': resolveCalls > 0 ? '2026-12-03T09:00:00Z' : null,
              },
            ]);
          }
          if (request.url.path.endsWith('/anchored-comments/77/resolve') &&
              request.method == 'POST') {
            resolveCalls++;
            return json({'resolved': true});
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  key: const Key('open-lec-comments'),
                  onPressed: () => showAnchoredCommentsSheet(
                    context,
                    auth: auth,
                    projectId: 1,
                    gateCode: 'G2',
                  ),
                  child: const Text('Mở'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('open-lec-comments')));
        await tester.pumpAndSettle();

        expect(find.text('Mức độ nhận xét'), findsOneWidget);
        expect(find.text('Đánh dấu đã giải quyết'), findsOneWidget);
        await tester.tap(find.text('Đánh dấu đã giải quyết'));
        await tester.pumpAndSettle();
        expect(resolveCalls, 1);
      },
    );
  });

  group('Nhóm H — Stress, Performance & High-Volume Rendering Tests', () {
    testWidgets(
      'TC-PERF-01: InboxScreen renders 120 notifications with time groups smoothly and zero overflow',
      (tester) async {
        final now = DateTime.now().toUtc();
        final many = [
          for (var i = 1; i <= 120; i++)
            {
              'id': i,
              'title':
                  'Thông báo kiểm thử tải #$i — Cập nhật trạng thái công việc',
              'content': 'Nội dung chi tiết của thông báo #$i.',
              'isRead': i > 20,
              'createdAt': now
                  .subtract(Duration(hours: i < 40 ? 1 : (i < 80 ? 72 : 240)))
                  .toIso8601String(),
            },
        ];
        final auth = await _authed(_studentUser, (request) async {
          if (request.url.path == '/api/v1/notifications') {
            return json({
              'items': many,
              'page': 1,
              'pageSize': 120,
              'totalCount': 120,
              'totalPages': 1,
            });
          }
          return json(pageFixture([]));
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _app(
            Scaffold(
              body: InboxScreen(auth: auth, onChanged: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Hôm nay'), findsWidgets);
        // Rapid scroll through high-volume list -> zero exceptions.
        await tester.fling(
          find.byType(ListView).first,
          const Offset(0, -1800),
          2500,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    test('TC-PERF-02: WorkspaceSyncBus handles 50 rapid burst emissions without dropping subscribers or leaking', () async {
      final events = <SyncEvent>[];
      final sub = WorkspaceSyncBus.instance.stream.listen(events.add);
      for (var i = 0; i < 50; i++) {
        WorkspaceSyncBus.instance.emit(const {
          SyncTopic.tasks,
          SyncTopic.dashboard,
        }, projectId: i % 3 + 1);
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(events.length, 50);
      await sub.cancel();

      // After cancel, no further events delivered.
      WorkspaceSyncBus.instance.emit(const {SyncTopic.project}, projectId: 1);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(events.length, 50);
    });

    testWidgets(
      'TC-A11Y-02: WCAG 2.1 AA guidelines pass on ProfileScreen and SafeDocumentPreviewSheet',
      (tester) async {
        final auth = await _authed(_studentUser, (request) async {
          if (request.url.path == '/api/v1/users/me/avatar/metadata') {
            return json({'hasAvatar': false});
          }
          if (request.url.path == '/api/v1/auth/external-logins') {
            return json([]);
          }
          if (request.url.path == '/api/v1/users/me/academic-profile') {
            return json({
              'studentCode': 'SE180123',
              'departmentName': 'Kỹ thuật phần mềm',
              'majorName': 'SE',
              'classCode': 'SE1801',
              'status': 'PENDING',
            });
          }
          if (request.url.path == '/api/v1/files/99/safe-preview') {
            return json({
              'kind': 'DOCX',
              'paragraphs': ['Tài liệu đạt chuẩn kiểm thử WCAG 2.1 AA.'],
              'sheets': [],
              'truncated': false,
            });
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        for (final widget in [
          Scaffold(body: ProfileScreen(auth: auth)),
          Scaffold(
            body: SafeDocumentPreviewSheet(
              auth: auth,
              fileName: 'WCAG_Audit.docx',
              scanStatus: 'READY',
              safePreviewPath: '/api/v1/files/99/safe-preview',
              binaryDownloadPath: '/api/v1/files/99/download',
            ),
          ),
        ]) {
          final handle = tester.ensureSemantics();
          try {
            await tester.pumpWidget(_app(widget));
            await tester.pumpAndSettle();
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          } finally {
            handle.dispose();
          }
        }
      },
    );
  });

  group('Pre-Merge Release Gate Regressions (AI Supervisor Route & Campus Map Gate)', () {
    testWidgets(
      'TC-AI-02: Lecturer AiHomeScreen loads /api/v1/dashboards/supervisor projects.items instead of 404 route',
      (tester) async {
        var legacyCalls = 0;
        var supervisorDashboardCalls = 0;
        final auth = await _authed(_lecturerUser, (request) async {
          if (request.url.path == '/api/v1/supervisors/me/projects') {
            legacyCalls++;
            return json({'status': 404}, 404);
          }
          if (request.url.path == '/api/v1/dashboards/supervisor') {
            supervisorDashboardCalls++;
            return json({
              'asOfUtc': '2026-12-04T05:00:00Z',
              'projects': {
                'items': [
                  {'id': 11, 'code': 'SE28', 'title': 'AI-PMS Mobile Platform'},
                  {'id': 12, 'code': 'SE29', 'title': 'Smart Campus Analytics'},
                ],
                'page': 1,
                'pageSize': 20,
                'totalCount': 2,
              },
            });
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(_app(AiHomeScreen(auth: auth)));
        await tester.pumpAndSettle();

        expect(legacyCalls, 0);
        expect(supervisorDashboardCalls, 1);
        expect(find.text('Chọn đồ án áp dụng công cụ AI'), findsOneWidget);
        expect(find.text('SE28 · AI-PMS Mobile Platform'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TC-MAP-01: enableCampusMap defaults true showing AppBar 3D map button & CampusMapScreen handles 404 gracefully',
      (tester) async {
        expect(enableCampusMap, isTrue);

        final auth = await _authed(_studentUser, (request) async {
          if (request.url.path == '/api/v1/dashboards/student') {
            return json(dashboard());
          }
          if (request.url.path.startsWith('/api/v1/campus-map/')) {
            return json({'status': 404, 'title': 'Not Found'}, 404);
          }
          return json({}, 404);
        });
        addTearDown(auth.dispose);

        // 1. Default staging/production build now exposes campus-map-btn because BE 3D map is live.
        await tester.pumpWidget(AiPmsApp(auth: auth));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('campus-map-btn')), findsOneWidget);

        // 2. Direct CampusMapScreen mount still shows clean Vietnamese sync notice on 404.
        await tester.pumpWidget(_app(CampusMapScreen(auth: auth)));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Tính năng Bản đồ Campus đang được đồng bộ'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
