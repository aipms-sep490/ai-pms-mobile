import 'dart:async';
import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/network/offline_cache_store.dart';
import 'package:ai_pms_mobile/core/push/push_notification_service.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/final_lock_screen.dart';
import 'package:ai_pms_mobile/features/lecturer/lecturer_assignments_screen.dart';
import 'package:ai_pms_mobile/features/lecturer/lecturer_health_heatmap_screen.dart';
import 'package:ai_pms_mobile/features/lecturer/mentor_process_notes_screen.dart';
import 'package:ai_pms_mobile/features/workspace/activity_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

class _FakePushProvider implements PushTokenProvider {
  _FakePushProvider(this.identity);
  final PushDeviceIdentity identity;
  final _refreshCtrl = StreamController<String>.broadcast();
  final _tapCtrl = StreamController<PushNotificationPayload>.broadcast();

  @override
  Future<PushDeviceIdentity?> obtainToken() async => identity;

  @override
  Stream<String> get tokenRefreshes => _refreshCtrl.stream;

  @override
  Stream<PushNotificationPayload> get notificationTaps => _tapCtrl.stream;

  void close() {
    _refreshCtrl.close();
    _tapCtrl.close();
  }
}

void main() {
  setUp(() => OfflineCacheStore.instance.wipeAll());

  testWidgets(
    'M-11, M-12, M-13 & M-14: Health INSUFFICIENT_DATA + Silent Member, Meeting lock, Mentor note, Supervisor lock/return, Assignments 320dp',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 667));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final calledPaths = <String>[];
      Map<String, dynamic>? lastSupervisorLockBody;
      Map<String, dynamic>? lastMentorNoteBody;
      var meetingLocked = false;

      final lecturerUser = {
        'id': 88,
        'email': 'lecturer@example.test',
        'fullName': 'TS. Nguyễn Minh',
        'roles': ['LECTURER'],
      };

      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          calledPaths.add('${request.method} ${request.url.path}');
          final p = request.url.path;
          if (p == '/api/v1/auth/login') {
            return json({...loginFixture(), 'user': lecturerUser});
          }
          if (p == '/api/v1/auth/me') return json(lecturerUser);
          if (p == '/api/v1/projects/1/hub/health-pulse') {
            return json({
              'status': 'INSUFFICIENT_DATA',
              'summary': 'Chưa đủ dữ liệu hoạt động tuần đầu.',
              'signals': [
                {
                  'code': 'TASKS',
                  'label': 'Tiến độ việc',
                  'status': 'INFO',
                  'detail': '2 việc',
                },
              ],
            });
          }
          if (p == '/api/v1/projects/1/hub/contribution-heatmap') {
            return json({
              'members': [
                {
                  'userId': 17,
                  'fullName': 'Trần Văn Im Lặng',
                  'totalActivities': 0,
                  'daysSinceLastActivity': 14,
                  'weeklyCounts': [0, 0, 0, 0],
                },
              ],
            });
          }
          if (p == '/api/v1/meetings/5') {
            return json({
              'id': 5,
              'projectId': 1,
              'title': 'Họp Sprint 3',
              'status': 'COMPLETED',
              'startAt': '2026-12-01T08:00:00Z',
              'endAt': '2026-12-01T09:00:00Z',
              'concurrencyToken': 'mtok-5',
              'canLockNotes': !meetingLocked,
              'notesLockedAt': meetingLocked ? '2026-12-01T10:00:00Z' : null,
              'participants': [],
              'feedbacks': [],
            });
          }
          if (p == '/api/v1/meetings/5/collaboration') {
            return json({'myRsvp': null, 'canLockNotes': !meetingLocked});
          }
          if (p == '/api/v1/projects/1') {
            return json({'id': 1, 'title': 'Đồ án V4', 'status': 'ACTIVE'});
          }
          if (p == '/api/v1/meetings/5/decisions') {
            return json(
              pageFixture([
                {
                  'id': 1,
                  'content': 'Dùng Flutter 3.50',
                  'status': 'SUPERSEDED',
                  'createdByFullName': 'Nhóm trưởng',
                  'createdAt': '2026-12-01T08:30:00Z',
                },
              ]),
            );
          }
          if (p == '/api/v1/meetings/5/notes/lock' &&
              request.method == 'POST') {
            meetingLocked = true;
            return json({'locked': true});
          }
          if (p == '/api/v1/projects/1/individual-process-scores') {
            return json({
              'isDisciplineMentor': true,
              'gates': [
                {
                  'gateInstanceId': 10,
                  'gateCode': 'G1',
                  'gateName': 'Gate 1',
                  'isFinalized': false,
                  'scores': [
                    {
                      'studentId': 17,
                      'studentFullName': 'Sinh viên SE',
                      'majorName': 'SE',
                      'mentorReferenceNotes': '',
                      'canEditMentorNote': true,
                      'concurrencyToken': 'ct-1',
                    },
                  ],
                },
              ],
            });
          }
          if (p ==
                  '/api/v1/projects/1/gates/10/individual-process-scores/17/mentor-note' &&
              request.method == 'PUT') {
            lastMentorNoteBody =
                jsonDecode(request.body) as Map<String, dynamic>;
            return json({'ok': true});
          }
          if (p == '/api/v1/projects/1/final-submission/lock-status') {
            return json({
              'status': 'PENDING_SUPERVISOR_LOCK',
              'isPrimarySupervisor': true,
              'canSupervisorLock': true,
              'draftConcurrencyToken': 'fl-tok',
              'draftItems': [
                {
                  'deliverableVersionId': 1,
                  'title': 'Báo cáo Final',
                  'versionNumber': 2,
                  'versionStatus': 'SUBMITTED',
                  'wasRequired': true,
                  'files': [],
                },
              ],
              'blockers': [],
            });
          }
          if (p == '/api/v1/projects/1/final-submission/supervisor-lock' &&
              request.method == 'POST') {
            lastSupervisorLockBody =
                jsonDecode(request.body) as Map<String, dynamic>;
            return json({'status': 'OPEN'});
          }
          if (p == '/api/v1/reviewers/me/gate-assignments') {
            return json(
              pageFixture([
                {
                  'id': '99',
                  'projectId': '1',
                  'projectCode': 'SE28',
                  'projectTitle': 'Đồ án liên ngành',
                  'gateCode': 'G2',
                  'status': 'REVOKED',
                },
              ]),
            );
          }
          if (p == '/api/v1/evaluation-assignments/my') {
            return json(
              pageFixture([
                {
                  'id': '101',
                  'projectId': '1',
                  'projectCode': 'SE28',
                  'projectTitle': 'Đồ án bảo vệ',
                  'evaluationType': 'DEFENSE',
                  'isNonBlocking': true,
                  'status': 'ASSIGNED',
                },
              ]),
            );
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      addTearDown(auth.dispose);
      addTearDown(api.close);
      await auth.signIn('lecturer@example.test', 'secret');

      // M-11 Health Pulse INSUFFICIENT_DATA + Silent Member > 10d
      await tester.pumpWidget(
        MaterialApp(
          home: LecturerHealthHeatmapScreen(auth: auth, projectId: 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chưa đủ dữ liệu'), findsOneWidget);
      expect(find.text('Silent Member > 10d'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // M-12 Meeting Notes Lock + Append-only Decisions
      await tester.pumpWidget(
        MaterialApp(
          home: MeetingDetailScreen(auth: auth, id: 5, onChanged: () {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dùng Flutter 3.50'), findsOneWidget);
      final lockBtn = find.byKey(const Key('lock-meeting-notes-btn'));
      await tester.scrollUntilVisible(
        lockBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(lockBtn);
      await tester.pumpAndSettle();
      final confirmLockBtn = find.byKey(const Key('impact-diff-confirm-btn'));
      await tester.ensureVisible(confirmLockBtn);
      await tester.pumpAndSettle();
      await tester.tap(confirmLockBtn);
      await tester.pumpAndSettle();
      expect(meetingLocked, isTrue);

      // M-12 Mentor Reference Note (zero numeric score inputs)
      await tester.pumpWidget(
        MaterialApp(home: MentorProcessNotesScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      final editNoteBtn = find.byKey(const Key('edit-mentor-note-10-17'));
      await tester.scrollUntilVisible(
        editNoteBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(editNoteBtn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('mentor-note-field')),
        'Đóng góp tốt phần kiến trúc API.',
      );
      final saveMentorBtn = find.byKey(const Key('mentor-note-save-btn'));
      await tester.ensureVisible(saveMentorBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveMentorBtn);
      await tester.pumpAndSettle();
      expect(
        lastMentorNoteBody?['mentorReferenceNotes'],
        'Đóng góp tốt phần kiến trúc API.',
      );

      // M-13 Primary Supervisor RETURN_TO_OPEN via /supervisor-lock (NEVER calls /checklist or /reopen)
      await tester.pumpWidget(
        MaterialApp(home: FinalLockScreen(auth: auth, projectId: 1)),
      );
      await tester.pumpAndSettle();
      final returnBtn = find.byKey(const Key('supervisor-return-open-btn'));
      await tester.scrollUntilVisible(
        returnBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(returnBtn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('impact-diff-reason-field')),
        'Cần cập nhật lại phụ lục kiểm thử cuối kỳ.',
      );
      final confirmReturnBtn = find.byKey(const Key('impact-diff-confirm-btn'));
      await tester.ensureVisible(confirmReturnBtn);
      await tester.pumpAndSettle();
      await tester.tap(confirmReturnBtn);
      await tester.pumpAndSettle();
      expect(lastSupervisorLockBody?['decision'], 'RETURN_TO_OPEN');
      expect(
        calledPaths,
        isNot(contains('GET /api/v1/projects/1/final-submission/checklist')),
      );
      expect(
        calledPaths,
        isNot(contains('POST /api/v1/projects/1/final-submission/reopen')),
      );

      // M-14 Assignments REVOKED lock + POL-06 label at 320dp 2.0x textScale
      await tester.pumpWidget(
        MaterialApp(home: LecturerAssignmentsScreen(auth: auth)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('đã bị thu hồi'), findsOneWidget);
      final evalTab = find.byKey(const Key('assignments-tab-eval'));
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(evalTab);
      await tester.pumpAndSettle();
      expect(find.text('POL-06 · Hội đồng bảo vệ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('M-15-MOB: PushNotificationService registers token on login and revokes with valid Bearer BEFORE signOut clears session', () async {
    final events = <String>[];
    String? revokeAuthHeader;

    final api = ApiClient(
      origin: 'https://api.example.test',
      client: MockClient((request) async {
        events.add('${request.method} ${request.url.path}');
        if (request.url.path == '/api/v1/auth/login') {
          return json(loginFixture());
        }
        if (request.url.path == '/api/v1/auth/me') return json(user);
        if (request.url.path == '/api/v1/users/me/device-tokens' &&
            request.method == 'POST') {
          return json({'id': 1, 'deviceId': 'dev-abc'});
        }
        if (request.url.path == '/api/v1/users/me/device-tokens/dev-abc' &&
            request.method == 'DELETE') {
          revokeAuthHeader = request.headers['Authorization'];
          return http.Response('', 204);
        }
        if (request.url.path == '/api/v1/auth/logout') {
          return http.Response('', 204);
        }
        return json({}, 404);
      }),
    );
    final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
    final provider = _FakePushProvider(
      const PushDeviceIdentity(
        deviceId: 'dev-abc',
        platform: 'ANDROID',
        token: 'fcm-123',
      ),
    );
    final push = PushNotificationService(auth: auth, provider: provider);
    addTearDown(() {
      push.dispose();
      provider.close();
      auth.dispose();
      api.close();
    });

    await auth.signIn('student@example.test', 'secret');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(push.registeredDeviceId, 'dev-abc');

    await auth.signOut();
    expect(revokeAuthHeader, 'Bearer fixture-access');
    final deleteIdx = events.indexOf(
      'DELETE /api/v1/users/me/device-tokens/dev-abc',
    );
    final logoutIdx = events.indexOf('POST /api/v1/auth/logout');
    expect(deleteIdx, greaterThan(-1));
    expect(logoutIdx, greaterThan(deleteIdx));
  });

  testWidgets(
    'M-16: OfflineCacheStore serves cached Dashboard on network offline and wipes cleanly on signOut',
    (tester) async {
      var offline = false;
      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return json(loginFixture());
          }
          if (request.url.path == '/api/v1/auth/me') return json(user);
          if (request.url.path == '/api/v1/auth/logout') {
            return http.Response('', 204);
          }
          if (request.url.path == '/api/v1/dashboards/student') {
            if (offline) throw Exception('SocketException: offline');
            return json(dashboard());
          }
          if (request.url.path == '/api/v1/students/me/next-actions') {
            if (offline) throw Exception('SocketException: offline');
            return json({'items': []});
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
          home: Scaffold(body: DashboardScreen(auth: auth)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('62%'), findsOneWidget);

      // Go offline -> refresh serves cached data with OfflineCacheBanner!
      offline = true;
      await tester.tap(find.byKey(const Key('refresh-dashboard-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline-cache-banner')), findsOneWidget);
      expect(find.text('62%'), findsOneWidget);

      // Sign out wipes offline cache completely (zero cross-user leakage).
      await auth.signOut();
      expect(
        OfflineCacheStore.instance.read(17, 'student_dashboard', 'home'),
        isNull,
      );
    },
  );
}
