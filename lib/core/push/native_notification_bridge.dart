import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Standardized meeting reminder trigger stages synced between Dart and Android.
class MeetingReminderStage {
  static const String pre30m = 'PRE_30M';
  static const String startSoon2m = 'START_SOON_2M';
}

/// Current Android OS notification, overlay bubble, and alarm permissions/preferences.
class NativeNotificationStatus {
  const NativeNotificationStatus({
    this.supported = false,
    this.notificationsGranted = false,
    this.overlayGranted = false,
    this.notificationsEnabled = true,
    this.meetingRemindersEnabled = true,
    this.meetingStartSoonAlertEnabled = true,
    this.meetingAlarmSoundEnabled = true,
    this.chatBubbleEnabled = true,
    this.backgroundSyncEnabled = true,
    this.scheduledMeetingsCount = 0,
    this.sdkInt = 0,
  });

  final bool supported;
  final bool notificationsGranted;
  final bool overlayGranted;
  final bool notificationsEnabled;
  final bool meetingRemindersEnabled;
  final bool meetingStartSoonAlertEnabled;
  final bool meetingAlarmSoundEnabled;
  final bool chatBubbleEnabled;
  final bool backgroundSyncEnabled;
  final int scheduledMeetingsCount;
  final int sdkInt;

  NativeNotificationStatus copyWith({
    bool? supported,
    bool? notificationsGranted,
    bool? overlayGranted,
    bool? notificationsEnabled,
    bool? meetingRemindersEnabled,
    bool? meetingStartSoonAlertEnabled,
    bool? meetingAlarmSoundEnabled,
    bool? chatBubbleEnabled,
    bool? backgroundSyncEnabled,
    int? scheduledMeetingsCount,
    int? sdkInt,
  }) => NativeNotificationStatus(
    supported: supported ?? this.supported,
    notificationsGranted: notificationsGranted ?? this.notificationsGranted,
    overlayGranted: overlayGranted ?? this.overlayGranted,
    notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
    meetingRemindersEnabled:
        meetingRemindersEnabled ?? this.meetingRemindersEnabled,
    meetingStartSoonAlertEnabled:
        meetingStartSoonAlertEnabled ?? this.meetingStartSoonAlertEnabled,
    meetingAlarmSoundEnabled:
        meetingAlarmSoundEnabled ?? this.meetingAlarmSoundEnabled,
    chatBubbleEnabled: chatBubbleEnabled ?? this.chatBubbleEnabled,
    backgroundSyncEnabled: backgroundSyncEnabled ?? this.backgroundSyncEnabled,
    scheduledMeetingsCount:
        scheduledMeetingsCount ?? this.scheduledMeetingsCount,
    sdkInt: sdkInt ?? this.sdkInt,
  );

  factory NativeNotificationStatus.fromMap(Map<Object?, Object?> map) =>
      NativeNotificationStatus(
        supported: true,
        notificationsGranted: map['notificationsGranted'] == true,
        overlayGranted: map['overlayGranted'] == true,
        notificationsEnabled: map['notificationsEnabled'] != false,
        meetingRemindersEnabled: map['meetingRemindersEnabled'] != false,
        meetingStartSoonAlertEnabled:
            map['meetingStartSoonAlertEnabled'] != false,
        meetingAlarmSoundEnabled: map['meetingAlarmSoundEnabled'] != false,
        chatBubbleEnabled: map['chatBubbleEnabled'] != false,
        backgroundSyncEnabled: map['backgroundSyncEnabled'] != false,
        scheduledMeetingsCount: map['scheduledMeetingsCount'] is num
            ? (map['scheduledMeetingsCount'] as num).toInt()
            : 0,
        sdkInt: map['sdkInt'] is num ? (map['sdkInt'] as num).toInt() : 0,
      );
}

/// Active ringing meeting alarm bell state pushed from native Android
/// (both 30-minute advance notice and 2-minute unattended-start urgent alert).
class ActiveMeetingAlarm {
  const ActiveMeetingAlarm({
    required this.meetingId,
    required this.title,
    required this.startAtUtc,
    this.projectCode = '',
    this.projectId,
    this.sourceType = 'MEETING',
    this.reminderStage = MeetingReminderStage.pre30m,
  });

  final int meetingId;
  final String title;
  final DateTime startAtUtc;
  final String projectCode;
  final int? projectId;
  final String sourceType;
  final String reminderStage;

  bool get isStartSoonUnattended =>
      reminderStage.trim().toUpperCase() == MeetingReminderStage.startSoon2m;

  static ActiveMeetingAlarm? fromMap(Map<Object?, Object?>? map) {
    if (map == null || map['ringing'] != true) return null;
    final id = map['meetingId'] is num ? (map['meetingId'] as num).toInt() : 0;
    final stage = '${map['reminderStage'] ?? MeetingReminderStage.pre30m}'
        .trim()
        .toUpperCase();
    final defaultLead = stage == MeetingReminderStage.startSoon2m
        ? const Duration(minutes: 2)
        : const Duration(minutes: 30);
    final startMs = map['startAtMs'] is num
        ? (map['startAtMs'] as num).toInt()
        : DateTime.now().toUtc().add(defaultLead).millisecondsSinceEpoch;
    final pid = map['projectId'] is num ? (map['projectId'] as num).toInt() : 0;
    return ActiveMeetingAlarm(
      meetingId: id > 0 ? id : 0,
      title: '${map['title'] ?? 'Cuộc họp đồ án'}'.trim(),
      projectCode: '${map['projectCode'] ?? ''}'.trim(),
      startAtUtc: DateTime.fromMillisecondsSinceEpoch(startMs, isUtc: true),
      projectId: pid > 0 ? pid : null,
      sourceType: '${map['sourceType'] ?? 'MEETING'}'.trim().toUpperCase(),
      reminderStage: stage.isNotEmpty ? stage : MeetingReminderStage.pre30m,
    );
  }
}

/// Meeting payload sent to Android AlarmManager for 30-min prior & 2-min unattended reminders.
class MeetingReminderScheduleItem {
  const MeetingReminderScheduleItem({
    required this.id,
    required this.title,
    required this.startAtUtc,
    this.projectId,
    this.projectCode = '',
    this.sourceType = 'MEETING',
  });

  final int id;
  final String title;
  final DateTime startAtUtc;
  final int? projectId;
  final String projectCode;
  final String sourceType;

  DateTime get triggerAtUtc => startAtUtc.subtract(const Duration(minutes: 30));

  DateTime get startSoonTriggerAtUtc =>
      startAtUtc.subtract(const Duration(minutes: 2));

  Map<String, Object?> toMap() => {
    'id': id,
    'projectId': projectId ?? 0,
    'title': title,
    'projectCode': projectCode,
    'startAtMs': startAtUtc.millisecondsSinceEpoch,
    'sourceType': sourceType,
  };
}

/// Incoming or pinned chat conversation preview shown on in-app & outside-app chat bubbles.
class NativeChatBubblePayload {
  const NativeChatBubblePayload({
    required this.conversationId,
    required this.conversationTitle,
    required this.senderName,
    required this.body,
    required this.receivedAt,
  });

  final String conversationId;
  final String conversationTitle;
  final String senderName;
  final String body;
  final DateTime receivedAt;
}

/// Platform contract for OS notifications, 30-min meeting alarms, and outside-app chat heads.
abstract class PlatformNotificationBridge {
  bool get isSupported;
  Stream<Map<String, dynamic>> get tapEvents;
  Stream<ActiveMeetingAlarm?> get alarmStateEvents => const Stream.empty();

  Future<NativeNotificationStatus> initialize();
  Future<NativeNotificationStatus> getStatus();
  Future<bool> requestNotificationPermission();
  Future<bool> openOverlayPermissionSettings();
  Future<bool> openNotificationSettings();

  Future<NativeNotificationStatus> updatePreferences({
    bool? notificationsEnabled,
    bool? meetingRemindersEnabled,
    bool? meetingStartSoonAlertEnabled,
    bool? meetingAlarmSoundEnabled,
    bool? chatBubbleEnabled,
    bool? backgroundSyncEnabled,
  });

  Future<void> syncSessionCredentials({
    required String apiBaseUrl,
    required String accessToken,
    required int userId,
    required String userName,
  });

  Future<void> clearSessionCredentials();

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? entityType,
    int? entityId,
    int? projectId,
    String channelId = 'aipms_general',
  });

  Future<void> showMeetingReminder({
    required int meetingId,
    required String title,
    String? projectCode,
    required DateTime startAtUtc,
    int? projectId,
    String sourceType = 'MEETING',
    String reminderStage = MeetingReminderStage.pre30m,
    bool? ringAlarm,
  });

  Future<void> stopMeetingAlarm() async {}

  Future<ActiveMeetingAlarm?> getActiveMeetingAlarm() async => null;

  Future<Set<int>> setMeetingMuted(int meetingId, bool muted) async => const {};

  Future<Set<int>> getMutedMeetingIds() async => const {};

  Future<Set<int>> markMeetingAttended(
    int meetingId, {
    bool attended = true,
    String sourceType = 'MEETING',
  }) async => const {};

  Future<Set<int>> getAttendedMeetingIds() async => const {};

  Future<void> showChatNotification({
    required String conversationId,
    required String conversationTitle,
    required String senderName,
    required String body,
    bool openOutsideBubble = true,
  });

  Future<bool> showChatBubble({
    required String conversationId,
    required String conversationTitle,
    required String senderName,
    required String body,
    bool autoExpand = false,
  });

  Future<void> dismissChatBubble();

  Future<int> syncMeetingReminders(List<MeetingReminderScheduleItem> meetings);

  Future<void> setBackgroundSyncActive(bool active);

  Future<Map<String, dynamic>?> consumeInitialLaunchPayload();

  void dispose();
}

/// Android MethodChannel implementation backed by `MainActivity.kt`.
class MethodChannelNotificationBridge implements PlatformNotificationBridge {
  MethodChannelNotificationBridge({MethodChannel? channel, this.forceSupported})
    : _channel = channel ?? const MethodChannel(_channelName) {
    if (isSupported) {
      _channel.setMethodCallHandler(_handleIncomingCall);
    }
  }

  static const String _channelName = 'vn.edu.aipms/native_notifications';

  final MethodChannel _channel;
  final bool? forceSupported;
  final _tapController = StreamController<Map<String, dynamic>>.broadcast();
  final _alarmController = StreamController<ActiveMeetingAlarm?>.broadcast();
  bool _disposed = false;

  @override
  bool get isSupported =>
      forceSupported ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  Stream<Map<String, dynamic>> get tapEvents => _tapController.stream;

  @override
  Stream<ActiveMeetingAlarm?> get alarmStateEvents => _alarmController.stream;

  Future<void> _handleIncomingCall(MethodCall call) async {
    if (_disposed) return;
    if (call.method == 'onNotificationTap' && call.arguments is Map) {
      final map = Map<String, dynamic>.from(call.arguments as Map);
      if (!_tapController.isClosed) {
        _tapController.add(map);
      }
    } else if (call.method == 'onMeetingAlarmChanged' &&
        call.arguments is Map) {
      final alarm = ActiveMeetingAlarm.fromMap(
        call.arguments as Map<Object?, Object?>,
      );
      if (!_alarmController.isClosed) {
        _alarmController.add(alarm);
      }
    }
  }

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    if (!isSupported || _disposed) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<NativeNotificationStatus> initialize() async {
    final map = await _invoke<Map<Object?, Object?>>('initialize');
    if (map == null) return const NativeNotificationStatus();
    return NativeNotificationStatus.fromMap(map);
  }

  @override
  Future<NativeNotificationStatus> getStatus() async {
    final map = await _invoke<Map<Object?, Object?>>('getStatus');
    if (map == null) return const NativeNotificationStatus();
    return NativeNotificationStatus.fromMap(map);
  }

  @override
  Future<bool> requestNotificationPermission() async =>
      await _invoke<bool>('requestNotificationPermission') ?? false;

  @override
  Future<bool> openOverlayPermissionSettings() async =>
      await _invoke<bool>('openOverlayPermissionSettings') ?? false;

  @override
  Future<bool> openNotificationSettings() async =>
      await _invoke<bool>('openNotificationSettings') ?? false;

  @override
  Future<NativeNotificationStatus> updatePreferences({
    bool? notificationsEnabled,
    bool? meetingRemindersEnabled,
    bool? meetingStartSoonAlertEnabled,
    bool? meetingAlarmSoundEnabled,
    bool? chatBubbleEnabled,
    bool? backgroundSyncEnabled,
  }) async {
    final map = await _invoke<Map<Object?, Object?>>('updatePreferences', {
      'notificationsEnabled': ?notificationsEnabled,
      'meetingRemindersEnabled': ?meetingRemindersEnabled,
      'meetingStartSoonAlertEnabled': ?meetingStartSoonAlertEnabled,
      'meetingAlarmSoundEnabled': ?meetingAlarmSoundEnabled,
      'chatBubbleEnabled': ?chatBubbleEnabled,
      'backgroundSyncEnabled': ?backgroundSyncEnabled,
    });
    if (map == null) return const NativeNotificationStatus();
    return NativeNotificationStatus.fromMap(map);
  }

  @override
  Future<void> syncSessionCredentials({
    required String apiBaseUrl,
    required String accessToken,
    required int userId,
    required String userName,
  }) async {
    await _invoke<bool>('syncSessionCredentials', {
      'apiBaseUrl': apiBaseUrl,
      'accessToken': accessToken,
      'userId': userId,
      'userName': userName,
    });
  }

  @override
  Future<void> clearSessionCredentials() async {
    await _invoke<bool>('clearSessionCredentials');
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
    await _invoke<bool>('showNotification', {
      'id': id,
      'title': title,
      'body': body,
      'entityType': ?entityType,
      'entityId': ?entityId,
      'projectId': ?projectId,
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
    await _invoke<bool>('showMeetingReminder', {
      'meetingId': meetingId,
      'title': title,
      'projectCode': ?projectCode,
      'startAtMs': startAtUtc.millisecondsSinceEpoch,
      'projectId': ?projectId,
      'sourceType': sourceType,
      'reminderStage': reminderStage,
      'ringAlarm': ?ringAlarm,
    });
  }

  @override
  Future<void> stopMeetingAlarm() async {
    await _invoke<bool>('stopMeetingAlarm');
  }

  @override
  Future<ActiveMeetingAlarm?> getActiveMeetingAlarm() async {
    final raw = await _invoke<Map<Object?, Object?>>('getActiveMeetingAlarm');
    return ActiveMeetingAlarm.fromMap(raw);
  }

  @override
  Future<Set<int>> setMeetingMuted(int meetingId, bool muted) async {
    final raw = await _invoke<List<Object?>>('setMeetingMuted', {
      'meetingId': meetingId,
      'muted': muted,
    });
    if (raw == null) return const {};
    return raw.whereType<num>().map((e) => e.toInt()).toSet();
  }

  @override
  Future<Set<int>> getMutedMeetingIds() async {
    final raw = await _invoke<List<Object?>>('getMutedMeetingIds');
    if (raw == null) return const {};
    return raw.whereType<num>().map((e) => e.toInt()).toSet();
  }

  @override
  Future<Set<int>> markMeetingAttended(
    int meetingId, {
    bool attended = true,
    String sourceType = 'MEETING',
  }) async {
    final raw = await _invoke<List<Object?>>('markMeetingAttended', {
      'meetingId': meetingId,
      'attended': attended,
      'sourceType': sourceType,
    });
    if (raw == null) return const {};
    return raw.whereType<num>().map((e) => e.toInt()).toSet();
  }

  @override
  Future<Set<int>> getAttendedMeetingIds() async {
    final raw = await _invoke<List<Object?>>('getAttendedMeetingIds');
    if (raw == null) return const {};
    return raw.whereType<num>().map((e) => e.toInt()).toSet();
  }

  @override
  Future<void> showChatNotification({
    required String conversationId,
    required String conversationTitle,
    required String senderName,
    required String body,
    bool openOutsideBubble = true,
  }) async {
    await _invoke<bool>('showChatNotification', {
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
  }) async =>
      await _invoke<bool>('showChatBubble', {
        'conversationId': conversationId,
        'conversationTitle': conversationTitle,
        'senderName': senderName,
        'body': body,
        'autoExpand': autoExpand,
      }) ??
      false;

  @override
  Future<void> dismissChatBubble() async {
    await _invoke<bool>('dismissChatBubble');
  }

  @override
  Future<int> syncMeetingReminders(
    List<MeetingReminderScheduleItem> meetings,
  ) async =>
      await _invoke<int>('syncMeetingReminders', {
        'meetings': [for (final item in meetings) item.toMap()],
      }) ??
      0;

  @override
  Future<void> setBackgroundSyncActive(bool active) async {
    await _invoke<bool>('setBackgroundSyncActive', {'active': active});
  }

  @override
  Future<Map<String, dynamic>?> consumeInitialLaunchPayload() async {
    final raw = await _invoke<Map<Object?, Object?>>(
      'consumeInitialLaunchPayload',
    );
    if (raw == null) return null;
    return Map<String, dynamic>.from(raw);
  }

  @override
  void dispose() {
    _disposed = true;
    if (isSupported) {
      _channel.setMethodCallHandler(null);
    }
    unawaited(_tapController.close());
    unawaited(_alarmController.close());
  }
}
