import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/web_app_config.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

typedef _AssignmentsData = ({
  List<Json> gateAssignments,
  List<Json> evaluationAssignments,
});

/// M-14: Read-only Lecturer companion for `GATE_REVIEWER` & `COUNCIL_EVALUATOR` assignments
/// with POL-06 non-blocking defense label, `REVOKED` lock handling, and safe Web Workbench redirect.
class LecturerAssignmentsScreen extends StatefulWidget {
  const LecturerAssignmentsScreen({
    super.key,
    required this.auth,
    this.onChanged,
    this.initialTab = 'gate',
  });

  final AuthController auth;
  final VoidCallback? onChanged;
  final String initialTab;

  @override
  State<LecturerAssignmentsScreen> createState() =>
      _LecturerAssignmentsScreenState();
}

class _LecturerAssignmentsScreenState extends State<LecturerAssignmentsScreen> {
  late String _tab = widget.initialTab;

  Future<_AssignmentsData> _load() async {
    Future<Object?> loadSafe(String path) async {
      try {
        return await widget.auth.request(path);
      } on ApiException catch (e) {
        if (e.statusCode == 404 || e.statusCode == 403) return null;
        rethrow;
      }
    }

    final results = await Future.wait<Object?>([
      loadSafe('/api/v1/reviewers/me/gate-assignments?page=1&pageSize=50'),
      loadSafe('/api/v1/evaluation-assignments/my?page=1&pageSize=50'),
    ]);
    List<Json> extract(Object? raw) {
      if (raw is Json && raw['items'] is List) return recordsOf(raw['items']);
      if (raw is List) return recordsOf(raw);
      return const <Json>[];
    }

    return (
      gateAssignments: extract(results[0]),
      evaluationAssignments: extract(results[1]),
    );
  }

  Future<void> _openWebWorkbench(String path) async {
    final uri = resolveWebAppUri(path);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Phân công phản biện & hội đồng')),
    body: RemotePage<_AssignmentsData>(
      title: 'Phân công đánh giá',
      showHeading: false,
      load: _load,
      leading: [
        HorizontalChoices(
          children: [
            ChoiceChip(
              key: const Key('assignments-tab-gate'),
              label: const Text('Cổng Gate'),
              selected: _tab == 'gate',
              onSelected: (_) => setState(() => _tab = 'gate'),
            ),
            ChoiceChip(
              key: const Key('assignments-tab-eval'),
              label: const Text('Hội đồng & PB'),
              selected: _tab == 'eval',
              onSelected: (_) => setState(() => _tab = 'eval'),
            ),
          ],
        ),
        const SizedBox(height: 14),
      ],
      content: (context, data, refresh) {
        final rows = _tab == 'gate'
            ? data.gateAssignments
            : data.evaluationAssignments;

        return [
          const AttentionBanner(
            title: 'Chế độ theo dõi nhanh trên di động',
            message: 'Việc chấm Rubric chi tiết, ra quyết định thẩm định Gate và ký bảng điểm Hội đồng được tối ưu trên Workbench AI-PMS web.',
            icon: Icons.desktop_windows_outlined,
          ),
          const SizedBox(height: 14),
          if (rows.isEmpty)
            Surface(
              child: Text(
                _tab == 'gate'
                    ? 'Bạn chưa có phân công thẩm định cổng Gate nào.'
                    : 'Bạn chưa có phân công chấm phản biện hoặc hội đồng bảo vệ nào.',
              ),
            )
          else
            for (final row in rows)
              Builder(
                builder: (context) {
                  final status = textOf(
                    row,
                    'status',
                    'ASSIGNED',
                  ).toUpperCase();
                  final revoked = status == 'REVOKED';
                  final stage = textOf(
                    row,
                    'stage',
                    textOf(
                      row,
                      'evaluationType',
                      textOf(row, 'assignmentType', ''),
                    ),
                  ).toUpperCase();
                  final isDefense =
                      stage.contains('DEFENSE') || row['isNonBlocking'] == true;
                  final webPath = _tab == 'gate'
                      ? '/review/gate-assignments'
                      : '/evaluator/workspace';

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Surface(
                      accentColor: revoked
                          ? AppColors.danger
                          : AppColors.primary,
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
                              if (textOf(row, 'gateCode', '').isNotEmpty)
                                StatusBadge(
                                  textOf(row, 'gateCode'),
                                  tone: StatusTone.primary,
                                ),
                              if (isDefense)
                                const StatusBadge(
                                  'POL-06 · Hội đồng bảo vệ',
                                  tone: StatusTone.info,
                                ),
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
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            [
                              if (stage.isNotEmpty) 'Giai đoạn: $stage',
                              if (textOf(row, 'role', '').isNotEmpty)
                                'Vai trò: ${textOf(row, 'role')}',
                              if (textOf(row, 'majorName', '').isNotEmpty)
                                'Chuyên ngành: ${textOf(row, 'majorName')}',
                              if (row['dueAt'] != null ||
                                  row['scheduledAt'] != null)
                                'Thời hạn / Lịch: ${displayDate(row['dueAt'] ?? row['scheduledAt'])}',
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
                                    'Phân công đã bị thu hồi và khóa quyền truy cập.',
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
                              onPressed: () => _openWebWorkbench(webPath),
                              icon: const Icon(Icons.open_in_new, size: 17),
                              label: const Text('Mở Workbench trên Web'),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
        ];
      },
    ),
  );
}
