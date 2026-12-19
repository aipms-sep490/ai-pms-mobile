import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../features/auth/auth_controller.dart';
import '../../features/workspace/workspace_models.dart';
import '../api_client.dart';
import '../realtime_hub_manager.dart';
import '../sync/workspace_sync_bus.dart';
import 'native_notification_bridge.dart';
import 'push_notification_service.dart';

/// Coordinates real device OS notifications, 30-minute pre-meeting AlarmManager reminders,
/// in-app floating chat bubbles, and outside-app Messenger-style Chat Head overlays.
class DeviceNotificationCoordinator extends ChangeNotifier {
  DeviceNotificationCoordinator({
    required this.auth,
    PlatformNotificationBridge? bridge,
    this.realtime,
  }) : bridge = bridge ?? MethodChannelNotificationBridge() {
    auth.addListener(_onAuthChanged);
    auth.addBeforeSignOutHook(_clearBeforeSignOut);
    _tapSub = this.bridge.tapEvents.listen(_onNativeTapMap);
    _alarmSub = this.bridge.alarmStateEvents.listen((alarm) {
      if (_disposed) return;
      _activeMeetingAlarm = alarm;
      _notify();
    });
    _syncSub = WorkspaceSyncBus.instance
        .onTopics(const {
          SyncTopic.meetings,
          SyncTopic.calendar,
          SyncTopic.dashboard,
        })
        .listen((_) => _scheduleMeetingSyncDebounced());
    if (realtime != null) {
      attachRealtime(realtime!);
    }
    if (auth.status == SessionStatus.authenticated) {
      unawaited(_bootstrapForSignedInUser());
    }
  }

  static DeviceNotificationCoordinator? activeInstance;

  final AuthController auth;
  final PlatformNotificationBridge bridge;
  RealtimeHubManager? realtime;

  NativeNotificationStatus _status = const NativeNotificationStatus();
  NativeChatBubblePayload? _activePreview;
  ActiveMeetingAlarm? _activeMeetingAlarm;
  Set<int> _mutedMeetingIds = const {};
  Set<int> _attendedMeetingIds = const {};
  bool _inAppBubbleVisible = true;
  bool _appInBackground = false;
  bool _permissionRequested = false;
  bool _disposed = false;
  int? _bootstrappedUserId;
  int _syncedTokenVersion = -1;
  Timer? _previewTimer;
  Timer? _meetingSyncDebounce;
  StreamSubscription<LiveNotificationEvent>? _notifSub;
  StreamSubscription<ChatHubEvent>? _chatSub;
  StreamSubscription<Map<String, dynamic>>? _tapSub;
  StreamSubscription<ActiveMeetingAlarm?>? _alarmSub;
  StreamSubscription<SyncEvent>? _syncSub;
  final _tapPayloads = StreamController<PushNotificationPayload>.broadcast();
  PushNotificationPayload? _pendingTap;

  NativeNotificationStatus get status => _status;
  NativeChatBubblePayload? get activePreview => _activePreview;
  ActiveMeetingAlarm? get activeMeetingAlarm => _activeMeetingAlarm;
  bool get isMeetingAlarmRinging => _activeMeetingAlarm != null;
  Set<int> get mutedMeetingIds => _mutedMeetingIds;
  bool isMeetingMuted(int meetingId) => _mutedMeetingIds.contains(meetingId);
  Set<int> get attendedMeetingIds => _attendedMeetingIds;
  bool isMeetingAttended(int meetingId) =>
      _attendedMeetingIds.contains(meetingId);
  bool get inAppBubbleVisible => _inAppBubbleVisible;
  bool get isSupported => bridge.isSupported;
  Stream<PushNotificationPayload> get tapPayloads => _tapPayloads.stream;

  void attachRealtime(RealtimeHubManager hub) {
    if (realtime == hub && _notifSub != null) return;
    _notifSub?.cancel();
    _chatSub?.cancel();
    realtime = hub;
    _notifSub = hub.notificationEvents.listen(_onLiveNotification);
    _chatSub = hub.chatEvents.listen(_onLiveChatEvent);
  }

  PushNotificationPayload? consumePendingTap() {
    final next = _pendingTap;
    _pendingTap = null;
    return next;
  }

  void setInAppBubbleVisible(bool visible) {
    if (_inAppBubbleVisible == visible) return;
    _inAppBubbleVisible = visible;
    if (!visible) clearPreview();
    _notify();
  }

  void clearPreview() {
    _previewTimer?.cancel();
    if (_activePreview == null) return;
    _activePreview = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _onAuthChanged() {
    if (_disposed) return;
    if (auth.status == SessionStatus.authenticated) {
      final uid = auth.user?.id;
      if (uid != null && uid != _bootstrappedUserId) {
        _syncedTokenVersion = auth.tokenVersion;
        unawaited(_bootstrapForSignedInUser());
      } else if (uid != null && auth.tokenVersion != _syncedTokenVersion) {
        // Re-sync freshly rotated JWT access token to native Android services
        // so Chat Head overlay & Background Sync never stick on a stale 401 token.
        _syncedTokenVersion = auth.tokenVersion;
        unawaited(syncCredentialsToNative());
      }
    } else if (auth.status == SessionStatus.anonymous) {
      _bootstrappedUserId = null;
      _syncedTokenVersion = -1;
      _activePreview = null;
      _activeMeetingAlarm = null;
      _mutedMeetingIds = const {};
      _attendedMeetingIds = const {};
      _previewTimer?.cancel();
      unawaited(bridge.clearSessionCredentials());
      _notify();
    }
  }

  Future<void> _clearBeforeSignOut() async {
    _bootstrappedUserId = null;
    _syncedTokenVersion = -1;
    _activePreview = null;
    _activeMeetingAlarm = null;
    _mutedMeetingIds = const {};
    _attendedMeetingIds = const {};
    _previewTimer?.cancel();
    await bridge.clearSessionCredentials();
    _notify();
  }

  Future<void> _bootstrapForSignedInUser() async {
    if (_disposed || auth.status != SessionStatus.authenticated) return;
    final user = auth.user;
    if (user == null) return;
    _bootstrappedUserId = user.id;

    _status = await bridge.initialize();
    if (_disposed) return;

    if (bridge.isSupported &&
        !_status.notificationsGranted &&
        !_permissionRequested) {
      _permissionRequested = true;
      await bridge.requestNotificationPermission();
      _status = await bridge.getStatus();
    }

    await syncCredentialsToNative();
    await syncUpcomingMeetingReminders();
    _activeMeetingAlarm = await bridge.getActiveMeetingAlarm();
    _mutedMeetingIds = await bridge.getMutedMeetingIds();
    _attendedMeetingIds = await bridge.getAttendedMeetingIds();

    final initial = await bridge.consumeInitialLaunchPayload();
    if (initial != null) {
      _onNativeTapMap(initial);
    }
    _notify();
  }

  Future<void> refreshStatus() async {
    if (_disposed) return;
    _status = await bridge.getStatus();
    _activeMeetingAlarm = await bridge.getActiveMeetingAlarm();
    _mutedMeetingIds = await bridge.getMutedMeetingIds();
    _attendedMeetingIds = await bridge.getAttendedMeetingIds();
    _notify();
  }

  Future<bool> requestNotificationPermission() async {
    final granted = await bridge.requestNotificationPermission();
    await refreshStatus();
    return granted;
  }

  Future<bool> openOverlayPermissionSettings() async {
    return bridge.openOverlayPermissionSettings();
  }

  Future<bool> openNotificationSettings() async {
    return bridge.openNotificationSettings();
  }

  Future<void> updatePreferences({
    bool? notificationsEnabled,
    bool? meetingRemindersEnabled,
    bool? meetingStartSoonAlertEnabled,
    bool? meetingAlarmSoundEnabled,
    bool? chatBubbleEnabled,
    bool? backgroundSyncEnabled,
  }) async {
    _status = await bridge.updatePreferences(
      notificationsEnabled: notificationsEnabled,
      meetingRemindersEnabled: meetingRemindersEnabled,
      meetingStartSoonAlertEnabled: meetingStartSoonAlertEnabled,
      meetingAlarmSoundEnabled: meetingAlarmSoundEnabled,
      chatBubbleEnabled: chatBubbleEnabled,
      backgroundSyncEnabled: backgroundSyncEnabled,
    );
    if (meetingAlarmSoundEnabled == false ||
        meetingRemindersEnabled == false ||
        notificationsEnabled == false) {
      _activeMeetingAlarm = null;
    }
    if (meetingRemindersEnabled == true ||
        meetingStartSoonAlertEnabled == true) {
      unawaited(syncUpcomingMeetingReminders());
    }
    _notify();
  }

  /// Immediately silences any currently ringing 30-minute meeting alarm bell.
  Future<void> silenceMeetingAlarm() async {
    _activeMeetingAlarm = null;
    _notify();
    await bridge.stopMeetingAlarm();
  }

  /// Toggles whether a specific meeting's 30-minute alarm bell is muted on this device.
  Future<bool> toggleMeetingMute(int meetingId) async {
    final nextMuted = !isMeetingMuted(meetingId);
    final updated = await bridge.setMeetingMuted(meetingId, nextMuted);
    if (!_disposed) {
      _mutedMeetingIds = updated.isNotEmpty || !nextMuted
          ? updated
          : {..._mutedMeetingIds, meetingId};
      if (nextMuted && _activeMeetingAlarm?.meetingId == meetingId) {
        _activeMeetingAlarm = null;
      }
      _notify();
    }
    return nextMuted;
  }

  /// Marks whether the current user has already joined/attended a meeting so the
  /// 2-minute unattended-start bell is suppressed and any ringing alarm for it stops.
  Future<void> markMeetingAttended(
    int meetingId, {
    bool attended = true,
    String sourceType = 'MEETING',
  }) async {
    if (_disposed || meetingId <= 0) return;
    final alreadyMatches = isMeetingAttended(meetingId) == attended;
    final ringingMatches =
        attended && _activeMeetingAlarm?.meetingId == meetingId;
    if (alreadyMatches && !ringingMatches) return;
    final updated = await bridge.markMeetingAttended(
      meetingId,
      attended: attended,
      sourceType: sourceType,
    );
    if (_disposed) return;
    if (updated.isNotEmpty || !attended) {
      _attendedMeetingIds = updated;
    } else {
      _attendedMeetingIds = {..._attendedMeetingIds, meetingId};
    }
    if (attended && _activeMeetingAlarm?.meetingId == meetingId) {
      _activeMeetingAlarm = null;
    }
    _notify();
  }

  /// Triggers a live ringing meeting alarm bell (30-min prior or 2-min unattended start)
  /// so the user can hear and test tap-to-silence immediately.
  Future<bool> triggerTestMeetingAlarmBell({
    int meetingId = 0,
    String title = 'Họp rà soát tiến độ tuần',
    String projectCode = 'AI-PMS',
    int? projectId,
    String reminderStage = MeetingReminderStage.pre30m,
  }) async {
    if (!bridge.isSupported) return false;
    await syncCredentialsToNative();
    final isStartSoon = reminderStage == MeetingReminderStage.startSoon2m;
    final sampleStart = DateTime.now().toUtc().add(
      isStartSoon ? const Duration(minutes: 2) : const Duration(minutes: 30),
    );
    final sourceType = meetingId > 0 ? 'MEETING' : 'CALENDAR';
    final alarm = ActiveMeetingAlarm(
      meetingId: meetingId,
      title: title,
      projectCode: projectCode,
      startAtUtc: sampleStart,
      projectId: projectId,
      sourceType: sourceType,
      reminderStage: reminderStage,
    );
    _activeMeetingAlarm = alarm;
    _notify();
    await bridge.showMeetingReminder(
      meetingId: meetingId,
      title: title,
      projectCode: projectCode,
      startAtUtc: sampleStart,
      projectId: projectId,
      sourceType: sourceType,
      reminderStage: reminderStage,
      ringAlarm: true,
    );
    return true;
  }

  Future<void> syncCredentialsToNative() async {
    if (_disposed ||
        !bridge.isSupported ||
        auth.status != SessionStatus.authenticated) {
      return;
    }
    final user = auth.user;
    if (user == null) return;
    try {
      final token = await auth.validAccessToken();
      if (_disposed || token.isEmpty) return;
      await bridge.syncSessionCredentials(
        apiBaseUrl: auth.api.origin,
        accessToken: token,
        userId: user.id,
        userName: user.fullName,
      );
    } catch (_) {
      // Best-effort sync; must never disrupt active UX.
    }
  }

  Future<void> handleLifecycleState(AppLifecycleState state) async {
    if (_disposed) return;
    if (state == AppLifecycleState.resumed) {
      _appInBackground = false;
      if (bridge.isSupported) {
        await bridge.setBackgroundSyncActive(false);
        await refreshStatus();
        if (auth.status == SessionStatus.authenticated) {
          unawaited(syncCredentialsToNative());
          unawaited(syncUpcomingMeetingReminders());
        }
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _appInBackground = true;
      if (bridge.isSupported &&
          auth.status == SessionStatus.authenticated &&
          _status.notificationsEnabled &&
          _status.backgroundSyncEnabled) {
        await syncCredentialsToNative();
        await bridge.setBackgroundSyncActive(true);
      }
    }
  }

  void _onNativeTapMap(Map<String, dynamic> map) {
    if (_disposed) return;
    final rawType = '${map['entityType'] ?? ''}'.trim().toUpperCase();
    if (rawType.isEmpty) return;
    final payload = PushNotificationPayload.fromMap({
      'entityType': rawType,
      'entityId': map['entityId'] ?? map['conversationId'],
      if (map['projectId'] != null) 'projectId': map['projectId'],
      if (map['title'] != null) 'title': map['title'],
    });
    if (payload == null) return;
    if (auth.status != SessionStatus.authenticated ||
        !_tapPayloads.hasListener) {
      _pendingTap = payload;
    } else if (!_tapPayloads.isClosed) {
      _tapPayloads.add(payload);
    }
  }

  void _onLiveNotification(LiveNotificationEvent event) {
    if (_disposed || !_status.notificationsEnabled) return;
    final entityType = (event.relatedEntityType ?? '').trim().toUpperCase();
    final channelId = entityType.contains('MEETING')
        ? 'aipms_meetings'
        : 'aipms_general';
    unawaited(
      bridge.showNotification(
        id: event.notificationId > 0
            ? 20000 + (event.notificationId % 25000)
            : DateTime.now().millisecondsSinceEpoch % 25000,
        title: event.title,
        body: event.content.isNotEmpty
            ? event.content
            : 'Bạn có thông báo mới trong AI-PMS.',
        entityType: entityType.isEmpty ? 'INBOX' : entityType,
        entityId: event.relatedEntityId ?? 0,
        channelId: channelId,
      ),
    );
    if (entityType.contains('MEETING') ||
        entityType.contains('STAGE_REVIEW_SESSION')) {
      _scheduleMeetingSyncDebounced();
    }
  }

  void _onLiveChatEvent(ChatHubEvent event) {
    if (_disposed || event.type != 'MessagesChanged') return;
    final shouldNotify = event.payload?['shouldNotify'] == true;
    final convId = event.conversationId?.trim() ?? '';
    if (!shouldNotify || convId.isEmpty) return;
    if (realtime?.isWatchingConversation(convId) == true) return;
    unawaited(_dispatchIncomingChatAlert(convId));
  }

  Future<void> _dispatchIncomingChatAlert(String conversationId) async {
    if (_disposed || auth.status != SessionStatus.authenticated) return;
    var title = 'Trò chuyện nhóm';
    var sender = 'Thành viên';
    var body = 'Bạn có tin nhắn mới';

    try {
      final raw = await auth.request('/api/v1/chat/conversations?pageSize=20');
      if (_disposed) return;
      final items = recordsOf(objectOf(raw)['items']);
      for (final row in items) {
        if ('${row['id']}' == conversationId) {
          final lastMsg = row['lastMessage'] is Json
              ? row['lastMessage'] as Json
              : const <String, dynamic>{};
          final senderId = '${lastMsg['senderId'] ?? ''}'.trim();
          if (senderId.isNotEmpty && senderId == '${auth.user?.id}') {
            return;
          }
          title = textOf(row, 'title', title);
          sender = textOf(lastMsg, 'senderName', title);
          body = textOf(lastMsg, 'body', '').trim();
          if (body.isEmpty) body = 'Đã gửi tệp đính kèm';
          break;
        }
      }
    } catch (_) {
      // Fall back to generic preview if conversation lookup fails transiently.
    }

    if (_disposed) return;
    _setPreview(
      NativeChatBubblePayload(
        conversationId: conversationId,
        conversationTitle: title,
        senderName: sender,
        body: body,
        receivedAt: DateTime.now(),
      ),
    );

    if (_status.notificationsEnabled) {
      await bridge.showChatNotification(
        conversationId: conversationId,
        conversationTitle: title,
        senderName: sender,
        body: body,
        openOutsideBubble: _appInBackground && _status.chatBubbleEnabled,
      );
    }
  }

  void _setPreview(NativeChatBubblePayload payload) {
    _previewTimer?.cancel();
    _activePreview = payload;
    _notify();
    _previewTimer = Timer(const Duration(seconds: 6), () {
      if (!_disposed && _activePreview == payload) {
        _activePreview = null;
        _notify();
      }
    });
  }

  /// Pops a conversation out into the outside-app floating Chat Head bubble (and sets in-app preview).
  Future<bool> popOutChatBubble({
    required String conversationId,
    required String conversationTitle,
    required String senderName,
    required String body,
    bool autoExpand = true,
  }) async {
    _setPreview(
      NativeChatBubblePayload(
        conversationId: conversationId,
        conversationTitle: conversationTitle,
        senderName: senderName,
        body: body,
        receivedAt: DateTime.now(),
      ),
    );
    await syncCredentialsToNative();
    final opened = await bridge.showChatBubble(
      conversationId: conversationId,
      conversationTitle: conversationTitle,
      senderName: senderName,
      body: body,
      autoExpand: autoExpand,
    );
    await refreshStatus();
    return opened;
  }

  Future<void> dismissOutsideChatBubble() async {
    await bridge.dismissChatBubble();
  }

  /// Sends a real OS meeting reminder (30-min style) + chat notification + outside-app chat bubble test.
  Future<bool> sendTestNotificationAndBubble() async {
    if (!bridge.isSupported) return false;
    await syncCredentialsToNative();
    final sampleStart = DateTime.now().toUtc().add(const Duration(minutes: 30));
    await bridge.showMeetingReminder(
      meetingId: 1,
      title: 'Họp rà soát tiến độ tuần',
      projectCode: 'AI-PMS',
      startAtUtc: sampleStart,
    );
    await bridge.showChatNotification(
      conversationId: '0',
      conversationTitle: 'Nhóm đồ án AI-PMS',
      senderName: 'F-Froggy · AI-PMS',
      body: 'Thông báo và bong bóng chat ngoài máy đã sẵn sàng!',
      openOutsideBubble: _status.chatBubbleEnabled && _status.overlayGranted,
    );
    await refreshStatus();
    return true;
  }

  void _scheduleMeetingSyncDebounced() {
    if (_disposed || auth.status != SessionStatus.authenticated) return;
    _meetingSyncDebounce?.cancel();
    _meetingSyncDebounce = Timer(const Duration(seconds: 2), () {
      if (!_disposed) unawaited(syncUpcomingMeetingReminders());
    });
  }

  /// Fetches upcoming meetings & stage review sessions for the next 14 days and schedules
  /// exact 30-minute prior Android AlarmManager reminders.
  Future<int> syncUpcomingMeetingReminders() async {
    if (_disposed || auth.status != SessionStatus.authenticated) return 0;
    if (!_status.notificationsEnabled || !_status.meetingRemindersEnabled) {
      return 0;
    }
    try {
      final nowUtc = auth.api.serverNowUtc();
      final query = Uri(
        queryParameters: {
          'from': nowUtc.toIso8601String(),
          'to': nowUtc.add(const Duration(days: 14)).toIso8601String(),
          'pageSize': '50',
        },
      ).query;
      final data = await auth.getJson('/api/v1/calendar?$query');
      if (_disposed || auth.status != SessionStatus.authenticated) return 0;
      final items = recordsOf(data['items']);
      final reminders = extractMeetingReminders(items, nowUtc);
      final count = await bridge.syncMeetingReminders(reminders);
      if (!_disposed) {
        _status = _status.copyWith(scheduledMeetingsCount: count);
        _notify();
      }
      return count;
    } catch (_) {
      return 0;
    }
  }

  /// Pure deterministic extractor for upcoming meetings & stage review sessions eligible
  /// for 30-minute prior OS reminders.
  static List<MeetingReminderScheduleItem> extractMeetingReminders(
    List<Json> calendarItems,
    DateTime nowUtc,
  ) {
    final out = <MeetingReminderScheduleItem>[];
    final seen = <String>{};
    for (final item in calendarItems) {
      final sourceType = textOf(item, 'sourceType', '').trim().toUpperCase();
      if (sourceType != 'MEETING' && sourceType != 'STAGE_REVIEW_SESSION') {
        continue;
      }
      final status = textOf(item, 'status', '').trim().toUpperCase();
      if (status == 'CANCELLED' || status == 'COMPLETED') continue;

      final id = item['sourceId'] is num
          ? (item['sourceId'] as num).toInt()
          : (int.tryParse('${item['sourceId'] ?? ''}') ?? 0);
      if (id <= 0) continue;

      final rawStart = textOf(item, 'startAt', '').trim().isNotEmpty
          ? textOf(item, 'startAt', '')
          : textOf(item, 'dueAt', '');
      final startUtc = parseApiUtcTimestamp(rawStart);
      if (startUtc == null || !startUtc.isAfter(nowUtc)) continue;

      final key = '${sourceType}_${id}_${startUtc.millisecondsSinceEpoch}';
      if (!seen.add(key)) continue;

      final projectId = item['projectId'] is num
          ? (item['projectId'] as num).toInt()
          : null;
      out.add(
        MeetingReminderScheduleItem(
          id: id,
          title: textOf(item, 'title', 'Cuộc họp đồ án'),
          startAtUtc: startUtc,
          projectId: projectId != null && projectId > 0 ? projectId : null,
          projectCode: textOf(item, 'projectCode', ''),
          sourceType: sourceType,
        ),
      );
    }
    out.sort((a, b) => a.startAtUtc.compareTo(b.startAtUtc));
    return out;
  }

  @override
  void dispose() {
    _disposed = true;
    if (activeInstance == this) activeInstance = null;
    _previewTimer?.cancel();
    _meetingSyncDebounce?.cancel();
    _notifSub?.cancel();
    _chatSub?.cancel();
    _tapSub?.cancel();
    _alarmSub?.cancel();
    _syncSub?.cancel();
    auth.removeListener(_onAuthChanged);
    auth.removeBeforeSignOutHook(_clearBeforeSignOut);
    bridge.dispose();
    unawaited(_tapPayloads.close());
    super.dispose();
  }
}
