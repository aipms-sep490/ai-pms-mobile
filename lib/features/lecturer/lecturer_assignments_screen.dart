import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/web_app_config.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

/// V5.2 Read-only Lecturer companion for Stage Review (`Phản biện Chặng`) assignments.
/// Uses `/api/v1/reviewers/me/gate-assignments` only (V4 evaluator tab decommissioned).
class LecturerAssignmentsScreen extends StatelessWidget {
  const LecturerAssignmentsScreen({
    super.key,
    required this.auth,
    this.onChanged,
  });

  final AuthController auth;
  final VoidCallback? onChanged;

  Future<List<Json>> _load() async {
    try {
      final raw = await auth.request(
        '/api/v1/reviewers/me/gate-assignments?page=1&pageSize=50',
      );
      if (raw is Json && raw['items'] is List) return recordsOf(raw['items']);
      if (raw is List) return recordsOf(raw);
      return const <Json>[];
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 403 || e.statusCode == 410) {
        return const <Json>[];
      }
      rethrow;
    }
  }

  Future<void> _openStageReviewsWeb() async {
    final uri = resolveWebAppUri('/lecturer/stage-reviews');
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Phản biện Chặng')),
    body: RemotePage<List<Json>>(
      title: 'Phản biện Chặng',
      showHeading: false,
      load: _load,
      content: (context, rows, refresh) => [
        const AttentionBanner(
          title: 'Theo dõi phân công Phản biện Chặng',
          message: 'Nhận xét chi tiết theo tiêu chí và quyết định Chặng (Đạt / Cần chỉnh sửa) được tối ưu trên Workbench Web.',
          icon: Icons.desktop_windows_outlined,
        ),
        const SizedBox(height: 14),
        if (rows.isEmpty)
          EmptyStateCard(
            icon: Icons.rate_review_outlined,
            tone: StatusTone.info,
            title: 'Chưa có phân công Phản biện Chặng.',
            subtitle: 'Khi Bộ môn phân công phản biện Chặng 1–3, danh sách nhóm sẽ xuất hiện tại đây.',
            action: OutlinedButton.icon(
              key: const Key('stage-reviews-open-web-empty-btn'),
              onPressed: _openStageReviewsWeb,
              icon: const Icon(Icons.open_in_new, size: 17),
              label: const Text('Mở Phản biện Chặng trên Web'),
            ),
          )
        else
          for (final row in rows)
            Builder(
              builder: (context) {
                final status = textOf(row, 'status', 'ASSIGNED').toUpperCase();
                final revoked = status == 'REVOKED';
                final gateCode = textOf(row, 'gateCode', '');
                final stageLabel = gateCode.isNotEmpty
                    ? gateCode.replaceFirstMapped(
                        RegExp(r'^G(\d+)$', caseSensitive: false),
                        (m) => 'Chặng ${m.group(1)}',
                      )
                    : '';

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Surface(
                    accentColor: revoked ? AppColors.danger : AppColors.primary,
                    borderColor: revoked
                        ? AppColors.dangerBorder
                        : AppColors.border,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (textOf(row, 'projectCode', '').isNotEmpty)
                              Text(
                                textOf(row, 'projectCode'),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            StatusBadge(
                              statusText(status),
                              tone: StatusBadge.toneForStatus(status),
                            ),
                            if (stageLabel.isNotEmpty)
                              StatusBadge(stageLabel, tone: StatusTone.primary),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          textOf(
                            row,
                            'projectName',
                            textOf(
                              row,
                              'projectTitle',
                              textOf(
                                row,
                                'title',
                                'Đồ án #${row['projectId']}',
                              ),
                            ),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          [
                            if (textOf(row, 'majorName', '').isNotEmpty)
                              'Chuyên ngành: ${textOf(row, 'majorName')}',
                            if (row['dueAt'] != null ||
                                row['scheduledAt'] != null)
                              'Lịch / Hạn: ${displayDate(row['dueAt'] ?? row['scheduledAt'])}',
                          ].join('\n'),
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: AppColors.textMuted,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (revoked)
                          const Row(
                            children: [
                              Icon(
                                Icons.lock_outline,
                                size: 16,
                                color: AppColors.danger,
                              ),
                              SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Phân công đã bị thu hồi.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          )
                        else
                          OutlinedButton.icon(
                            key: Key(
                              'stage-review-web-btn-${row['id'] ?? row['projectId']}',
                            ),
                            onPressed: _openStageReviewsWeb,
                            icon: const Icon(Icons.open_in_new, size: 17),
                            label: const Text('Mở Phản biện trên Web'),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
      ],
    ),
  );
}
