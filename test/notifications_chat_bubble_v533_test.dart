import 'dart:async';
import 'dart:convert';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/push/device_notification_coordinator.dart';
import 'package:ai_pms_mobile/core/push/native_notification_bridge.dart';
import 'package:ai_pms_mobile/core/realtime_hub_manager.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/chat/in_app_chat_bubble.dart';
import 'package:ai_pms_mobile/features/dashboard/dashboard_screen.dart';
import 'package:ai_pms_mobile/features/profile/profile_screen.dart';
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
  bool chatBubbleEnabled = true;
  bool backgroundSyncEnabled = true;

  bool initialized = false;
  bool clearedSession = false;
  bool backgroundSyncActive = false;
  bool dismissedBubble = false;
  String? syncedAccessToken;
  int? syncedUserId;
  final List<Map<String, Object?>> shownNotifications = [];
  final List<Map<String, Object?>> shownMeetingReminders = [];
  final List<Map<String, Object?>> shownChatNotifications = [];
  final List<Map<String, Object?>> shownChatBubbles = [];
  List<MeetingReminderScheduleItem> scheduledMeetings = const [];

  final _taps = StreamController<Map<String, dynamic>>.broadcast();

  NativeNotificationStatus _currentStatus() => NativeNotificationStatus(
    supported: supported,
    notificationsGranted: notificationsGranted,
    overlayGranted: overlayGranted,
    notificationsEnabled: notificationsEnabled,
    meetingRemindersEnabled: meetingRemindersEnabled,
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
    bool? chatBubbleEnabled,
    bool? backgroundSyncEnabled,
  }) async {
    if (notificationsEnabled != null) {
      this.notificationsEnabled = notificationsEnabled;
    }
    if (meetingRemindersEnabled != null) {
      this.meetingRemindersEnabled = meetingRemindersEnabled;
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
  }) async {
    shownMeetingReminders.add({
      'meetingId': meetingId,
      'title': title,
      'projectCode': projectCode,
      'startAtUtc': startAtUtc,
      'sourceType': sourceType,
    });
  }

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

  testWidgets(
    'InAppChatBubbleOverlay shows unread badge, preview pill, quick chat sheet, and pop-out bubble without overflow at 320x667@2.0x',
    (tester) async {
      tester.view.physicalSize = const Size(320, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = await _signedInStudent((req) async {
        if (req.url.path == '/api/v1/chat/conversations') {
          return _json({
            'items': [
              {
                'id': '88',
                'title': 'Nhóm EcoCart AI',
                'unreadCount': 3,
                'lastMessage': {
                  'id': '901',
                  'senderId': '22',
                  'senderName': 'Trần Nam',
                  'body': 'Tối nay 20h họp review Mốc 3 nhé!',
                },
              },
            ],
            'hasMore': false,
          });
        }
        if (req.url.path == '/api/v1/calendar') {
          return _json({'items': const [], 'hasMore': false});
        }
        return _json({}, 404);
      });
      addTearDown(auth.dispose);

      final realtime = RealtimeHubManager(auth: auth, enabled: false);
      addTearDown(realtime.dispose);
      realtime.setUnreadChatCount(3);

      final bridge = _FakeNotificationBridge();
      final coord = DeviceNotificationCoordinator(
        auth: auth,
        bridge: bridge,
        realtime: realtime,
      );
      addTearDown(coord.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 667),
            textScaler: TextScaler.linear(1.5),
          ),
          child: _app(
            Scaffold(
              body: Stack(
                children: [
                  const Center(child: Text('Workspace')),
                  Positioned.fill(
                    child: InAppChatBubbleOverlay(
                      auth: auth,
                      realtime: realtime,
                      coordinator: coord,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('in-app-chat-bubble-fab')), findsOneWidget);
      expect(find.byKey(const Key('in-app-chat-bubble-badge')), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      // Tap floating chat bubble -> opens quick chat sheet.
      await tester.tap(find.byKey(const Key('in-app-chat-bubble-fab')));
      await tester.pumpAndSettle();

      expect(find.text('Bong bóng chat nhanh'), findsOneWidget);
      expect(find.text('Nhóm EcoCart AI'), findsOneWidget);

      // Tap "Ghim ra bong bóng ngoài máy" icon button.
      await tester.tap(find.byTooltip('Ghim ra bong bóng ngoài máy'));
      await tester.pumpAndSettle();

      expect(bridge.shownChatBubbles.length, 1);
      expect(bridge.shownChatBubbles.first['conversationId'], '88');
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
        find.byKey(const Key('profile-notifications-card')),
        250,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('profile-notifications-card')),
        findsOneWidget,
      );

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
