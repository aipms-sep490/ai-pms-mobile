import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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

/// Optional persistence adapter for [OfflineCacheStore] so cached read-only snapshots
/// survive app restarts while remaining strictly user-isolated and wiped on sign-out.
abstract class OfflineCachePersistence {
  Future<String?> readUser(int userId);
  Future<void> writeUser(int userId, String serializedJson);
  Future<void> deleteUser(int userId);
  Future<void> deleteAll();
}

/// Encrypted-at-rest persistence using `flutter_secure_storage` (already in pubspec).
class SecureOfflineCachePersistence implements OfflineCachePersistence {
  SecureOfflineCachePersistence([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.unlocked_this_device,
            ),
          );

  static const String _keyPrefix = 'aipms_offline_cache_u_';
  static const String _indexKey = 'aipms_offline_cache_users';

  final FlutterSecureStorage _storage;

  String _userKey(int userId) => '$_keyPrefix$userId';

  Future<Set<int>> _readIndex() async {
    try {
      final raw = await _storage.read(key: _indexKey);
      if (raw == null || raw.isEmpty) return <int>{};
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<num>().map((n) => n.toInt()).toSet();
      }
    } catch (_) {}
    return <int>{};
  }

  Future<void> _writeIndex(Set<int> ids) async {
    try {
      if (ids.isEmpty) {
        await _storage.delete(key: _indexKey);
      } else {
        await _storage.write(key: _indexKey, value: jsonEncode(ids.toList()));
      }
    } catch (_) {}
  }

  @override
  Future<String?> readUser(int userId) async {
    try {
      return await _storage.read(key: _userKey(userId));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeUser(int userId, String serializedJson) async {
    try {
      await _storage.write(key: _userKey(userId), value: serializedJson);
      final ids = await _readIndex();
      if (ids.add(userId)) {
        await _writeIndex(ids);
      }
    } catch (_) {
      // Persistence is strictly best-effort; RAM cache remains authoritative.
    }
  }

  @override
  Future<void> deleteUser(int userId) async {
    try {
      await _storage.delete(key: _userKey(userId));
      final ids = await _readIndex();
      if (ids.remove(userId)) {
        await _writeIndex(ids);
      }
    } catch (_) {}
  }

  @override
  Future<void> deleteAll() async {
    try {
      final ids = await _readIndex();
      for (final id in ids) {
        await _storage.delete(key: _userKey(id));
      }
      await _storage.delete(key: _indexKey);
    } catch (_) {}
  }
}

/// Strictly allowlisted, `userId`-isolated read-only offline cache for V4 mobile companion.
/// Never stores tokens, passwords, unpublished scores, or private chat threads.
/// Automatically enforces TTL (24h), LRU size cap, and wipes on sign-out, account switch,
/// or `401` session expiration.
class OfflineCacheStore {
  OfflineCacheStore({
    this.maxAge = const Duration(hours: 24),
    this.maxEntriesPerUser = 30,
    this.maxPersistedBytesPerUser = 256 * 1024,
  });

  static final OfflineCacheStore instance = OfflineCacheStore();

  static const Set<String> allowedScopes = {
    'student_dashboard',
    'supervisor_dashboard',
    'tasks',
    'calendar',
    'inbox',
  };

  final Duration maxAge;
  final int maxEntriesPerUser;
  final int maxPersistedBytesPerUser;

  final Map<int, Map<String, OfflineCacheEntry>> _entries = {};
  OfflineCachePersistence? _persistence;

  void configurePersistence(OfflineCachePersistence? persistence) {
    _persistence = persistence;
  }

  static bool isNetworkOfflineError(Object error) =>
      error is ApiException && (error.isNetworkError || error.statusCode == 0);

  Future<void> hydrateUser(int? userId) async {
    final persistence = _persistence;
    if (persistence == null || userId == null || userId <= 0) return;
    final raw = await persistence.readUser(userId);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final nowUtc = DateTime.now().toUtc();
      final bucket = _entries.putIfAbsent(userId, () => {});
      for (final entry in decoded.entries) {
        final compositeKey = entry.key;
        final sep = compositeKey.indexOf('::');
        if (sep <= 0) continue;
        final scope = compositeKey.substring(0, sep);
        if (!allowedScopes.contains(scope)) continue;
        final payload = entry.value;
        if (payload is! Map<String, dynamic>) continue;
        final savedAt = DateTime.tryParse('${payload['savedAtUtc']}')?.toUtc();
        final data = payload['data'];
        if (savedAt == null || data == null) continue;
        if (nowUtc.difference(savedAt) > maxAge) continue;
        // Keep fresher in-memory entries if already saved during this session.
        final existing = bucket[compositeKey];
        if (existing == null || existing.savedAtUtc.isBefore(savedAt)) {
          bucket[compositeKey] = OfflineCacheEntry(
            data: data,
            savedAtUtc: savedAt,
          );
        }
      }
      _pruneBucket(bucket);
    } catch (_) {
      // Corrupt persisted blob is discarded cleanly.
      unawaited(persistence.deleteUser(userId));
    }
  }

  void _pruneBucket(Map<String, OfflineCacheEntry> bucket) {
    final nowUtc = DateTime.now().toUtc();
    bucket.removeWhere(
      (_, entry) => nowUtc.difference(entry.savedAtUtc) > maxAge,
    );
    while (bucket.length > maxEntriesPerUser) {
      String? oldestKey;
      DateTime? oldestTime;
      for (final e in bucket.entries) {
        if (oldestTime == null || e.value.savedAtUtc.isBefore(oldestTime)) {
          oldestKey = e.key;
          oldestTime = e.value.savedAtUtc;
        }
      }
      if (oldestKey == null) break;
      bucket.remove(oldestKey);
    }
  }

  void _persistUser(int userId) {
    final persistence = _persistence;
    if (persistence == null) return;
    final bucket = _entries[userId];
    if (bucket == null || bucket.isEmpty) {
      unawaited(persistence.deleteUser(userId));
      return;
    }
    try {
      final map = <String, dynamic>{
        for (final entry in bucket.entries)
          entry.key: {
            'savedAtUtc': entry.value.savedAtUtc.toIso8601String(),
            'data': entry.value.data,
          },
      };
      var encoded = jsonEncode(map);
      // Trim oldest entries until under UTF-8 byte budget (Vietnamese UTF-8
      // chars are up to 3 bytes each, unlike UTF-16 `.length`).
      while (utf8.encode(encoded).length > maxPersistedBytesPerUser &&
          map.isNotEmpty) {
        final oldest = bucket.entries.reduce(
          (a, b) => a.value.savedAtUtc.isBefore(b.value.savedAtUtc) ? a : b,
        );
        bucket.remove(oldest.key);
        map.remove(oldest.key);
        encoded = jsonEncode(map);
      }
      if (map.isEmpty) {
        unawaited(persistence.deleteUser(userId));
      } else {
        unawaited(persistence.writeUser(userId, encoded));
      }
    } catch (_) {}
  }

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
      _pruneBucket(bucket);
      _persistUser(userId);
    } catch (_) {
      // Non-serializable payloads are skipped silently.
    }
  }

  OfflineCacheEntry? read(int? userId, String scope, String key) {
    if (userId == null || userId <= 0 || !allowedScopes.contains(scope)) {
      return null;
    }
    final bucket = _entries[userId];
    final compositeKey = '$scope::$key';
    final entry = bucket?[compositeKey];
    if (entry == null) return null;
    if (DateTime.now().toUtc().difference(entry.savedAtUtc) > maxAge) {
      bucket?.remove(compositeKey);
      _persistUser(userId);
      return null;
    }
    return entry;
  }

  void wipeUser(int? userId) {
    if (userId == null) return;
    _entries.remove(userId);
    final persistence = _persistence;
    if (persistence != null) {
      unawaited(persistence.deleteUser(userId));
    }
  }

  void wipeAll() {
    _entries.clear();
    final persistence = _persistence;
    if (persistence != null) {
      unawaited(persistence.deleteAll());
    }
  }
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
    container: true,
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
