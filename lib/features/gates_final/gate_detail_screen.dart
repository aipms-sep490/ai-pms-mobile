import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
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
import 'document_annotations_sheet.dart';
import 'reference_rubric_sheet.dart';

int _parsePositiveInt(Object? raw) {
  if (raw is int) return raw > 0 ? raw : 0;
  if (raw is num) {
    final v = raw.toInt();
    return v > 0 ? v : 0;
  }
  if (raw is String) {
    final v = int.tryParse(raw.trim()) ?? 0;
    return v > 0 ? v : 0;
  }
  return 0;
}

typedef _StageDetailData = ({
  Json? gate,
  Json? checklist,
  Json? session,
  List<Json> comments,
  String? flmUrl,
  Map<int, Json> gateAnnotationSummaries,
  Map<int, Json> fileAnnotationSummaries,
});

/// Detailed Stage screen (`Chi tiết Chặng`) showing evidence requirements,
/// read-only reference rubric sheet, FLM link, live review session schedule,
/// and anchored comments.
class GateDetailScreen extends StatefulWidget {
  const GateDetailScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.gateCode,
    this.gateTitle,
    this.initialGate,
    this.initialSession,
    this.flmUrl,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final String gateCode;
  final String? gateTitle;
  final Json? initialGate;
  final Json? initialSession;
  final String? flmUrl;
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

  String get _stageDisplayCode {
    final normalized = widget.gateCode.trim().toUpperCase();
    final match = RegExp(r'^[GR](\d+)$').firstMatch(normalized);
    if (match == null) return widget.gateCode;
    return match.group(1) == '4' ? 'Mốc 4' : 'Chặng ${match.group(1)}';
  }

  Future<String?> _loadFlmUrl() async {
    if (widget.flmUrl != null && externalUri(widget.flmUrl) != null) {
      return widget.flmUrl;
    }
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/external-portals',
      );
      if (raw is Json) {
        final url = textOf(raw, 'flmUrl', '');
        if (externalUri(url) != null) return url;
      }
    } catch (_) {}
    return null;
  }

  Future<_StageDetailData> _load() async {
    Future<Json?> loadChecklist() async {
      try {
        final raw = await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/review-gates/${widget.gateCode}/checklist',
        );
        return raw is Json ? raw : null;
      } on ApiException catch (e) {
        // BE N6 returns 403 for Students when a gate's tailored checklist is
        // still DRAFT (unpublished), and 404/410 when absent. Fall back to the
        // gate's standard requirements from /review-gates cleanly.
        if (e.statusCode == 403 || e.statusCode == 404 || e.statusCode == 410) {
          return null;
        }
        rethrow;
      }
    }

    Future<Json?> loadGateFromList() async {
      // Only reuse initialGate on the initial load (_revision == 0); pull-to-refresh
      // and SyncBus reloads must always fetch live requirements/artifacts from BE.
      if (_revision == 0 &&
          widget.initialGate != null &&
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

    Future<Json?> loadSession(Json? gate) async {
      try {
        final raw = await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/stage-review-sessions',
        );
        final list = raw is List
            ? recordsOf(raw)
            : raw is Json && raw['items'] is List
            ? recordsOf(raw['items'])
            : const <Json>[];
        final gateId = _parsePositiveInt(gate?['id']);
        final targetCode = widget.gateCode.trim().toUpperCase();
        final seqMatch = RegExp(r'^[GR](\d+)$').firstMatch(targetCode);
        final targetSeq =
            (gate?['sequence'] as num?)?.toInt() ??
            (seqMatch != null ? int.tryParse(seqMatch.group(1)!) : null);
        Json? best;
        for (final s in list) {
          final sGateId = _parsePositiveInt(s['gateInstanceId']);
          final sCode = textOf(s, 'gateCode', '').trim().toUpperCase();
          final sSeq = (s['sequence'] as num?)?.toInt();
          final matches =
              (gateId > 0 && sGateId == gateId) ||
              (targetCode.isNotEmpty && sCode == targetCode) ||
              (targetSeq != null && sSeq == targetSeq);
          if (!matches) continue;
          if (best == null ||
              (s['publishedAt'] != null && best['publishedAt'] == null)) {
            best = s;
          }
        }
        if (best != null) return best;
      } catch (_) {}
      return widget.initialSession;
    }

    final results = await Future.wait<Object?>([
      loadGateFromList(),
      loadChecklist(),
      widget.auth
          .request(
            '/api/v1/projects/${widget.projectId}/hub/gates/${widget.gateCode}/anchored-comments',
          )
          .catchError((_) => const <dynamic>[]),
      _loadFlmUrl(),
    ]);
    final loadedGate = results[0] is Json
        ? results[0] as Json
        : widget.initialGate;
    final checklistJson = results[1] is Json ? results[1] as Json : null;
    final reqs = loadedGate != null && loadedGate['requirements'] is List
        ? recordsOf(loadedGate['requirements'])
        : checklistJson != null && checklistJson['requirements'] is List
        ? recordsOf(checklistJson['requirements'])
        : const <Json>[];
    final gateTargetIds = <int>{};
    final fileIds = <int>{};
    for (final req in reqs) {
      // StudentGateRequirementDto.Id is serialized as a numeric string on BE;
      // use stable RequirementId as GATE_EVIDENCE targetId so v1->v2 revision
      // checklists and summary badges stay consistent across evidence uploads.
      final reqId = _parsePositiveInt(req['requirementId']) > 0
          ? _parsePositiveInt(req['requirementId'])
          : _parsePositiveInt(req['id']);
      final artifact = req['latestArtifact'] is Map
          ? objectOf(req['latestArtifact'])
          : null;
      final evId = _parsePositiveInt(
        artifact?['evidenceId'] ?? req['latestEvidenceId'],
      );
      if (reqId > 0) gateTargetIds.add(reqId);
      if (evId > 0) gateTargetIds.add(evId);
      final fid = _parsePositiveInt(
        artifact?['fileId'] ?? req['latestFileId'] ?? req['fileId'],
      );
      if (fid > 0) fileIds.add(fid);
    }
    final secondary = await Future.wait<Object?>([
      loadSession(loadedGate),
      gateTargetIds.isNotEmpty
          ? fetchDocumentAnnotationSummary(
              widget.auth,
              widget.projectId,
              targetType: 'GATE_EVIDENCE',
              targetIds: gateTargetIds.toList(),
            )
          : Future<Map<int, Json>>.value(const {}),
      fileIds.isNotEmpty
          ? fetchDocumentAnnotationSummary(
              widget.auth,
              widget.projectId,
              targetType: 'PROJECT_FILE',
              targetIds: fileIds.toList(),
            )
          : Future<Map<int, Json>>.value(const {}),
    ]);
    final session = secondary[0] as Json?;
    final gateAnn = secondary[1] as Map<int, Json>;
    final fileAnn = secondary[2] as Map<int, Json>;
    final rawComments = results[2];
    final comments = rawComments is List
        ? recordsOf(rawComments)
        : rawComments is Json && rawComments['items'] is List
        ? recordsOf(rawComments['items'])
        : const <Json>[];
    return (
      gate: loadedGate,
      checklist: checklistJson,
      session: session,
      comments: comments,
      flmUrl: results[3] as String?,
      gateAnnotationSummaries: gateAnn,
      fileAnnotationSummaries: fileAnn,
    );
  }

  Future<void> _openUrl(String rawUrl) async {
    final uri = externalUri(rawUrl);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể mở liên kết trên thiết bị.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể mở liên kết trên thiết bị.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.gateTitle ?? _stageDisplayCode)),
    body: RemotePage<_StageDetailData>(
      title: _stageDisplayCode,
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
        final session =
            data.session ??
            (gate['reviewSession'] is Json
                ? gate['reviewSession'] as Json
                : null);
        final meetingUrl = textOf(
          session ?? gate,
          'meetingUrl',
          textOf(gate, 'reviewMeetingUrl', ''),
        );
        final roomCode = textOf(
          session ?? gate,
          'roomCode',
          textOf(session ?? gate, 'roomName', ''),
        );
        final sessionStart =
            session?['scheduledStartAt'] ?? gate['reviewScheduledStartAt'];
        final sessionEnd = session?['scheduledEndAt'];
        final sessionMode = textOf(
          session ?? const {},
          'mode',
          '',
        ).toUpperCase();
        final sessionIsOnline =
            sessionMode == 'ONLINE' ||
            (sessionMode != 'OFFLINE' && externalUri(meetingUrl) != null);

        return [
          AcademicHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _stageDisplayCode.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: AppColors.primary,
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
                  humanizeStageTitle(
                    textOf(
                      gate,
                      'gateName',
                      textOf(
                        checklist,
                        'gateName',
                        widget.gateTitle ?? _stageDisplayCode,
                      ),
                    ),
                  ),
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                if (dueAt != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Hạn nộp: ${displayDate(dueAt)}${revisionDueAt != null ? ' · Hạn sửa: ${displayDate(revisionDueAt)}' : ''}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (data.flmUrl != null) ...[
            OutlinedButton.icon(
              key: const Key('stage-detail-flm-btn'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.info,
                backgroundColor: AppColors.infoBg,
                side: const BorderSide(color: AppColors.infoBorder),
              ),
              onPressed: () => _openUrl(data.flmUrl!),
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('Tải biểu mẫu FLM ↗'),
            ),
            const SizedBox(height: 10),
          ],
          OutlinedButton.icon(
            key: const Key('open-reference-rubric-btn'),
            onPressed: () => showReferenceRubricSheet(
              context,
              auth: widget.auth,
              projectId: widget.projectId,
            ),
            icon: const Icon(Icons.rule_folder_outlined, size: 18),
            label: const Text('Rubric tham khảo'),
          ),
          const SizedBox(height: 12),
          if (meetingUrl.isNotEmpty ||
              roomCode.isNotEmpty ||
              sessionStart != null) ...[
            Surface(
              accentColor: AppColors.info,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Lịch báo cáo Chặng',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          color: AppColors.navy,
                        ),
                      ),
                      StatusBadge(
                        sessionIsOnline ? 'Trực tuyến' : 'Trực tiếp',
                        tone: sessionIsOnline
                            ? StatusTone.info
                            : StatusTone.neutral,
                      ),
                      if (roomCode.isNotEmpty)
                        StatusBadge(
                          'Phòng: $roomCode',
                          tone: StatusTone.primary,
                        ),
                    ],
                  ),
                  if (sessionStart != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      sessionEnd != null
                          ? 'Thời gian: ${displayDate(sessionStart)} → ${displayDate(sessionEnd)}'
                          : 'Thời gian: ${displayDate(sessionStart)}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSoft,
                      ),
                    ),
                  ],
                  if (externalUri(meetingUrl) != null) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('stage-detail-meeting-btn'),
                      onPressed: () => _openUrl(meetingUrl),
                      icon: const Icon(Icons.videocam_outlined, size: 18),
                      label: const Text('Tham gia phòng Review ↗'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (unresolvedCritical > 0) ...[
            ContextualBlockerBanner(
              title: 'Còn $unresolvedCritical nhận xét Nghiêm trọng chưa xử lý',
              message: 'Cần xử lý dứt điểm các nhận xét nghiêm trọng trước khi đạt Chặng.',
            ),
            const SizedBox(height: 12),
          ],
          if (blockers.isNotEmpty) ...[
            ContextualBlockerBanner(
              title: 'Điều kiện chưa đạt của $_stageDisplayCode',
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
                : 'Tiêu chí của Chặng',
            trailing: StatusBadge('${displayItems.length} mục'),
          ),
          const SizedBox(height: 10),
          if (displayItems.isEmpty)
            const EmptyStateCard(
              icon: Icons.description_outlined,
              title: 'Chưa có danh mục yêu cầu minh chứng cho Chặng này.',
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
                  final artifact = req['latestArtifact'] is Map
                      ? objectOf(req['latestArtifact'])
                      : (req['latestVersion'] is Map
                            ? objectOf(req['latestVersion'])
                            : null);
                  final statusRaw =
                      (req['verificationStatus'] ??
                              req['status'] ??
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
                  final isMandatory =
                      req['isMandatory'] == true || req['isRequired'] == true;
                  final fileName = textOf(
                    artifact ?? const <String, dynamic>{},
                    'filename',
                    textOf(
                      artifact ?? const <String, dynamic>{},
                      'fileName',
                      textOf(
                        req,
                        'latestFileName',
                        textOf(req, 'fileName', ''),
                      ),
                    ),
                  );
                  final rawFileId =
                      artifact?['fileId'] ??
                      req['latestFileId'] ??
                      req['fileId'];
                  final parsedFileId = _parsePositiveInt(rawFileId);
                  final fileId = parsedFileId > 0 ? parsedFileId : null;
                  final reqId = _parsePositiveInt(req['requirementId']) > 0
                      ? _parsePositiveInt(req['requirementId'])
                      : _parsePositiveInt(req['id']);
                  final evId = _parsePositiveInt(
                    artifact?['evidenceId'] ?? req['latestEvidenceId'],
                  );
                  final rawVersion =
                      artifact?['version'] ??
                      artifact?['versionNumber'] ??
                      (req['latestVersion'] is Map
                          ? null
                          : req['latestVersion']);
                  final parsedVersion = _parsePositiveInt(rawVersion);
                  final version = parsedVersion > 0 ? parsedVersion : 1;
                  final linkUrl = textOf(
                    artifact ?? const <String, dynamic>{},
                    'linkUrl',
                    textOf(
                      artifact ?? const <String, dynamic>{},
                      'externalUrl',
                      textOf(req, 'linkUrl', ''),
                    ),
                  );
                  final downloadUrl = textOf(
                    artifact ?? const <String, dynamic>{},
                    'downloadUrl',
                    '',
                  );
                  final isLinkOnlyArtifact =
                      artifact != null &&
                      (artifact['isLinkOnlyArtifact'] == true ||
                          (linkUrl.isNotEmpty &&
                              downloadUrl.isEmpty &&
                              fileId == null &&
                              fileName.isEmpty));
                  final hasGateArtifact =
                      artifact != null &&
                      reqId > 0 &&
                      version > 0 &&
                      !isLinkOnlyArtifact;
                  final canPreview =
                      hasGateArtifact || fileId != null || isLinkOnlyArtifact;
                  final gateEvBase =
                      '/api/v1/projects/${widget.projectId}/review-gates/${Uri.encodeComponent(widget.gateCode)}/requirements/$reqId/evidence/$version';
                  final gateStatus = textOf(
                    data.gate ?? const <String, dynamic>{},
                    'status',
                    '',
                  ).toUpperCase();
                  final gateImmutable =
                      gateStatus == 'PASSED' || gateStatus == 'FAILED';
                  final annTargetId = reqId > 0 ? reqId : evId;
                  final annSummary =
                      (reqId > 0
                          ? data.gateAnnotationSummaries[reqId]
                          : null) ??
                      (evId > 0 ? data.gateAnnotationSummaries[evId] : null) ??
                      (fileId != null
                          ? data.fileAnnotationSummaries[fileId]
                          : null);
                  final annBadge = buildAnnotationSummaryBadge(annSummary);
                  final scanStatus =
                      (artifact?['scanStatus'] ?? req['scanStatus']) as String?;
                  final contentType =
                      (artifact?['contentType'] ?? req['contentType'])
                          as String?;
                  return RecordTile(
                    title: title,
                    icon: completed
                        ? Icons.check_circle_outline
                        : Icons.description_outlined,
                    badge:
                        '${isMandatory ? 'Bắt buộc · ' : ''}${statusText(effectiveStatus)}',
                    badgeTone: StatusBadge.toneForStatus(effectiveStatus),
                    subtitle: [
                      if (textOf(req, 'code', '').isNotEmpty)
                        textOf(req, 'code'),
                      if (fileName.isNotEmpty) 'Tệp mới nhất: $fileName',
                      if (isLinkOnlyArtifact) 'Liên kết minh chứng: $linkUrl',
                      if (textOf(req, 'description', '').isNotEmpty)
                        textOf(req, 'description'),
                    ].join('\n'),
                    onTap: !canPreview
                        ? null
                        : isLinkOnlyArtifact
                        ? () async {
                            final uri = externalUri(linkUrl);
                            if (uri != null) {
                              await launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              );
                            }
                          }
                        : () => showSafeDocumentPreviewSheet(
                            context,
                            auth: widget.auth,
                            fileName: fileName.isNotEmpty ? fileName : title,
                            contentType: contentType,
                            scanStatus: scanStatus,
                            safePreviewPath: hasGateArtifact
                                ? '$gateEvBase/safe-preview'
                                : '/api/v1/files/$fileId/safe-preview',
                            binaryDownloadPath: hasGateArtifact
                                ? '$gateEvBase/download'
                                : '/api/v1/files/$fileId/download',
                            streamPdfFileId: fileId,
                            streamPdfPath: hasGateArtifact
                                ? '$gateEvBase/stream-pdf'
                                : null,
                            streamPdfTokenPath: hasGateArtifact
                                ? '$gateEvBase/preview-token'
                                : null,
                            onOpenDocumentAnnotations: () async {
                              final useGateEv = annTargetId > 0;
                              if (!useGateEv && fileId == null) return;
                              final changed =
                                  await showDocumentAnnotationsSheet(
                                    context,
                                    auth: widget.auth,
                                    projectId: widget.projectId,
                                    targetType: useGateEv
                                        ? 'GATE_EVIDENCE'
                                        : 'PROJECT_FILE',
                                    targetId: useGateEv ? annTargetId : fileId!,
                                    documentTitle: fileName.isNotEmpty
                                        ? fileName
                                        : title,
                                    fileVersion: version,
                                    gateCode: widget.gateCode,
                                    readOnly: gateImmutable,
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
                            onOpenAnchoredComments: () async {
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
                          ),
                    footer:
                        (scanStatus != null && scanStatus.isNotEmpty) ||
                            annBadge != null
                        ? Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (scanStatus != null && scanStatus.isNotEmpty)
                                ScanStatusBadge(scanStatus),
                              ?annBadge,
                            ],
                          )
                        : null,
                  );
                },
              ),
          if (requirements.isNotEmpty && tailoredItems.isNotEmpty) ...[
            const SizedBox(height: 18),
            SectionHeader(
              'Tiêu chí nhận xét tham khảo',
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
          const AcademicNotice(
            tone: NoticeTone.info,
            title: 'Tải lên gói minh chứng dung lượng lớn',
            message: 'Việc tải lên tệp dung lượng lớn và nộp gói Chặng được tối ưu trên AI-PMS Web.',
          ),
        ];
      },
    ),
  );
}
