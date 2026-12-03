import 'package:material_ui/material_ui.dart';

import '../../ui/app_theme.dart';
import '../../ui/impact_diff_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'anchored_comments_sheet.dart';

typedef _GateDetailData = ({Json checklist, List<Json> comments});

/// Detailed Review Gate screen showing checklist requirements, blockers, and anchored comments.
class GateDetailScreen extends StatefulWidget {
  const GateDetailScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.gateCode,
    this.gateTitle,
    this.initialGate,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final String gateCode;
  final String? gateTitle;
  final Json? initialGate;
  final VoidCallback? onChanged;

  @override
  State<GateDetailScreen> createState() => _GateDetailScreenState();
}

class _GateDetailScreenState extends State<GateDetailScreen> {
  int _revision = 0;

  Future<_GateDetailData> _load() async {
    final results = await Future.wait<Object?>([
      widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/review-gates/${widget.gateCode}/checklist',
      ),
      widget.auth
          .request(
            '/api/v1/projects/${widget.projectId}/hub/gates/${widget.gateCode}/anchored-comments',
          )
          .catchError((_) => const <dynamic>[]),
    ]);
    final checklist = objectOf(results[0]);
    final rawComments = results[1];
    final comments = rawComments is List
        ? recordsOf(rawComments)
        : rawComments is Json && rawComments['items'] is List
        ? recordsOf(rawComments['items'])
        : const <Json>[];
    return (checklist: checklist, comments: comments);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.gateTitle ?? 'Cổng kiểm duyệt ${widget.gateCode}'),
    ),
    body: RemotePage<_GateDetailData>(
      title: 'Cổng ${widget.gateCode}',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, data, refresh) {
        final checklist = data.checklist;
        final gateStatus = textOf(
          checklist,
          'status',
          textOf(widget.initialGate ?? const {}, 'status', 'OPEN'),
        );
        final items = checklist['items'] is List
            ? recordsOf(checklist['items'])
            : checklist['requirements'] is List
            ? recordsOf(checklist['requirements'])
            : const <Json>[];
        final rawBlockers =
            checklist['blockingReasons'] ??
            checklist['blockers'] ??
            widget.initialGate?['blockingReasons'];
        final blockers = rawBlockers is List
            ? rawBlockers
                  .map(
                    (b) => b is String
                        ? b
                        : b is Json
                        ? textOf(b, 'message', textOf(b, 'code', ''))
                        : '',
                  )
                  .where((s) => s.isNotEmpty)
                  .toList()
            : const <String>[];
        final unresolvedCritical = data.comments
            .where(
              (c) =>
                  textOf(c, 'severity', '').toUpperCase() == 'CRITICAL' &&
                  c['resolvedAt'] == null,
            )
            .length;

        return [
          NavyHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      widget.gateCode,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.amber,
                      ),
                    ),
                    StatusBadge(
                      statusText(gateStatus),
                      tone: StatusBadge.toneForStatus(gateStatus),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  textOf(
                    checklist,
                    'gateName',
                    widget.gateTitle ?? 'Cổng kiểm duyệt ${widget.gateCode}',
                  ),
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onNavy,
                  ),
                ),
                if (checklist['submissionCloseAt'] != null ||
                    widget.initialGate?['submissionCloseAt'] != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Hạn nộp: ${displayDate(checklist['submissionCloseAt'] ?? widget.initialGate?['submissionCloseAt'])}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.onNavyMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (unresolvedCritical > 0) ...[
            ContextualBlockerBanner(
              title: 'Còn $unresolvedCritical nhận xét Nghiêm trọng chưa xử lý',
              message: 'Các nhận xét mức CRITICAL cần được giải quyết trước khi qua cổng kiểm duyệt.',
            ),
            const SizedBox(height: 12),
          ],
          if (blockers.isNotEmpty) ...[
            ContextualBlockerBanner(
              title: 'Điều kiện chưa đạt của cổng ${widget.gateCode}',
              blockers: blockers,
            ),
            const SizedBox(height: 12),
          ],
          FilledButton.icon(
            key: const Key('open-anchored-comments-btn'),
            onPressed: () async {
              final changed = await showAnchoredCommentsSheet(
                context,
                auth: widget.auth,
                projectId: widget.projectId,
                gateCode: widget.gateCode,
              );
              if (changed && mounted) {
                widget.onChanged?.call();
                setState(() => _revision++);
              }
            },
            icon: const Icon(Icons.comment_outlined),
            label: Text('Nhận xét gắn minh chứng (${data.comments.length})'),
          ),
          const SizedBox(height: 20),
          SectionHeader(
            'Danh mục minh chứng yêu cầu',
            trailing: StatusBadge('${items.length} mục'),
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            const Surface(
              child: Text('Chưa có danh mục yêu cầu minh chứng cho cổng này.'),
            )
          else
            for (final req in items)
              RecordTile(
                title: textOf(req, 'title', textOf(req, 'name', 'Minh chứng')),
                icon: req['isCompleted'] == true || req['status'] == 'APPROVED'
                    ? Icons.check_circle_outline
                    : Icons.description_outlined,
                badge:
                    '${req['isRequired'] == true ? 'Bắt buộc · ' : ''}${statusText(req['status'] ?? (req['isCompleted'] == true ? 'APPROVED' : 'PENDING'))}',
                badgeTone: StatusBadge.toneForStatus(
                  (req['status'] as String?) ??
                      (req['isCompleted'] == true ? 'APPROVED' : 'PENDING'),
                ),
                subtitle: [
                  if (textOf(req, 'code', '').isNotEmpty) textOf(req, 'code'),
                  if (textOf(req, 'latestFileName', '').isNotEmpty)
                    'Tệp mới nhất: ${textOf(req, 'latestFileName')}',
                  if (textOf(req, 'description', '').isNotEmpty)
                    textOf(req, 'description'),
                ].join('\n'),
              ),
          const SizedBox(height: 14),
          const AttentionBanner(
            title: 'Tải lên hồ sơ dung lượng lớn',
            message: 'Việc tải lên gói minh chứng dung lượng lớn và nộp lại hồ sơ cổng kiểm duyệt được tối ưu trên AI-PMS web.',
            icon: Icons.cloud_upload_outlined,
          ),
        ];
      },
    ),
  );
}
