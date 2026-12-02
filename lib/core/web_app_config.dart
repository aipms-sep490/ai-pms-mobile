/// Build-time environment configuration helpers for Web companion links & app version.
const String appVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '1.2.0',
);

const String webAppBaseUrl = String.fromEnvironment(
  'WEB_APP_URL',
  defaultValue: 'https://aipims.khaidz.com',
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
