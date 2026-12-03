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

  static PushNotificationPayload? fromMap(Map<String, dynamic> data) {
    final rawType = data['relatedEntityType'] ?? data['entityType'];
    if (rawType is! String || rawType.trim().isEmpty) return null;
    final entityId =
        DeepLinkRouter.parseEntityId(
          data['relatedEntityId'] ?? data['entityId'],
        ) ??
        0;
    final projectId = DeepLinkRouter.parseEntityId(data['projectId']);
    if (entityId <= 0 && (projectId == null || projectId <= 0)) return null;
    return PushNotificationPayload(
      entityType: rawType.trim().toUpperCase(),
      entityId: entityId > 0 ? entityId : projectId!,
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
/// - Registers `(deviceId, platform, token, appVersion)` on login/restore.
/// - Revokes `DELETE /api/v1/users/me/device-tokens/{deviceId}` BEFORE `AuthController.signOut()`
///   clears the access token so shared devices never leak notifications across accounts.
/// - Routes tap payloads exclusively through [DeepLinkRouter] while authenticated.
class PushNotificationService {
  PushNotificationService({
    required this.auth,
    required this.provider,
    String? appVersion,
  }) : _appVersion = appVersion ?? cfg.appVersion {
    auth.addListener(_onAuthChanged);
    auth.addBeforeSignOutHook(revokeBeforeSignOut);
    _tokenRefreshSub = provider.tokenRefreshes.listen(_onTokenRefreshed);
  }

  final AuthController auth;
  final PushTokenProvider provider;
  final String _appVersion;

  StreamSubscription<String>? _tokenRefreshSub;
  String? _registeredDeviceId;
  String? _registeredPlatform;
  String? _registeredToken;
  int? _registeredUserId;
  bool _disposed = false;

  String? get registeredDeviceId => _registeredDeviceId;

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

  Future<void> syncRegistration() async {
    if (_disposed || auth.status != SessionStatus.authenticated) return;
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
  }

  /// Revokes this device's push token BEFORE access credentials are cleared on sign-out.
  Future<void> revokeBeforeSignOut() async {
    final deviceId = _registeredDeviceId;
    _registeredDeviceId = null;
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
    if (_disposed || auth.status != SessionStatus.authenticated) return;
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
  }
}
