import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api_client.dart';
import '../../core/network/offline_cache_store.dart';
import '../../core/refresh_token_store.dart';
import 'google_auth.dart';

enum SessionStatus { loading, authenticated, anonymous }

class AuthUser {
  const AuthUser({
    required this.id,
    required this.email,
    required this.fullName,
    required this.roles,
    this.mustChangePassword = false,
    this.departmentId,
    this.majorId,
    this.title,
    this.phone,
    this.studentCode,
    this.employeeCode,
    this.lastLoginAt,
    this.passwordChangedAt,
  });

  final int id;
  final String email;
  final String fullName;
  final List<String> roles;
  final bool mustChangePassword;
  final int? departmentId;
  final int? majorId;
  final String? title;
  final String? phone;
  final String? studentCode;
  final String? employeeCode;
  final String? lastLoginAt;
  final String? passwordChangedAt;

  bool get isStudent => roles.contains('STUDENT');
  bool get isLecturer =>
      roles.contains('LECTURER') || roles.contains('SUPERVISOR');
  bool get isAdmin => roles.contains('ADMIN');
  bool get isDepartmentStaff =>
      roles.contains('DEPARTMENT_STAFF') ||
      roles.contains('HEAD_OF_DEPARTMENT');
  bool get isDualLecturerDepartment => isLecturer && isDepartmentStaff;
  bool get isDualAdminDepartment => isAdmin && isDepartmentStaff;

  AuthUser mergeProfile(Map<String, dynamic> profile) {
    String? optStr(String key, String? fallback) {
      final raw = profile[key];
      if (raw is String && raw.trim().isNotEmpty) return raw.trim();
      return fallback;
    }

    int? optInt(String key, int? fallback) {
      final raw = profile[key];
      if (raw is num && raw.toInt() > 0) return raw.toInt();
      return fallback;
    }

    return AuthUser(
      id: id,
      email: optStr('email', email) ?? email,
      fullName: optStr('fullName', fullName) ?? fullName,
      roles: roles,
      mustChangePassword: mustChangePassword,
      departmentId: optInt('departmentId', departmentId),
      majorId: optInt('majorId', majorId),
      title: optStr('title', title),
      phone: optStr('phone', phone),
      studentCode: optStr('studentCode', studentCode),
      employeeCode: optStr('employeeCode', employeeCode),
      lastLoginAt: optStr('lastLoginAt', lastLoginAt),
      passwordChangedAt: optStr('passwordChangedAt', passwordChangedAt),
    );
  }

  factory AuthUser.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! int ||
        (value['id'] as int) <= 0 ||
        value['email'] is! String ||
        value['fullName'] is! String ||
        value['roles'] is! List ||
        !(value['roles'] as List).every((role) => role is String)) {
      throw const ApiException(
        'Thông tin tài khoản từ máy chủ không hợp lệ.',
        statusCode: 401,
      );
    }
    String? optStr(String key) {
      final raw = value[key];
      return raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
    }

    return AuthUser(
      id: value['id'] as int,
      email: value['email'] as String,
      fullName: value['fullName'] as String,
      roles: List<String>.unmodifiable(
        (value['roles'] as List).cast<String>().map(
          (role) => role.trim().toUpperCase(),
        ),
      ),
      mustChangePassword: value['mustChangePassword'] == true,
      departmentId: (value['departmentId'] as num?)?.toInt(),
      majorId: (value['majorId'] as num?)?.toInt(),
      title: optStr('title'),
      phone: optStr('phone'),
      studentCode: optStr('studentCode'),
      employeeCode: optStr('employeeCode'),
      lastLoginAt: optStr('lastLoginAt'),
      passwordChangedAt: optStr('passwordChangedAt'),
    );
  }
}

class _Session {
  const _Session({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.user,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final AuthUser user;

  factory _Session.fromJson(
    Object? value,
    DateTime nowUtc, {
    bool hasServerDate = true,
  }) {
    if (value is! Map<String, dynamic>) throw _invalidSession;
    final accessToken = value['accessToken'];
    final refreshToken = value['refreshToken'];
    final expiry = value['expiresAtUtc'];
    final refreshExpiry = value['refreshTokenExpiresAtUtc'];
    final expiresAt = expiry is String ? parseApiUtcTimestamp(expiry) : null;
    final refreshExpiresAt = refreshExpiry is String
        ? parseApiUtcTimestamp(refreshExpiry)
        : null;
    // When CORS/proxies omit the HTTP `Date` header, a device whose local clock
    // is ahead of UTC by a few hours must not lock out a freshly issued token
    // from `/login` or `/refresh` (still require refreshExpiresAt > expiresAt
    // and reject grossly stale tokens > 24h behind local clock).
    final effectiveNow = hasServerDate
        ? nowUtc
        : nowUtc.subtract(const Duration(hours: 24));
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty ||
        value['tokenType'] != 'Bearer' ||
        expiresAt == null ||
        !expiresAt.isAfter(effectiveNow) ||
        refreshExpiresAt == null ||
        !refreshExpiresAt.isAfter(effectiveNow) ||
        !refreshExpiresAt.isAfter(expiresAt)) {
      throw _invalidSession;
    }
    return _Session(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: expiresAt,
      user: AuthUser.fromJson(value['user']),
    );
  }

  _Session withUser(AuthUser current) => _Session(
    accessToken: accessToken,
    refreshToken: refreshToken,
    expiresAt: expiresAt,
    user: current,
  );
}

const _invalidSession = ApiException(
  'Phiên đăng nhập từ máy chủ không hợp lệ.',
  statusCode: 401,
);
const _changedSession = ApiException(
  'Phiên đăng nhập đã thay đổi.',
  statusCode: 401,
);

class AuthController extends ChangeNotifier {
  AuthController({
    required this._api,
    required this._storage,
    GoogleIdTokenProvider? googleProvider,
    String? googleAuthOrigin,
    this.ownsApi = false,
  }) : _googleProvider = googleProvider ?? PlatformGoogleIdTokenProvider(),
       _googleAuthOrigin =
           (googleAuthOrigin ??
                   const String.fromEnvironment('GOOGLE_AUTH_ORIGIN'))
               .trim();

  final ApiClient _api;
  final RefreshTokenStore _storage;
  final GoogleIdTokenProvider _googleProvider;
  final String _googleAuthOrigin;
  final bool ownsApi;
  SessionStatus _status = SessionStatus.loading;
  _Session? _session;
  String? _savedRefreshToken;
  int _generation = 0;
  int _tokenVersion = 0;
  int? _refreshGeneration;
  Future<String>? _refreshFlight;
  Future<void>? _restoreFlight;
  Future<void>? _profileHydrateFlight;
  int? _profileHydratedForUserId;
  Future<void> _persistence = Future<void>.value();
  bool _disposed = false;
  bool _hasOfflineRestorePending = false;
  String? _pendingSignInNotice;
  final List<Future<void> Function()> _beforeSignOutHooks = [];

  ApiClient get api => _api;
  SessionStatus get status => _status;
  AuthUser? get user => _session?.user;
  int get tokenVersion => _tokenVersion;
  bool get hasOfflineRestorePending =>
      _hasOfflineRestorePending && _savedRefreshToken != null;
  String? get pendingSignInNotice => _pendingSignInNotice;

  String? consumePendingSignInNotice() {
    final msg = _pendingSignInNotice;
    _pendingSignInNotice = null;
    return msg;
  }

  void addBeforeSignOutHook(Future<void> Function() hook) {
    if (!_beforeSignOutHooks.contains(hook)) _beforeSignOutHooks.add(hook);
  }

  void removeBeforeSignOutHook(Future<void> Function() hook) {
    _beforeSignOutHooks.remove(hook);
  }

  Map<String, String> _googleOriginHeaders([String? cookie]) {
    final origin = _googleAuthOrigin.isNotEmpty
        ? _googleAuthOrigin
        : _api.origin;
    return {
      if (!kIsWeb && origin.isNotEmpty) 'Origin': origin,
      if (!kIsWeb && cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
    };
  }

  void _publish(SessionStatus next) {
    if (_disposed) return;
    _status = next;
    notifyListeners();
  }

  Future<void> _persist(String? token, int version) {
    final operation = _persistence.catchError((Object _) {}).then((_) async {
      if (version != _generation) return;
      try {
        if (token == null) {
          await _storage.clear();
        } else {
          await _storage.write(token);
        }
      } catch (_) {
        throw const ApiException(
          'Không truy cập được bộ nhớ an toàn trên thiết bị. Vui lòng thử lại.',
        );
      }
    });
    _persistence = operation;
    return operation;
  }

  Future<void> _clear() async {
    final previousUserId = _session?.user.id;
    final version = ++_generation;
    _session = null;
    _savedRefreshToken = null;
    _restoreFlight = null;
    _profileHydrateFlight = null;
    _profileHydratedForUserId = null;
    OfflineCacheStore.instance.wipeUser(previousUserId);
    OfflineCacheStore.instance.wipeAll();
    try {
      await _persist(null, version);
    } finally {
      _publish(SessionStatus.anonymous);
    }
  }

  Future<void> _revoke(String token) async {
    try {
      await _api.request(
        '/api/v1/auth/logout',
        method: 'POST',
        body: {'refreshToken': token},
      );
    } catch (_) {
      // Local logout still completes if the server is unreachable.
    }
  }

  Future<String> _adopt(_Session next, int version) async {
    if (version != _generation || _disposed) {
      unawaited(_revoke(next.refreshToken));
      throw _changedSession;
    }
    try {
      await _persist(next.refreshToken, version);
    } catch (_) {
      if (version == _generation) {
        await _clear().catchError((Object _) {});
      }
      unawaited(_revoke(next.refreshToken));
      throw const ApiException(
        'Không lưu được phiên đăng nhập an toàn trên thiết bị. Vui lòng thử lại.',
      );
    }
    if (version != _generation || _disposed) {
      unawaited(_revoke(next.refreshToken));
      throw _changedSession;
    }
    _session = next;
    _savedRefreshToken = next.refreshToken;
    _hasOfflineRestorePending = false;
    _tokenVersion++;
    unawaited(OfflineCacheStore.instance.hydrateUser(next.user.id));
    _publish(SessionStatus.authenticated);
    return next.accessToken;
  }

  Future<String> _refresh() {
    final version = _generation;
    if (_refreshGeneration == version && _refreshFlight != null) {
      return _refreshFlight!;
    }
    final token = _session?.refreshToken ?? _savedRefreshToken;
    if (token == null) {
      return Future.error(
        const ApiException('Vui lòng đăng nhập để tiếp tục.', statusCode: 401),
      );
    }
    _refreshGeneration = version;
    final operation = _rotate(token, version).whenComplete(() {
      if (_refreshGeneration == version) _refreshFlight = null;
    });
    _refreshFlight = operation;
    return operation;
  }

  /// Fetches `/api/v1/users/me/profile` once per authenticated user (best-effort)
  /// to hydrate fields not present on `/api/v1/auth/me` (such as `departmentId`,
  /// `majorId`, `phone`, `title`, `studentCode`, `employeeCode`).
  Future<void> hydrateProfileIfNeeded({bool force = false}) {
    final current = _session;
    if (current == null || _disposed) return Future<void>.value();
    final uid = current.user.id;
    if (!force && _profileHydratedForUserId == uid) {
      return Future<void>.value();
    }
    if (!force && _profileHydrateFlight != null) {
      return _profileHydrateFlight!;
    }
    final version = _generation;
    final op = () async {
      try {
        final profile = await request('/api/v1/users/me/profile');
        if (version != _generation || _disposed || _session == null) return;
        if (profile is Map<String, dynamic>) {
          _session = _session!.withUser(_session!.user.mergeProfile(profile));
          _profileHydratedForUserId = uid;
          notifyListeners();
        }
      } catch (_) {
        // Best-effort hydration: keep `/auth/me` user cleanly when endpoint
        // is unavailable (older BE or unit tests).
        if (version == _generation) _profileHydratedForUserId = uid;
      } finally {
        if (version == _generation) _profileHydrateFlight = null;
      }
    }();
    _profileHydrateFlight = op;
    return op;
  }

  /// Applies an already-fetched `/api/v1/users/me/profile` payload to the active user.
  void mergeUserProfile(Map<String, dynamic> profile) {
    final current = _session;
    if (current == null || _disposed) return;
    _session = current.withUser(current.user.mergeProfile(profile));
    _profileHydratedForUserId = current.user.id;
    notifyListeners();
  }

  Future<String> _rotate(String token, int version) async {
    try {
      final value = await _api.request(
        '/api/v1/auth/refresh',
        method: 'POST',
        body: {'refreshToken': token},
      );
      final accessToken = await _adopt(
        _Session.fromJson(
          value,
          _api.serverNowUtc(),
          hasServerDate: _api.hasServerDate,
        ),
        version,
      );
      if (version == _generation && !_disposed) {
        unawaited(hydrateProfileIfNeeded());
      }
      return accessToken;
    } on ApiException catch (error) {
      if (version == _generation && [401, 403].contains(error.statusCode)) {
        await _clear();
      }
      rethrow;
    }
  }

  /// Returns a valid bearer token for foreground SignalR / streaming calls.
  Future<String> validAccessToken() async {
    final current = _session;
    if (current == null) {
      throw const ApiException(
        'Vui lòng đăng nhập để tiếp tục.',
        statusCode: 401,
      );
    }
    if (_api.hasServerDate &&
        !current.expiresAt.isAfter(
          _api.serverNowUtc().add(const Duration(seconds: 20)),
        )) {
      return _refresh();
    }
    return current.accessToken;
  }

  /// Forces a single-flight token rotation when a downstream channel receives 401.
  Future<String> forceRefreshAccessToken() async {
    if (_session == null && _savedRefreshToken == null) {
      throw const ApiException(
        'Vui lòng đăng nhập để tiếp tục.',
        statusCode: 401,
      );
    }
    return _refresh();
  }

  Future<void> restore() {
    if (_status == SessionStatus.authenticated) return Future<void>.value();
    return _restoreFlight ??= _restore().whenComplete(() {
      if (_status != SessionStatus.authenticated) {
        _restoreFlight = null;
      }
    });
  }

  Future<void> _restore() async {
    final version = _generation;
    try {
      final token = await _storage.read();
      if (version != _generation || _disposed) return;
      _savedRefreshToken = token;
      if (token == null) {
        _hasOfflineRestorePending = false;
        _publish(SessionStatus.anonymous);
      } else {
        await _refresh();
      }
    } on ApiException catch (error) {
      // Invalid refresh tokens are cleared; transient network failures retain storage.
      if (version == _generation) {
        _hasOfflineRestorePending =
            error.isNetworkError && _savedRefreshToken != null;
        _publish(SessionStatus.anonymous);
      }
    } catch (_) {
      if (version == _generation) {
        _hasOfflineRestorePending = _savedRefreshToken != null;
        _publish(SessionStatus.anonymous);
      }
    }
  }

  /// Refreshes `/api/v1/auth/me` and `/api/v1/users/me/profile` for the active
  /// session without rotating tokens.
  Future<void> refreshCurrentUser() async {
    final version = _generation;
    final current = _session;
    if (current == null || _disposed) return;
    final raw = await request('/api/v1/auth/me');
    if (version != _generation || _disposed || _session == null) return;
    var updated = AuthUser.fromJson(raw);
    try {
      final profile = await request('/api/v1/users/me/profile');
      if (profile is Map<String, dynamic>) {
        updated = updated.mergeProfile(profile);
      }
    } catch (_) {}
    if (version != _generation || _disposed || _session == null) return;
    _session = _session!.withUser(updated);
    notifyListeners();
  }

  /// Clears local credentials cleanly after a successful password change,
  /// since the backend revokes all active JWT and refresh sessions.
  Future<void> completePasswordChangeLogout([
    String notice =
        'Đổi mật khẩu thành công. Vui lòng đăng nhập lại bằng mật khẩu mới.',
  ]) async {
    _pendingSignInNotice = notice;
    for (final hook in List<Future<void> Function()>.of(_beforeSignOutHooks)) {
      try {
        await hook();
      } catch (_) {}
    }
    await _clear();
  }

  Future<void> signIn(String email, String password) async {
    if (email.trim().isEmpty || password.isEmpty) {
      throw const ApiException('Vui lòng nhập email và mật khẩu.');
    }
    final version = ++_generation;
    _session = null;
    _savedRefreshToken = null;
    _publish(SessionStatus.anonymous);
    await _persist(null, version);
    final value = await _api.request(
      '/api/v1/auth/login',
      method: 'POST',
      body: {'email': email.trim(), 'password': password},
    );
    await _completeLogin(value, version);
  }

  Future<void> signInWithGoogle() async {
    final version = ++_generation;
    _session = null;
    _savedRefreshToken = null;
    _publish(SessionStatus.anonymous);
    await _persist(null, version);
    try {
      final challengeResponse = await _api.requestRaw(
        '/api/v1/auth/google/challenge',
        method: 'POST',
        headers: _googleOriginHeaders(),
        body: {'purpose': 'LOGIN'},
      );
      if (version != _generation || _disposed) throw _changedSession;
      final challenge = GoogleChallengeData.fromResponse(challengeResponse);
      final idToken = await _googleProvider.obtainIdToken(
        clientId: challenge.clientId,
        nonce: challenge.nonce,
      );
      if (version != _generation || _disposed) throw _changedSession;
      if (!challenge.expiresAtUtc.isAfter(_api.serverNowUtc())) {
        throw const ApiException(
          'Phiên đăng nhập Google đã hết hạn. Vui lòng thử lại.',
          statusCode: 401,
          errorCode: 'GOOGLE_CHALLENGE_EXPIRED',
        );
      }
      final loginResponse = await _api.request(
        '/api/v1/auth/google/login',
        method: 'POST',
        headers: _googleOriginHeaders(challenge.bindingCookie),
        body: {'challengeId': challenge.challengeId, 'idToken': idToken},
      );
      await _completeLogin(loginResponse, version);
    } catch (error) {
      throw ApiException(
        googleAuthErrorMessage(error),
        statusCode: error is ApiException ? error.statusCode : 0,
        errorCode: error is ApiException ? error.errorCode : null,
      );
    }
  }

  Future<void> linkGoogleAccount(String currentPassword) async {
    if (currentPassword.isEmpty) {
      throw const ApiException('Nhập mật khẩu hiện tại để liên kết Google.');
    }
    final version = _generation;
    Future<ApiResponseData> requestChallenge(String bearer) {
      return _api.requestRaw(
        '/api/v1/auth/google/challenge',
        method: 'POST',
        headers: {'Authorization': 'Bearer $bearer', ..._googleOriginHeaders()},
        body: {'purpose': 'LINK'},
      );
    }

    try {
      var token = await validAccessToken();
      if (version != _generation || _disposed) throw _changedSession;
      ApiResponseData challengeResponse;
      try {
        challengeResponse = await requestChallenge(token);
      } on ApiException catch (error) {
        if (error.statusCode != 401 || version != _generation) rethrow;
        token = await _refresh();
        if (version != _generation || _disposed) throw _changedSession;
        challengeResponse = await requestChallenge(token);
      }
      if (version != _generation || _disposed) throw _changedSession;
      final challenge = GoogleChallengeData.fromResponse(challengeResponse);
      final idToken = await _googleProvider.obtainIdToken(
        clientId: challenge.clientId,
        nonce: challenge.nonce,
      );
      if (version != _generation || _disposed) throw _changedSession;
      if (!challenge.expiresAtUtc.isAfter(_api.serverNowUtc())) {
        throw const ApiException(
          'Phiên liên kết Google đã hết hạn. Vui lòng thử lại.',
          statusCode: 401,
          errorCode: 'GOOGLE_CHALLENGE_EXPIRED',
        );
      }
      final linkToken = await validAccessToken();
      if (version != _generation || _disposed) throw _changedSession;
      await _api.request(
        '/api/v1/auth/google/link',
        method: 'POST',
        headers: {
          'Authorization': 'Bearer $linkToken',
          ..._googleOriginHeaders(challenge.bindingCookie),
        },
        body: {
          'challengeId': challenge.challengeId,
          'idToken': idToken,
          'currentPassword': currentPassword,
        },
      );
    } catch (error) {
      throw ApiException(
        googleAuthErrorMessage(error, isLinking: true),
        statusCode: error is ApiException ? error.statusCode : 0,
        errorCode: error is ApiException ? error.errorCode : null,
      );
    }
  }

  Future<void> unlinkGoogleAccount(String currentPassword) async {
    if (currentPassword.isEmpty) {
      throw const ApiException('Nhập mật khẩu hiện tại để hủy liên kết.');
    }
    final version = _generation;
    try {
      final token = await validAccessToken();
      if (version != _generation || _disposed) throw _changedSession;
      await _api.request(
        '/api/v1/auth/google/unlink',
        method: 'POST',
        headers: {'Authorization': 'Bearer $token', ..._googleOriginHeaders()},
        body: {'currentPassword': currentPassword},
      );
    } catch (error) {
      throw ApiException(
        googleAuthErrorMessage(error, isUnlinking: true),
        statusCode: error is ApiException ? error.statusCode : 0,
        errorCode: error is ApiException ? error.errorCode : null,
      );
    }
  }

  Future<void> _completeLogin(Object? value, int version) async {
    var adoptAttempted = false;
    try {
      final next = _Session.fromJson(
        value,
        _api.serverNowUtc(),
        hasServerDate: _api.hasServerDate,
      );
      final current = await _api.request(
        '/api/v1/auth/me',
        headers: {'Authorization': 'Bearer ${next.accessToken}'},
      );
      adoptAttempted = true;
      await _adopt(next.withUser(AuthUser.fromJson(current)), version);
      if (version == _generation && !_disposed) {
        unawaited(hydrateProfileIfNeeded());
      }
    } catch (_) {
      if (!adoptAttempted &&
          value is Map<String, dynamic> &&
          value['refreshToken'] is String) {
        unawaited(_revoke(value['refreshToken'] as String));
      }
      rethrow;
    }
  }

  Future<void> signOut() async {
    // Run pre-logout hooks (such as push device-token revocation) while the bearer token is still valid.
    for (final hook in List<Future<void> Function()>.of(_beforeSignOutHooks)) {
      try {
        await hook();
      } catch (_) {
        // Best-effort hook must never prevent local sign-out.
      }
    }
    // Capture refresh token AFTER pre-logout hooks so any token rotated during a hook is revoked.
    final token = _session?.refreshToken ?? _savedRefreshToken;
    try {
      await _clear();
    } finally {
      if (_googleProvider case final GoogleSessionCleaner cleaner) {
        unawaited(cleaner.signOut());
      }
      if (token != null) await _revoke(token);
    }
  }

  Future<Map<String, dynamic>> getJson(String path) async {
    final value = await request(path);
    if (value is! Map<String, dynamic>) {
      throw const ApiException('Phản hồi từ máy chủ không hợp lệ.');
    }
    return value;
  }

  Stream<String> requestNdjsonStream(
    String path, {
    Map<String, String>? fields,
    List<ApiUpload> uploads = const [],
    Duration? requestTimeout,
  }) async* {
    final version = _generation;
    var token = await validAccessToken();
    var retried = false;
    while (true) {
      if (version != _generation || _disposed) throw _changedSession;
      var emittedAny = false;
      try {
        await for (final line in _api.requestNdjsonStream(
          path,
          headers: {'Authorization': 'Bearer $token'},
          fields: fields,
          uploads: uploads,
          requestTimeout: requestTimeout,
        )) {
          if (version != _generation || _disposed) throw _changedSession;
          emittedAny = true;
          yield line;
        }
        return;
      } on ApiException catch (error) {
        if (emittedAny ||
            retried ||
            error.statusCode != 401 ||
            version != _generation) {
          if (retried && version == _generation && error.statusCode == 401) {
            await _clear();
          }
          rethrow;
        }
        retried = true;
        final updated = _session;
        token = updated != null && updated.accessToken != token
            ? updated.accessToken
            : await _refresh();
      }
    }
  }

  Future<Object?> request(
    String path, {
    String method = 'GET',
    Object? body,
    Duration? requestTimeout,
    ApiUpload? upload,
    List<ApiUpload> uploads = const [],
    bool binary = false,
    bool retryOnAuthFailure = true,
  }) async {
    final version = _generation;
    final current = _session;
    if (current == null) {
      throw const ApiException(
        'Vui lòng đăng nhập để tiếp tục.',
        statusCode: 401,
      );
    }
    var token = current.accessToken;
    if (_api.hasServerDate &&
        !current.expiresAt.isAfter(
          _api.serverNowUtc().add(const Duration(seconds: 15)),
        )) {
      token = await _refresh();
    }
    Future<Object?> send(String bearer) async {
      if (version != _generation || _disposed) throw _changedSession;
      final result = await _api.request(
        path,
        method: method,
        body: body,
        requestTimeout: requestTimeout,
        upload: upload,
        uploads: uploads,
        binary: binary,
        headers: {'Authorization': 'Bearer $bearer'},
      );
      if (version != _generation || _disposed) throw _changedSession;
      return result;
    }

    try {
      return await send(token);
    } on ApiException catch (error) {
      if (!retryOnAuthFailure ||
          error.statusCode != 401 ||
          version != _generation) {
        rethrow;
      }
      final updated = _session;
      final replacement = updated != null && updated.accessToken != token
          ? updated.accessToken
          : await _refresh();
      if (version != _generation) throw _changedSession;
      try {
        return await send(replacement);
      } on ApiException catch (retryError) {
        if (version == _generation && retryError.statusCode == 401) {
          await _clear();
        }
        rethrow;
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation += 1;
    if (ownsApi) _api.close();
    super.dispose();
  }
}
