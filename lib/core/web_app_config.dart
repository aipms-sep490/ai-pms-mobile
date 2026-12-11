/// Build-time environment configuration helpers for Web companion links & app version.
const String appVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '1.4.1',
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

/// Default FPTU external portal URLs used only as fallback when Backend V5.2
/// `/external-portals` or `/external-result` endpoints are not yet configured.
const String defaultFapPortalUrl = String.fromEnvironment(
  'FAP_PORTAL_URL',
  defaultValue: 'https://fap.fpt.edu.vn',
);

const String defaultEduNextPortalUrl = String.fromEnvironment(
  'EDUNEXT_PORTAL_URL',
  defaultValue: 'https://fu-edunext.fpt.edu.vn',
);

const String defaultFlmPortalUrl = String.fromEnvironment(
  'FLM_PORTAL_URL',
  defaultValue: 'https://flm.fpt.edu.vn',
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
