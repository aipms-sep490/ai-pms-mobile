import 'ui/preferences.dart';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/api_client.dart';
import 'core/network/offline_cache_store.dart';
import 'core/push/device_notification_coordinator.dart';
import 'core/push/push_notification_service.dart';
import 'core/refresh_token_store.dart';
import 'features/auth/auth_controller.dart';
import 'ui/app_error_boundary.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  installReleaseErrorBoundary();
  await preferences.restore();
  if (!kIsWeb) {
    OfflineCacheStore.instance.configurePersistence(
      SecureOfflineCachePersistence(),
    );
  }
  final auth = AuthController(
    api: ApiClient(origin: const String.fromEnvironment('API_BASE_URL')),
    storage: kIsWeb ? MemoryRefreshTokenStore() : SecureRefreshTokenStore(),
    ownsApi: true,
  );
  final pushService = PushNotificationService(
    auth: auth,
    provider: const NoOpPushTokenProvider(),
  );
  final notificationCoordinator = DeviceNotificationCoordinator(auth: auth);
  DeviceNotificationCoordinator.activeInstance = notificationCoordinator;
  runApp(
    AiPmsApp(
      auth: auth,
      enableRealtime: true,
      pushService: pushService,
      notificationCoordinator: notificationCoordinator,
    ),
  );
  auth.restore();
}
