import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Current Android OS notification, overlay bubble, and alarm permissions/preferences.
class NativeNotificationStatus {
  const NativeNotificationStatus({
    this.supported = false,
    this.notificationsGranted = false,
    this.overlayGranted = false,
    this.notificationsEnabled = true,
    this.meetingRemindersEnabled = true,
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
        chatBubbleEnabled: map['chatBubbleEnabled'] != false,
        backgroundSyncEnabled: map['backgroundSyncEnabled'] != false,
        scheduledMeetingsCount: map['scheduledMeetingsCount'] is num
            ? (map['scheduledMeetingsCount'] as num).toInt()
            : 0,
        sdkInt: map['sdkInt'] is num ? (map['sdkInt'] as num).toInt() : 0,
      );
}

/// Meeting payload sent to Android AlarmManager for exact 30-minute prior reminders.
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

  Future<NativeNotificationStatus> initialize();
  Future<NativeNotificationStatus> getStatus();
  Future<bool> requestNotificationPermission();
  Future<bool> openOverlayPermissionSettings();
  Future<bool> openNotificationSettings();

  Future<NativeNotificationStatus> updatePreferences({
    bool? notificationsEnabled,
    bool? meetingRemindersEnabled,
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
  });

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
  bool _disposed = false;

  @override
  bool get isSupported =>
      forceSupported ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  Stream<Map<String, dynamic>> get tapEvents => _tapController.stream;

  Future<void> _handleIncomingCall(MethodCall call) async {
    if (_disposed) return;
    if (call.method == 'onNotificationTap' && call.arguments is Map) {
      final map = Map<String, dynamic>.from(call.arguments as Map);
      if (!_tapController.isClosed) {
        _tapController.add(map);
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
    bool? chatBubbleEnabled,
    bool? backgroundSyncEnabled,
  }) async {
    final map = await _invoke<Map<Object?, Object?>>('updatePreferences', {
      'notificationsEnabled': ?notificationsEnabled,
      'meetingRemindersEnabled': ?meetingRemindersEnabled,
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
  }) async {
    await _invoke<bool>('showMeetingReminder', {
      'meetingId': meetingId,
      'title': title,
      'projectCode': ?projectCode,
      'startAtMs': startAtUtc.millisecondsSinceEpoch,
      'projectId': ?projectId,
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
  }
}
