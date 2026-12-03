import 'dart:async';

import 'package:flutter/foundation.dart';

import '../features/auth/auth_controller.dart';
import 'signalr_client.dart';
import 'ws_connector.dart';

class ChatHubEvent {
  const ChatHubEvent({
    required this.type,
    this.conversationId,
    this.userId,
    this.isTyping,
    this.onlineUserIds = const [],
  });

  final String type;
  final String? conversationId;
  final String? userId;
  final bool? isTyping;
  final List<String> onlineUserIds;
}

class LiveNotificationEvent {
  const LiveNotificationEvent({
    required this.notificationId,
    required this.title,
    required this.content,
    this.notificationType,
    this.relatedEntityType,
    this.relatedEntityId,
  });

  final int notificationId;
  final String title;
  final String content;
  final String? notificationType;
  final String? relatedEntityType;
  final int? relatedEntityId;
}

/// Coordinates foreground SignalR connections for `/hubs/chat` and `/hubs/notifications`.
/// Automatically starts/stops with auth session and app lifecycle.
class RealtimeHubManager extends ChangeNotifier {
  RealtimeHubManager({
    required this.auth,
    this.socketFactory,
    this.enabled = true,
  }) {
    auth.addListener(_onAuthChanged);
    _syncSession();
  }

  final AuthController auth;
  final WebSocketFactory? socketFactory;
  final bool enabled;

  SignalRHubClient? _chatHub;
  SignalRHubClient? _notificationHub;
  int? _connectedUserId;
  bool _paused = false;
  bool _disposed = false;
  int _hubEpoch = 0;
  Future<void> _hubOp = Future<void>.value();
  HubConnectionStatus _chatStatus = HubConnectionStatus.disconnected;
  HubConnectionStatus _notificationStatus = HubConnectionStatus.disconnected;
  int _unreadNotificationBump = 0;
  LiveNotificationEvent? _latestNotification;
  final Map<String, int> _watchedConversations = <String, int>{};

  final _chatEvents = StreamController<ChatHubEvent>.broadcast();
  final _notificationEvents =
      StreamController<LiveNotificationEvent>.broadcast();

  HubConnectionStatus get chatStatus => _chatStatus;
  HubConnectionStatus get notificationStatus => _notificationStatus;
  bool get chatConnected => _chatStatus == HubConnectionStatus.connected;
  bool get notificationConnected =>
      _notificationStatus == HubConnectionStatus.connected;
  int get unreadNotificationBump => _unreadNotificationBump;
  LiveNotificationEvent? get latestNotification => _latestNotification;

  Stream<ChatHubEvent> get chatEvents => _chatEvents.stream;
  Stream<LiveNotificationEvent> get notificationEvents =>
      _notificationEvents.stream;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _enqueueHubOp(Future<void> Function() action) {
    _hubOp = _hubOp.catchError((Object _) {}).then((_) => action());
  }

  void clearUnreadBump() {
    if (_unreadNotificationBump == 0 && _latestNotification == null) return;
    _unreadNotificationBump = 0;
    _latestNotification = null;
    _notify();
  }

  void setAppPaused(bool paused) {
    if (_paused == paused || _disposed) return;
    _paused = paused;
    if (paused) {
      final epoch = ++_hubEpoch;
      _enqueueHubOp(() => _stopHubs(epoch));
    } else {
      _syncSession(forceRestart: true);
    }
  }

  Future<void> watchConversation(String conversationId) async {
    if (conversationId.isEmpty || _disposed) return;
    final count = (_watchedConversations[conversationId] ?? 0) + 1;
    _watchedConversations[conversationId] = count;
    if (count == 1) {
      await _chatHub?.invoke('WatchConversation', [conversationId]);
    }
  }

  Future<void> unwatchConversation(String conversationId) async {
    if (conversationId.isEmpty) return;
    final current = _watchedConversations[conversationId] ?? 0;
    if (current <= 1) {
      _watchedConversations.remove(conversationId);
      await _chatHub?.invoke('UnwatchConversation', [conversationId]);
    } else {
      _watchedConversations[conversationId] = current - 1;
    }
  }

  Future<void> dropConversationWatch(String conversationId) async {
    if (conversationId.isEmpty) return;
    final existed = _watchedConversations.remove(conversationId) != null;
    if (existed) {
      await _chatHub?.invoke('UnwatchConversation', [conversationId]);
    }
  }

  Future<void> setTyping(String conversationId, bool isTyping) async {
    if (_disposed) return;
    await _chatHub?.invoke('SetTyping', [conversationId, isTyping]);
  }

  void _onAuthChanged() => _syncSession();

  void _syncSession({bool forceRestart = false}) {
    if (!enabled || _disposed) return;
    final user = auth.user;
    final isAuthed = auth.status == SessionStatus.authenticated && user != null;
    if (!isAuthed) {
      _connectedUserId = null;
      _watchedConversations.clear();
      _unreadNotificationBump = 0;
      _latestNotification = null;
      final epoch = ++_hubEpoch;
      _enqueueHubOp(() => _stopHubs(epoch));
      _notify();
      return;
    }
    if (_paused) {
      // Keep unread badges and watched conversations across background pauses.
      final epoch = ++_hubEpoch;
      _enqueueHubOp(() => _stopHubs(epoch));
      return;
    }
    if (!forceRestart &&
        _connectedUserId == user.id &&
        _notificationHub != null) {
      return;
    }
    _connectedUserId = user.id;
    final epoch = ++_hubEpoch;
    _enqueueHubOp(() => _startHubs(epoch));
  }

  Future<void> _startHubs(int epoch) async {
    await _stopHubs(epoch);
    if (_disposed ||
        epoch != _hubEpoch ||
        !enabled ||
        _paused ||
        auth.status != SessionStatus.authenticated) {
      return;
    }

    final roles = auth.user?.roles ?? const <String>[];
    final isPureAdmin =
        roles.isNotEmpty && roles.every((r) => r.toUpperCase() == 'ADMIN');

    if (!isPureAdmin) {
      final chat = SignalRHubClient(
        api: auth.api,
        hubPath: '/hubs/chat',
        tokenProvider: auth.validAccessToken,
        forceRefreshToken: auth.forceRefreshAccessToken,
        socketFactory: socketFactory,
      );
      chat.addStatusListener((next) {
        if (_disposed || epoch != _hubEpoch) return;
        _chatStatus = next;
        if (next == HubConnectionStatus.connected &&
            _watchedConversations.isNotEmpty) {
          for (final id in List<String>.of(_watchedConversations.keys)) {
            unawaited(chat.invoke('WatchConversation', [id]));
          }
        }
        _notify();
      });
      for (final name in const [
        'MessagesChanged',
        'ConversationChanged',
        'ReadStateChanged',
        'AccessRevoked',
      ]) {
        chat.on(name, (args) {
          if (_disposed || epoch != _hubEpoch || _chatEvents.isClosed) return;
          final map = args.isNotEmpty && args.first is Map<String, dynamic>
              ? args.first as Map<String, dynamic>
              : const <String, dynamic>{};
          final id = map['conversationId']?.toString();
          if (name == 'AccessRevoked' && id != null && id.isNotEmpty) {
            _watchedConversations.remove(id);
          }
          _chatEvents.add(ChatHubEvent(type: name, conversationId: id));
        });
      }
      chat.on('TypingChanged', (args) {
        if (_disposed || epoch != _hubEpoch || _chatEvents.isClosed) return;
        final map = args.isNotEmpty && args.first is Map<String, dynamic>
            ? args.first as Map<String, dynamic>
            : const <String, dynamic>{};
        _chatEvents.add(
          ChatHubEvent(
            type: 'TypingChanged',
            conversationId: map['conversationId']?.toString(),
            userId: map['userId']?.toString(),
            isTyping: map['isTyping'] == true,
          ),
        );
      });
      chat.on('PresenceChanged', (args) {
        if (_disposed || epoch != _hubEpoch || _chatEvents.isClosed) return;
        final map = args.isNotEmpty && args.first is Map<String, dynamic>
            ? args.first as Map<String, dynamic>
            : const <String, dynamic>{};
        final ids = map['onlineUserIds'] is List
            ? (map['onlineUserIds'] as List).map((e) => '$e').toList()
            : const <String>[];
        _chatEvents.add(
          ChatHubEvent(
            type: 'PresenceChanged',
            conversationId: map['conversationId']?.toString(),
            onlineUserIds: ids,
          ),
        );
      });
      _chatHub = chat;
      unawaited(chat.start());
    }

    // Native clients can send Bearer header to /hubs/notifications; web also tries cleanly.
    final notifications = SignalRHubClient(
      api: auth.api,
      hubPath: '/hubs/notifications',
      tokenProvider: auth.validAccessToken,
      forceRefreshToken: auth.forceRefreshAccessToken,
      socketFactory: socketFactory,
    );
    notifications.addStatusListener((next) {
      if (_disposed || epoch != _hubEpoch) return;
      _notificationStatus = next;
      _notify();
    });
    notifications.on('NotificationReceived', (args) {
      if (_disposed || epoch != _hubEpoch || _notificationEvents.isClosed) {
        return;
      }
      final map = args.isNotEmpty && args.first is Map<String, dynamic>
          ? args.first as Map<String, dynamic>
          : const <String, dynamic>{};
      final id = _asInt(map['notificationId']) ?? 0;
      final event = LiveNotificationEvent(
        notificationId: id,
        title: _asNonEmptyString(map['title']) ?? 'Thông báo mới',
        content: _asString(map['content']) ?? '',
        notificationType: _asNonEmptyString(map['notificationType']),
        relatedEntityType: _asNonEmptyString(map['relatedEntityType']),
        relatedEntityId: _asInt(map['relatedEntityId']),
      );
      _unreadNotificationBump++;
      _latestNotification = event;
      _notificationEvents.add(event);
      _notify();
    });
    _notificationHub = notifications;
    unawaited(notifications.start());
  }

  Future<void> _stopHubs(int epoch) async {
    final chat = _chatHub;
    final notifications = _notificationHub;
    _chatHub = null;
    _notificationHub = null;
    _chatStatus = HubConnectionStatus.disconnected;
    _notificationStatus = HubConnectionStatus.disconnected;
    await chat?.stop();
    await notifications?.stop();
    if (!_disposed && epoch == _hubEpoch) {
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final epoch = ++_hubEpoch;
    auth.removeListener(_onAuthChanged);
    _enqueueHubOp(() => _stopHubs(epoch));
    unawaited(_chatEvents.close());
    unawaited(_notificationEvents.close());
    super.dispose();
  }
}

String? _asString(Object? value) => value is String ? value : null;

String? _asNonEmptyString(Object? value) {
  if (value is String && value.trim().isNotEmpty) return value.trim();
  return null;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}
