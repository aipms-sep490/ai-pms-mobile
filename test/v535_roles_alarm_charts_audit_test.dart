import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_pms_mobile/app.dart';
import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/auth/project_role_context.dart';
import 'package:ai_pms_mobile/core/network/v4_error_mapper.dart';
import 'package:ai_pms_mobile/core/push/device_notification_coordinator.dart';
import 'package:ai_pms_mobile/core/push/native_notification_bridge.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/gates_final/gate_detail_screen.dart';
import 'package:ai_pms_mobile/features/lecturer/lecturer_assignments_screen.dart';
import 'package:ai_pms_mobile/features/peer_eval/champion_box_voting_screen.dart';
import 'package:ai_pms_mobile/features/supervisor/supervisor_screens.dart';
import 'package:ai_pms_mobile/features/workspace/activity_screen.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_kanban_view.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:ai_pms_mobile/ui/data_visuals.dart';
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

Uint8List _bytes(Object body) =>
    Uint8List.fromList(utf8.encode(jsonEncode(body)));

Widget _themed(Widget child, {Key? appKey}) =>
    MaterialApp(key: appKey, theme: buildAppTheme(), home: child);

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

class _AlarmFakeBridge implements PlatformNotificationBridge {
  bool notificationsGranted = true;
  bool overlayGranted = true;
  bool notificationsEnabled = true;
  bool meetingRemindersEnabled = true;
  bool meetingStartSoonAlertEnabled = true;
  bool meetingAlarmSoundEnabled = true;
  bool chatBubbleEnabled = true;
  bool backgroundSyncEnabled = true;
  int stopCalls = 0;
  ActiveMeetingAlarm? activeAlarm;
  final Set<int> mutedIds = <int>{};
  final Set<int> attendedIds = <int>{};
  String? lastReminderStage;

  final _taps = StreamController<Map<String, dynamic>>.broadcast();
  final _alarms = StreamController<ActiveMeetingAlarm?>.broadcast();

  NativeNotificationStatus _status() => NativeNotificationStatus(
    supported: true,
    notificationsGranted: notificationsGranted,
    overlayGranted: overlayGranted,
    notificationsEnabled: notificationsEnabled,
    meetingRemindersEnabled: meetingRemindersEnabled,
    meetingStartSoonAlertEnabled: meetingStartSoonAlertEnabled,
    meetingAlarmSoundEnabled: meetingAlarmSoundEnabled,
    chatBubbleEnabled: chatBubbleEnabled,
    backgroundSyncEnabled: backgroundSyncEnabled,
    scheduledMeetingsCount: 0,
    sdkInt: 34,
  );

  @override
  bool get isSupported => true;

  @override
  Stream<Map<String, dynamic>> get tapEvents => _taps.stream;

  @override
  Stream<ActiveMeetingAlarm?> get alarmStateEvents => _alarms.stream;

  @override
  Future<NativeNotificationStatus> initialize() async => _status();

  @override
  Future<NativeNotificationStatus> getStatus() async => _status();

  @override
  Future<bool> requestNotificationPermission() async => true;

  @override
  Future<bool> openOverlayPermissionSettings() async => true;

  @override
  Future<bool> openNotificationSettings() async => true;

  @override
  Future<NativeNotificationStatus> updatePreferences({
    bool? notificationsEnabled,
    bool? meetingRemindersEnabled,
    bool? meetingStartSoonAlertEnabled,
    bool? meetingAlarmSoundEnabled,
    bool? chatBubbleEnabled,
    bool? backgroundSyncEnabled,
  }) async {
    if (notificationsEnabled != null) {
      this.notificationsEnabled = notificationsEnabled;
    }
    if (meetingRemindersEnabled != null) {
      this.meetingRemindersEnabled = meetingRemindersEnabled;
    }
    if (meetingStartSoonAlertEnabled != null) {
      this.meetingStartSoonAlertEnabled = meetingStartSoonAlertEnabled;
    }
    if (meetingAlarmSoundEnabled != null) {
      this.meetingAlarmSoundEnabled = meetingAlarmSoundEnabled;
    }
    if (chatBubbleEnabled != null) this.chatBubbleEnabled = chatBubbleEnabled;
    if (backgroundSyncEnabled != null) {
      this.backgroundSyncEnabled = backgroundSyncEnabled;
    }
    return _status();
  }

  @override
  Future<void> syncSessionCredentials({
    required String apiBaseUrl,
    required String accessToken,
    required int userId,
    required String userName,
  }) async {}

  @override
  Future<void> clearSessionCredentials() async {
    activeAlarm = null;
    attendedIds.clear();
    _alarms.add(null);
  }

  @override
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? entityType,
    int? entityId,
    int? projectId,
    String channelId = 'aipms_general',
  }) async {}

  @override
  Future<void> showMeetingReminder({
    required int meetingId,
    required String title,
    String? projectCode,
    required DateTime startAtUtc,
    int? projectId,
    String sourceType = 'MEETING',
    String reminderStage = MeetingReminderStage.pre30m,
    bool? ringAlarm,
  }) async {
    lastReminderStage = reminderStage;
    if (ringAlarm ?? meetingAlarmSoundEnabled) {
      activeAlarm = ActiveMeetingAlarm(
        meetingId: meetingId,
        title: title,
        projectCode: projectCode ?? '',
        startAtUtc: startAtUtc,
        projectId: projectId,
        sourceType: sourceType,
        reminderStage: reminderStage,
      );
      _alarms.add(activeAlarm);
    }
  }

  @override
  Future<void> stopMeetingAlarm() async {
    stopCalls++;
    activeAlarm = null;
    _alarms.add(null);
  }

  @override
  Future<ActiveMeetingAlarm?> getActiveMeetingAlarm() async => activeAlarm;

  @override
  Future<Set<int>> setMeetingMuted(int meetingId, bool muted) async {
    if (muted) {
      mutedIds.add(meetingId);
    } else {
      mutedIds.remove(meetingId);
    }
    return Set<int>.of(mutedIds);
  }

  @override
  Future<Set<int>> getMutedMeetingIds() async => Set<int>.of(mutedIds);

  @override
  Future<Set<int>> markMeetingAttended(
    int meetingId, {
    bool attended = true,
    String sourceType = 'MEETING',
  }) async {
    if (attended) {
      attendedIds.add(meetingId);
      if (activeAlarm?.meetingId == meetingId) {
        activeAlarm = null;
        _alarms.add(null);
      }
    } else {
      attendedIds.remove(meetingId);
    }
    return Set<int>.of(attendedIds);
  }

  @override
  Future<Set<int>> getAttendedMeetingIds() async => Set<int>.of(attendedIds);

  @override
  Future<void> showChatNotification({
    required String conversationId,
    required String conversationTitle,
    required String senderName,
    required String body,
    bool openOutsideBubble = true,
  }) async {}

  @override
  Future<bool> showChatBubble({
    required String conversationId,
    required String conversationTitle,
    required String senderName,
    required String body,
    bool autoExpand = false,
  }) async => true;

  @override
  Future<void> dismissChatBubble() async {}

  @override
  Future<int> syncMeetingReminders(
    List<MeetingReminderScheduleItem> meetings,
  ) async => meetings.length;

  @override
  Future<void> setBackgroundSyncActive(bool active) async {}

  @override
  Future<Map<String, dynamic>?> consumeInitialLaunchPayload() async => null;

  @override
  void dispose() {
    unawaited(_taps.close());
    unawaited(_alarms.close());
  }
}

void main() {
  group('V5.3.5 Error Architecture & Business Condition Mapping', () {
    test('ApiException.requiresReload distinguishes stale concurrency from V5.2 business 409s', () {
      const businessBlocks = [
        'PEER_VOTING_REQUIRED',
        'MENTOR_MKT_REVIEW_REQUIRED',
        'EVIDENCE_REQUIRED',
        'EVALUATOR_ROLE_CONFLICT',
        'PROJECT_NOT_ACTIVE',
        'CORE_GATE_TASK_CANNOT_CANCEL',
        'FINAL_SUBMISSION_LOCKED',
      ];
      for (final code in businessBlocks) {
        final ex = ApiException('Blocked', statusCode: 409, errorCode: code);
        expect(ex.requiresReload, isFalse, reason: '$code is a business block');
        expect(
          ex.isConditionBlock,
          isTrue,
          reason: '$code should flag condition block',
        );
      }

      const staleCodes = [
        'STALE_CONCURRENCY_TOKEN',
        'CONCURRENCY_CONFLICT',
        'PEER_STALE',
        'CHAT_STALE',
        'WORKING_AGREEMENT_STALE',
      ];
      for (final code in staleCodes) {
        final ex = ApiException('Stale', statusCode: 409, errorCode: code);
        expect(ex.requiresReload, isTrue, reason: '$code must trigger reload');
      }

      const codeless409 = ApiException('Conflict', statusCode: 409);
      expect(codeless409.requiresReload, isTrue);
    });

    test('parseV4ApiError maps V5.2/V5.3 codes, 422 fieldErrors, and 410 server detail', () {
      final closed = parseV4ApiError(
        409,
        _bytes({'code': 'VIDEO_JOIN_WINDOW_CLOSED', 'detail': 'Closed'}),
      );
      expect(closed.message, contains('phòng họp'));

      final invalid = parseV4ApiError(
        422,
        _bytes({
          'title': 'Validation failed',
          'errors': {
            'edunextSubmissionUrl': ['URL phải dùng https://'],
          },
        }),
      );
      expect(invalid.message, contains('URL phải dùng https://'));

      final gone = parseV4ApiError(
        410,
        _bytes({
          'code': 'FEATURE_DECOMMISSIONED',
          'detail': 'Chấm điểm câu trả lời đã được gỡ trong V5.2.',
        }),
      );
      expect(gone.message, contains('đã được gỡ'));
    });
  });

  group('V5.3.5 Lecturer 3-Hat Workspace, D17 COI & Gate Evidence Review', () {
    testWidgets(
      'LecturerProjectRoster merges PRIMARY + Mentor MKT + Stage Reviewer with strict D17 COI filter separation',
      (tester) async {
        const lecturer = {
          'id': 42,
          'email': 'gv.multi@fpt.edu.vn',
          'fullName': 'TS. Nguyễn Đa Vai',
          'roles': ['LECTURER'],
        };
        final auth = await _signedInAs(lecturer, (req) async {
          if (req.url.path == '/api/v1/dashboards/supervisor') {
            return _json({
              'capacity': {
                'assignedProjects': 1,
                'profileMaxActiveProjects': 5,
              },
              'pendingProgressReviews': 1,
              'overdueTasks': 0,
              'projects': pageFixture([
                {
                  'id': 10,
                  'code': 'PRJ-IT10',
                  'title': 'Hệ thống quản lý học vụ',
                  'status': 'ACTIVE',
                  'progressPercentage': 62,
                  'supervisorRole': 'PRIMARY',
                },
              ]),
            });
          }
          if (req.url.path == '/api/v1/supervisors/assignments') {
            return _json([
              {
                'projectId': 10,
                'projectCode': 'PRJ-IT10',
                'projectTitle': 'Hệ thống quản lý học vụ',
                'assignmentType': 'PRIMARY',
                'status': 'ACTIVE',
              },
              {
                'projectId': 20,
                'projectCode': 'PRJ-MKT20',
                'projectTitle': 'Chiến dịch thương hiệu số IT-MKT',
                'assignmentType': 'DISCIPLINE_MENTOR',
                'status': 'ACTIVE',
              },
            ]);
          }
          if (req.url.path == '/api/v1/reviewers/me/gate-assignments') {
            return _json([
              {
                'id': '301',
                'projectId': '30',
                'projectCode': 'PRJ-REV30',
                'projectName': 'Ứng dụng Du lịch Thông minh',
                'gateCode': 'G2',
                'status': 'ASSIGNED',
              },
            ]);
          }
          if (req.url.path == '/api/v1/supervisors/me/triage-queue') {
            return _json({'totalCount': 0, 'items': const []});
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        final roster = await LecturerProjectRoster.load(auth);
        expect(roster.primaryCount, 1);
        expect(roster.mentorCount, 1);
        expect(roster.reviewerCount, 1);
        expect(roster.projects.length, 3);

        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: SupervisorDashboardScreen(
                auth: auth,
                onChanged: () {},
                onOpenProjects: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('lecturer-hat-distribution-bar')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('Chiến dịch thương hiệu số IT-MKT'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Chiến dịch thương hiệu số IT-MKT'), findsOneWidget);

        // Switch to Stage Review filter -> D17 COI: must ONLY show project 30, NEVER PRIMARY project 10!
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
        await tester.pumpAndSettle();
        final stageChip = find.byKey(
          const ValueKey('lecturer-role/STAGE_REVIEW'),
        );
        await tester.ensureVisible(stageChip);
        await tester.tap(stageChip);
        await tester.pumpAndSettle();

        expect(find.text('Ứng dụng Du lịch Thông minh'), findsOneWidget);
        expect(find.text('Hệ thống quản lý học vụ'), findsNothing);
      },
    );

    testWidgets(
      'LecturerAssignmentsScreen opens GateDetailScreen & parses real latestArtifact DTO cleanly',
      (tester) async {
        const reviewer = {
          'id': 55,
          'email': 'gv.rev@fpt.edu.vn',
          'fullName': 'ThS. Phạm Phản Biện',
          'roles': ['LECTURER'],
        };
        final auth = await _signedInAs(reviewer, (req) async {
          if (req.url.path == '/api/v1/reviewers/me/gate-assignments') {
            return _json([
              {
                'id': 901,
                'projectId': 77,
                'projectCode': 'PRJ-77',
                'projectName': 'Nền tảng AI Logistics',
                'gateCode': 'G2',
                'status': 'ASSIGNED',
              },
            ]);
          }
          if (req.url.path == '/api/v1/projects/77/review-gates/G2/checklist') {
            return _json({
              'gateCode': 'G2',
              'title': 'Thiết kế kiến trúc',
              'status': 'IN_REVIEW',
              'requirements': [
                {
                  'id': 501,
                  'evidenceCode': 'SDD_DOC',
                  'title': 'Tài liệu thiết kế hệ thống',
                  'isMandatory': true,
                  'verificationStatus': 'PENDING',
                  'latestArtifact': {
                    'evidenceId': 8801,
                    'version': 2,
                    'filename': 'SDD_Architecture_v2.pdf',
                    'contentType': 'application/pdf',
                    'scanStatus': 'CLEAN',
                  },
                },
              ],
            });
          }
          if (req.url.path ==
              '/api/v1/projects/77/document-annotations/summary') {
            return _json({'items': const []});
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(_themed(LecturerAssignmentsScreen(auth: auth)));
        await tester.pumpAndSettle();

        final inspectBtn = find.byKey(
          const Key('stage-review-inspect-btn-901'),
        );
        expect(inspectBtn, findsOneWidget);
        await tester.tap(inspectBtn);
        await tester.pumpAndSettle();

        expect(find.byType(GateDetailScreen), findsOneWidget);
        expect(find.text('Tài liệu thiết kế hệ thống'), findsOneWidget);
        expect(find.textContaining('SDD_Architecture_v2.pdf'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('V5.3.5 Non-Core Roles (Dept Staff + Dual Admin/Staff)', () {
    testWidgets(
      'Dual ADMIN + DEPARTMENT_STAFF user switches cleanly between Dept Oversight and Platform Health; Portfolio risk bar filters server-side',
      (tester) async {
        final queries = <String>[];
        const dualUser = {
          'id': 9,
          'email': 'dual.hod@fpt.edu.vn',
          'fullName': 'TS. Trần Quản Trị Bộ Môn',
          'roles': ['ADMIN', 'DEPARTMENT_STAFF'],
          'departmentId': 3,
        };
        final auth = await _signedInAs(dualUser, (req) async {
          if (req.url.path == '/api/v1/dashboards/department') {
            queries.add(req.url.query);
            return _json({
              'summary': {
                'totalProjects': 4,
                'projectStates': [
                  {'status': 'ACTIVE', 'count': 3},
                  {'status': 'DRAFT', 'count': 1},
                ],
                'riskLevels': [
                  {'status': 'HIGH', 'count': 2},
                  {'status': 'LOW', 'count': 2},
                ],
              },
              'projects': pageFixture([
                {
                  'id': 40,
                  'code': 'PRJ-40',
                  'title': 'Nhóm có rủi ro chậm tiến độ',
                  'status': 'ACTIVE',
                  'analysis': {
                    'riskLevel': 'HIGH',
                    'reasons': ['Trễ hạn mốc 2'],
                  },
                },
              ]),
            });
          }
          if (req.url.path == '/api/v1/risk-alerts/portfolio') {
            queries.add(req.url.query);
            return _json({
              'items': [
                {
                  'projectId': 40,
                  'projectCode': 'PRJ-40',
                  'projectTitle': 'Nhóm có rủi ro chậm tiến độ',
                  'analysis': {
                    'riskLevel': 'HIGH',
                    'reasons': ['Trễ hạn mốc 2'],
                  },
                },
              ],
              'page': 1,
              'totalPages': 1,
              'totalCount': 1,
            });
          }
          if (req.url.path == '/api/v1/system') {
            return _json({'status': 'HEALTHY', 'version': '5.3.5'});
          }
          if (req.url.path == '/api/v1/dashboards/me') {
            return _json({'activeUsersCount': 120});
          }
          if (req.url.path ==
              '/api/v1/notifications/email-deliveries/summary') {
            return _json({
              'sentCount': 45,
              'failedCount': 0,
              'pendingCount': 2,
            });
          }
          if (req.url.path == '/api/v1/security/roles') {
            return _json({'totalCount': 6, 'items': const []});
          }
          if (req.url.path == '/api/v1/security/audit-logs') {
            return _json({'items': const []});
          }
          return _json({}, 404);
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(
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

        expect(
          find.byKey(const Key('companion-view-dept-chip')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('companion-view-admin-chip')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('portfolio-risk-distribution-bar')),
          findsOneWidget,
        );

        final highRiskPill = find.text('Cao: 2');
        await tester.ensureVisible(highRiskPill);
        await tester.tap(highRiskPill);
        await tester.pumpAndSettle();
        expect(queries.any((q) => q.contains('riskLevel=HIGH')), isTrue);

        await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('companion-view-admin-chip')));
        await tester.pumpAndSettle();
        expect(find.text('120 người dùng'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('V5.3.5 30-Minute Pre-Meeting Alarm Bell & Tap-to-Silence', () {
    testWidgets(
      'Ringing alarm shows pulsing top banner in AiPmsApp and tapping Silence stops it immediately',
      (tester) async {
        final bridge = _AlarmFakeBridge();
        final auth = await _signedInAs(user, (req) async {
          if (req.url.path == '/api/v1/dashboards/student') {
            return _json(dashboard());
          }
          if (req.url.path == '/api/v1/notifications/unread-count') {
            return _json({'unreadCount': 0});
          }
          if (req.url.path == '/api/v1/notifications') {
            return _json(pageFixture(const []));
          }
          if (req.url.path == '/api/v1/calendar/events') {
            return _json(const []);
          }
          return _json({}, 404);
        });
        final coord = DeviceNotificationCoordinator(auth: auth, bridge: bridge);
        DeviceNotificationCoordinator.activeInstance = coord;
        addTearDown(() {
          if (identical(DeviceNotificationCoordinator.activeInstance, coord)) {
            DeviceNotificationCoordinator.activeInstance = null;
          }
          coord.dispose();
          bridge.dispose();
          auth.dispose();
        });

        await tester.pumpWidget(
          AiPmsApp(
            auth: auth,
            notificationCoordinator: coord,
            enableRealtime: false,
          ),
        );
        await tester.pumpAndSettle();

        await coord.triggerTestMeetingAlarmBell();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(
          find.byKey(const Key('meeting-alarm-ringing-banner')),
          findsOneWidget,
        );
        final silenceBtn = find.byKey(const Key('meeting-alarm-silence-btn'));
        expect(silenceBtn, findsOneWidget);

        await tester.tap(silenceBtn);
        await tester.pumpAndSettle();

        expect(bridge.stopCalls, greaterThanOrEqualTo(1));
        expect(
          find.byKey(const Key('meeting-alarm-ringing-banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'MeetingDetailScreen renders Bell card, per-meeting mute toggle, Attendance bar & Leader attendance button',
      (tester) async {
        final bridge = _AlarmFakeBridge();
        final futureStart = DateTime.now()
            .toUtc()
            .add(const Duration(hours: 2))
            .toIso8601String();
        final futureEnd = DateTime.now()
            .toUtc()
            .add(const Duration(hours: 3))
            .toIso8601String();

        final auth = await _signedInAs(user, (req) async {
          if (req.url.path == '/api/v1/meetings/50') {
            return _json({
              'id': 50,
              'projectId': 1,
              'title': 'Họp rà soát Chặng 2',
              'status': 'SCHEDULED',
              'startAt': futureStart,
              'endAt': futureEnd,
              'feedbacks': const [],
              'participants': [
                {
                  'userId': 17,
                  'fullName': 'Sinh viên kiểm thử',
                  'rsvpStatus': 'ACCEPTED',
                  'attendanceStatus': 'ATTENDED',
                },
                {
                  'userId': 18,
                  'fullName': 'Lê Minh B',
                  'rsvpStatus': 'PENDING',
                  'attendanceStatus': 'ABSENT',
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/meetings/50/collaboration') {
            return _json({'myRsvp': null, 'notesVersion': 0});
          }
          if (req.url.path == '/api/v1/projects/1') {
            return _json({'id': 1, 'teamId': 5, 'status': 'ACTIVE'});
          }
          if (req.url.path == '/api/v1/teams/5') {
            return _json({
              'id': 5,
              'members': [
                {
                  'userId': 17,
                  'fullName': 'Sinh viên kiểm thử',
                  'isLeader': true,
                },
                {'userId': 18, 'fullName': 'Lê Minh B', 'isLeader': false},
              ],
            });
          }
          return _json({}, 404);
        });
        final coord = DeviceNotificationCoordinator(auth: auth, bridge: bridge);
        DeviceNotificationCoordinator.activeInstance = coord;
        addTearDown(() {
          if (identical(DeviceNotificationCoordinator.activeInstance, coord)) {
            DeviceNotificationCoordinator.activeInstance = null;
          }
          coord.dispose();
          bridge.dispose();
          auth.dispose();
        });

        await tester.pumpWidget(
          _themed(MeetingDetailScreen(auth: auth, id: 50, onChanged: () {})),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('meeting-alarm-bell-card')),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.byKey(const Key('meeting-alarm-bell-card')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('meeting-bell-toggle-btn')));
        await tester.pumpAndSettle();
        expect(bridge.mutedIds.contains(50), isTrue);

        await tester.tap(find.byKey(const Key('meeting-bell-toggle-btn')));
        await tester.pumpAndSettle();
        expect(bridge.mutedIds.contains(50), isFalse);

        await tester.scrollUntilVisible(
          find.byKey(const Key('meeting-attendance-btn')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('meeting-attendance-btn')), findsOneWidget);
        expect(
          find.byKey(const Key('meeting-attendance-distribution-bar')),
          findsOneWidget,
        );
      },
    );
  });

  group('V5.3.5 Cross-Role Gating, Kanban Reopen & Charts Zero-Overflow', () {
    testWidgets(
      'ChampionBoxVotingScreen shows Open M4 button to Team Leader but hides it from Admin (no 403 trap)',
      (tester) async {
        final leaderAuth = await _signedInAs(user, (req) async {
          if (req.url.path == '/api/v1/projects/1/peer-evaluations/rounds') {
            return _json(pageFixture(const []));
          }
          if (req.url.path == '/api/v1/meetings/50/collaboration') {
            return _json({'myRsvp': null, 'notesVersion': 0});
          }
          if (req.url.path == '/api/v1/projects/1') {
            return _json({'id': 1, 'teamId': 5, 'status': 'ACTIVE'});
          }
          if (req.url.path == '/api/v1/teams/5') {
            return _json({
              'id': 5,
              'members': [
                {
                  'userId': 17,
                  'fullName': 'Sinh viên kiểm thử',
                  'isLeader': true,
                },
              ],
            });
          }
          return _json({}, 404);
        });
        addTearDown(leaderAuth.dispose);

        await tester.pumpWidget(
          _themed(
            PeerEvaluationScreen(
              auth: leaderAuth,
              projectId: 1,
              onChanged: () {},
            ),
            appKey: const ValueKey('leader-box-voting'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('box-open-m4-btn')), findsOneWidget);

        const adminAccount = {
          'id': 1,
          'email': 'admin@fpt.edu.vn',
          'fullName': 'Quản trị viên',
          'roles': ['ADMIN'],
        };
        final adminAuth = await _signedInAs(adminAccount, (req) async {
          if (req.url.path == '/api/v1/projects/1/peer-evaluations/rounds') {
            return _json(pageFixture(const []));
          }
          if (req.url.path == '/api/v1/meetings/50/collaboration') {
            return _json({'myRsvp': null, 'notesVersion': 0});
          }
          if (req.url.path == '/api/v1/projects/1') {
            return _json({'id': 1, 'teamId': 5, 'status': 'ACTIVE'});
          }
          return _json({}, 404);
        });
        addTearDown(adminAuth.dispose);

        await tester.pumpWidget(
          _themed(
            PeerEvaluationScreen(
              auth: adminAuth,
              projectId: 1,
              onChanged: () {},
            ),
            appKey: const ValueKey('admin-box-voting'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('box-open-m4-btn')), findsNothing);
      },
    );

    testWidgets(
      'TasksKanbanView requires reopen reason from DONE and preserves 409 EVIDENCE_REQUIRED business message without reload',
      (tester) async {
        var mutatedCount = 0;
        Map<String, dynamic>? lastBody;
        final auth = await _signedInAs(user, (req) async {
          if (req.url.path == '/api/v1/tasks/202' && req.method == 'GET') {
            return _json({
              ...taskFixture(status: 'DONE', token: 'tok-done'),
              'id': 202,
              'title': 'Kiểm thử chấp nhận',
            });
          }
          if (req.url.path == '/api/v1/tasks/202/execution-actions') {
            return _json({
              'resourceType': 'TASK',
              'resourceId': 202,
              'projectId': 1,
              'projectStatus': 'ACTIVE',
              'resourceStatus': 'DONE',
              'concurrencyToken': 'tok-done',
              'actions': [
                {'code': 'change_task_status', 'allowed': true},
              ],
            });
          }
          if (req.url.path == '/api/v1/tasks/202/status' &&
              req.method == 'PUT') {
            lastBody = jsonDecode(req.body) as Map<String, dynamic>;
            return _json({
              'code': 'EVIDENCE_REQUIRED',
              'detail': 'Cần đính kèm minh chứng trước khi chuyển trạng thái.',
            }, 409);
          }
          return _json({});
        });
        addTearDown(auth.dispose);

        await tester.pumpWidget(
          _themed(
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
                        'id': 202,
                        'title': 'Kiểm thử chấp nhận',
                        'status': 'DONE',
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

        await tester.tap(find.byKey(const Key('kanban-col-DONE')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('kanban-move-202')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('kanban-target-IN_PROGRESS')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Chuyển sang Đang thực hiện'));
        await tester.pumpAndSettle();
        expect(find.textContaining('lý do mở lại'), findsOneWidget);
        expect(lastBody, isNull);

        await tester.enterText(
          find.byType(TextField).last,
          'Bổ sung kịch bản kiểm thử biên',
        );
        await tester.tap(find.text('Chuyển sang Đang thực hiện'));
        await tester.pumpAndSettle();

        expect(lastBody?['newStatus'], 'IN_PROGRESS');
        expect(lastBody?['reason'], 'Bổ sung kịch bản kiểm thử biên');
        expect(
          mutatedCount,
          0,
          reason: 'Business 409 must NOT trigger stale reload',
        );
        expect(find.textContaining('minh chứng'), findsOneWidget);
      },
    );

    testWidgets(
      'Data visuals & unified AcademicNotice render zero-overflow at 320×667 @ 2.0x text scale',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 667));
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(() {
          tester.binding.setSurfaceSize(null);
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });

        await tester.pumpWidget(
          _themed(
            Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  const AcademicProgressRing(
                    progress: 0.72,
                    size: 64,
                    caption: 'Tiến độ',
                  ),
                  const SizedBox(height: 12),
                  SegmentedDistributionBar(
                    title: 'Phân bổ trạng thái đồ án',
                    segments: [
                      DistributionSegment(
                        label: 'Đang thực hiện',
                        count: 8,
                        color: AppColors.primary,
                        selected: true,
                        onTap: () {},
                      ),
                      const DistributionSegment(
                        label: 'Cần bổ sung minh chứng gấp',
                        count: 3,
                        color: AppColors.danger,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const VisualFlowStepper(
                    steps: [
                      FlowStepNode(label: 'C1', state: FlowStepState.completed),
                      FlowStepNode(label: 'C2', state: FlowStepState.active),
                      FlowStepNode(label: 'C3', state: FlowStepState.blocked),
                      FlowStepNode(label: 'M4', state: FlowStepState.pending),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AcademicNotice(
                    tone: NoticeTone.problem,
                    title: 'Điều kiện bàn giao đang chặn',
                    message: 'Cần hoàn tất đánh giá chéo Mốc 4 trước khi gửi gói cuối kỳ.',
                    retry: () {},
                    onDismiss: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    test('MeetingReminderScheduleItem computes 30m & 2m triggers and ActiveMeetingAlarm distinguishes START_SOON_2M', () {
      final start = DateTime.utc(2026, 12, 20, 10, 0);
      final item = MeetingReminderScheduleItem(
        id: 88,
        title: 'Họp Sprint 4',
        startAtUtc: start,
      );
      expect(item.triggerAtUtc, DateTime.utc(2026, 12, 20, 9, 30));
      expect(item.startSoonTriggerAtUtc, DateTime.utc(2026, 12, 20, 9, 58));

      final alarm30 = ActiveMeetingAlarm.fromMap({
        'ringing': true,
        'meetingId': 88,
        'title': 'Họp Sprint 4',
        'startAtMs': start.millisecondsSinceEpoch,
        'reminderStage': MeetingReminderStage.pre30m,
      });
      expect(alarm30?.isStartSoonUnattended, isFalse);

      final alarm2 = ActiveMeetingAlarm.fromMap({
        'ringing': true,
        'meetingId': 88,
        'title': 'Họp Sprint 4',
        'startAtMs': start.millisecondsSinceEpoch,
        'reminderStage': MeetingReminderStage.startSoon2m,
      });
      expect(alarm2?.isStartSoonUnattended, isTrue);
    });

    testWidgets(
      '2-min unattended start bell shows urgent banner, silences on markMeetingAttended, and respects Profile toggle',
      (tester) async {
        final bridge = _AlarmFakeBridge();
        final auth = await _signedInAs(user, (req) async {
          if (req.url.path == '/api/v1/dashboards/student') {
            return _json(dashboard());
          }
          if (req.url.path == '/api/v1/notifications/unread-count') {
            return _json({'unreadCount': 0});
          }
          if (req.url.path == '/api/v1/calendar') {
            return _json({'items': const [], 'hasMore': false});
          }
          if (req.url.path == '/api/v1/notifications') {
            return _json(pageFixture(const []));
          }
          return _json({}, 404);
        });
        final coord = DeviceNotificationCoordinator(auth: auth, bridge: bridge);
        DeviceNotificationCoordinator.activeInstance = coord;
        addTearDown(() {
          if (identical(DeviceNotificationCoordinator.activeInstance, coord)) {
            DeviceNotificationCoordinator.activeInstance = null;
          }
          coord.dispose();
          bridge.dispose();
          auth.dispose();
        });

        await tester.pumpWidget(
          AiPmsApp(
            auth: auth,
            notificationCoordinator: coord,
            enableRealtime: false,
          ),
        );
        await tester.pumpAndSettle();

        // Trigger the 2-minute unattended urgent bell
        await coord.triggerTestMeetingAlarmBell(
          meetingId: 50,
          title: 'Họp chốt kiến trúc',
          reminderStage: MeetingReminderStage.startSoon2m,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(bridge.lastReminderStage, MeetingReminderStage.startSoon2m);
        expect(coord.activeMeetingAlarm?.isStartSoonUnattended, isTrue);
        expect(find.textContaining('Bạn chưa tham dự'), findsOneWidget);

        // Marking meeting attended immediately stops the ringing alarm & tracks attendance
        await coord.markMeetingAttended(50);
        await tester.pumpAndSettle();
        expect(coord.isMeetingAttended(50), isTrue);
        expect(bridge.attendedIds.contains(50), isTrue);
        expect(coord.activeMeetingAlarm, isNull);
        expect(
          find.byKey(const Key('meeting-alarm-ringing-banner')),
          findsNothing,
        );

        // Preference toggle persists cleanly to native bridge
        await coord.updatePreferences(meetingStartSoonAlertEnabled: false);
        expect(bridge.meetingStartSoonAlertEnabled, isFalse);
        expect(coord.status.meetingStartSoonAlertEnabled, isFalse);

        await coord.updatePreferences(meetingStartSoonAlertEnabled: true);
        expect(bridge.meetingStartSoonAlertEnabled, isTrue);
        expect(coord.status.meetingStartSoonAlertEnabled, isTrue);
      },
    );

    testWidgets(
      'MeetingDetailScreen bell card stays compact without dev buttons, hides for past meetings, and switches to Đã tham dự once attended',
      (tester) async {
        final bridge = _AlarmFakeBridge();
        final futureStart = DateTime.now()
            .toUtc()
            .add(const Duration(hours: 1))
            .toIso8601String();
        final futureEnd = DateTime.now()
            .toUtc()
            .add(const Duration(hours: 2))
            .toIso8601String();
        final pastStart = DateTime.now()
            .toUtc()
            .subtract(const Duration(hours: 2))
            .toIso8601String();
        final pastEnd = DateTime.now()
            .toUtc()
            .subtract(const Duration(hours: 1))
            .toIso8601String();

        final auth = await _signedInAs(user, (req) async {
          if (req.url.path == '/api/v1/meetings/51') {
            return _json({
              'id': 51,
              'projectId': 1,
              'title': 'Họp chưa tham dự',
              'status': 'SCHEDULED',
              'startAt': futureStart,
              'endAt': futureEnd,
              'feedbacks': const [],
              'participants': [
                {
                  'userId': 17,
                  'fullName': 'Sinh viên kiểm thử',
                  'rsvpStatus': 'ACCEPTED',
                  'attendanceStatus': 'INVITED',
                },
              ],
            });
          }
          if (req.url.path == '/api/v1/meetings/52') {
            return _json({
              'id': 52,
              'projectId': 1,
              'title': 'Họp đã qua giờ bắt đầu',
              'status': 'SCHEDULED',
              'startAt': pastStart,
              'endAt': pastEnd,
              'feedbacks': const [],
              'participants': const [],
            });
          }
          if (req.url.path == '/api/v1/meetings/51/collaboration' ||
              req.url.path == '/api/v1/meetings/52/collaboration') {
            return _json({'myRsvp': null, 'notesVersion': 0});
          }
          if (req.url.path == '/api/v1/projects/1') {
            return _json({'id': 1, 'teamId': 5, 'status': 'ACTIVE'});
          }
          return _json({}, 404);
        });
        final coord = DeviceNotificationCoordinator(auth: auth, bridge: bridge);
        DeviceNotificationCoordinator.activeInstance = coord;
        addTearDown(() {
          if (identical(DeviceNotificationCoordinator.activeInstance, coord)) {
            DeviceNotificationCoordinator.activeInstance = null;
          }
          coord.dispose();
          bridge.dispose();
          auth.dispose();
        });

        await tester.pumpWidget(
          _themed(MeetingDetailScreen(auth: auth, id: 51, onChanged: () {})),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.byKey(const Key('meeting-alarm-bell-card')),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Nhắc lịch họp'), findsOneWidget);
        expect(
          find.textContaining('Nhắc trước 30 phút & 2 phút nếu chưa tham dự'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('meeting-bell-toggle-btn')),
          findsOneWidget,
        );
        expect(find.text('Nghe thử 30p'), findsNothing);
        expect(find.text('Nghe thử 2p'), findsNothing);

        // Once user attends (e.g., joins LiveKit room), card immediately switches to Đã tham dự
        await coord.markMeetingAttended(51);
        await tester.pumpAndSettle();
        expect(find.text('Đã tham dự'), findsOneWidget);
        expect(find.textContaining('Tự tắt nhắc khẩn 2 phút'), findsOneWidget);

        // Past SCHEDULED meeting (not ringing) hides the future reminder card cleanly
        await tester.pumpWidget(
          _themed(
            MeetingDetailScreen(auth: auth, id: 52, onChanged: () {}),
            appKey: const ValueKey('past-meeting-detail'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('meeting-alarm-bell-card')), findsNothing);
      },
    );
  });
}
