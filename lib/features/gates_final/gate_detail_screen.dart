import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/impact_diff_sheet.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../meetings/video_meeting_screen.dart';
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
  Json? capabilities,
  List<Json> supervisorFeedbacks,
  List<Json> comments,
  String? flmUrl,
  Map<int, Json> gateAnnotationSummaries,
  Map<int, Json> fileAnnotationSummaries,
  ProjectRoleContext roleContext,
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
  bool _submitting = false;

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

    Future<({Json? gate, Json? capabilities, List<Json> supervisorFeedbacks})>
    loadGateFromList() async {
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
        final caps = raw is Json && raw['capabilities'] is Json
            ? raw['capabilities'] as Json
            : null;
        final supFbs = raw is Json && raw['supervisorFeedbacks'] is List
            ? recordsOf(raw['supervisorFeedbacks']).where((f) {
                final c = textOf(f, 'gateCode', '').toUpperCase();
                return c.isEmpty || c == widget.gateCode.toUpperCase();
              }).toList()
            : const <Json>[];
        for (final g in list) {
          final code = textOf(
            g,
            'gateCode',
            textOf(g, 'code', ''),
          ).toUpperCase();
          if (code == widget.gateCode.toUpperCase()) {
            return (gate: g, capabilities: caps, supervisorFeedbacks: supFbs);
          }
        }
        return (
          gate: widget.initialGate,
          capabilities: caps,
          supervisorFeedbacks: supFbs,
        );
      } catch (_) {}
      return (
        gate: widget.initialGate,
        capabilities: null,
        supervisorFeedbacks: const <Json>[],
      );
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
        final gateId = _parsePositiveInt(
          gate?['gateInstanceId'] ?? gate?['id'],
        );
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
    final gateBundle =
        results[0]!
            as ({
              Json? gate,
              Json? capabilities,
              List<Json> supervisorFeedbacks,
            });
    final loadedGate = gateBundle.gate ?? widget.initialGate;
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
      ProjectRoleContext.resolve(widget.auth, widget.projectId),
    ]);
    final session = secondary[0] as Json?;
    final gateAnn = secondary[1] as Map<int, Json>;
    final fileAnn = secondary[2] as Map<int, Json>;
    final roleContext = secondary[3] as ProjectRoleContext;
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
      capabilities: gateBundle.capabilities,
      supervisorFeedbacks: gateBundle.supervisorFeedbacks,
      comments: comments,
      flmUrl: results[3] as String?,
      gateAnnotationSummaries: gateAnn,
      fileAnnotationSummaries: fileAnn,
      roleContext: roleContext,
    );
  }

  Future<void> _submitEvidenceSheet(Json req, Json gate) async {
    final reqIdStr = textOf(req, 'id', textOf(req, 'requirementId', ''));
    if (reqIdStr.isEmpty) return;
    final art = req['latestArtifact'] is Map
        ? objectOf(req['latestArtifact'])
        : null;
    final currentVer = _parsePositiveInt(art?['version']);
    final gateToken = textOf(gate, 'concurrencyToken', '');
    var mode = 'FILE'; // FILE | LINK
    PlatformFile? pickedFile;
    var submitting = false;
    String? formError;

    final done = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: [textOf(req, 'title', ''), '', ''],
        builder: (sheetCtx, ctrls) {
          final nameCtrl = ctrls[0];
          final linkCtrl = ctrls[1];
          final notesCtrl = ctrls[2];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Nộp minh chứng · ${textOf(req, 'code', 'Chặng')}',
              footer: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: submitting
                          ? null
                          : () => Navigator.pop(sheetCtx, false),
                      child: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('gate-submit-evidence-confirm-btn'),
                      onPressed: submitting
                          ? null
                          : () async {
                              if (mode == 'FILE') {
                                if (pickedFile == null) {
                                  setSheet(
                                    () => formError =
                                        'Hãy chọn tệp minh chứng để tải lên.',
                                  );
                                  return;
                                }
                              } else {
                                final link = linkCtrl.text.trim();
                                final name = nameCtrl.text.trim();
                                if (name.isEmpty ||
                                    link.isEmpty ||
                                    externalUri(link) == null) {
                                  setSheet(
                                    () => formError = 'Nhập tên minh chứng và liên kết hợp lệ (https://...).',
                                  );
                                  return;
                                }
                              }
                              setSheet(() {
                                submitting = true;
                                formError = null;
                              });
                              try {
                                if (mode == 'FILE') {
                                  final bytes = await pickedFile!.readAsBytes();
                                  final upload = ApiUpload(
                                    pickedFile!.name,
                                    bytes,
                                    field: 'File',
                                  );
                                  await widget.auth.request(
                                    '/api/v1/projects/${widget.projectId}/review-gates/${Uri.encodeComponent(widget.gateCode)}/evidence/file',
                                    method: 'POST',
                                    body: <String, String>{
                                      'RequirementId': reqIdStr,
                                      'ExpectedVersion': '$currentVer',
                                      if (notesCtrl.text.trim().isNotEmpty)
                                        'Notes': notesCtrl.text.trim(),
                                      if (gateToken.isNotEmpty)
                                        'ConcurrencyToken': gateToken,
                                    },
                                    upload: upload,
                                  );
                                } else {
                                  await widget.auth.request(
                                    '/api/v1/projects/${widget.projectId}/review-gates/${Uri.encodeComponent(widget.gateCode)}/evidence',
                                    method: 'POST',
                                    body: <String, dynamic>{
                                      'requirementId': reqIdStr,
                                      'artifactName': nameCtrl.text.trim(),
                                      'linkUrl': linkCtrl.text.trim(),
                                      if (notesCtrl.text.trim().isNotEmpty)
                                        'notes': notesCtrl.text.trim(),
                                      'expectedVersion': currentVer,
                                      if (gateToken.isNotEmpty)
                                        'concurrencyToken': gateToken,
                                    },
                                  );
                                }
                                if (sheetCtx.mounted) {
                                  Navigator.pop(sheetCtx, true);
                                }
                              } catch (e) {
                                if (!sheetCtx.mounted) return;
                                setSheet(() {
                                  submitting = false;
                                  formError = errorText(e);
                                });
                              }
                            },
                      child: Text(submitting ? 'Đang nộp…' : 'Nộp minh chứng'),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    textOf(req, 'title', 'Minh chứng yêu cầu'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  if (formError != null) ...[
                    const SizedBox(height: 10),
                    AcademicNotice(
                      message: formError!,
                      tone: NoticeTone.problem,
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Tải tệp lên'),
                        selected: mode == 'FILE',
                        onSelected: submitting
                            ? null
                            : (_) => setSheet(() => mode = 'FILE'),
                      ),
                      ChoiceChip(
                        label: const Text('Gửi liên kết'),
                        selected: mode == 'LINK',
                        onSelected: submitting
                            ? null
                            : (_) => setSheet(() => mode = 'LINK'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (mode == 'FILE') ...[
                    OutlinedButton.icon(
                      onPressed: submitting
                          ? null
                          : () async {
                              final f = await FilePicker.pickFile();
                              if (f != null && sheetCtx.mounted) {
                                setSheet(() => pickedFile = f);
                              }
                            },
                      icon: const Icon(Icons.upload_file_outlined, size: 18),
                      label: Text(
                        pickedFile == null
                            ? 'Chọn tệp minh chứng'
                            : pickedFile!.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ] else ...[
                    TextField(
                      controller: nameCtrl,
                      maxLength: 200,
                      decoration: const InputDecoration(
                        labelText: 'Tên tài liệu / Minh chứng *',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: linkCtrl,
                      maxLength: 1000,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Liên kết minh chứng (https://...) *',
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLength: 1000,
                    minLines: 2,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú phiên bản (tùy chọn)',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (done == true && mounted) {
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      showAppFeedbackSnackBar(
        context,
        'Đã nộp minh chứng thành công.',
        tone: NoticeTone.info,
      );
      setState(() => _revision++);
    }
  }

  Future<void> _submitGateForReview(Json gate) async {
    if (_submitting) return;
    final gateToken = textOf(gate, 'concurrencyToken', '');
    final decision = await showImpactDiffSheet(
      context,
      title: 'Nộp hồ sơ $_stageDisplayCode để phản biện?',
      summary: 'Các minh chứng đã tải lên sẽ được đóng gói chuyển cho Phản biện Chặng kiểm tra.',
      beforeLabel: statusText(textOf(gate, 'status', 'OPEN')),
      afterLabel: 'Chờ phản biện',
      consequences: const [
        'Đảm bảo mọi minh chứng bắt buộc đã được tải lên đúng phiên bản.',
        'Hồ sơ Chặng sẽ chuyển sang trạng thái chờ Phản biện xác nhận.',
      ],
      confirmLabel: 'Nộp duyệt Chặng',
      confirmIntent: ActionIntent.primary,
      reasonLabel: 'Ghi chú gửi Phản biện (tùy chọn)',
      reasonHint: 'Nêu ngắn gọn các thay đổi chính trong vòng nộp này…',
    );
    if (!mounted || decision == null || !decision.confirmed) return;
    setState(() => _submitting = true);
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/review-gates/${Uri.encodeComponent(widget.gateCode)}/submit-for-review',
        method: 'POST',
        body: <String, dynamic>{
          if (decision.reason != null && decision.reason!.isNotEmpty)
            'notes': decision.reason,
          if (gateToken.isNotEmpty) 'concurrencyToken': gateToken,
        },
      );
      if (!mounted) return;
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      showAppFeedbackSnackBar(
        context,
        'Đã nộp hồ sơ $_stageDisplayCode để phản biện.',
        tone: NoticeTone.info,
      );
      setState(() => _revision++);
    } catch (e) {
      if (mounted) {
        showAppFeedbackSnackBar(
          context,
          errorText(e),
          tone: NoticeTone.problem,
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _addSupervisorFeedback() async {
    if (_submitting) return;
    String? formError;
    final fb = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: const [''],
        builder: (sheetCtx, ctrls) => StatefulBuilder(
          builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
            title: 'Nhận xét của GVHD · $_stageDisplayCode',
            footer: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(sheetCtx),
                    child: const Text('Hủy'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    key: const Key('gate-supervisor-feedback-submit-btn'),
                    onPressed: () {
                      final txt = ctrls[0].text.trim();
                      if (txt.length < 3) {
                        setSheet(
                          () => formError = 'Nhập nhận xét tối thiểu 3 ký tự.',
                        );
                        return;
                      }
                      Navigator.pop(sheetCtx, txt);
                    },
                    child: const Text('Gửi nhận xét'),
                  ),
                ),
              ],
            ),
            child: TextField(
              controller: ctrls[0],
              maxLength: 2000,
              minLines: 3,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: 'Nhận xét của GVHD *',
                hintText: 'Góp ý cho nhóm về hồ sơ và tiến độ Chặng này…',
                errorText: formError,
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || fb == null) return;
    setState(() => _submitting = true);
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/review-gates/${Uri.encodeComponent(widget.gateCode)}/feedback',
        method: 'POST',
        body: {'feedback': fb},
      );
      if (!mounted) return;
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
      }, projectId: widget.projectId);
      showAppFeedbackSnackBar(
        context,
        'Đã gửi nhận xét GVHD cho $_stageDisplayCode.',
        tone: NoticeTone.info,
      );
      setState(() => _revision++);
    } catch (e) {
      if (mounted) {
        showAppFeedbackSnackBar(
          context,
          errorText(e),
          tone: NoticeTone.problem,
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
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
        final displayItems = requirements;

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
        final reviewWindowEndAt = gate['reviewWindowEndAt'];
        final revisionDueAt = gate['revisionDueAt'];
        final objective = textOf(gate, 'objective', '');
        final roundNo = gate['latestRoundNumber'] ?? gate['roundNumber'];
        final reviewerFeedbacks = gate['reviewerFeedbacks'] is List
            ? recordsOf(gate['reviewerFeedbacks'])
            : const <Json>[];
        final isStudent = widget.auth.user?.isStudent ?? false;
        final isLecturer = widget.auth.user?.isLecturer ?? false;
        final offline = OfflineReadOnlyScope.isOfflineOf(context);
        final upperGateStatus = gateStatus.toUpperCase();
        final gateClosed =
            upperGateStatus == 'PASSED' || upperGateStatus == 'FAILED';
        final canSubmitPackage =
            isStudent &&
            !offline &&
            !gateClosed &&
            (data.capabilities?['canSubmitPackage'] != false ||
                data.capabilities?['canSubmitRevision'] == true);
        final session =
            data.session ??
            (gate['scheduledSession'] is Json
                ? gate['scheduledSession'] as Json
                : gate['reviewSession'] is Json
                ? gate['reviewSession'] as Json
                : null);
        final sessionMeetingId = _parsePositiveInt(session?['meetingId']);
        final sessionReviewers = session?['reviewers'] is List
            ? recordsOf(session!['reviewers'])
            : const <Json>[];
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
        final sessionIsHybrid = sessionMode == 'HYBRID';
        final sessionIsOnline =
            sessionMode == 'ONLINE' ||
            sessionIsHybrid ||
            (sessionMode != 'OFFLINE' && externalUri(meetingUrl) != null);
        final sessionModeLabel = sessionIsHybrid
            ? 'Kết hợp'
            : sessionIsOnline
            ? 'Trực tuyến'
            : 'Trực tiếp';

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
                if (objective.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    objective,
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppColors.textSoft,
                    ),
                  ),
                ],
                if (dueAt != null ||
                    reviewWindowEndAt != null ||
                    revisionDueAt != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (dueAt != null) 'Hạn nộp: ${displayDate(dueAt)}',
                      if (reviewWindowEndAt != null)
                        'Hạn phản biện: ${displayDate(reviewWindowEndAt)}',
                      if (revisionDueAt != null)
                        'Hạn sửa: ${displayDate(revisionDueAt)}',
                    ].join(' · '),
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
                        sessionModeLabel,
                        tone: sessionIsOnline
                            ? StatusTone.info
                            : StatusTone.neutral,
                      ),
                      if (roomCode.isNotEmpty)
                        StatusBadge(
                          'Phòng $roomCode',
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
                  if (sessionReviewers.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final rv in sessionReviewers)
                          StatusBadge(() {
                            final roleRaw = textOf(rv, 'sessionRole', '');
                            final name = textOf(rv, 'fullName', 'Phản biện');
                            return roleRaw.isNotEmpty
                                ? '$name (${roleDisplayName(roleRaw)})'
                                : name;
                          }(), tone: StatusTone.neutral),
                      ],
                    ),
                  ],
                  if (sessionMeetingId > 0) ...[
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      key: const Key('stage-detail-inapp-video-btn'),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => VideoMeetingScreen(
                            auth: widget.auth,
                            meetingId: sessionMeetingId,
                            projectId: widget.projectId,
                            meetingTitle: 'Phản biện $_stageDisplayCode',
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.video_call_outlined, size: 18),
                      label: const Text('Vào phòng họp video'),
                    ),
                  ],
                  if (externalUri(meetingUrl) != null) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('stage-detail-meeting-btn'),
                      onPressed: () => _openUrl(meetingUrl),
                      icon: const Icon(Icons.videocam_outlined, size: 18),
                      label: const Text('Tham gia phòng phản biện ↗'),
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
          if (canSubmitPackage && requirements.isNotEmpty) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('gate-submit-for-review-btn'),
              onPressed: _submitting ? null : () => _submitGateForReview(gate),
              icon: const Icon(Icons.send_outlined, size: 18),
              label: const Text('Nộp duyệt Chặng'),
            ),
          ],
          if (isLecturer &&
              !offline &&
              !data.roleContext.isStageReviewer &&
              (!data.roleContext.lecturerAuthorityResolved ||
                  data.roleContext.isAssignedSupervisor)) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('gate-add-supervisor-feedback-btn'),
              onPressed: _submitting ? null : _addSupervisorFeedback,
              icon: const Icon(Icons.rate_review_outlined, size: 18),
              label: const Text('Gửi nhận xét GVHD cho Chặng'),
            ),
          ],
          if (reviewerFeedbacks.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionHeader(
              'Nhận xét từ Phản biện Chặng',
              icon: Icons.gavel_outlined,
              trailing: StatusBadge('${reviewerFeedbacks.length}'),
            ),
            const SizedBox(height: 8),
            for (final fb in reviewerFeedbacks)
              RecordTile(
                title: textOf(fb, 'reviewerName', 'Giảng viên phản biện'),
                icon: Icons.person_outline,
                badge: textOf(fb, 'decision', '').isNotEmpty
                    ? statusText(fb['decision'])
                    : null,
                badgeTone: StatusBadge.toneForStatus(fb['decision'] as String?),
                secondaryBadge: fb['roundNumber'] != null
                    ? 'Vòng ${fb['roundNumber']}'
                    : null,
                subtitle: [
                  if (textOf(fb, 'scope', '').isNotEmpty)
                    'Phạm vi: ${_gateScopeLabel(textOf(fb, 'scope'))}',
                  if (textOf(fb, 'notes', '').isNotEmpty) textOf(fb, 'notes'),
                  if (fb['decidedAt'] != null)
                    'Thời gian: ${displayDate(fb['decidedAt'])}',
                ].join('\n'),
              ),
          ],
          if (data.supervisorFeedbacks.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionHeader(
              'Nhận xét của GVHD',
              icon: Icons.school_outlined,
              trailing: StatusBadge('${data.supervisorFeedbacks.length}'),
            ),
            const SizedBox(height: 8),
            for (final sfb in data.supervisorFeedbacks)
              RecordTile(
                title: textOf(sfb, 'supervisorName', 'GVHD'),
                icon: Icons.comment_outlined,
                subtitle: [
                  textOf(sfb, 'feedback', ''),
                  if (sfb['submittedAt'] != null)
                    displayDate(sfb['submittedAt']),
                ].where((s) => s.isNotEmpty).join('\n'),
              ),
          ],
          if (displayItems.isNotEmpty || tailoredItems.isEmpty) ...[
            const SizedBox(height: 20),
            SectionHeader(
              'Danh mục minh chứng yêu cầu',
              trailing: StatusBadge('${displayItems.length} mục'),
            ),
            const SizedBox(height: 10),
          ],
          if (displayItems.isEmpty && tailoredItems.isEmpty)
            const EmptyStateCard(
              icon: Icons.description_outlined,
              title: 'Chưa có danh mục yêu cầu minh chứng cho Chặng này.',
            )
          else if (displayItems.isNotEmpty)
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
                  final scanDetails = artifact?['scanDetails'] as String?;
                  final contentType =
                      (artifact?['contentType'] ?? req['contentType'])
                          as String?;
                  final reqScope = textOf(req, 'scope', '');
                  final reqScopeText = _gateScopeLabel(reqScope);
                  final reqType = textOf(req, 'type', '');
                  final reqTypeText = _artifactTypeLabel(reqType);
                  final verifications = req['verifications'] is List
                      ? recordsOf(req['verifications'])
                      : const <Json>[];
                  final reqReviewerCount =
                      (req['requiredReviewerCount'] as num?)?.toInt() ?? 1;
                  final templateDocId = _parsePositiveInt(
                    req['templateDocumentId'],
                  );
                  final templateDocTitle = textOf(
                    req,
                    'templateDocumentTitle',
                    textOf(
                      req,
                      'templateDocumentFileName',
                      'Biểu mẫu tham khảo',
                    ),
                  );
                  final submittedByName = textOf(
                    artifact ?? const {},
                    'submittedByName',
                    textOf(artifact ?? const {}, 'submittedBy', ''),
                  );
                  final sizeBytes = artifact?['sizeBytes'] as num?;
                  final sha = textOf(artifact ?? const {}, 'sha256', '');
                  final shortSha = sha.length > 12
                      ? '${sha.substring(0, 12)}…'
                      : sha;
                  final canStudentUploadReq =
                      isStudent && !offline && !gateImmutable && reqId > 0;
                  return RecordTile(
                    title: title,
                    icon: completed
                        ? Icons.check_circle_outline
                        : Icons.description_outlined,
                    badge:
                        '${isMandatory ? 'Bắt buộc · ' : ''}${statusText(effectiveStatus)}',
                    badgeTone: StatusBadge.toneForStatus(effectiveStatus),
                    secondaryBadge:
                        reqReviewerCount > 1 || verifications.isNotEmpty
                        ? '${verifications.length}/$reqReviewerCount phản biện'
                        : (reqScopeText.isNotEmpty ? reqScopeText : null),
                    subtitle: [
                      [
                        if (textOf(req, 'code', '').isNotEmpty)
                          textOf(req, 'code'),
                        if (reqTypeText.isNotEmpty) reqTypeText,
                        if (reqScopeText.isNotEmpty) 'Phạm vi: $reqScopeText',
                      ].join(' · '),
                      if (fileName.isNotEmpty)
                        'Tệp phiên bản $version: $fileName${sizeBytes != null && sizeBytes > 0 ? ' (${formatFileSize(sizeBytes)})' : ''}',
                      if (submittedByName.isNotEmpty || shortSha.isNotEmpty)
                        [
                          if (submittedByName.isNotEmpty)
                            'Nộp bởi: $submittedByName',
                          if (shortSha.isNotEmpty) 'Mã kiểm chứng: $shortSha',
                        ].join(' · '),
                      if (isLinkOnlyArtifact) 'Liên kết minh chứng: $linkUrl',
                      if (textOf(req, 'reviewerFeedback', '').isNotEmpty)
                        'Góp ý phản biện: ${textOf(req, 'reviewerFeedback')}',
                      for (final ver in verifications)
                        () {
                          final vName = textOf(
                            ver,
                            'reviewerName',
                            textOf(ver, 'fullName', 'Phản biện'),
                          );
                          final vStatus = statusText(
                            ver['status'] ?? ver['decision'] ?? 'VERIFIED',
                          );
                          final vNote = textOf(
                            ver,
                            'note',
                            textOf(ver, 'feedback', ''),
                          );
                          return vNote.isNotEmpty
                              ? '• $vName ($vStatus): $vNote'
                              : '• $vName: $vStatus';
                        }(),
                      if (textOf(req, 'description', '').isNotEmpty)
                        textOf(req, 'description'),
                    ].where((s) => s.trim().isNotEmpty).join('\n'),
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
                            scanDetails: scanDetails,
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
                            onOpenDocumentAnnotations: (jump) async {
                              final useGateEv = annTargetId > 0;
                              if (!useGateEv && fileId == null) return;
                              final changed =
                                  await showDocumentAnnotationsSheet(
                                    context,
                                    onJump: jump,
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
                                evidenceId: evId > 0 ? evId : null,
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
                            annBadge != null ||
                            templateDocId > 0 ||
                            canStudentUploadReq
                        ? Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (scanStatus != null && scanStatus.isNotEmpty)
                                ScanStatusBadge(
                                  scanStatus,
                                  scanDetails: scanDetails,
                                ),
                              ?annBadge,
                              if (templateDocId > 0)
                                TextButton.icon(
                                  onPressed: () => showSafeDocumentPreviewSheet(
                                    context,
                                    auth: widget.auth,
                                    fileName: templateDocTitle,
                                    safePreviewPath:
                                        '/api/v1/files/$templateDocId/safe-preview',
                                    binaryDownloadPath:
                                        '/api/v1/files/$templateDocId/download',
                                    streamPdfFileId: templateDocId,
                                  ),
                                  icon: const Icon(
                                    Icons.description_outlined,
                                    size: 15,
                                  ),
                                  label: const Text('Biểu mẫu'),
                                ),
                              if (canStudentUploadReq)
                                TextButton.icon(
                                  key: Key('gate-upload-req-$reqId'),
                                  onPressed: () =>
                                      _submitEvidenceSheet(req, gate),
                                  icon: const Icon(
                                    Icons.upload_outlined,
                                    size: 15,
                                  ),
                                  label: Text(
                                    artifact == null
                                        ? 'Nộp minh chứng'
                                        : 'Cập nhật v${version + 1}',
                                  ),
                                ),
                            ],
                          )
                        : null,
                  );
                },
              ),
          if (tailoredItems.isNotEmpty) ...[
            const SizedBox(height: 18),
            SectionHeader(
              'Tiêu chí nhận xét tham khảo',
              trailing: StatusBadge('${tailoredItems.length} mục'),
            ),
            const SizedBox(height: 10),
            for (final item in tailoredItems)
              Builder(
                builder: (_) {
                  final itemCode = textOf(item, 'itemCode', '');
                  final coreQuestion = textOf(
                    item,
                    'coreQuestion',
                    textOf(
                      item,
                      'title',
                      textOf(item, 'criterionTitle', 'Tiêu chí'),
                    ),
                  );
                  final title = itemCode.isNotEmpty && coreQuestion != itemCode
                      ? '$itemCode · $coreQuestion'
                      : coreQuestion;
                  final isApplicable = item['isApplicable'] != false;
                  final advisoryStatus = textOf(
                    item,
                    'advisoryStatus',
                    textOf(item, 'reviewStatus', textOf(item, 'status', '')),
                  ).toUpperCase();
                  final badgeLabel = !isApplicable
                      ? 'Không áp dụng'
                      : switch (advisoryStatus) {
                          'READY' => 'Đầy đủ mục',
                          'NEEDS_WORK' => 'Cần bổ sung',
                          'BLOCKED' => 'Đang chặn',
                          '' => 'Tham khảo',
                          _ => statusText(advisoryStatus),
                        };
                  final badgeTone = !isApplicable
                      ? StatusTone.neutral
                      : switch (advisoryStatus) {
                          'READY' => StatusTone.success,
                          'NEEDS_WORK' => StatusTone.warning,
                          'BLOCKED' => StatusTone.danger,
                          _ => StatusBadge.toneForStatus(advisoryStatus),
                        };
                  final notes = textOf(
                    item,
                    'advisoryNotes',
                    textOf(item, 'naReason', textOf(item, 'description', '')),
                  );
                  final tailoredEvidence = item['tailoredEvidence'] is List
                      ? (item['tailoredEvidence'] as List)
                            .whereType<String>()
                            .map((s) => s.trim())
                            .where((s) => s.isNotEmpty)
                            .toList()
                      : textOf(item, 'tailoredEvidence', '').isNotEmpty
                      ? [textOf(item, 'tailoredEvidence')]
                      : const <String>[];
                  final reviewerFocus = textOf(
                    item,
                    'reviewerFocusPrompt',
                    textOf(item, 'reviewerFocus', ''),
                  );
                  final checkpoints = item['tailoredCheckpoints'] is List
                      ? (item['tailoredCheckpoints'] as List)
                            .whereType<String>()
                            .map((s) => s.trim())
                            .where((s) => s.isNotEmpty)
                            .toList()
                      : const <String>[];
                  final subtitleLines = <String>[
                    if (textOf(item, 'section', '').isNotEmpty)
                      'Mục: ${textOf(item, 'section')}',
                    if (notes.isNotEmpty) notes,
                    if (tailoredEvidence.isNotEmpty)
                      'Minh chứng gợi ý: ${tailoredEvidence.join(' · ')}',
                    if (reviewerFocus.isNotEmpty)
                      'Trọng tâm rà soát: $reviewerFocus',
                    if (checkpoints.isNotEmpty)
                      'Điểm rà soát: ${checkpoints.join(' · ')}',
                  ];
                  return RecordTile(
                    title: title,
                    icon: Icons.fact_check_outlined,
                    badge: badgeLabel,
                    badgeTone: badgeTone,
                    subtitle: subtitleLines.join('\n'),
                  );
                },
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

String _gateScopeLabel(String raw) {
  final clean = raw.trim();
  if (clean.isEmpty) return '';
  return switch (clean.toUpperCase()) {
    'COMMON' => 'Dùng chung',
    'MAJOR_SPECIFIC' => 'Theo chuyên ngành',
    'INDIVIDUAL' => 'Cá nhân',
    'INTEGRATION' => 'Tích hợp liên ngành',
    'IT' => 'Kỹ thuật (IT)',
    'MKT' => 'Marketing (MKT)',
    _ => statusText(clean),
  };
}

String _artifactTypeLabel(String raw) {
  final clean = raw.trim();
  if (clean.isEmpty) return '';
  return switch (clean.toUpperCase()) {
    'FILE' => 'Tệp đính kèm',
    'LINK' => 'Liên kết',
    'DELIVERABLE' => 'Sản phẩm bàn giao',
    'TEXT' => 'Văn bản',
    'PLAN' => 'Kế hoạch',
    'DOCUMENT' => 'Tài liệu',
    'REPORT' => 'Báo cáo',
    'PRESENTATION' => 'Bài trình chiếu',
    'SOURCE_CODE' => 'Mã nguồn',
    'DEMO' => 'Sản phẩm mẫu',
    'VIDEO' => 'Video',
    _ => statusText(clean),
  };
}
