/// Build-time environment configuration helpers for Web companion links & app version.
const String appVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '1.3.0',
);

const String webAppBaseUrl = String.fromEnvironment(
  'WEB_APP_URL',
  defaultValue: 'https://aipims.khaidz.com',
);

/// Optional GitHub Releases `/latest` API endpoint used for direct-APK update checks.
/// Blank by default so unit/widget tests never trigger live external network calls.
const String apkReleasesApiUrl = String.fromEnvironment(
  'APK_RELEASES_API_URL',
  defaultValue: '',
);

/// Compile-time gate for `/api/v1/campus-map/*` entry points.
/// Enabled by default now that backend 3D campus map APIs are live.
const bool enableCampusMap = bool.fromEnvironment(
  'ENABLE_CAMPUS_MAP',
  defaultValue: true,
);

/// Resolves a relative path safely onto [webAppBaseUrl], blocking untrusted schemes/hosts.
Uri? resolveWebAppUri([String relativePath = '/']) {
  final base = Uri.tryParse(webAppBaseUrl.trim());
  if (base == null ||
      !['http', 'https'].contains(base.scheme) ||
      base.host.isEmpty ||
      base.userInfo.isNotEmpty) {
    return null;
  }
  final cleanPath = relativePath.trim().isEmpty ? '/' : relativePath.trim();
  if (!cleanPath.startsWith('/') ||
      cleanPath.contains('\\') ||
      cleanPath.contains('..')) {
    return null;
  }
  final resolved = base.resolve(cleanPath);
  if (resolved.origin != base.origin) return null;
  return resolved;
}
