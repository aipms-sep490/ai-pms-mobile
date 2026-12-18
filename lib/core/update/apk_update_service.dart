import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../http_client_factory.dart';
import '../web_app_config.dart';

/// Immutable description of a newer signed Android APK release published on GitHub.
class ApkReleaseInfo {
  const ApkReleaseInfo({
    required this.tagName,
    required this.versionName,
    required this.downloadUri,
    required this.releasePageUri,
    this.assetName,
    this.notes,
  });

  final String tagName;
  final String versionName;
  final Uri downloadUri;
  final Uri releasePageUri;
  final String? assetName;
  final String? notes;
}

enum ApkUpdateCheckStatus {
  idle,
  checking,
  updateAvailable,
  upToDate,
  unavailable,
}

/// Compares two semantic version strings (`v1.2.1+13` vs `1.2.0`).
/// Returns `> 0` if [a] is newer than [b], `0` if equal, `< 0` if older.
int compareSemanticVersions(String a, String b) {
  List<int> parse(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) {
      s = s.substring(1);
    }
    final cut = s.indexOf(RegExp(r'[+\-]'));
    if (cut >= 0) s = s.substring(0, cut);
    final parts = s.split('.');
    return [
      for (var i = 0; i < 3; i++)
        i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
    ];
  }

  final pa = parse(a);
  final pb = parse(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  return 0;
}

/// Validates that an update download / release URI points strictly to a trusted HTTPS GitHub host.
Uri? parseTrustedApkReleaseUri(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  final host = uri.host.toLowerCase();
  const trustedHosts = {
    'github.com',
    'api.github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
  };
  if (!trustedHosts.contains(host)) return null;
  return uri;
}

/// Lightweight, zero-dependency in-app APK release checker designed for direct APK distribution.
/// Never blocks startup, never throws into UI trees, and validates HTTPS trusted hosts strictly.
class ApkUpdateService extends ChangeNotifier {
  ApkUpdateService({
    this.client,
    String? releasesApiUrl,
    String? currentVersion,
    this.supportedAbisProvider,
  }) : _releasesApiUrl = releasesApiUrl ?? apkReleasesApiUrl,
       _currentVersion = currentVersion ?? appVersion;

  static final ApkUpdateService instance = ApkUpdateService();

  static const _requestTimeout = Duration(seconds: 6);
  static const _abiChannel = MethodChannel('vn.edu.aipms/native_notifications');

  final http.Client? client;
  final String _releasesApiUrl;
  final String _currentVersion;
  final Future<List<String>> Function()? supportedAbisProvider;

  ApkUpdateCheckStatus _status = ApkUpdateCheckStatus.idle;
  ApkReleaseInfo? _availableRelease;
  bool _bannerDismissed = false;
  bool _checkedOnce = false;
  Future<ApkReleaseInfo?>? _inFlight;

  ApkUpdateCheckStatus get status => _status;
  ApkReleaseInfo? get availableRelease => _availableRelease;
  bool get hasUpdate =>
      _status == ApkUpdateCheckStatus.updateAvailable &&
      _availableRelease != null;
  bool get shouldShowBanner => hasUpdate && !_bannerDismissed;
  String get currentVersion => _currentVersion;

  void dismissBanner() {
    if (_bannerDismissed) return;
    _bannerDismissed = true;
    notifyListeners();
  }

  /// Runs a silent single-flight check once per app session (no-op on Web or when URL is blank).
  Future<ApkReleaseInfo?> checkSilently() async {
    if (kIsWeb || _checkedOnce || _releasesApiUrl.trim().isEmpty) {
      return _availableRelease;
    }
    return checkForUpdate(force: false);
  }

  /// Checks GitHub Releases `/latest` for a newer signed APK version.
  Future<ApkReleaseInfo?> checkForUpdate({bool force = true}) {
    if (!force && _checkedOnce) return Future.value(_availableRelease);
    if (_inFlight != null) return _inFlight!;

    final endpoint = parseTrustedApkReleaseUri(_releasesApiUrl);
    if (endpoint == null) {
      _status = ApkUpdateCheckStatus.unavailable;
      notifyListeners();
      return Future.value(null);
    }

    final future = _runCheck(endpoint).whenComplete(() {
      _inFlight = null;
    });
    _inFlight = future;
    return future;
  }

  Future<ApkReleaseInfo?> _runCheck(Uri endpoint) async {
    _status = ApkUpdateCheckStatus.checking;
    notifyListeners();

    final ownedClient = client == null;
    final httpClient = client ?? createPlatformHttpClient();
    try {
      final response = await httpClient
          .get(
            endpoint,
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'AI-PMS-Mobile',
            },
          )
          .timeout(_requestTimeout);
      if (response.statusCode != 200) {
        _status = ApkUpdateCheckStatus.unavailable;
        notifyListeners();
        return null;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        _status = ApkUpdateCheckStatus.unavailable;
        notifyListeners();
        return null;
      }
      if (decoded['draft'] == true || decoded['prerelease'] == true) {
        _checkedOnce = true;
        _availableRelease = null;
        _status = ApkUpdateCheckStatus.upToDate;
        notifyListeners();
        return null;
      }

      final tagName = '${decoded['tag_name'] ?? ''}'.trim();
      final htmlUri = parseTrustedApkReleaseUri(decoded['html_url'] as String?);
      if (tagName.isEmpty || htmlUri == null) {
        _status = ApkUpdateCheckStatus.unavailable;
        notifyListeners();
        return null;
      }

      _checkedOnce = true;
      if (compareSemanticVersions(tagName, _currentVersion) <= 0) {
        _availableRelease = null;
        _status = ApkUpdateCheckStatus.upToDate;
        notifyListeners();
        return null;
      }

      final supportedAbis = await _resolveSupportedAbis();
      final picked = _pickPreferredApkAsset(
        decoded['assets'],
        supportedAbis: supportedAbis,
      );
      final info = ApkReleaseInfo(
        tagName: tagName,
        versionName: tagName.startsWith('v') || tagName.startsWith('V')
            ? tagName.substring(1)
            : tagName,
        downloadUri: picked?.$2 ?? htmlUri,
        releasePageUri: htmlUri,
        assetName: picked?.$1,
        notes: decoded['body'] is String ? decoded['body'] as String : null,
      );
      _availableRelease = info;
      _bannerDismissed = false;
      _status = ApkUpdateCheckStatus.updateAvailable;
      notifyListeners();
      return info;
    } catch (_) {
      _status = ApkUpdateCheckStatus.unavailable;
      notifyListeners();
      return null;
    } finally {
      if (ownedClient) httpClient.close();
    }
  }

  Future<List<String>> _resolveSupportedAbis() async {
    if (supportedAbisProvider != null) {
      try {
        final abis = await supportedAbisProvider!();
        if (abis.isNotEmpty) {
          return abis.map((e) => e.trim().toLowerCase()).toList();
        }
      } catch (_) {}
    }
    if (client == null &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      try {
        final raw = await _abiChannel
            .invokeListMethod<String>('getSupportedAbis')
            .timeout(const Duration(milliseconds: 500));
        if (raw != null && raw.isNotEmpty) {
          return raw.map((e) => e.trim().toLowerCase()).toList();
        }
      } catch (_) {}
    }
    return const <String>['arm64-v8a'];
  }

  (String, Uri)? _pickPreferredApkAsset(
    Object? rawAssets, {
    List<String> supportedAbis = const <String>['arm64-v8a'],
  }) {
    if (rawAssets is! List) return null;
    final candidates = <(String, Uri)>[];
    (String, Uri)? universal;
    (String, Uri)? anyApk;
    for (final item in rawAssets) {
      if (item is! Map) continue;
      final name = '${item['name'] ?? ''}'.trim();
      if (!name.toLowerCase().endsWith('.apk')) continue;
      final uri = parseTrustedApkReleaseUri(
        item['browser_download_url'] as String?,
      );
      if (uri == null) continue;
      candidates.add((name, uri));
      final lower = name.toLowerCase();
      if (lower.contains('universal')) {
        universal ??= (name, uri);
      }
      anyApk ??= (name, uri);
    }
    // Match device ABIs in priority order reported by Android Build.SUPPORTED_ABIS.
    for (final abi in supportedAbis) {
      if (abi.isEmpty) continue;
      for (final candidate in candidates) {
        if (candidate.$1.toLowerCase().contains(abi)) {
          return candidate;
        }
      }
    }
    return universal ?? anyApk;
  }

  @visibleForTesting
  void resetForTest() {
    _status = ApkUpdateCheckStatus.idle;
    _availableRelease = null;
    _bannerDismissed = false;
    _checkedOnce = false;
    _inFlight = null;
  }
}
