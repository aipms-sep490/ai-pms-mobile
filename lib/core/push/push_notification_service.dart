import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../features/auth/auth_controller.dart';
import '../../features/workspace/workspace_models.dart';
import '../realtime_hub_manager.dart';
import '../routing/deep_link_router.dart';
import '../web_app_config.dart' as cfg;

/// Device identity and push token obtained from FCM/APNs or test double.
class PushDeviceIdentity {
  const PushDeviceIdentity({
    required this.deviceId,
    required this.platform,
    required this.token,
  });

  final String deviceId;
  final String platform;
  final String token;
}

/// Safe metadata-only payload received when tapping a push notification.
class PushNotificationPayload {
  const PushNotificationPayload({
    required this.entityType,
    required this.entityId,
    this.projectId,
    this.title,
  });

  final String entityType;
  final int entityId;
  final int? projectId;
  final String? title;

  /// Aggregate / top-level screens that legitimately have no numeric entity ID
  /// (e.g., native Android notification taps for Inbox, Chat Inbox, Calendar,
  /// or fallback/test Meeting Alarm taps).
  static const Set<String> _idlessEntityTypes = <String>{
    'INBOX',
    'CHAT_INBOX',
    'CALENDAR',
    'MEETING',
    'STAGE_REVIEW_SESSION',
  };

  static PushNotificationPayload? fromMap(Map<String, dynamic> data) {
    final rawType = data['relatedEntityType'] ?? data['entityType'];
    if (rawType is! String || rawType.trim().isEmpty) return null;
    final normalizedType = rawType.trim().toUpperCase();
    final entityId =
        DeepLinkRouter.parseEntityId(
          data['relatedEntityId'] ?? data['entityId'],
        ) ??
        0;
    final projectId = DeepLinkRouter.parseEntityId(data['projectId']);
    if (entityId <= 0 &&
        (projectId == null || projectId <= 0) &&
        !_idlessEntityTypes.contains(normalizedType)) {
      return null;
    }
    return PushNotificationPayload(
      entityType: normalizedType,
      entityId: entityId > 0 ? entityId : (projectId ?? 0),
      projectId: projectId,
      title: data['title'] is String ? data['title'] as String : null,
    );
  }
}

/// Platform abstraction for obtaining FCM/APNs device tokens and tap streams.
abstract class PushTokenProvider {
  Future<PushDeviceIdentity?> obtainToken();
  Stream<String> get tokenRefreshes;
  Stream<PushNotificationPayload> get notificationTaps;
}

/// No-op provider used when Firebase native credentials are not bundled yet.
class NoOpPushTokenProvider implements PushTokenProvider {
  const NoOpPushTokenProvider();

  @override
  Future<PushDeviceIdentity?> obtainToken() async => null;

  @override
  Stream<String> get tokenRefreshes => const Stream<String>.empty();

  @override
  Stream<PushNotificationPayload> get notificationTaps =>
      const Stream<PushNotificationPayload>.empty();
}

/// Manages push token lifecycle with strict security guarantees:
/// - Single-flight registration preventing duplicate concurrent POSTs.
/// - Awaits any in-flight registration before revoking `DELETE /api/v1/users/me/device-tokens/{deviceId}`
///   so shared devices never leave orphaned tokens on fast sign-out.
/// - Buffers cold-start notification taps until authentication completes.
class PushNotificationService {
  PushNotificationService({
    required this.auth,
    required this.provider,
    String? appVersion,
  }) : _appVersion = appVersion ?? cfg.appVersion {
    auth.addListener(_onAuthChanged);
    auth.addBeforeSignOutHook(revokeBeforeSignOut);
    _tokenRefreshSub = provider.tokenRefreshes.listen(_onTokenRefreshed);
    _coldTapSub = provider.notificationTaps.listen((payload) {
      if (!_disposed && auth.status != SessionStatus.authenticated) {
        _pendingTapPayload = payload;
      }
    });
  }

  final AuthController auth;
  final PushTokenProvider provider;
  final String _appVersion;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<PushNotificationPayload>? _coldTapSub;
  Future<void>? _registrationFlight;
  String? _inFlightDeviceId;
  String? _registeredDeviceId;
  String? _registeredPlatform;
  String? _registeredToken;
  int? _registeredUserId;
  PushNotificationPayload? _pendingTapPayload;
  bool _disposed = false;

  String? get registeredDeviceId => _registeredDeviceId;

  PushNotificationPayload? consumePendingTap() {
    final next = _pendingTapPayload;
    _pendingTapPayload = null;
    return next;
  }

  void _onAuthChanged() {
    if (_disposed) return;
    if (auth.status == SessionStatus.authenticated) {
      final userId = auth.user?.id;
      if (userId != null && userId != _registeredUserId) {
        unawaited(syncRegistration());
      }
    } else if (auth.status == SessionStatus.anonymous) {
      _registeredUserId = null;
      _registeredDeviceId = null;
      _registeredPlatform = null;
      _registeredToken = null;
      _inFlightDeviceId = null;
    }
  }

  void _onTokenRefreshed(String newToken) {
    if (_disposed || auth.status != SessionStatus.authenticated) return;
    if (newToken.trim().isEmpty || newToken == _registeredToken) return;
    final deviceId = _registeredDeviceId;
    final platform = _registeredPlatform;
    if (deviceId == null || platform == null) {
      unawaited(syncRegistration());
      return;
    }
    unawaited(
      _postRegistration(
        PushDeviceIdentity(
          deviceId: deviceId,
          platform: platform,
          token: newToken.trim(),
        ),
      ),
    );
  }

  Future<void> syncRegistration() {
    if (_disposed || auth.status != SessionStatus.authenticated) {
      return Future<void>.value();
    }
    if (_registeredUserId == auth.user?.id && _registeredDeviceId != null) {
      return Future<void>.value();
    }
    return _registrationFlight ??= _runSyncRegistration().whenComplete(() {
      _registrationFlight = null;
    });
  }

  Future<void> _runSyncRegistration() async {
    try {
      final identity = await provider.obtainToken();
      if (_disposed ||
          identity == null ||
          auth.status != SessionStatus.authenticated) {
        return;
      }
      await _postRegistration(identity);
    } catch (_) {
      // Push registration is best-effort and must never block normal app flows.
    }
  }

  Future<void> _postRegistration(PushDeviceIdentity identity) async {
    final userId = auth.user?.id;
    if (userId == null) return;
    _inFlightDeviceId = identity.deviceId;
    try {
      await auth.request(
        '/api/v1/users/me/device-tokens',
        method: 'POST',
        body: {
          'deviceId': identity.deviceId,
          'platform': identity.platform.toUpperCase(),
          'token': identity.token,
          'appVersion': _appVersion,
        },
      );
      if (_disposed || auth.user?.id != userId) return;
      _registeredUserId = userId;
      _registeredDeviceId = identity.deviceId;
      _registeredPlatform = identity.platform.toUpperCase();
      _registeredToken = identity.token;
    } finally {
      if (_inFlightDeviceId == identity.deviceId) {
        _inFlightDeviceId = null;
      }
    }
  }

  /// Revokes this device's push token BEFORE access credentials are cleared on sign-out.
  Future<void> revokeBeforeSignOut() async {
    final inFlight = _registrationFlight;
    if (inFlight != null) {
      try {
        await inFlight.timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    final deviceId = _registeredDeviceId ?? _inFlightDeviceId;
    _registeredDeviceId = null;
    _inFlightDeviceId = null;
    _registeredPlatform = null;
    _registeredToken = null;
    _registeredUserId = null;
    if (deviceId == null || deviceId.isEmpty) return;
    try {
      final encoded = Uri.encodeComponent(deviceId);
      await auth.request(
        '/api/v1/users/me/device-tokens/$encoded',
        method: 'DELETE',
      );
    } catch (_) {
      // Best-effort revocation so offline sign-out always completes cleanly.
    }
  }

  Future<void> handleNotificationTap(
    BuildContext context,
    PushNotificationPayload payload,
    VoidCallback onChanged, {
    RealtimeHubManager? realtime,
  }) async {
    if (_disposed) return;
    if (auth.status != SessionStatus.authenticated) {
      _pendingTapPayload = payload;
      return;
    }
    await DeepLinkRouter.openEntity(
      context,
      auth,
      EntityTarget(payload.entityType, payload.entityId),
      onChanged,
      realtime: realtime,
      projectId: payload.projectId,
    );
  }

  void dispose() {
    _disposed = true;
    auth.removeListener(_onAuthChanged);
    auth.removeBeforeSignOutHook(revokeBeforeSignOut);
    _tokenRefreshSub?.cancel();
    _coldTapSub?.cancel();
  }
}
