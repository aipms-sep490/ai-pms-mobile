import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../core/web_app_config.dart';
import '../../ui/app_motion.dart';
import '../../ui/app_theme.dart';
import '../../ui/impact_diff_sheet.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../peer_eval/champion_box_voting_screen.dart';
import '../workspace/workspace_models.dart';
import 'document_annotations_sheet.dart';

typedef _FinalHandoverData = ({
  Json lockStatus,
  Json? checklist,
  String inferredTrackCode,
  Map<int, Json> deliverablesById,
  Map<int, Json> fileAnnotationSummaries,
  ProjectRoleContext roleContext,
});

/// V5.2 Final Handover screen (`Bàn giao cuối kỳ: Box Voting → Mentor MKT → GVHD Xác nhận → EduNext`).
///
/// - **Student:** Checks Box Voting readiness, submits final draft (`POST .../request-lock`),
///   copies full SHA-256 verification digest, opens EduNext, and records receipt (`PATCH .../edunext-receipt`).
/// - **Mentor MKT (`DISCIPLINE_MENTOR`):** Reviews grouped `Chung & Tích hợp` / `MKT` / `IT` files via
///   `SafeDocumentPreviewSheet`, then approves MKT portion (`ActionIntent.confirm` green) or returns to open.
/// - **Primary Supervisor:** Sees disabled green confirm button paired with waiting notice while
///   `PENDING_MENTOR_CHECK` (still allowing return to open); confirms final version (`ActionIntent.confirm`
///   green) once `PENDING_SUPERVISOR_LOCK`.
class FinalLockScreen extends StatefulWidget {
  const FinalLockScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback? onChanged;

  @override
  State<FinalLockScreen> createState() => _FinalLockScreenState();
}

class _FinalLockScreenState extends State<FinalLockScreen> {
  final _receiptCodeCtrl = TextEditingController();
  final _receiptUrlCtrl = TextEditingController();

  int _revision = 0;
  bool _saving = false;
  bool _savingReceipt = false;
  bool _receiptPrefilled = false;
  bool _copiedSha = false;
  String? _notice;
  bool _failed = false;
  List<String> _serverBlockers = const [];

  bool get _isStudent => widget.auth.user?.isStudent ?? false;
  bool get _isLecturer => widget.auth.user?.isLecturer ?? false;

  @override
  void dispose() {
    _receiptCodeCtrl.dispose();
    _receiptUrlCtrl.dispose();
    super.dispose();
  }

  Future<_FinalHandoverData> _load() async {
    final results = await Future.wait<Object?>([
      widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/final-submission/lock-status',
      ),
      _isStudent
          ? widget.auth
                .request(
                  '/api/v1/projects/${widget.projectId}/final-submission/checklist',
                )
                .catchError((_) => null)
          : Future<Object?>.value(null),
      widget.auth
          .request(
            '/api/v1/projects/${widget.projectId}/deliverables?page=1&pageSize=100',
          )
          .catchError((_) => null),
      ProjectRoleContext.resolve(
        widget.auth,
        widget.projectId,
      ).catchError((_) => ProjectRoleContext(projectId: widget.projectId)),
      widget.auth
          .request('/api/v1/projects/${widget.projectId}')
          .catchError((_) => null),
    ]);
    final lockStatus = objectOf(results[0]);
    var inferredTrack = textOf(lockStatus, 'trackCode', '').toUpperCase();
    if (inferredTrack.isEmpty && results[4] is Json) {
      final proj = results[4] as Json;
      inferredTrack = textOf(
        proj,
        'trackCode',
        textOf(proj, 'projectMode', ''),
      ).toUpperCase();
      if (inferredTrack.isEmpty && proj['majors'] is List) {
        final codes = recordsOf(proj['majors'])
            .map(
              (m) =>
                  textOf(m, 'majorCode', textOf(m, 'code', '')).toUpperCase(),
            )
            .toSet();
        final hasMkt = codes.any((c) => c.contains('MKT') || c.contains('MAR'));
        final hasIt = codes.any(
          (c) =>
              c.contains('SE') ||
              c.contains('IT') ||
              c.contains('AI') ||
              c.contains('IS'),
        );
        if (hasMkt && hasIt) {
          inferredTrack = 'IT_MKT';
        } else if (hasMkt) {
          inferredTrack = 'MKT_ONLY';
        } else if (hasIt) {
          inferredTrack = 'IT_ONLY';
        }
      }
    }
    if (!_receiptPrefilled && lockStatus['edunextReceipt'] is Json) {
      final receipt = lockStatus['edunextReceipt'] as Json;
      _receiptCodeCtrl.text = textOf(receipt, 'receiptCode', '');
      _receiptUrlCtrl.text = textOf(receipt, 'submissionUrl', '');
      _receiptPrefilled = true;
    }
    final deliverablesById = <int, Json>{};
    final rawDeliverables = results[2];
    final deliverableList =
        rawDeliverables is Json && rawDeliverables['items'] is List
        ? recordsOf(rawDeliverables['items'])
        : rawDeliverables is List
        ? recordsOf(rawDeliverables)
        : const <Json>[];
    for (final d in deliverableList) {
      final did = idOf(d);
      if (did > 0) deliverablesById[did] = d;
    }
    final draftFileIds = <int>{};
    if (lockStatus['draftItems'] is List) {
      for (final item in recordsOf(lockStatus['draftItems'])) {
        if (item['files'] is List) {
          for (final file in recordsOf(item['files'])) {
            final fid = idOf(file);
            if (fid > 0) draftFileIds.add(fid);
          }
        }
      }
    }
    final fileAnnotationSummaries = draftFileIds.isNotEmpty
        ? await fetchDocumentAnnotationSummary(
            widget.auth,
            widget.projectId,
            targetType: 'PROJECT_FILE',
            targetIds: draftFileIds.toList(),
          )
        : const <int, Json>{};
    return (
      lockStatus: lockStatus,
      checklist: results[1] is Json ? results[1] as Json : null,
      inferredTrackCode: inferredTrack,
      deliverablesById: deliverablesById,
      fileAnnotationSummaries: fileAnnotationSummaries,
      roleContext: results[3] is ProjectRoleContext
          ? results[3]! as ProjectRoleContext
          : ProjectRoleContext(projectId: widget.projectId),
    );
  }

  Future<void> _openFinalDraftEditorSheet(
    Map<int, Json> deliverablesById,
  ) async {
    Json? existingDraft;
    List<Json> periods = const [];
    try {
      final fetched = await Future.wait<Object?>([
        widget.auth
            .request(
              '/api/v1/projects/${widget.projectId}/final-submission-draft',
            )
            .catchError((_) => null),
        widget.auth
            .request(
              '/api/v1/projects/${widget.projectId}/final-submission-periods?page=1&pageSize=20',
            )
            .catchError((_) => null),
      ]);
      if (fetched[0] is Json) existingDraft = fetched[0] as Json;
      final rawPeriods = fetched[1];
      if (rawPeriods is Json && rawPeriods['items'] is List) {
        periods = recordsOf(rawPeriods['items']);
      } else if (rawPeriods is List) {
        periods = recordsOf(rawPeriods);
      }
    } catch (_) {}
    if (!mounted) return;

    final existingItems = existingDraft?['items'] is List
        ? recordsOf(existingDraft!['items'])
        : const <Json>[];
    final selectedVersionIds = <int>{
      for (final item in existingItems)
        if ((item['deliverableVersionId'] as num?) != null)
          (item['deliverableVersionId'] as num).toInt(),
    };
    final candidates = <Json>[];
    final seenVerIds = <int>{};
    for (final item in existingItems) {
      final vid = (item['deliverableVersionId'] as num?)?.toInt() ?? 0;
      if (vid > 0 && seenVerIds.add(vid)) candidates.add(item);
    }
    final needsVersionFetch = <Json>[];
    for (final d in deliverablesById.values) {
      final lv = d['latestVersion'] is Json ? d['latestVersion'] as Json : null;
      final vid = (lv?['id'] ?? d['latestVersionId']) as num?;
      if (vid != null && vid.toInt() > 0) {
        if (seenVerIds.add(vid.toInt())) {
          candidates.add({
            'deliverableVersionId': vid.toInt(),
            'deliverableId': idOf(d),
            'title': textOf(d, 'title', 'Sản phẩm bàn giao'),
            'versionNumber':
                lv?['versionNumber'] ?? d['latestVersionNumber'] ?? 1,
            'versionStatus': lv?['status'] ?? d['status'] ?? 'SUBMITTED',
          });
        }
      } else if (idOf(d) > 0 &&
          ((d['latestVersion'] as num?)?.toInt() ?? 0) > 0) {
        needsVersionFetch.add(d);
      }
    }
    if (needsVersionFetch.isNotEmpty) {
      final versionLists = await Future.wait(
        needsVersionFetch.map(
          (d) => widget.auth
              .request('/api/v1/deliverables/${idOf(d)}/versions')
              .catchError((_) => null),
        ),
      );
      if (!mounted) return;
      for (var i = 0; i < needsVersionFetch.length; i++) {
        final d = needsVersionFetch[i];
        final raw = versionLists[i];
        final list = raw is Map && raw['items'] is List
            ? recordsOf(raw['items'])
            : raw is List
            ? recordsOf(raw)
            : const <Json>[];
        if (list.isEmpty) continue;
        list.sort(
          (a, b) => ((b['versionNumber'] as num?)?.toInt() ?? 0).compareTo(
            (a['versionNumber'] as num?)?.toInt() ?? 0,
          ),
        );
        final latest = list.first;
        final vid = idOf(latest);
        if (vid > 0 && seenVerIds.add(vid)) {
          candidates.add({
            'deliverableVersionId': vid,
            'deliverableId': idOf(d),
            'title': textOf(d, 'title', 'Sản phẩm bàn giao'),
            'versionNumber': latest['versionNumber'] ?? d['latestVersion'] ?? 1,
            'versionStatus': latest['status'] ?? d['status'] ?? 'SUBMITTED',
          });
        }
      }
    }

    int? selectedPeriodId =
        (existingDraft?['projectPeriodId'] as num?)?.toInt() ??
        (periods.isNotEmpty ? idOf(periods.first) : null);
    final token = textOf(existingDraft ?? const {}, 'concurrencyToken', '');
    var saving = false;
    String? sheetError;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: [textOf(existingDraft ?? const {}, 'notes', '')],
        builder: (sheetCtx, ctrls) {
          final notesCtrl = ctrls[0];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: existingDraft == null
                  ? 'Tạo bản nháp gói cuối kỳ'
                  : 'Chỉnh sửa gói bàn giao cuối',
              maxHeightFraction: 0.9,
              footer: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: saving
                          ? null
                          : () => Navigator.pop(sheetCtx, false),
                      child: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('final-draft-save-btn'),
                      onPressed: saving
                          ? null
                          : () async {
                              if (selectedPeriodId == null ||
                                  selectedPeriodId! <= 0) {
                                setSheet(
                                  () => sheetError =
                                      'Chọn đợt nộp cuối kỳ trước khi lưu.',
                                );
                                return;
                              }
                              if (selectedVersionIds.isEmpty) {
                                setSheet(
                                  () => sheetError = 'Chọn ít nhất 1 phiên bản sản phẩm bàn giao.',
                                );
                                return;
                              }
                              setSheet(() {
                                saving = true;
                                sheetError = null;
                              });
                              try {
                                final isUpdate = existingDraft != null;
                                await widget.auth.request(
                                  '/api/v1/projects/${widget.projectId}/final-submission-draft',
                                  method: isUpdate ? 'PUT' : 'POST',
                                  body: <String, dynamic>{
                                    'projectPeriodId': selectedPeriodId,
                                    if (notesCtrl.text.trim().isNotEmpty)
                                      'notes': notesCtrl.text.trim(),
                                    'deliverableVersionIds': selectedVersionIds
                                        .toList(),
                                    if (isUpdate && token.isNotEmpty)
                                      'concurrencyToken': token,
                                  },
                                );
                                if (sheetCtx.mounted) {
                                  Navigator.pop(sheetCtx, true);
                                }
                              } catch (e) {
                                if (!sheetCtx.mounted) return;
                                setSheet(() {
                                  saving = false;
                                  sheetError = errorText(e);
                                });
                              }
                            },
                      child: Text(saving ? 'Đang lưu…' : 'Lưu gói cuối'),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (sheetError != null) ...[
                    AcademicNotice(
                      message: sheetError!,
                      tone: NoticeTone.problem,
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (periods.isNotEmpty) ...[
                    DropdownButtonFormField<int>(
                      initialValue:
                          periods.any((p) => idOf(p) == selectedPeriodId)
                          ? selectedPeriodId
                          : idOf(periods.first),
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Đợt nộp cuối kỳ *',
                      ),
                      items: [
                        for (final p in periods)
                          DropdownMenuItem<int>(
                            value: idOf(p),
                            child: Text(
                              textOf(p, 'name', 'Đợt nộp cuối kỳ'),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: saving
                          ? null
                          : (v) => setSheet(() => selectedPeriodId = v),
                    ),
                    const SizedBox(height: 10),
                  ],
                  const Text(
                    'Chọn phiên bản sản phẩm đưa vào gói cuối:',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (candidates.isEmpty)
                    const AcademicNotice(
                      tone: NoticeTone.waiting,
                      message: 'Chưa có phiên bản sản phẩm bàn giao nào được tải lên. Hãy nộp phiên bản ở mục Sản phẩm trước.',
                    )
                  else
                    for (final c in candidates)
                      Builder(
                        builder: (_) {
                          final vid =
                              (c['deliverableVersionId'] as num?)?.toInt() ?? 0;
                          final checked = selectedVersionIds.contains(vid);
                          return CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: checked,
                            onChanged: saving
                                ? null
                                : (v) => setSheet(() {
                                    if (v == true) {
                                      selectedVersionIds.add(vid);
                                    } else {
                                      selectedVersionIds.remove(vid);
                                    }
                                  }),
                            title: Text(textOf(c, 'title', 'Sản phẩm')),
                            subtitle: Text(
                              'v${c['versionNumber'] ?? 1} · ${statusText(c['versionStatus'])}',
                            ),
                          );
                        },
                      ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLength: 2000,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú gói bàn giao cuối (tùy chọn)',
                      hintText: 'Tóm tắt phiên bản nộp và hướng dẫn cài đặt…',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (saved == true && mounted) {
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      setState(() {
        _failed = false;
        _notice = 'Đã lưu bản nháp gói bàn giao cuối kỳ.';
        _revision++;
      });
    }
  }

  Future<void> _deptStaffLockOverride(
    Json lockStatus, {
    required bool forceLock,
  }) async {
    if (_saving) return;
    final decision = await showImpactDiffSheet(
      context,
      title: forceLock
          ? 'Khóa cưỡng chế gói cuối (Bộ môn)?'
          : 'Mở lại gói cuối kỳ (Bộ môn)?',
      summary: forceLock
          ? 'Cán bộ Bộ môn chốt bản cuối trong trường hợp đặc biệt và ghi nhận lý do vào nhật ký học vụ.'
          : 'Mở khóa lại gói cuối đã chốt để nhóm và GVHD cập nhật lại bản bàn giao.',
      beforeLabel: statusText(
        textOf(lockStatus, 'lockWorkflowStatus', forceLock ? 'OPEN' : 'LOCKED'),
      ),
      afterLabel: forceLock ? 'Đã khóa cưỡng chế' : 'Đang mở',
      consequences: forceLock
          ? const [
              'Sinh mã kiểm chứng toàn vẹn cố định cho bản bàn giao hiện tại.',
              'Lý do khóa cưỡng chế hiển thị công khai trong hồ sơ đồ án.',
            ]
          : const [
              'Gỡ khóa hiện tại và cho phép nhóm nộp duyệt lại từ đầu.',
              'Mọi thao tác được lưu vết kiểm toán Bộ môn.',
            ],
      confirmLabel: forceLock ? 'Khóa cưỡng chế' : 'Mở lại gói cuối',
      dangerous: true,
      confirmIntent: ActionIntent.danger,
      requireReason: true,
      minReasonLength: 10,
      reasonLabel: forceLock ? 'Lý do khóa cưỡng chế *' : 'Lý do mở lại gói *',
      reasonHint: 'Ghi rõ lý do nghiệp vụ (tối thiểu 10 ký tự)',
    );
    if (!mounted || decision == null || !decision.confirmed) return;
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      final token =
          lockStatus['concurrencyToken'] ?? lockStatus['draftConcurrencyToken'];
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/final-submission/${forceLock ? 'force-lock' : 'reopen'}',
        method: 'POST',
        body: {
          'reason': decision.reason ?? '',
          if (token is String && token.isNotEmpty) 'concurrencyToken': token,
        },
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = forceLock
              ? 'Đã khóa cưỡng chế gói bàn giao cuối kỳ.'
              : 'Đã mở lại gói bàn giao cuối kỳ.';
          _revision++;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(e);
          _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _copySha256(String sha256) async {
    await Clipboard.setData(ClipboardData(text: sha256));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    setState(() {
      _copiedSha = true;
      _failed = false;
      _notice = 'Đã sao chép đầy đủ mã kiểm chứng toàn vẹn (64 ký tự).';
    });
  }

  Future<void> _requestConfirmation(Json lockStatus) async {
    if (_saving) return;
    final decision = await showImpactDiffSheet(
      context,
      title: 'Gửi duyệt phiên bản cuối?',
      summary: 'Gói bàn giao cuối kỳ sẽ chuyển sang bước kiểm tra của Mentor MKT (nếu liên ngành) và GVHD Chính.',
      beforeLabel: 'Đang mở',
      afterLabel: 'Chờ xác nhận cuối kỳ',
      consequences: const [
        'Nhóm tạm ngừng chỉnh sửa gói bàn giao trong thời gian chờ xác nhận.',
        'Đồ án cần đạt Chặng 3 và hoàn tất đánh giá chéo Mốc 4.',
      ],
      confirmLabel: 'Gửi duyệt phiên bản cuối',
      confirmIntent: ActionIntent.primary,
    );
    if (!mounted || decision == null || !decision.confirmed) return;

    setState(() {
      _saving = true;
      _notice = null;
      _serverBlockers = const [];
    });
    try {
      final token =
          lockStatus['draftConcurrencyToken'] ?? lockStatus['concurrencyToken'];
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/final-submission/request-lock',
        method: 'POST',
        body: {
          if (token is String && token.isNotEmpty) 'concurrencyToken': token,
        },
      );
      HapticFeedback.mediumImpact();
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã gửi gói bàn giao cuối kỳ thành công.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          _serverBlockers = error is ApiException
              ? error.blockingRequirements
              : const [];
          _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _mentorReviewDecision(
    Json lockStatus, {
    required bool approve,
    String? reviewConcurrencyToken,
  }) async {
    if (_saving) return;
    final decision = await showImpactDiffSheet(
      context,
      title: approve ? 'Xác nhận phần MKT đạt?' : 'Trả gói bàn giao về nhóm?',
      summary: approve
          ? 'Xác nhận phần tài liệu Marketing đã đạt yêu cầu để chuyển sang GVHD Chính xác nhận phiên bản cuối.'
          : 'Mở lại gói bàn giao để nhóm chỉnh sửa phần MKT theo góp ý của bạn.',
      beforeLabel: 'Chờ Mentor MKT kiểm tra',
      afterLabel: approve ? 'Chờ GVHD Xác nhận' : 'Đang mở',
      consequences: approve
          ? const [
              'Trạng thái chuyển sang Chờ GVHD Chính xác nhận phiên bản cuối.',
              'GVHD Chính và nhóm sẽ nhận thông báo ngay lập tức.',
            ]
          : const [
              'Nhóm mở lại bản nháp để bổ sung phần MKT theo lý do bạn nhập.',
            ],
      confirmLabel: approve ? 'Xác nhận phần MKT đạt' : 'Trả về sửa',
      dangerous: !approve,
      confirmIntent: approve ? ActionIntent.confirm : ActionIntent.danger,
      requireReason: !approve,
      minReasonLength: 10,
      reasonLabel: approve ? 'Ghi chú kiểm tra MKT' : 'Lý do trả về sửa',
      reasonHint: approve
          ? 'Ghi chú ngắn (không bắt buộc)'
          : 'Nêu rõ mục MKT cần nhóm chỉnh sửa (tối thiểu 10 ký tự)',
    );
    if (!mounted || decision == null || !decision.confirmed) return;

    setState(() {
      _saving = true;
      _notice = null;
      _serverBlockers = const [];
    });
    try {
      final mentorReviews = lockStatus['mentorReviews'] is List
          ? recordsOf(lockStatus['mentorReviews'])
          : const <Json>[];
      // For multi-mentor projects, send ONLY this mentor's review concurrencyToken
      // rather than overwriting with draftConcurrencyToken.
      final token =
          (reviewConcurrencyToken != null && reviewConcurrencyToken.isNotEmpty)
          ? reviewConcurrencyToken
          : (mentorReviews.isEmpty
                ? (lockStatus['draftConcurrencyToken'] ??
                      lockStatus['concurrencyToken'])
                : null);
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/final-submission/mentor-review',
        method: 'POST',
        body: {
          'decision': approve ? 'APPROVE_MENTOR_CHECK' : 'RETURN_TO_OPEN',
          if (decision.reason != null) 'notes': decision.reason,
          if (token is String && token.isNotEmpty) 'concurrencyToken': token,
        },
      );
      HapticFeedback.mediumImpact();
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = approve
              ? 'Đã xác nhận phần MKT đạt và chuyển sang GVHD Chính.'
              : 'Đã trả gói bàn giao về nhóm chỉnh sửa.';
          _revision++;
        });
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          _serverBlockers = error.blockingRequirements;
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _supervisorDecision(
    Json lockStatus, {
    required bool confirmFinal,
  }) async {
    if (_saving) return;
    final decision = await showImpactDiffSheet(
      context,
      title: confirmFinal
          ? 'Xác nhận phiên bản cuối?'
          : 'Trả hồ sơ về nhóm chỉnh sửa?',
      summary: confirmFinal
          ? 'Xác nhận bản cuối bất biến và gửi liên kết EduNext để nhóm nộp bài chính thức.'
          : 'Mở lại gói hồ sơ để nhóm sinh viên bổ sung hoặc chỉnh sửa các mục còn thiếu.',
      beforeLabel: 'Chờ GVHD Xác nhận',
      afterLabel: confirmFinal ? 'Đã xác nhận' : 'Đang mở',
      consequences: confirmFinal
          ? const [
              'Phiên bản cuối được cố định bằng mã kiểm chứng toàn vẹn.',
              'Hệ thống gửi thông báo kèm liên kết EduNext cho nhóm sinh viên.',
            ]
          : const [
              'Gói hồ sơ trở về trạng thái Đang mở và nhóm nhận lý do cần sửa.',
              'Trưởng nhóm gửi duyệt lại sau khi bổ sung xong.',
            ],
      confirmLabel: confirmFinal ? 'Xác nhận phiên bản cuối' : 'Trả về sửa',
      dangerous: !confirmFinal,
      confirmIntent: confirmFinal ? ActionIntent.confirm : ActionIntent.danger,
      requireReason: !confirmFinal,
      minReasonLength: 10,
      reasonLabel: confirmFinal ? 'Ghi chú xác nhận' : 'Lý do trả về sửa',
      reasonHint: confirmFinal
          ? 'Ghi chú ngắn (không bắt buộc)'
          : 'Nêu rõ mục cần nhóm bổ sung (tối thiểu 10 ký tự)',
    );
    if (!mounted || decision == null || !decision.confirmed) return;

    setState(() {
      _saving = true;
      _notice = null;
      _serverBlockers = const [];
    });
    try {
      final token =
          lockStatus['draftConcurrencyToken'] ?? lockStatus['concurrencyToken'];
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/final-submission/supervisor-lock',
        method: 'POST',
        body: {
          'decision': confirmFinal ? 'LOCK' : 'RETURN_TO_OPEN',
          if (decision.reason != null) 'notes': decision.reason,
          if (token is String && token.isNotEmpty) 'concurrencyToken': token,
        },
      );
      HapticFeedback.mediumImpact();
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = confirmFinal
              ? 'Đã xác nhận phiên bản cuối thành công và gửi link EduNext cho nhóm.'
              : 'Đã trả hồ sơ về nhóm chỉnh sửa.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          _serverBlockers = error is ApiException
              ? error.blockingRequirements
              : const [];
          _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveEdunextReceipt() async {
    if (_savingReceipt) return;
    final code = _receiptCodeCtrl.text.trim();
    final url = _receiptUrlCtrl.text.trim();
    if (code.isEmpty && url.isEmpty) {
      setState(() {
        _failed = true;
        _notice = 'Nhập mã biên nhận hoặc đường dẫn bài nộp trên EduNext.';
      });
      return;
    }
    if (url.isNotEmpty &&
        (externalUri(url) == null ||
            !url.toLowerCase().startsWith('https://'))) {
      setState(() {
        _failed = true;
        _notice = 'Đường dẫn EduNext phải dùng giao thức bảo mật https://.';
      });
      return;
    }
    setState(() {
      _savingReceipt = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/final-submission/edunext-receipt',
        method: 'PATCH',
        body: {
          if (code.isNotEmpty) 'receiptCode': code,
          if (url.isNotEmpty) 'submissionUrl': url,
        },
      );
      HapticFeedback.mediumImpact();
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã lưu biên nhận nộp bài EduNext.';
          _revision++;
        });
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _savingReceipt = false);
    }
  }

  Future<void> _openEduNext(String rawUrl) async {
    final uri = externalUri(rawUrl) ?? externalUri(defaultEduNextPortalUrl);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể mở cổng EduNext.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể mở cổng EduNext.')),
        );
      }
    }
  }

  List<String> _extractBlockers(Json lockStatus, Json? checklist) {
    final out = <String>[..._serverBlockers];
    void addAll(Object? raw) {
      if (raw is! List) return;
      for (final item in raw) {
        final text = item is String
            ? item.trim()
            : item is Json
            ? textOf(item, 'message', textOf(item, 'code', '')).trim()
            : '';
        if (text.isNotEmpty && !out.contains(text)) out.add(text);
      }
    }

    addAll(lockStatus['blockers']);
    addAll(lockStatus['blockingRequirements']);
    addAll(checklist?['blockers']);
    addAll(checklist?['blockingRequirements']);
    return out;
  }

  /// Classifies a final handover item into `COMMON`, `MKT`, or `IT` based on
  /// backend scope/major metadata with safe keyword fallback.
  String _classifyDisciplineGroup(Json item, Map<int, Json> deliverablesById) {
    final delivId = (item['deliverableId'] as num?)?.toInt() ?? 0;
    final delivMeta = deliverablesById[delivId];
    final combined = [
      textOf(item, 'evidenceScope', ''),
      textOf(item, 'scope', ''),
      textOf(item, 'majorCode', ''),
      textOf(item, 'discipline', ''),
      if (delivMeta != null) textOf(delivMeta, 'evidenceScope', ''),
      if (delivMeta != null) textOf(delivMeta, 'deliverableType', ''),
    ].join(' ').toUpperCase();

    if (combined.contains('MKT') || combined.contains('MARKETING')) {
      return 'MKT';
    }
    if (combined.contains('SE') ||
        combined.contains('IT') ||
        combined.contains('SOFTWARE') ||
        combined.contains('TECH')) {
      return 'IT';
    }
    if (combined.contains('COMMON') || combined.contains('INTEGRATION')) {
      return 'COMMON';
    }
    // Check item title when explicit scope isn't present in payload.
    final title = textOf(item, 'title', '').toUpperCase();
    if (title.contains('MKT') ||
        title.contains('MARKETING') ||
        title.contains('TRUYỀN THÔNG') ||
        title.contains('CHIẾN DỊCH') ||
        title.contains('THỊ TRƯỜNG')) {
      return 'MKT';
    }
    if (title.contains('SRS') ||
        title.contains('SOURCE') ||
        title.contains('MÃ NGUỒN') ||
        title.contains('KIẾN TRÚC') ||
        title.contains('DATABASE') ||
        title.contains('API') ||
        title.contains('TEST')) {
      return 'IT';
    }
    return 'COMMON';
  }

  Widget _buildDraftItemCard(
    Json item,
    String groupKey,
    Map<int, Json> fileAnnotationSummaries,
  ) {
    final files = item['files'] is List
        ? recordsOf(item['files'])
        : const <Json>[];
    final versionLabel =
        'v${item['versionNumber'] ?? 1} · ${statusText(item['versionStatus'])}';
    final scopeMeta = '${files.length} tệp đính kèm';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (groupKey == 'MKT')
                  const MajorTag('MKT', code: 'MKT')
                else if (groupKey == 'IT')
                  const MajorTag('IT', code: 'SE')
                else
                  const StatusBadge('Chung', tone: StatusTone.info),
                StatusBadge(
                  versionLabel,
                  tone: StatusBadge.toneForStatus(
                    item['versionStatus'] as String?,
                  ),
                ),
                if (item['wasRequired'] == true)
                  const StatusBadge('Bắt buộc', tone: StatusTone.neutral),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              textOf(item, 'title', 'Sản phẩm bàn giao'),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              scopeMeta,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textMuted,
              ),
            ),
            if (files.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final file in files)
                Builder(
                  builder: (context) {
                    final fileId = idOf(file);
                    final fileName = textOf(file, 'fileName', 'Tệp đính kèm');
                    final contentType = file['contentType'] as String?;
                    final scanStatus = file['scanStatus'] as String?;
                    final sizeBytes =
                        (file['sizeBytes'] ?? file['fileSizeBytes']) as num?;
                    return AcademicFileRow(
                      key: ValueKey('final-lock-file-$fileId'),
                      fileName: fileName,
                      contentType: contentType,
                      sizeBytes: sizeBytes,
                      scanStatus: scanStatus,
                      annotationBadge: buildAnnotationSummaryBadge(
                        fileAnnotationSummaries[fileId],
                      ),
                      onTap: fileId > 0
                          ? () => showSafeDocumentPreviewSheet(
                              context,
                              auth: widget.auth,
                              fileName: fileName,
                              contentType: contentType,
                              scanStatus: scanStatus,
                              safePreviewPath:
                                  '/api/v1/files/$fileId/safe-preview',
                              binaryDownloadPath:
                                  '/api/v1/files/$fileId/download',
                              streamPdfFileId: fileId,
                              onOpenDocumentAnnotations: (jump) async {
                                final changed =
                                    await showDocumentAnnotationsSheet(
                                      context,
                                      onJump: jump,
                                      auth: widget.auth,
                                      projectId: widget.projectId,
                                      targetType: 'PROJECT_FILE',
                                      targetId: fileId,
                                      documentTitle: fileName,
                                    );
                                if (changed && mounted) {
                                  setState(() => _revision++);
                                }
                              },
                            )
                          : null,
                    );
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bàn giao cuối kỳ')),
    body: RemotePage<_FinalHandoverData>(
      title: 'Bàn giao cuối kỳ',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, data, refresh) {
        final lockStatus = data.lockStatus;
        final status = textOf(
          lockStatus,
          'lockWorkflowStatus',
          textOf(
            lockStatus,
            'status',
            textOf(lockStatus, 'lockStatus', 'OPEN'),
          ),
        ).toUpperCase();
        final projectStatus = textOf(
          lockStatus,
          'projectStatus',
          'ACTIVE',
        ).toUpperCase();
        final projectActive = projectStatus == 'ACTIVE';
        final isPendingMentor = status == 'PENDING_MENTOR_CHECK';
        final isPendingSupervisor = status == 'PENDING_SUPERVISOR_LOCK';
        final isConfirmed = status == 'LOCKED';

        final boxVotingStatus = textOf(
          lockStatus,
          'boxVotingStatus',
          '',
        ).toUpperCase();
        final boxVotingIncomplete =
            boxVotingStatus.isNotEmpty &&
            !const {
              'CLOSED',
              'CLOSED_BY_OVERRIDE',
              'EXEMPT',
            }.contains(boxVotingStatus);

        final mentorReviews = lockStatus['mentorReviews'] is List
            ? recordsOf(lockStatus['mentorReviews'])
            : const <Json>[];
        final hasMentorStep = mentorReviews.isNotEmpty || isPendingMentor;

        final myId = widget.auth.user?.id;
        Json? myPendingMentorReview;
        var isAssignedMentorReviewer = false;
        for (final r in mentorReviews) {
          final dec = textOf(r, 'decision', '').toUpperCase();
          final reviewerId = (r['reviewerUserId'] as num?)?.toInt();
          if (myId != null && reviewerId == myId) {
            isAssignedMentorReviewer = true;
          }
          if (dec == 'PENDING' &&
              ((myId != null && reviewerId == myId) ||
                  lockStatus['canMentorReview'] == true)) {
            myPendingMentorReview = r;
          }
        }
        final roleCtx = data.roleContext;
        final hasResolvedSup =
            roleCtx.isPrimarySupervisor ||
            roleCtx.isDisciplineMentor ||
            roleCtx.isStageReviewer ||
            roleCtx.primarySupervisorName != null;
        final isMentorMktActor =
            _isLecturer &&
            isPendingMentor &&
            (myPendingMentorReview != null ||
                (mentorReviews.isEmpty &&
                    (roleCtx.isDisciplineMentor ||
                        lockStatus['canMentorReview'] == true ||
                        lockStatus['isDisciplineMentor'] == true)));

        final isPrimarySupervisor =
            _isLecturer &&
            !roleCtx.isStageReviewer &&
            !isMentorMktActor &&
            !isAssignedMentorReviewer &&
            (hasResolvedSup
                ? roleCtx.isPrimarySupervisor
                : (lockStatus['isPrimarySupervisor'] != false &&
                      lockStatus['isDisciplineMentor'] != true));
        final canSupervisorConfirm =
            isPrimarySupervisor &&
            isPendingSupervisor &&
            lockStatus['canSupervisorLock'] != false;
        final supervisorBlockedByMentor =
            isPrimarySupervisor && isPendingMentor;

        final externalPortals = lockStatus['externalPortals'] is Json
            ? lockStatus['externalPortals'] as Json
            : const <String, dynamic>{};
        final edunextUrl = textOf(
          externalPortals,
          'eduNextUrl',
          defaultEduNextPortalUrl,
        );
        final flmUrl = textOf(externalPortals, 'flmUrl', '');
        final edunextReceipt = lockStatus['edunextReceipt'] is Json
            ? lockStatus['edunextReceipt'] as Json
            : null;
        final receiptSubmittedAt = edunextReceipt?['submittedAt'];
        final submissionCycle =
            (lockStatus['submissionCycle'] ?? lockStatus['cycleNumber'])
                as num?;
        final lockRequestedAt = lockStatus['lockRequestedAt'];
        final lastReturnedAt = lockStatus['lastReturnedAt'];
        final forceLockReason = textOf(lockStatus, 'forceLockReason', '');
        final checklistDeadline =
            data.checklist?['deadline'] ??
            data.checklist?['submissionDeadline'];
        final isLeadDeptStaff = roleCtx.isLeadDepartmentStaff;
        final offline = OfflineReadOnlyScope.isOfflineOf(context);

        final sha256 = textOf(
          lockStatus,
          'manifestSha256',
          textOf(lockStatus, 'finalManifestSha256', ''),
        );

        final blockers = _extractBlockers(lockStatus, data.checklist);
        final lastReturnReason = textOf(lockStatus, 'lastReturnReason', '');
        final draftItems = lockStatus['draftItems'] is List
            ? recordsOf(lockStatus['draftItems'])
            : const <Json>[];
        final checklistItems = data.checklist?['items'] is List
            ? recordsOf(data.checklist!['items'])
            : const <Json>[];
        final checklistAllowsSubmit =
            data.checklist == null ||
            (data.checklist!['canSubmit'] != false &&
                data.checklist!['canRequestLock'] != false);
        final hasResolvedTeam = roleCtx.teamMembers.isNotEmpty;
        final canStudentRequest =
            _isStudent &&
            (!hasResolvedTeam || roleCtx.isTeamLeader) &&
            projectActive &&
            status == 'OPEN' &&
            !boxVotingIncomplete &&
            lockStatus['canRequestLock'] != false &&
            checklistAllowsSubmit;

        final commonItems = <Json>[];
        final mktItems = <Json>[];
        final itItems = <Json>[];
        for (final item in draftItems) {
          switch (_classifyDisciplineGroup(item, data.deliverablesById)) {
            case 'MKT':
              mktItems.add(item);
            case 'IT':
              itItems.add(item);
            default:
              commonItems.add(item);
          }
        }
        final hasMultipleGroups =
            [commonItems, mktItems, itItems].where((g) => g.isNotEmpty).length >
            1;

        final actorRoleLabel = isMentorMktActor || isAssignedMentorReviewer
            ? 'Mentor Marketing'
            : isPrimarySupervisor
            ? 'GVHD Chính'
            : roleCtx.isStageReviewer
            ? 'Phản biện Chặng'
            : _isStudent
            ? (roleCtx.isTeamLeader ? 'Trưởng nhóm' : 'Thành viên')
            : (widget.auth.user?.roles.isNotEmpty == true
                  ? roleDisplayName(widget.auth.user!.roles.first)
                  : '');
        final trackLabel = data.inferredTrackCode.isNotEmpty
            ? data.inferredTrackCode
            : textOf(
                lockStatus,
                'trackCode',
                hasMentorStep ? 'IT_MKT' : '',
              ).toUpperCase();

        return [
          if (actorRoleLabel.isNotEmpty) ...[
            PmsV1RoleHeader(
              avatar: InitialsAvatar(
                name: widget.auth.user?.fullName ?? 'AI-PMS',
                size: 40,
              ),
              title: widget.auth.user?.fullName ?? 'Xác nhận bản cuối',
              roleLabel: actorRoleLabel,
              subtitle: trackLabel == 'IT_MKT'
                  ? 'Đồ án liên ngành IT & Marketing'
                  : trackLabel == 'MKT_ONLY'
                  ? 'Đồ án chuyên ngành Marketing'
                  : trackLabel == 'IT_ONLY'
                  ? 'Đồ án chuyên ngành Công nghệ thông tin'
                  : null,
            ),
            const SizedBox(height: 14),
          ],
          AnimatedSwitcher(
            duration: AppMotion.duration(context, AppMotion.standard),
            switchInCurve: AppMotion.enter,
            switchOutCurve: AppMotion.exit,
            child: PmsV1Section(
              key: ValueKey('handover-stepper-$status-$hasMentorStep'),
              title: 'Quy trình xác nhận',
              action: StatusBadge(
                statusText(status),
                tone: StatusBadge.toneForStatus(status),
              ),
              child: VisualFlowStepper(
                key: const Key('final-handover-visual-stepper'),
                steps: [
                  FlowStepNode(
                    label: 'Box Voting & Gửi gói',
                    state: isPendingMentor || isPendingSupervisor || isConfirmed
                        ? FlowStepState.completed
                        : boxVotingIncomplete
                        ? FlowStepState.blocked
                        : FlowStepState.active,
                  ),
                  if (hasMentorStep)
                    FlowStepNode(
                      label: 'Mentor MKT kiểm tra',
                      state: isPendingSupervisor || isConfirmed
                          ? FlowStepState.completed
                          : isPendingMentor
                          ? FlowStepState.active
                          : FlowStepState.pending,
                    ),
                  FlowStepNode(
                    label: 'GVHD Xác nhận & EduNext',
                    state: isConfirmed
                        ? FlowStepState.completed
                        : isPendingSupervisor
                        ? FlowStepState.active
                        : FlowStepState.pending,
                  ),
                ],
              ),
            ),
          ),
          if (submissionCycle != null ||
              lockRequestedAt != null ||
              checklistDeadline != null ||
              flmUrl.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (submissionCycle != null)
                  StatusBadge(
                    'Lần nộp thứ $submissionCycle',
                    tone: StatusTone.info,
                  ),
                if (lockRequestedAt != null)
                  StatusBadge(
                    'Gửi duyệt: ${displayDate(lockRequestedAt)}',
                    tone: StatusTone.neutral,
                  ),
                if (checklistDeadline != null)
                  StatusBadge(
                    'Hạn cuối: ${displayDate(checklistDeadline)}',
                    tone: StatusTone.warning,
                  ),
                if (externalUri(flmUrl) != null)
                  OutlinedButton.icon(
                    key: const Key('final-open-flm-btn'),
                    onPressed: () => _openEduNext(flmUrl),
                    icon: const Icon(Icons.description_outlined, size: 16),
                    label: const Text('Biểu mẫu FLM ↗'),
                  ),
              ],
            ),
          ],
          if (forceLockReason.isNotEmpty) ...[
            const SizedBox(height: 12),
            AttentionBanner(
              title: 'Gói bàn giao đã được Bộ môn khóa cưỡng chế',
              message: forceLockReason,
              icon: Icons.admin_panel_settings_outlined,
              tone: NoticeTone.info,
            ),
          ],
          if (sha256.isNotEmpty) ...[
            const SizedBox(height: 12),
            Surface(
              key: const Key('final-sha256-card'),
              color: AppColors.surface,
              borderColor: AppColors.infoBorder,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.fingerprint,
                            size: 18,
                            color: AppColors.primary,
                          ),
                          SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Mã kiểm chứng toàn vẹn (64 ký tự)',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.text,
                              ),
                            ),
                          ),
                        ],
                      ),
                      OutlinedButton.icon(
                        key: const Key('copy-sha256-btn'),
                        onPressed: () => _copySha256(sha256),
                        icon: Icon(
                          _copiedSha ? Icons.check : Icons.copy_outlined,
                          size: 16,
                        ),
                        label: Text(_copiedSha ? 'Đã sao chép' : 'Sao chép mã'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: SelectableBody(
                      sha256,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        fontFamily: 'monospace',
                        color: AppColors.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (_notice != null) ...[
            FeedbackBanner(_notice!, failed: _failed),
            const SizedBox(height: 12),
          ],
          if (lastReturnReason.isNotEmpty) ...[
            AttentionBanner(
              title: lastReturnedAt != null
                  ? 'Gói bàn giao trả về sửa · ${displayDate(lastReturnedAt)}'
                  : 'Gói bàn giao vừa được trả về chỉnh sửa',
              message: lastReturnReason,
              icon: Icons.reply_outlined,
              tone: NoticeTone.waiting,
            ),
            const SizedBox(height: 12),
          ],
          if (_isStudent && boxVotingIncomplete && status == 'OPEN') ...[
            Surface(
              key: const Key('box-voting-gate-card'),
              color: AppColors.warningBg,
              borderColor: AppColors.warningBorder,
              accentColor: AppColors.warning,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Chưa hoàn tất Champion Box Voting',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.warning,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Cả nhóm cần hoàn tất đánh giá chéo Mốc 4 trước khi gửi gói cuối kỳ.',
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppColors.textSoft,
                    ),
                  ),
                  const SizedBox(height: 10),
                  AcademicAction(
                    buttonKey: const Key('goto-box-voting-btn'),
                    label: 'Đi bỏ phiếu Box Voting',
                    intent: ActionIntent.primary,
                    glyph: const Icon(Icons.how_to_vote_outlined, size: 18),
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => PeerEvaluationScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            onChanged: widget.onChanged ?? () {},
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (blockers.isNotEmpty) ...[
            ContextualBlockerBanner(
              title: 'Điều kiện đang chặn bàn giao cuối kỳ',
              blockers: blockers,
            ),
            const SizedBox(height: 12),
          ],
          if (mentorReviews.isNotEmpty) ...[
            const SectionHeader(
              'Trạng thái kiểm tra Mentor MKT',
              icon: Icons.fact_check_outlined,
            ),
            const SizedBox(height: 8),
            for (final rev in mentorReviews)
              RecordTile(
                title: textOf(rev, 'reviewerName', 'Mentor MKT'),
                icon: Icons.person_outline,
                badge: statusText(rev['decision'] ?? 'PENDING'),
                badgeTone: StatusBadge.toneForStatus(
                  rev['decision'] as String?,
                ),
                secondaryBadge: textOf(rev, 'majorCode', '').isNotEmpty
                    ? textOf(rev, 'majorCode')
                    : null,
                subtitle: [
                  if (textOf(rev, 'feedbackNotes', '').isNotEmpty)
                    textOf(rev, 'feedbackNotes'),
                  if (rev['reviewedAt'] != null)
                    'Cập nhật: ${displayDate(rev['reviewedAt'])}',
                ].join('\n'),
              ),
            const SizedBox(height: 8),
          ],
          if (_isStudent &&
              (!hasResolvedTeam || roleCtx.isTeamLeader) &&
              status == 'OPEN' &&
              projectActive &&
              !offline) ...[
            OutlinedButton.icon(
              key: const Key('student-edit-final-draft-btn'),
              onPressed: _saving
                  ? null
                  : () => _openFinalDraftEditorSheet(data.deliverablesById),
              icon: const Icon(Icons.edit_document, size: 18),
              label: const Text('Soạn / cập nhật gói bàn giao cuối'),
            ),
            const SizedBox(height: 10),
          ],
          if (canStudentRequest) ...[
            AcademicAction(
              buttonKey: const Key('student-request-lock-btn'),
              label: _saving ? 'Đang gửi duyệt…' : 'Gửi duyệt phiên bản cuối',
              intent: ActionIntent.primary,
              glyph: const Icon(Icons.send_outlined, size: 18),
              loading: _saving,
              onPressed: () => _requestConfirmation(lockStatus),
            ),
            const SizedBox(height: 16),
          ],
          if (isLeadDeptStaff && !offline) ...[
            Surface(
              key: const Key('dept-staff-lock-override-card'),
              accentColor: AppColors.warning,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Quyền điều phối Bộ môn',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isConfirmed
                        ? 'Mở khóa lại gói bàn giao trong trường hợp đặc biệt có lý do hợp lệ.'
                        : 'Khóa cưỡng chế gói bàn giao hiện tại khi nhóm/GVHD không thể thao tác đúng hạn.',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: Key(
                      isConfirmed
                          ? 'dept-reopen-final-btn'
                          : 'dept-force-lock-final-btn',
                    ),
                    onPressed: _saving
                        ? null
                        : () => _deptStaffLockOverride(
                            lockStatus,
                            forceLock: !isConfirmed,
                          ),
                    icon: Icon(
                      isConfirmed
                          ? Icons.lock_open_outlined
                          : Icons.gpp_maybe_outlined,
                      size: 18,
                    ),
                    label: Text(
                      isConfirmed ? 'Mở lại gói cuối' : 'Khóa cưỡng chế',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (isMentorMktActor) ...[
            Surface(
              key: const Key('mentor-mkt-action-card'),
              accentColor: AppColors.tagMkt,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Kiểm tra phần MKT (Mentor MKT)',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      MajorTag('MKT', code: 'MKT'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Mở xem trước các tệp Chung & MKT bên dưới rồi xác nhận đạt hoặc trả về nhóm sửa.',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 14),
                  AcademicAction(
                    buttonKey: const Key('mentor-approve-mkt-btn'),
                    label: _saving ? 'Đang xử lý…' : 'Xác nhận phần MKT đạt',
                    intent: ActionIntent.confirm,
                    loading: _saving,
                    onPressed: () => _mentorReviewDecision(
                      lockStatus,
                      approve: true,
                      reviewConcurrencyToken:
                          myPendingMentorReview?['concurrencyToken'] as String?,
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const Key('mentor-return-open-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      backgroundColor: Colors.transparent,
                      side: const BorderSide(color: AppColors.dangerBorder),
                      minimumSize: const Size(0, AcademicTokens.minTouch),
                    ),
                    onPressed: _saving
                        ? null
                        : () => _mentorReviewDecision(
                            lockStatus,
                            approve: false,
                            reviewConcurrencyToken:
                                myPendingMentorReview?['concurrencyToken']
                                    as String?,
                          ),
                    icon: const Icon(Icons.undo_outlined, size: 18),
                    label: const Text('Trả về sửa'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (supervisorBlockedByMentor || canSupervisorConfirm) ...[
            Surface(
              key: const Key('supervisor-confirm-card'),
              accentColor: supervisorBlockedByMentor
                  ? AppColors.warning
                  : AppColors.confirm,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Quyết định của GVHD Chính',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  if (supervisorBlockedByMentor)
                    const AcademicNotice(
                      tone: NoticeTone.waiting,
                      message: 'Đang chờ Mentor MKT xác nhận phần MKT trước khi GVHD Chính xác nhận phiên bản cuối.',
                    )
                  else
                    const Text(
                      'Mở xem trước hồ sơ bên dưới trước khi xác nhận phiên bản cuối hoặc trả về sửa.',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  const SizedBox(height: 14),
                  AcademicAction(
                    buttonKey: const Key('supervisor-lock-final-btn'),
                    label: _saving ? 'Đang xử lý…' : 'Xác nhận phiên bản cuối',
                    intent: ActionIntent.confirm,
                    loading: _saving,
                    onPressed: supervisorBlockedByMentor
                        ? null
                        : () => _supervisorDecision(
                            lockStatus,
                            confirmFinal: true,
                          ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const Key('supervisor-return-open-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      backgroundColor: Colors.transparent,
                      side: const BorderSide(color: AppColors.dangerBorder),
                      minimumSize: const Size(0, AcademicTokens.minTouch),
                    ),
                    onPressed: _saving
                        ? null
                        : () => _supervisorDecision(
                            lockStatus,
                            confirmFinal: false,
                          ),
                    icon: const Icon(Icons.undo_outlined, size: 18),
                    label: const Text('Trả về sửa'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (isConfirmed) ...[
            Surface(
              key: const Key('final-confirmed-edunext-card'),
              color: AppColors.successBg,
              borderColor: AppColors.successBorder,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: CheckmarkDrawBadge(
                      semanticLabel: 'Đã xác nhận phiên bản cuối',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Đã xác nhận phiên bản cuối',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.successInk,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Hãy nộp đúng phiên bản này lên cổng EduNext của Trường và dán biên nhận bên dưới.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppColors.textSoft,
                    ),
                  ),
                  const SizedBox(height: 14),
                  AcademicAction(
                    buttonKey: const Key('open-edunext-btn'),
                    label: 'Mở EduNext nộp bài chính thức ↗',
                    intent: ActionIntent.primary,
                    glyph: const Icon(Icons.open_in_new, size: 18),
                    onPressed: () => _openEduNext(edunextUrl),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_isStudent || isPrimarySupervisor) ...[
              FormSectionCard(
                title: 'Biên nhận nộp bài EduNext',
                subtitle: receiptSubmittedAt != null
                    ? 'Đã ghi nhận lúc ${displayDate(receiptSubmittedAt)}'
                    : 'Dán mã biên nhận hoặc đường dẫn xác nhận sau khi nộp',
                icon: Icons.receipt_long_outlined,
                trailing: receiptSubmittedAt != null
                    ? const StatusBadge(
                        'Đã nộp EduNext',
                        tone: StatusTone.success,
                      )
                    : const StatusBadge(
                        'Chờ dán biên nhận',
                        tone: StatusTone.warning,
                      ),
                children: [
                  TextField(
                    key: const Key('edunext-receipt-code-field'),
                    controller: _receiptCodeCtrl,
                    enabled: !_savingReceipt,
                    maxLength: 120,
                    decoration: const InputDecoration(
                      labelText: 'Mã biên nhận EduNext',
                      hintText: 'Ví dụ: EDUNEXT-2026-SE28',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('edunext-receipt-url-field'),
                    controller: _receiptUrlCtrl,
                    enabled: !_savingReceipt,
                    maxLength: 500,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Đường dẫn bài nộp (tùy chọn)',
                      hintText: 'https://fu-edunext.fpt.edu.vn/...',
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('save-edunext-receipt-btn'),
                    onPressed: _savingReceipt ? null : _saveEdunextReceipt,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: Text(
                      _savingReceipt
                          ? 'Đang lưu biên nhận…'
                          : 'Lưu biên nhận EduNext',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ] else if (edunextReceipt != null) ...[
              Surface(
                key: const Key('edunext-receipt-readonly-card'),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'Biên nhận nộp bài EduNext',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        StatusBadge(
                          receiptSubmittedAt != null
                              ? 'Đã nộp EduNext'
                              : 'Chưa có biên nhận',
                          tone: receiptSubmittedAt != null
                              ? StatusTone.success
                              : StatusTone.warning,
                        ),
                      ],
                    ),
                    if (textOf(
                      edunextReceipt,
                      'receiptCode',
                      '',
                    ).isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Mã biên nhận: ${textOf(edunextReceipt, 'receiptCode')}',
                        style: const TextStyle(fontSize: 13.5),
                      ),
                    ],
                    if (receiptSubmittedAt != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Ghi nhận lúc: ${displayDate(receiptSubmittedAt)}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                    if (externalUri(
                          textOf(edunextReceipt, 'submissionUrl', ''),
                        ) !=
                        null) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => _openEduNext(
                          textOf(edunextReceipt, 'submissionUrl', ''),
                        ),
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('Mở bài nộp EduNext ↗'),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
          ],
          if (textOf(lockStatus, 'draftNotes', '').isNotEmpty)
            ContentSection(
              'Ghi chú gói bàn giao',
              textOf(lockStatus, 'draftNotes'),
            ),
          if (checklistItems.isNotEmpty) ...[
            SectionHeader(
              'Danh mục kiểm tra bàn giao',
              trailing: StatusBadge('${checklistItems.length} mục'),
            ),
            const SizedBox(height: 10),
            for (final item in checklistItems)
              Builder(
                builder: (_) {
                  final complete =
                      item['isComplete'] == true ||
                      item['isMet'] == true ||
                      item['passed'] == true;
                  final ver = item['selectedVersionNumber'];
                  final detail = [
                    if (ver != null) 'Phiên bản đã chọn: v$ver',
                    if (textOf(item, 'detail', '').isNotEmpty)
                      textOf(item, 'detail'),
                    if (textOf(item, 'message', '').isNotEmpty)
                      textOf(item, 'message'),
                  ].join(' · ');
                  return RecordTile(
                    title: textOf(
                      item,
                      'title',
                      textOf(item, 'code', 'Hạng mục'),
                    ),
                    icon: complete
                        ? Icons.check_circle_outline
                        : Icons.radio_button_unchecked,
                    badge: complete ? 'Đạt' : 'Chưa đạt',
                    badgeTone: complete
                        ? StatusTone.success
                        : StatusTone.warning,
                    subtitle: detail,
                  );
                },
              ),
            const SizedBox(height: 12),
          ],
          SectionHeader(
            'Hồ sơ trong gói bàn giao cuối',
            trailing: StatusBadge('${draftItems.length} mục'),
          ),
          const SizedBox(height: 10),
          if (draftItems.isEmpty)
            const EmptyStateCard(
              icon: Icons.inventory_2_outlined,
              title: 'Chưa có sản phẩm trong gói bàn giao cuối.',
            )
          else if (!hasMultipleGroups) ...[
            for (final item in draftItems)
              _buildDraftItemCard(
                item,
                _classifyDisciplineGroup(item, data.deliverablesById),
                data.fileAnnotationSummaries,
              ),
          ] else ...[
            if (commonItems.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: SectionHeader(
                  'Chung & Tích hợp',
                  icon: Icons.layers_outlined,
                ),
              ),
              for (final item in commonItems)
                _buildDraftItemCard(
                  item,
                  'COMMON',
                  data.fileAnnotationSummaries,
                ),
              const SizedBox(height: 8),
            ],
            if (mktItems.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: SectionHeader(
                  'Phần Marketing (MKT)',
                  icon: Icons.campaign_outlined,
                ),
              ),
              for (final item in mktItems)
                _buildDraftItemCard(item, 'MKT', data.fileAnnotationSummaries),
              const SizedBox(height: 8),
            ],
            if (itItems.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: SectionHeader(
                  'Phần Kỹ thuật (IT)',
                  icon: Icons.code_outlined,
                ),
              ),
              for (final item in itItems)
                _buildDraftItemCard(item, 'IT', data.fileAnnotationSummaries),
            ],
          ],
        ];
      },
    ),
  );
}
