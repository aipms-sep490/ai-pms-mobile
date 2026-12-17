import 'dart:async';

import 'package:flutter/foundation.dart';

import '../features/auth/auth_controller.dart';
import 'signalr_client.dart';
import 'sync/workspace_sync_bus.dart';
import 'ws_connector.dart';

class ChatHubEvent {
  const ChatHubEvent({
    required this.type,
    this.conversationId,
    this.userId,
    this.isTyping,
    this.onlineUserIds = const [],
    this.payload,
  });

  final String type;
  final String? conversationId;
  final String? userId;
  final bool? isTyping;
  final List<String> onlineUserIds;
  final Map<String, dynamic>? payload;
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
/// Self-heals on JWT rotation/role changes, syncs authoritative unread counts,
/// and bridges realtime events into [WorkspaceSyncBus].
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
  String _connectedRolesKey = '';
  bool _paused = false;
  bool _disposed = false;
  int _hubEpoch = 0;
  Future<void> _hubOp = Future<void>.value();
  HubConnectionStatus _chatStatus = HubConnectionStatus.disconnected;
  HubConnectionStatus _notificationStatus = HubConnectionStatus.disconnected;
  int _unreadNotificationBump = 0;
  int _serverUnreadNotifications = 0;
  int _unreadChatCount = 0;
  LiveNotificationEvent? _latestNotification;
  final Set<int> _seenNotificationIds = <int>{};
  final Map<String, int> _watchedConversations = <String, int>{};
  final List<String> _watchOrder = <String>[];

  final _chatEvents = StreamController<ChatHubEvent>.broadcast();
  final _notificationEvents =
      StreamController<LiveNotificationEvent>.broadcast();

  HubConnectionStatus get chatStatus => _chatStatus;
  HubConnectionStatus get notificationStatus => _notificationStatus;
  bool get chatConnected => _chatStatus == HubConnectionStatus.connected;
  bool get notificationConnected =>
      _notificationStatus == HubConnectionStatus.connected;
  bool get isLive => chatConnected || notificationConnected;
  bool get isReconnecting =>
      _chatStatus == HubConnectionStatus.reconnecting ||
      _chatStatus == HubConnectionStatus.connecting ||
      _notificationStatus == HubConnectionStatus.reconnecting ||
      _notificationStatus == HubConnectionStatus.connecting;
  int get unreadNotificationBump => _unreadNotificationBump;
  int get totalUnreadNotifications =>
      _serverUnreadNotifications + _unreadNotificationBump;
  int get unreadChatCount => _unreadChatCount;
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

  void setServerUnreadNotifications(int count) {
    final normalized = count < 0 ? 0 : count;
    if (_serverUnreadNotifications == normalized &&
        _unreadNotificationBump == 0) {
      return;
    }
    _serverUnreadNotifications = normalized;
    _unreadNotificationBump = 0;
    _notify();
  }

  void setUnreadChatCount(int count) {
    final normalized = count < 0 ? 0 : count;
    if (_unreadChatCount == normalized) return;
    _unreadChatCount = normalized;
    _notify();
  }

  void clearChatUnread() => setUnreadChatCount(0);

  /// Fetches authoritative unread notification count (and chat unread count for non-admin).
  Future<void> syncUnreadCounts() async {
    if (_disposed || auth.status != SessionStatus.authenticated) return;
    try {
      final raw = await auth.request('/api/v1/notifications/unread-count');
      if (_disposed || auth.status != SessionStatus.authenticated) return;
      if (raw is Map<String, dynamic>) {
        final count =
            _asInt(raw['unreadCount'] ?? raw['count'] ?? raw['total']) ?? 0;
        setServerUnreadNotifications(count);
      } else if (raw is num) {
        setServerUnreadNotifications(raw.toInt());
      }
    } catch (_) {
      // Best-effort badge refresh must never disrupt active UX.
    }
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

  bool isWatchingConversation(String conversationId) =>
      _watchedConversations.containsKey(conversationId);

  Future<void> watchConversation(String conversationId) async {
    if (conversationId.isEmpty || _disposed) return;
    final count = (_watchedConversations[conversationId] ?? 0) + 1;
    _watchedConversations[conversationId] = count;
    _watchOrder
      ..remove(conversationId)
      ..add(conversationId);
    await _chatHub?.invoke('WatchConversation', [conversationId]);
  }

  Future<void> unwatchConversation(String conversationId) async {
    if (conversationId.isEmpty) return;
    final current = _watchedConversations[conversationId] ?? 0;
    if (current <= 1) {
      _watchedConversations.remove(conversationId);
      _watchOrder.remove(conversationId);
      await _chatHub?.invoke('UnwatchConversation', [conversationId]);
      if (_watchOrder.isNotEmpty) {
        await _chatHub?.invoke('WatchConversation', [_watchOrder.last]);
      }
    } else {
      _watchedConversations[conversationId] = current - 1;
    }
  }

  Future<void> dropConversationWatch(String conversationId) async {
    if (conversationId.isEmpty) return;
    final existed = _watchedConversations.remove(conversationId) != null;
    _watchOrder.remove(conversationId);
    if (existed) {
      await _chatHub?.invoke('UnwatchConversation', [conversationId]);
      if (_watchOrder.isNotEmpty) {
        await _chatHub?.invoke('WatchConversation', [_watchOrder.last]);
      }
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
      _connectedRolesKey = '';
      _watchedConversations.clear();
      _watchOrder.clear();
      _seenNotificationIds.clear();
      _unreadNotificationBump = 0;
      _serverUnreadNotifications = 0;
      _unreadChatCount = 0;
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
    final rolesKey = ([...user.roles]..sort()).join(',');
    final isPureAdmin =
        user.roles.isNotEmpty &&
        user.roles.every((r) => r.toUpperCase() == 'ADMIN');
    final notifDead =
        _notificationHub == null ||
        _notificationStatus == HubConnectionStatus.disconnected;
    final chatDead =
        !isPureAdmin &&
        (_chatHub == null || _chatStatus == HubConnectionStatus.disconnected);
    if (!forceRestart &&
        _connectedUserId == user.id &&
        _connectedRolesKey == rolesKey &&
        !notifDead &&
        !chatDead) {
      return;
    }
    _connectedUserId = user.id;
    _connectedRolesKey = rolesKey;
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
        if (next == HubConnectionStatus.connected && _watchOrder.isNotEmpty) {
          // Backend stores a single active Watching slot per connection.
          unawaited(chat.invoke('WatchConversation', [_watchOrder.last]));
        }
        _notify();
      });
      for (final name in const [
        'MessagesChanged',
        'ConversationChanged',
        'ReadStateChanged',
        'ReactionsChanged',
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
            _watchOrder.remove(id);
          }
          if (name == 'MessagesChanged' &&
              map['shouldNotify'] == true &&
              (id == null || !_watchedConversations.containsKey(id))) {
            _unreadChatCount++;
            _notify();
          }
          _chatEvents.add(
            ChatHubEvent(
              type: name,
              conversationId: id,
              payload: map.isEmpty ? null : Map<String, dynamic>.from(map),
            ),
          );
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
      chat.on('MessageLinksChanged', (args) {
        if (_disposed || epoch != _hubEpoch || _chatEvents.isClosed) return;
        final map = args.isNotEmpty && args.first is Map<String, dynamic>
            ? Map<String, dynamic>.from(args.first as Map<String, dynamic>)
            : const <String, dynamic>{};
        _chatEvents.add(
          ChatHubEvent(
            type: 'MessageLinksChanged',
            conversationId: map['conversationId']?.toString(),
            payload: map,
          ),
        );
      });
      _chatHub = chat;
      unawaited(chat.start());
    }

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
      if (next == HubConnectionStatus.connected) {
        unawaited(syncUnreadCounts());
      }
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
      if (id > 0 && !_seenNotificationIds.add(id)) {
        return;
      }
      if (_seenNotificationIds.length > 200) {
        _seenNotificationIds.remove(_seenNotificationIds.first);
      }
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
      _emitSyncTopicsForNotification(event.relatedEntityType);
      _notify();
    });
    _notificationHub = notifications;
    unawaited(notifications.start());
  }

  void _emitSyncTopicsForNotification(String? rawType) {
    final type = (rawType ?? '').trim().toUpperCase();
    final topics = <SyncTopic>{SyncTopic.inbox, SyncTopic.dashboard};
    if (type.contains('TASK')) {
      topics.addAll(const {
        SyncTopic.tasks,
        SyncTopic.project,
        SyncTopic.calendar,
      });
    } else if (type.contains('MILESTONE')) {
      topics.addAll(const {
        SyncTopic.milestones,
        SyncTopic.project,
        SyncTopic.calendar,
      });
    } else if (type.contains('MEETING') || type.contains('ACTION_ITEM')) {
      topics.addAll(const {
        SyncTopic.meetings,
        SyncTopic.project,
        SyncTopic.calendar,
      });
    } else if (type.contains('REPORT')) {
      topics.addAll(const {
        SyncTopic.reports,
        SyncTopic.project,
        SyncTopic.calendar,
      });
    } else if (type.contains('GATE') ||
        type.contains('FINAL') ||
        type.contains('DOCUMENT_ANNOTATION')) {
      topics.addAll(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.calendar,
      });
    } else if (type.contains('SUPERVISOR_BROADCAST')) {
      topics.addAll(const {SyncTopic.project, SyncTopic.tasks});
    } else if (type.contains('WEEKLY_FOCUS')) {
      topics.addAll(const {SyncTopic.tasks, SyncTopic.project});
    } else if (type.contains('RESULT') ||
        type.contains('APPEAL') ||
        type.contains('CORRECTION')) {
      topics.addAll(const {SyncTopic.results, SyncTopic.project});
    } else if (type.contains('PROJECT') ||
        type.contains('TEAM') ||
        type.contains('AGREEMENT') ||
        type.contains('PEER') ||
        type.contains('SUPERVISOR')) {
      topics.add(SyncTopic.project);
    }
    WorkspaceSyncBus.instance.emit(topics);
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
