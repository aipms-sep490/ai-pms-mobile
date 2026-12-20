import 'dart:async';
import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/formatting/vietnamese_humanizer.dart';
import 'package:ai_pms_mobile/core/push/device_notification_coordinator.dart';
import 'package:ai_pms_mobile/core/push/native_notification_bridge.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/profile/profile_screen.dart';
import 'package:ai_pms_mobile/features/workspace/activity_screen.dart';
import 'package:ai_pms_mobile/features/workspace/tasks_screen.dart';
import 'package:ai_pms_mobile/ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mobile_fixtures.dart';

class _FakeNotificationBridge implements PlatformNotificationBridge {
  _FakeNotificationBridge();

  final bool supported = true;
  bool overlayGranted = true;
  bool notificationsGranted = true;
  bool notificationsEnabled = true;
  bool meetingRemindersEnabled = true;
  bool meetingStartSoonAlertEnabled = true;
  bool meetingAlarmSoundEnabled = true;
  bool chatBubbleEnabled = true;
  bool backgroundSyncEnabled = true;

  bool initialized = false;
  bool clearedSession = false;
  bool backgroundSyncActive = false;
  bool dismissedBubble = false;
  int stopAlarmCalls = 0;
  ActiveMeetingAlarm? activeAlarm;
  final Set<int> mutedMeetingIds = <int>{};
  final Set<int> attendedMeetingIds = <int>{};
  String? syncedAccessToken;
  int? syncedUserId;
  final List<Map<String, Object?>> shownNotifications = [];
  final List<Map<String, Object?>> shownMeetingReminders = [];
  final List<Map<String, Object?>> shownChatNotifications = [];
  final List<Map<String, Object?>> shownChatBubbles = [];
  List<MeetingReminderScheduleItem> scheduledMeetings = const [];

  final _taps = StreamController<Map<String, dynamic>>.broadcast();
  final _alarms = StreamController<ActiveMeetingAlarm?>.broadcast();

  NativeNotificationStatus _currentStatus() => NativeNotificationStatus(
    supported: supported,
    notificationsGranted: notificationsGranted,
    overlayGranted: overlayGranted,
    notificationsEnabled: notificationsEnabled,
    meetingRemindersEnabled: meetingRemindersEnabled,
    meetingStartSoonAlertEnabled: meetingStartSoonAlertEnabled,
    meetingAlarmSoundEnabled: meetingAlarmSoundEnabled,
    chatBubbleEnabled: chatBubbleEnabled,
    backgroundSyncEnabled: backgroundSyncEnabled,
    scheduledMeetingsCount: scheduledMeetings.length,
    sdkInt: 34,
  );

  @override
  bool get isSupported => supported;

  @override
  Stream<Map<String, dynamic>> get tapEvents => _taps.stream;

  @override
  Stream<ActiveMeetingAlarm?> get alarmStateEvents => _alarms.stream;

  @override
  Future<NativeNotificationStatus> initialize() async {
    initialized = true;
    return _currentStatus();
  }

  @override
  Future<NativeNotificationStatus> getStatus() async => _currentStatus();

  @override
  Future<bool> requestNotificationPermission() async {
    notificationsGranted = true;
    return true;
  }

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
    if (chatBubbleEnabled != null) {
      this.chatBubbleEnabled = chatBubbleEnabled;
    }
    if (backgroundSyncEnabled != null) {
      this.backgroundSyncEnabled = backgroundSyncEnabled;
    }
    return _currentStatus();
  }

  @override
  Future<void> syncSessionCredentials({
    required String apiBaseUrl,
    required String accessToken,
    required int userId,
    required String userName,
  }) async {
    syncedAccessToken = accessToken;
    syncedUserId = userId;
  }

  @override
  Future<void> clearSessionCredentials() async {
    clearedSession = true;
    backgroundSyncActive = false;
    syncedAccessToken = null;
    syncedUserId = null;
    scheduledMeetings = const [];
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
  }) async {
    shownNotifications.add({
      'id': id,
      'title': title,
      'body': body,
      'entityType': entityType,
      'entityId': entityId,
      'channelId': channelId,
    });
  }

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
    shownMeetingReminders.add({
      'meetingId': meetingId,
      'title': title,
      'projectCode': projectCode,
      'startAtUtc': startAtUtc,
      'sourceType': sourceType,
      'reminderStage': reminderStage,
      'ringAlarm': ringAlarm,
    });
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
    stopAlarmCalls++;
    activeAlarm = null;
    _alarms.add(null);
  }

  @override
  Future<ActiveMeetingAlarm?> getActiveMeetingAlarm() async => activeAlarm;

  @override
  Future<Set<int>> setMeetingMuted(int meetingId, bool muted) async {
    if (muted) {
      mutedMeetingIds.add(meetingId);
    } else {
      mutedMeetingIds.remove(meetingId);
    }
    return Set<int>.of(mutedMeetingIds);
  }

  @override
  Future<Set<int>> getMutedMeetingIds() async => Set<int>.of(mutedMeetingIds);

  @override
  Future<Set<int>> markMeetingAttended(
    int meetingId, {
    bool attended = true,
    String sourceType = 'MEETING',
  }) async {
    if (attended) {
      attendedMeetingIds.add(meetingId);
      if (activeAlarm?.meetingId == meetingId) {
        activeAlarm = null;
        _alarms.add(null);
      }
    } else {
      attendedMeetingIds.remove(meetingId);
    }
    return Set<int>.of(attendedMeetingIds);
  }

  @override
  Future<Set<int>> getAttendedMeetingIds() async =>
      Set<int>.of(attendedMeetingIds);

  @override
  Future<void> showChatNotification({
    required String conversationId,
    required String conversationTitle,
    required String senderName,
    required String body,
    bool openOutsideBubble = true,
  }) async {
    shownChatNotifications.add({
      'conversationId': conversationId,
      'conversationTitle': conversationTitle,
      'senderName': senderName,
      'body': body,
      'openOutsideBubble': openOutsideBubble,
    });
  }

  @override
  Future<bool> showChatBubble({
    required String conversationId,
    required String conversationTitle,
    required String senderName,
    required String body,
    bool autoExpand = false,
  }) async {
    shownChatBubbles.add({
      'conversationId': conversationId,
      'conversationTitle': conversationTitle,
      'senderName': senderName,
      'body': body,
      'autoExpand': autoExpand,
    });
    return overlayGranted;
  }

  @override
  Future<void> dismissChatBubble() async {
    dismissedBubble = true;
  }

  @override
  Future<int> syncMeetingReminders(
    List<MeetingReminderScheduleItem> meetings,
  ) async {
    scheduledMeetings = List.of(meetings);
    return meetings.length;
  }

  @override
  Future<void> setBackgroundSyncActive(bool active) async {
    backgroundSyncActive = active;
  }

  @override
  Future<Map<String, dynamic>?> consumeInitialLaunchPayload() async => null;

  @override
  void dispose() {
    unawaited(_taps.close());
    unawaited(_alarms.close());
  }
}

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<AuthController> _signedInStudent(
  Future<http.Response> Function(http.Request) handler,
) async {
  final api = ApiClient(
    origin: 'https://api.example.test',
    client: MockClient((req) async {
      if (req.url.path == '/api/v1/auth/login') {
        return _json(loginFixture());
      }
      if (req.url.path == '/api/v1/auth/me') {
        return _json(user);
      }
      if (req.url.path == '/api/v1/auth/logout') {
        return http.Response('', 204);
      }
      return handler(req);
    }),
  );
  final auth = AuthController(
    api: api,
    storage: MemoryRefreshTokenStore(),
    ownsApi: true,
  );
  await auth.signIn('mobile-smoke@example.test', 'fixture-password');
  return auth;
}

Widget _app(Widget home) => MaterialApp(
  theme: buildAppTheme(),
  locale: const Locale('vi'),
  supportedLocales: const [Locale('vi')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: home,
);

void main() {
  test('extractMeetingReminders filters upcoming MEETING & STAGE_REVIEW_SESSION and computes 30-min prior trigger', () {
    final nowUtc = DateTime.utc(2026, 12, 18, 9, 0);
    final meetingStart = DateTime.utc(2026, 12, 18, 11, 30);
    final reviewStart = DateTime.utc(2026, 12, 19, 14, 0);

    final items = <Map<String, dynamic>>[
      {
        'sourceType': 'MEETING',
        'sourceId': 101,
        'projectId': 5,
        'projectCode': 'PRJ-01',
        'title': 'Họp tuần 8',
        'status': 'SCHEDULED',
        'startAt': meetingStart.toIso8601String(),
      },
      {
        'sourceType': 'STAGE_REVIEW_SESSION',
        'sourceId': 202,
        'projectId': 5,
        'projectCode': 'PRJ-01',
        'title': 'Review Mốc 2',
        'status': 'SCHEDULED',
        'startAt': reviewStart.toIso8601String(),
      },
      {
        'sourceType': 'MEETING',
        'sourceId': 102,
        'title': 'Họp đã hủy',
        'status': 'CANCELLED',
        'startAt': meetingStart.toIso8601String(),
      },
      {
        'sourceType': 'MEETING',
        'sourceId': 103,
        'title': 'Họp đã qua',
        'status': 'SCHEDULED',
        'startAt': nowUtc
            .subtract(const Duration(minutes: 10))
            .toIso8601String(),
      },
      {
        'sourceType': 'TASK',
        'sourceId': 999,
        'title': 'Task không phải lịch họp',
        'status': 'IN_PROGRESS',
        'dueAt': meetingStart.toIso8601String(),
      },
    ];

    final extracted = DeviceNotificationCoordinator.extractMeetingReminders(
      items,
      nowUtc,
    );
    expect(extracted.length, 2);
    expect(extracted[0].id, 101);
    expect(extracted[0].triggerAtUtc, DateTime.utc(2026, 12, 18, 11, 0));
    expect(extracted[1].id, 202);
    expect(extracted[1].sourceType, 'STAGE_REVIEW_SESSION');
    expect(extracted[1].triggerAtUtc, DateTime.utc(2026, 12, 19, 13, 30));
  });

  test('DeviceNotificationCoordinator syncs 30-min meeting alarms, background lifecycle, and wipes on sign-out', () async {
    final meetingStart = DateTime.now().toUtc().add(const Duration(hours: 2));
    final auth = await _signedInStudent((req) async {
      if (req.url.path == '/api/v1/calendar') {
        return _json({
          'items': [
            {
              'sourceType': 'MEETING',
              'sourceId': 501,
              'projectId': 12,
              'projectCode': 'PRJ-ECOCART',
              'title': 'Họp kiểm tra tiến độ Mốc 3',
              'status': 'SCHEDULED',
              'startAt': meetingStart.toIso8601String(),
            },
          ],
          'hasMore': false,
        });
      }
      return _json({}, 404);
    });
    addTearDown(auth.dispose);

    final bridge = _FakeNotificationBridge();
    final coord = DeviceNotificationCoordinator(auth: auth, bridge: bridge);
    addTearDown(coord.dispose);

    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(bridge.initialized, isTrue);
    expect(bridge.syncedUserId, auth.user?.id);
    expect(bridge.syncedAccessToken, isNotEmpty);
    expect(bridge.scheduledMeetings.length, 1);
    expect(bridge.scheduledMeetings.first.id, 501);
    expect(coord.status.scheduledMeetingsCount, 1);

    // Pausing app activates native background notification & chat bubble sync.
    await coord.handleLifecycleState(AppLifecycleState.paused);
    expect(bridge.backgroundSyncActive, isTrue);

    // Resuming app stops background polling so foreground SignalR takes over.
    await coord.handleLifecycleState(AppLifecycleState.resumed);
    expect(bridge.backgroundSyncActive, isFalse);

    // Test notification + bubble action dispatches both meeting reminder & chat bubble.
    await coord.sendTestNotificationAndBubble();
    expect(bridge.shownMeetingReminders.length, 1);
    expect(bridge.shownChatNotifications.length, 1);
    expect(bridge.shownChatNotifications.first['openOutsideBubble'], isTrue);

    // Sign-out wipes credentials, stops background sync, and cancels alarms.
    await auth.signOut();
    expect(bridge.clearedSession, isTrue);
    expect(bridge.syncedAccessToken, isNull);
    expect(bridge.scheduledMeetings, isEmpty);
  });

  testWidgets(
    'Dashboard Journey Strip displays Mốc 1–4, Voting, Xác nhận, Nộp bài and locked-step copy',
    (tester) async {
      final auth = await _signedInStudent((req) async {
        if (req.url.path == '/api/v1/dashboards/student') {
          return _json(dashboard());
        }
        if (req.url.path == '/api/v1/dashboards/me/next-actions') {
          return _json({'items': const []});
        }
        return _json({}, 404);
      });
      addTearDown(auth.dispose);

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

      expect(find.text('Đề cương'), findsOneWidget);
      expect(find.text('Mốc 1–4'), findsWidgets);
      expect(find.text('Voting'), findsOneWidget);
      expect(find.text('Xác nhận'), findsOneWidget);
      expect(find.text('Nộp bài'), findsOneWidget);
      expect(find.text('Chặng 1–3'), findsNothing);
      expect(find.text('Mốc 4 & Voting'), findsNothing);

      // Tapping locked Nộp bài opens clear Vietnamese requirement sheet.
      await tester.ensureVisible(find.byKey(const Key('journey-step-4')));
      await tester.tap(find.byKey(const Key('journey-step-4')));
      await tester.pumpAndSettle();
      expect(find.text('Nộp bài chưa mở'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('humanizeDisplayText converts WEEKLY, Review Gate 1-3, Action Items and English labels to Vietnamese', () {
    expect(
      humanizeDisplayText('Hoàn tất báo cáo WEEKLY'),
      'Hoàn tất báo cáo tuần',
    );
    expect(humanizeDisplayText('Nộp gói Review Gate 1'), 'Nộp gói Chặng 1');
    expect(humanizeDisplayText('Review Gate G2'), 'Chặng 2');
    expect(
      humanizeDisplayText('Báo cáo BIWEEKLY & Action Items'),
      'Báo cáo 2 tuần & Việc cần làm',
    );
    expect(humanizeDisplayText('Meeting AI Copilot'), 'Trợ lý họp AI');
  });

  testWidgets(
    'MeetingDetailScreen allows Team Leader to mark group attendance (ATTENDED/ABSENT) via PUT /meetings/{id}/notes',
    (tester) async {
      Map<String, dynamic>? savedNotesBody;
      var attendanceSaved = false;

      final auth = await _signedInStudent((req) async {
        if (req.url.path == '/api/v1/meetings/501' && req.method == 'GET') {
          return _json({
            'id': 501,
            'projectId': 12,
            'title': 'Họp Review Gate 2 & tiến độ WEEKLY',
            'status': 'SCHEDULED',
            'scheduledStartAt': '2026-12-20T09:00:00Z',
            'scheduledEndAt': '2026-12-20T10:00:00Z',
            'agenda': 'Rà soát tiến độ Chặng 2',
            'meetingNotes': 'Ghi chú ban đầu',
            'minutes': 'Biên bản ban đầu',
            'decisions': 'Chốt kiến trúc',
            'blockers': '',
            'concurrencyToken': 'tok-501',
            'createdBy': 99,
            'participants': [
              {
                'userId': 1,
                'fullName': 'Nguyễn Minh An',
                'rsvpStatus': 'ACCEPTED',
                'attendanceStatus': attendanceSaved ? 'ATTENDED' : 'INVITED',
              },
              {
                'userId': 2,
                'fullName': 'Trần Nam',
                'rsvpStatus': 'INVITED',
                'attendanceStatus': attendanceSaved ? 'ATTENDED' : 'INVITED',
              },
            ],
            'feedbacks': const [],
          });
        }
        if (req.url.path == '/api/v1/meetings/501/notes' &&
            req.method == 'PUT') {
          savedNotesBody = jsonDecode(req.body) as Map<String, dynamic>;
          attendanceSaved = true;
          return _json({'id': 501, 'concurrencyToken': 'tok-502'});
        }
        if (req.url.path == '/api/v1/projects/12') {
          return _json({
            'id': 12,
            'status': 'ACTIVE',
            'team': {
              'leaderUserId': 17,
              'members': [
                {
                  'userId': 17,
                  'fullName': 'Sinh viên kiểm thử',
                  'role': 'LEADER',
                },
                {'userId': 2, 'fullName': 'Trần Nam', 'role': 'MEMBER'},
              ],
            },
          });
        }
        if (req.url.path == '/api/v1/meetings/501/collaboration') {
          return _json({'canEditNotes': false, 'revisions': const []});
        }
        if (req.url.path == '/api/v1/projects/12/decisions') {
          return _json({'items': const []});
        }
        if (req.url.path == '/api/v1/projects/12/action-items') {
          return _json({'items': const []});
        }
        return _json({}, 404);
      });
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        _app(MeetingDetailScreen(auth: auth, id: 501, onChanged: () {})),
      );
      await tester.pumpAndSettle();

      // Humanized title replaces Review Gate & WEEKLY.
      expect(find.textContaining('Chặng 2'), findsWidgets);
      expect(find.textContaining('WEEKLY'), findsNothing);
      expect(
        find.byKey(const Key('meeting-attendance-quick-btn')),
        findsOneWidget,
      );

      // Open Leader attendance sheet, mark all present, and save.
      await tester.ensureVisible(
        find.byKey(const Key('meeting-attendance-quick-btn')),
      );
      await tester.tap(find.byKey(const Key('meeting-attendance-quick-btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('attendance-mark-all-present-btn')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('attendance-mark-all-present-btn')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('attendance-save-btn')));
      await tester.pumpAndSettle();

      expect(savedNotesBody, isNotNull);
      expect(savedNotesBody!['concurrencyToken'], 'tok-501');
      expect(savedNotesBody!['meetingNotes'], 'Ghi chú ban đầu');
      final attendances = (savedNotesBody!['attendances'] as List)
          .cast<Map<String, dynamic>>();
      expect(attendances.length, 2);
      expect(
        attendances.every((a) => a['attendanceStatus'] == 'ATTENDED'),
        isTrue,
      );
      expect(find.text('Có mặt 2/2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TaskDetailScreen displays complete TaskDto fields (milestone, sprint, labels, parent, audit) and supports adding dependencies',
    (tester) async {
      Map<String, dynamic>? addedDependencyBody;
      final auth = await _signedInStudent((req) async {
        if (req.url.path == '/api/v1/tasks/701' && req.method == 'GET') {
          return _json({
            'id': 701,
            'projectId': 12,
            'milestoneId': 40,
            'sprintId': 8,
            'parentTaskId': 700,
            'title': 'Triển khai API điểm danh',
            'description': 'Bổ sung điểm danh trưởng nhóm',
            'status': 'IN_PROGRESS',
            'priority': 'HIGH',
            'storyPoints': 5,
            'dueAt': '2026-12-25T10:00:00Z',
            'completedAt': '2026-12-24T08:00:00Z',
            'assigneeFullName': 'Nguyễn Minh An',
            'createdByFullName': 'Trần Nam',
            'createdAt': '2026-12-10T09:00:00Z',
            'updatedAt': '2026-12-18T11:00:00Z',
            'labels': ['backend', 'mobile'],
            'concurrencyToken': 'tok-701',
            'dependencies': const [],
            'subtasks': const [],
          });
        }
        if (req.url.path == '/api/v1/tasks/701/execution-actions') {
          return _json({
            ...capabilityFixture(status: 'IN_PROGRESS'),
            'resourceId': 701,
            'projectId': 12,
            'concurrencyToken': 'tok-701',
            'actions': [
              {'code': 'change_task_status', 'allowed': true, 'reasons': []},
              {'code': 'update_task', 'allowed': true, 'reasons': []},
              {'code': 'assign_task', 'allowed': true, 'reasons': []},
              {'code': 'create_task', 'allowed': true, 'reasons': []},
            ],
          });
        }
        if (req.url.path == '/api/v1/tasks/700') {
          return _json({
            'id': 700,
            'projectId': 12,
            'title': 'Hoàn thiện phân hệ Cuộc họp',
            'status': 'IN_PROGRESS',
          });
        }
        if (req.url.path == '/api/v1/milestones/project/12') {
          return _json([
            {'id': 40, 'title': 'Mốc 3 · Hoàn thiện sản phẩm'},
          ]);
        }
        if (req.url.path == '/api/v1/projects/12/sprints') {
          return _json({
            'items': [
              {'id': 8, 'name': 'Đợt 3 · Tích hợp'},
            ],
          });
        }
        if (req.url.path == '/api/v1/tasks/project/12') {
          return _json({
            'items': [
              {
                'id': 701,
                'title': 'Triển khai API điểm danh',
                'status': 'IN_PROGRESS',
              },
              {'id': 702, 'title': 'Thiết kế DB điểm danh', 'status': 'DONE'},
            ],
          });
        }
        if (req.url.path == '/api/v1/tasks/dependency' &&
            req.method == 'POST') {
          addedDependencyBody = jsonDecode(req.body) as Map<String, dynamic>;
          return _json({'id': 1}, 201);
        }
        if (req.url.path == '/api/v1/tasks/701/comments' ||
            req.url.path == '/api/v1/tasks/701/attachments' ||
            req.url.path == '/api/v1/tasks/701/history' ||
            req.url.path == '/api/v1/projects/12/members') {
          return _json({'items': const []});
        }
        return _json({}, 404);
      });
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        _app(TaskDetailScreen(auth: auth, id: 701, onChanged: () {})),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mốc 3 · Hoàn thiện sản phẩm'), findsOneWidget);
      expect(find.text('Đợt 3 · Tích hợp'), findsOneWidget);
      expect(find.text('5 điểm'), findsOneWidget);
      expect(find.text('Hoàn thiện phân hệ Cuộc họp'), findsOneWidget);
      expect(find.textContaining('Trần Nam'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('backend'),
        250,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('backend'), findsOneWidget);
      expect(find.text('mobile'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('task-add-dependency-btn')),
        250,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(
        find.byKey(const Key('task-add-dependency-btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('task-add-dependency-btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('task-dependency-confirm-btn')));
      await tester.pumpAndSettle();

      expect(addedDependencyBody, isNotNull);
      expect(addedDependencyBody!['taskId'], 701);
      expect(addedDependencyBody!['dependsOnTaskId'], 702);
      expect(addedDependencyBody!['dependencyType'], 'FINISH_TO_START');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ProfileScreen renders notification & chat bubble settings card and triggers test notification at 320x667@2.0x',
    (tester) async {
      tester.view.physicalSize = const Size(320, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = await _signedInStudent((req) async {
        if (req.url.path == '/api/v1/users/me/avatar/metadata') {
          return _json({'hasAvatar': false});
        }
        if (req.url.path == '/api/v1/auth/external-logins') {
          return _json(const []);
        }
        if (req.url.path == '/api/v1/students/me/academic-profile') {
          return _json({'verificationStatus': 'VERIFIED', 'majorCode': 'SE'});
        }
        if (req.url.path == '/api/v1/calendar') {
          return _json({'items': const [], 'hasMore': false});
        }
        return _json({}, 404);
      });
      addTearDown(auth.dispose);

      final bridge = _FakeNotificationBridge();
      final coord = DeviceNotificationCoordinator(auth: auth, bridge: bridge);
      addTearDown(coord.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 667),
            textScaler: TextScaler.linear(2.0),
          ),
          child: _app(
            Scaffold(
              body: ProfileScreen(auth: auth, notificationCoordinator: coord),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('profile-settings')),
        250,
      );
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('profile-settings'))),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile-settings')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('profile-notifications-card')),
        250,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('profile-notifications-card')),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.byKey(const Key('profile-open-chat-bubble-btn')),
        200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile-open-chat-bubble-btn')));
      await tester.pumpAndSettle();

      expect(bridge.shownChatBubbles.length, 1);
      expect(bridge.shownChatBubbles.first['conversationId'], '');

      await tester.scrollUntilVisible(
        find.byKey(const Key('profile-test-notif-bubble-btn')),
        200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('profile-test-notif-bubble-btn')));
      await tester.pumpAndSettle();

      expect(bridge.shownMeetingReminders.length, 1);
      expect(bridge.shownChatNotifications.length, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
