import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/web_app_config.dart';
import '../features/workspace/workspace_models.dart';
import 'app_theme.dart';
import 'keyboard_safe_sheet.dart';
import 'mobile_components.dart';

/// Quick-access modal sheet for the official FPTU academic ecosystem portals:
/// FLM (syllabus & templates), EduNext (final handover upload), and FAP (defense results).
Future<void> showFptuPortalSheet(
  BuildContext context, {
  String? flmUrl,
  String? edunextUrl,
  VoidCallback? onOpenFap,
}) {
  final resolvedFlm = (flmUrl != null && flmUrl.trim().isNotEmpty)
      ? flmUrl.trim()
      : defaultFlmPortalUrl;
  final resolvedEduNext = (edunextUrl != null && edunextUrl.trim().isNotEmpty)
      ? edunextUrl.trim()
      : defaultEduNextPortalUrl;
  const resolvedFap = defaultFapPortalUrl;

  Future<void> launchPortal(BuildContext sheetCtx, String rawUrl) async {
    final uri = externalUri(rawUrl);
    if (uri == null || uri.scheme != 'https') {
      if (sheetCtx.mounted) {
        showAppFeedbackSnackBar(
          sheetCtx,
          'Liên kết cổng không hợp lệ.',
          tone: NoticeTone.problem,
        );
      }
      return;
    }
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && sheetCtx.mounted) {
        showAppFeedbackSnackBar(
          sheetCtx,
          'Không thể mở trình duyệt ngoài trên thiết bị này.',
          tone: NoticeTone.problem,
        );
      }
    } catch (_) {
      if (sheetCtx.mounted) {
        showAppFeedbackSnackBar(
          sheetCtx,
          'Không thể mở trình duyệt ngoài trên thiết bị này.',
          tone: NoticeTone.problem,
        );
      }
    }
  }

  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetCtx) => KeyboardSafeSheet(
      key: const Key('fptu-portal-sheet'),
      title: 'Cổng FPTU',
      subtitle: 'Truy cập nhanh hệ sinh thái học vụ đồ án',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PortalActionTile(
            key: const Key('fptu-portal-flm-tile'),
            icon: Icons.menu_book_outlined,
            tone: StatusTone.primary,
            title: 'FLM · Biểu mẫu & Đề cương',
            subtitle: 'Tải khung đề cương, mẫu báo cáo và tiêu chí chuẩn',
            badge: 'Ngoài ứng dụng ↗',
            onTap: () => launchPortal(sheetCtx, resolvedFlm),
          ),
          const SizedBox(height: 10),
          _PortalActionTile(
            key: const Key('fptu-portal-edunext-tile'),
            icon: Icons.cloud_upload_outlined,
            tone: StatusTone.success,
            title: 'EduNext · Nộp bản cuối',
            subtitle: 'Nộp hồ sơ đã được GVHD xác nhận lên cổng trường',
            badge: 'Ngoài ứng dụng ↗',
            onTap: () => launchPortal(sheetCtx, resolvedEduNext),
          ),
          const SizedBox(height: 10),
          _PortalActionTile(
            key: const Key('fptu-portal-fap-tile'),
            icon: Icons.school_outlined,
            tone: StatusTone.info,
            title: 'FAP · Kết quả bảo vệ',
            subtitle: onOpenFap != null
                ? 'Xem trạng thái đồng bộ kết quả đồ án từ FAP'
                : 'Mở cổng thông tin sinh viên FPT University',
            badge: onOpenFap != null ? 'Trong ứng dụng' : 'Ngoài ứng dụng ↗',
            onTap: () {
              if (onOpenFap != null) {
                Navigator.pop(sheetCtx);
                onOpenFap();
              } else {
                launchPortal(sheetCtx, resolvedFap);
              }
            },
          ),
        ],
      ),
    ),
  );
}

class _PortalActionTile extends StatelessWidget {
  const _PortalActionTile({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.onTap,
  });

  final IconData icon;
  final StatusTone tone;
  final String title;
  final String subtitle;
  final String badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (fg, bg, border) = statusTonePalette(tone);
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AcademicTokens.minTouch),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(icon, size: 20, color: fg),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      StatusBadge(badge, tone: tone),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
