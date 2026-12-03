import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../ui/app_theme.dart';
import '../../ui/remote_page.dart';
import '../api_client.dart';

/// Read-only cached snapshot tagged with its UTC save timestamp.
class OfflineCacheEntry {
  const OfflineCacheEntry({required this.data, required this.savedAtUtc});

  final Object data;
  final DateTime savedAtUtc;
}

/// Strictly allowlisted, `userId`-isolated read-only offline cache for V4 mobile companion.
/// Never stores tokens, passwords, unpublished scores, or private chat threads.
/// Automatically wiped on sign-out, account switch, or `401` session expiration.
class OfflineCacheStore {
  OfflineCacheStore();

  static final OfflineCacheStore instance = OfflineCacheStore();

  static const Set<String> allowedScopes = {
    'student_dashboard',
    'supervisor_dashboard',
    'tasks',
    'calendar',
    'inbox',
  };

  final Map<int, Map<String, OfflineCacheEntry>> _entries = {};

  static bool isNetworkOfflineError(Object error) =>
      error is ApiException && error.statusCode == 0;

  void save(int? userId, String scope, String key, Object jsonCompatibleData) {
    if (userId == null || userId <= 0 || !allowedScopes.contains(scope)) return;
    try {
      // Deep-clone through JSON to guarantee isolation from live mutable maps/lists.
      final snapshot = jsonDecode(jsonEncode(jsonCompatibleData));
      final bucket = _entries.putIfAbsent(userId, () => {});
      bucket['$scope::$key'] = OfflineCacheEntry(
        data: snapshot as Object,
        savedAtUtc: DateTime.now().toUtc(),
      );
    } catch (_) {
      // Non-serializable payloads are skipped silently.
    }
  }

  OfflineCacheEntry? read(int? userId, String scope, String key) {
    if (userId == null || userId <= 0 || !allowedScopes.contains(scope)) {
      return null;
    }
    return _entries[userId]?['$scope::$key'];
  }

  void wipeUser(int? userId) {
    if (userId == null) return;
    _entries.remove(userId);
  }

  void wipeAll() => _entries.clear();
}

/// Warm offline cache banner displayed when showing a cached read-only snapshot.
class OfflineCacheBanner extends StatelessWidget {
  const OfflineCacheBanner({
    super.key,
    required this.savedAtUtc,
    required this.onRetry,
    this.retrying = false,
  });

  final DateTime savedAtUtc;
  final VoidCallback onRetry;
  final bool retrying;

  String _formatLocalTime(DateTime utc) {
    final local = utc.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Surface(
      key: const Key('offline-cache-banner'),
      color: AppColors.warningBg,
      borderColor: AppColors.warningBorder,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.cloud_off_outlined,
                color: AppColors.warning,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Đang xem dữ liệu lưu tạm · Cập nhật lúc ${_formatLocalTime(savedAtUtc)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Chế độ chỉ đọc khi mất kết nối mạng. Các thao tác ghi tạm thời bị khóa.',
            style: TextStyle(fontSize: 13, color: AppColors.textSoft),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: retrying ? null : onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Thử lại'),
          ),
        ],
      ),
    ),
  );
}
