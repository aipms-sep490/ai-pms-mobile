import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/impact_diff_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'anchored_comments_sheet.dart';

typedef _GateDetailData = ({Json? gate, Json? checklist, List<Json> comments});

/// Detailed Review Gate screen showing evidence requirements (from timeline),
/// optional tailored rubric checklist (gracefully handles 404 when untailored),
/// blockers, and anchored comments.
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

class _GateDetailScreenState extends State<GateDetailScreen>
    with SyncBusMixin<GateDetailScreen> {
  int _revision = 0;

  @override
  Set<SyncTopic> get syncTopics => const {SyncTopic.gates, SyncTopic.project};

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted) setState(() => _revision++);
  }

  Future<_GateDetailData> _load() async {
    Future<Json?> loadChecklist() async {
      try {
        final raw = await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/review-gates/${widget.gateCode}/checklist',
        );
        return raw is Json ? raw : null;
      } on ApiException catch (e) {
        // Untailored gates return 404 on `/checklist` — valid state, use timeline requirements.
        if (e.statusCode == 404) return null;
        rethrow;
      }
    }

    Future<Json?> loadGateFromList() async {
      if (widget.initialGate != null &&
          widget.initialGate!['requirements'] is List) {
        return widget.initialGate;
      }
      try {
        final raw = await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/review-gates',
        );
        final list = raw is Json && raw['gates'] is List
            ? recordsOf(raw['gates'])
            : raw is Json && raw['items'] is List
            ? recordsOf(raw['items'])
            : raw is List
            ? recordsOf(raw)
            : const <Json>[];
        for (final g in list) {
          final code = textOf(
            g,
            'gateCode',
            textOf(g, 'code', ''),
          ).toUpperCase();
          if (code == widget.gateCode.toUpperCase()) return g;
        }
      } catch (_) {}
      return widget.initialGate;
    }

    final results = await Future.wait<Object?>([
      loadGateFromList(),
      loadChecklist(),
      widget.auth
          .request(
            '/api/v1/projects/${widget.projectId}/hub/gates/${widget.gateCode}/anchored-comments',
          )
          .catchError((_) => const <dynamic>[]),
    ]);
    final rawComments = results[2];
    final comments = rawComments is List
        ? recordsOf(rawComments)
        : rawComments is Json && rawComments['items'] is List
        ? recordsOf(rawComments['items'])
        : const <Json>[];
    return (
      gate: results[0] is Json ? results[0] as Json : widget.initialGate,
      checklist: results[1] is Json ? results[1] as Json : null,
      comments: comments,
    );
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
        final gate =
            data.gate ?? widget.initialGate ?? const <String, dynamic>{};
        final checklist = data.checklist ?? const <String, dynamic>{};
        final gateStatus = textOf(
          gate,
          'status',
          textOf(checklist, 'status', 'OPEN'),
        );
        final requirements = gate['requirements'] is List
            ? recordsOf(gate['requirements'])
            : checklist['requirements'] is List
            ? recordsOf(checklist['requirements'])
            : const <Json>[];
        final tailoredItems = checklist['items'] is List
            ? recordsOf(checklist['items'])
            : const <Json>[];
        final displayItems = requirements.isNotEmpty
            ? requirements
            : tailoredItems;

        final rawBlockers =
            gate['blockingReasons'] ??
            checklist['blockingReasons'] ??
            checklist['blockers'] ??
            gate['blockers'];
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
        final dueAt =
            gate['submissionDueAt'] ??
            gate['windowEnd'] ??
            checklist['submissionCloseAt'] ??
            gate['submissionCloseAt'];
        final revisionDueAt = gate['revisionDueAt'];
        final roundNo = gate['latestRoundNumber'] ?? gate['roundNumber'];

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
                    if (roundNo != null)
                      StatusBadge('Vòng $roundNo', tone: StatusTone.neutral),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  textOf(
                    gate,
                    'gateName',
                    textOf(
                      checklist,
                      'gateName',
                      widget.gateTitle ?? 'Cổng kiểm duyệt ${widget.gateCode}',
                    ),
                  ),
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onNavy,
                  ),
                ),
                if (dueAt != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Hạn nộp: ${displayDate(dueAt)}${revisionDueAt != null ? ' · Hạn sửa: ${displayDate(revisionDueAt)}' : ''}',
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
                WorkspaceSyncBus.instance.emit(const {
                  SyncTopic.gates,
                  SyncTopic.project,
                }, projectId: widget.projectId);
                setState(() => _revision++);
              }
            },
            icon: const Icon(Icons.comment_outlined),
            label: Text('Nhận xét gắn minh chứng (${data.comments.length})'),
          ),
          const SizedBox(height: 20),
          SectionHeader(
            requirements.isNotEmpty
                ? 'Danh mục minh chứng yêu cầu'
                : 'Checklist tiêu chí cổng',
            trailing: StatusBadge('${displayItems.length} mục'),
          ),
          const SizedBox(height: 10),
          if (displayItems.isEmpty)
            const Surface(
              child: Text('Chưa có danh mục yêu cầu minh chứng cho cổng này.'),
            )
          else
            for (final req in displayItems)
              Builder(
                builder: (_) {
                  final title = textOf(
                    req,
                    'title',
                    textOf(
                      req,
                      'name',
                      textOf(req, 'criterionTitle', 'Minh chứng'),
                    ),
                  );
                  final statusRaw =
                      (req['status'] ??
                              req['reviewStatus'] ??
                              req['latestStatus'])
                          as String?;
                  final completed =
                      req['isCompleted'] == true ||
                      req['isComplete'] == true ||
                      req['isMet'] == true ||
                      statusRaw?.toUpperCase() == 'APPROVED' ||
                      statusRaw?.toUpperCase() == 'VERIFIED' ||
                      statusRaw?.toUpperCase() == 'PASSED';
                  final effectiveStatus =
                      statusRaw ?? (completed ? 'APPROVED' : 'PENDING');
                  final fileName = textOf(
                    req,
                    'latestFileName',
                    textOf(req, 'fileName', ''),
                  );
                  final rawFileId = req['latestFileId'] ?? req['fileId'];
                  final fileId = rawFileId is int && rawFileId > 0
                      ? rawFileId
                      : null;
                  final scanStatus = req['scanStatus'] as String?;
                  return RecordTile(
                    title: title,
                    icon: completed
                        ? Icons.check_circle_outline
                        : Icons.description_outlined,
                    badge:
                        '${req['isRequired'] == true ? 'Bắt buộc · ' : ''}${statusText(effectiveStatus)}',
                    badgeTone: StatusBadge.toneForStatus(effectiveStatus),
                    subtitle: [
                      if (textOf(req, 'code', '').isNotEmpty)
                        textOf(req, 'code'),
                      if (fileName.isNotEmpty) 'Tệp mới nhất: $fileName',
                      if (textOf(req, 'description', '').isNotEmpty)
                        textOf(req, 'description'),
                    ].join('\n'),
                    onTap: fileId == null
                        ? null
                        : () => showSafeDocumentPreviewSheet(
                            context,
                            auth: widget.auth,
                            fileName: fileName.isNotEmpty ? fileName : title,
                            contentType: req['contentType'] as String?,
                            scanStatus: scanStatus,
                            safePreviewPath:
                                '/api/v1/files/$fileId/safe-preview',
                            binaryDownloadPath:
                                '/api/v1/files/$fileId/download',
                          ),
                    footer: scanStatus != null && scanStatus.isNotEmpty
                        ? ScanStatusBadge(scanStatus)
                        : null,
                  );
                },
              ),
          if (requirements.isNotEmpty && tailoredItems.isNotEmpty) ...[
            const SizedBox(height: 18),
            SectionHeader(
              'Checklist tiêu chí thẩm định',
              trailing: StatusBadge('${tailoredItems.length} mục'),
            ),
            const SizedBox(height: 10),
            for (final item in tailoredItems)
              RecordTile(
                title: textOf(
                  item,
                  'title',
                  textOf(
                    item,
                    'criterionTitle',
                    textOf(item, 'code', 'Tiêu chí'),
                  ),
                ),
                icon: Icons.fact_check_outlined,
                badge: statusText(
                  item['reviewStatus'] ?? item['status'] ?? 'PENDING',
                ),
                badgeTone: StatusBadge.toneForStatus(
                  (item['reviewStatus'] ?? item['status']) as String?,
                ),
                subtitle: textOf(item, 'description', ''),
              ),
          ],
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
