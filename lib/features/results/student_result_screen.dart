import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/web_app_config.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

typedef _ExternalResultData = ({
  String provider,
  String connectionStatus,
  String portalUrl,
  String message,
  bool pendingBackendIntegration,
});

/// V5.2 FAP Waiting Screen (`Vùng chờ kết quả FAP`).
/// Calls `GET /api/v1/projects/$projectId/external-result` exclusively.
/// Gracefully renders the clean waiting state when Backend V5.2 `/external-result`
/// is not yet deployed (`404`/`501`).
class StudentResultScreen extends StatelessWidget {
  const StudentResultScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback? onChanged;

  Future<_ExternalResultData> _load() async {
    try {
      final raw = await auth.getJson(
        '/api/v1/projects/$projectId/external-result',
      );
      final provider = textOf(raw, 'provider', 'FAP');
      final status = textOf(
        raw,
        'connectionStatus',
        'NOT_CONNECTED',
      ).toUpperCase();
      final portalUrl = textOf(raw, 'fapPortalUrl', defaultFapPortalUrl);
      final message = textOf(
        raw,
        'message',
        'Điểm học phần chính thức được công bố trực tiếp trên cổng FAP của Đại học FPT.',
      );
      return (
        provider: provider,
        connectionStatus: status,
        portalUrl: portalUrl,
        message: message,
        pendingBackendIntegration: false,
      );
    } on ApiException catch (e) {
      // TODO(BE-V5.2): Remove 404/501 graceful placeholder once `GET /api/v1/projects/{id}/external-result` is deployed.
      if (e.statusCode == 404 || e.statusCode == 501 || e.statusCode == 410) {
        return const (
          provider: 'FAP',
          connectionStatus: 'NOT_CONNECTED',
          portalUrl: defaultFapPortalUrl,
          message: 'Điểm chính thức được Trường công bố trên cổng FAP. Vùng đồng bộ tự động đang chờ kết nối Backend V5.2.',
          pendingBackendIntegration: true,
        );
      }
      rethrow;
    }
  }

  Future<void> _openFap(BuildContext context, String rawUrl) async {
    final uri = externalUri(rawUrl) ?? externalUri(defaultFapPortalUrl);
    if (uri == null) return;
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không thể mở cổng FAP trên thiết bị này.'),
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không thể mở cổng FAP trên thiết bị này.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kết quả đồ án (FAP)')),
    body: RemotePage<_ExternalResultData>(
      title: 'Kết quả đồ án (FAP)',
      showHeading: false,
      load: _load,
      content: (context, data, refresh) => [
        Surface(
          key: const Key('fap-waiting-card'),
          accentColor: AppColors.info,
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.infoBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.infoBorder),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.school_outlined,
                      size: 24,
                      color: AppColors.info,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Kết quả đồ án (FAP)',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 4),
                        StatusBadge(
                          data.pendingBackendIntegration
                              ? 'Chờ đồng bộ FAP'
                              : data.connectionStatus == 'CONNECTED'
                              ? 'Đã kết nối ${data.provider}'
                              : 'Tra cứu trên ${data.provider}',
                          tone: StatusTone.info,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                data.message,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: AppColors.textSoft,
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                key: const Key('open-fap-portal-btn'),
                onPressed: () => _openFap(context, data.portalUrl),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Mở cổng FAP'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
