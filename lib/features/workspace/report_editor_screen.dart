import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../core/upload_policy_helper.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import 'weekly_focus_screen.dart';
import 'workspace_models.dart';

/// Quick progress report composer backed by `/progress-reports/prefill`,
/// create/update draft, and submit with concurrency & 409 lock handling.
class ReportEditorScreen extends StatefulWidget {
  const ReportEditorScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.existingReport,
    this.initialPeriodId,
  });

  final AuthController auth;
  final int projectId;
  final Json? existingReport;
  final int? initialPeriodId;

  @override
  State<ReportEditorScreen> createState() => _ReportEditorScreenState();
}

class _ReportEditorScreenState extends State<ReportEditorScreen> {
  final _form = GlobalKey<FormState>();
  final _summary = TextEditingController();
  final _completed = TextEditingController();
  final _inProgress = TextEditingController();
  final _planned = TextEditingController();
  final _blockers = TextEditingController();
  final _risks = TextEditingController();
  final _nextActions = TextEditingController();
  final _bundleFileNameCtrl = TextEditingController();

  String _reportType = 'WEEKLY';
  String _periodStart = _isoDate(
    DateTime.now().subtract(const Duration(days: 6)),
  );
  String _periodEnd = _isoDate(DateTime.now());
  int? _periodId;
  String? _concurrencyToken;
  int? _reportId;
  Json? _savedDraft;
  bool _loading = true;
  bool _saving = false;
  bool _draftingAi = false;
  bool _dirty = false;
  bool _needsReload = false;
  bool _insufficientData = false;
  bool _loadingEvidence = false;
  bool _bundlingEvidence = false;
  bool _uploadingEvidence = false;
  List<Json> _evidence = [];
  List<Json> _evidenceCandidates = [];
  List<Json> _meetingMinutes = [];
  List<Json> _attachedFiles = [];
  List<Json> _cycles = [];
  Json? _weeklyFocusComparison;
  bool _canSubmitByRole = true;
  final Set<int> _selectedCandidateFileIds = <int>{};
  final Set<int> _selectedMeetingIds = <int>{};
  bool _includeReportSummary = true;
  bool _replacePreviousBundles = true;
  List<String> _bundleWarnings = const <String>[];
  String? _error;
  String? _notice;

  bool get _editing => _reportId != null;

  Json? get _selectedCycle {
    if (_periodId == null) return null;
    for (final c in _cycles) {
      if (idOf(c) == _periodId) return c;
    }
    return null;
  }

  bool get _isCycleLateBlocked {
    final c = _selectedCycle;
    if (c == null) return false;
    final policy = textOf(c, 'latePolicy', '').toUpperCase();
    final isOverdue =
        c['isOverdue'] == true ||
        textOf(c, 'status', '').toUpperCase() == 'OVERDUE';
    if (!isOverdue) {
      final dueRaw = c['dueAt'] ?? c['periodEnd'];
      final dueUtc = dueRaw is String ? parseApiUtcTimestamp(dueRaw) : null;
      if (dueUtc != null && dueUtc.isBefore(widget.auth.api.serverNowUtc())) {
        return policy == 'BLOCK';
      }
      return false;
    }
    return policy == 'BLOCK';
  }

  bool get _isCycleLateFlagged {
    final c = _selectedCycle;
    if (c == null) return false;
    final policy = textOf(c, 'latePolicy', '').toUpperCase();
    if (policy == 'BLOCK') return false;
    if (c['isOverdue'] == true ||
        textOf(c, 'status', '').toUpperCase() == 'OVERDUE') {
      return true;
    }
    final dueRaw = c['dueAt'];
    final dueUtc = dueRaw is String ? parseApiUtcTimestamp(dueRaw) : null;
    return dueUtc != null && dueUtc.isBefore(widget.auth.api.serverNowUtc());
  }

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _summary.dispose();
    _completed.dispose();
    _inProgress.dispose();
    _planned.dispose();
    _blockers.dispose();
    _risks.dispose();
    _nextActions.dispose();
    _bundleFileNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final existing = widget.existingReport;
    final roleFuture = ProjectRoleContext.resolve(
      widget.auth,
      widget.projectId,
    ).catchError((_) => ProjectRoleContext(projectId: widget.projectId));
    final cyclesFuture = widget.auth
        .request('/api/v1/projects/${widget.projectId}/reporting-cycles')
        .catchError((_) => null);

    if (existing != null) {
      _hydrateExisting(existing);
      final results = await Future.wait<Object?>([roleFuture, cyclesFuture]);
      if (!mounted) return;
      _applyRoleAndCycles(results[0] as ProjectRoleContext, results[1]);
      setState(() => _loading = false);
      await _loadReportEvidence();
      return;
    }

    final results = await Future.wait<Object?>([roleFuture, cyclesFuture]);
    if (!mounted) return;
    _applyRoleAndCycles(results[0] as ProjectRoleContext, results[1]);
    await _loadPrefill();
  }

  void _applyRoleAndCycles(ProjectRoleContext roleCtx, Object? rawCycles) {
    final isStudent = widget.auth.user?.isStudent ?? false;
    final canSubmit =
        !isStudent || roleCtx.teamMembers.isEmpty || roleCtx.isTeamLeader;
    final parsed = rawCycles is Json && rawCycles['items'] is List
        ? recordsOf(rawCycles['items'])
        : rawCycles is List
        ? recordsOf(rawCycles)
        : const <Json>[];
    _canSubmitByRole = canSubmit;
    _cycles = parsed;
    if (!_editing && _cycles.isNotEmpty) {
      Json? chosen;
      if (widget.initialPeriodId != null) {
        for (final c in _cycles) {
          if (idOf(c) == widget.initialPeriodId) {
            chosen = c;
            break;
          }
        }
      }
      chosen ??= _cycles.cast<Json?>().firstWhere(
        (c) =>
            c != null &&
            c['existingReportId'] == null &&
            textOf(c, 'status', '').toUpperCase() != 'CLOSED',
        orElse: () => null,
      );
      chosen ??= _cycles.first;
      _applyCycleSelection(chosen, markDirty: false);
    }
  }

  void _applyCycleSelection(Json cycle, {required bool markDirty}) {
    final cid = idOf(cycle);
    _periodId = cid > 0 ? cid : null;
    final rawType = textOf(cycle, 'reportType', '').toUpperCase();
    if (rawType.isNotEmpty) _reportType = rawType;
    final start = textOf(cycle, 'periodStart', '');
    final end = textOf(cycle, 'periodEnd', '');
    if (start.isNotEmpty) _periodStart = start;
    if (end.isNotEmpty) _periodEnd = end;
    if (markDirty) _dirty = true;
  }

  Future<void> _loadReportEvidence() async {
    final id = _reportId;
    if (id == null) return;
    setState(() => _loadingEvidence = true);
    try {
      final raw = await widget.auth.request(
        '/api/v1/progress-reports/$id/evidence',
      );
      if (!mounted) return;
      if (raw is Json) {
        final candidates = raw['candidates'] is List
            ? recordsOf(raw['candidates'])
            : const <Json>[];
        final minutes = raw['meetingMinutes'] is List
            ? recordsOf(raw['meetingMinutes'])
            : const <Json>[];
        final attached = raw['attachedFiles'] is List
            ? recordsOf(raw['attachedFiles'])
            : const <Json>[];
        setState(() {
          _evidenceCandidates = candidates;
          _meetingMinutes = minutes;
          _attachedFiles = attached;
          _selectedCandidateFileIds.retainAll(
            candidates
                .map((c) => (c['fileId'] as num?)?.toInt())
                .whereType<int>(),
          );
          _selectedMeetingIds.retainAll(
            minutes
                .map(
                  (m) =>
                      (m['meetingId'] as num?)?.toInt() ??
                      (m['id'] as num?)?.toInt(),
                )
                .whereType<int>(),
          );
          _loadingEvidence = false;
        });
      } else {
        setState(() => _loadingEvidence = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loadingEvidence = false);
    }
  }

  Future<void> _bundleSelectedEvidence() async {
    final id = _reportId;
    if (id == null ||
        _bundlingEvidence ||
        (_selectedCandidateFileIds.isEmpty && _selectedMeetingIds.isEmpty)) {
      return;
    }
    setState(() {
      _bundlingEvidence = true;
      _error = null;
      _bundleWarnings = const <String>[];
    });
    try {
      final bundleName = _bundleFileNameCtrl.text.trim();
      final res = await widget.auth.request(
        '/api/v1/progress-reports/$id/evidence/bundle',
        method: 'POST',
        body: {
          'fileIds': _selectedCandidateFileIds.toList(),
          if (_selectedMeetingIds.isNotEmpty)
            'meetingIds': _selectedMeetingIds.toList(),
          if (bundleName.isNotEmpty) 'bundleFileName': bundleName,
          'includeReportSummary': _includeReportSummary,
          'replacePreviousBundles': _replacePreviousBundles,
        },
      );
      if (!mounted) return;
      final resObj = res is Map ? objectOf(res) : const <String, dynamic>{};
      final warnings = resObj['warnings'] is List
          ? (resObj['warnings'] as List)
                .map((e) => '$e'.trim())
                .where((s) => s.isNotEmpty)
                .toList()
          : const <String>[];
      final totalPicked =
          _selectedCandidateFileIds.length + _selectedMeetingIds.length;
      setState(() {
        _bundleWarnings = warnings;
        _notice =
            'Đã gom $totalPicked minh chứng / biên bản họp vào gói đính kèm báo cáo.';
      });
      await _loadReportEvidence();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _bundlingEvidence = false);
    }
  }

  Future<void> _deleteAttachedFile(Json file) async {
    final fid = idOf(file);
    if (fid <= 0 || _uploadingEvidence || _bundlingEvidence || _saving) return;
    final fname = textOf(file, 'fileName', 'Tệp #$fid');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Gỡ tệp đính kèm khỏi báo cáo nháp?'),
        content: Text('Tệp "$fname" sẽ bị xóa khỏi báo cáo nháp này.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: ActionIntent.danger.style,
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xóa tệp'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _uploadingEvidence = true;
      _error = null;
    });
    try {
      await widget.auth.request('/api/v1/files/$fid', method: 'DELETE');
      if (!mounted) return;
      setState(() {
        _notice = 'Đã gỡ tệp "$fname" khỏi bản nháp báo cáo.';
      });
      await _loadReportEvidence();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _uploadingEvidence = false);
    }
  }

  static String _formatSize(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  int get _selectedTotalBytes {
    var total = 0;
    for (final c in _evidenceCandidates) {
      final fid = (c['fileId'] as num?)?.toInt() ?? 0;
      if (_selectedCandidateFileIds.contains(fid)) {
        total += (c['sizeBytes'] as num?)?.toInt() ?? 0;
      }
    }
    for (final m in _meetingMinutes) {
      final mid = (m['meetingId'] as num?)?.toInt() ?? idOf(m);
      if (_selectedMeetingIds.contains(mid)) {
        total += (m['estimatedSizeBytes'] as num?)?.toInt() ?? 0;
      }
    }
    return total;
  }

  Widget _buildCandidateTile(Json cand) {
    final fid = (cand['fileId'] as num?)?.toInt() ?? 0;
    final fname = textOf(cand, 'fileName', 'Minh chứng #$fid');
    final source = textOf(cand, 'sourceTitle', '');
    final sizeBytes = (cand['sizeBytes'] as num?)?.toInt() ?? 0;
    final uploader = textOf(cand, 'uploadedByName', '');
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      value: _selectedCandidateFileIds.contains(fid),
      onChanged: fid <= 0
          ? null
          : (checked) => setState(() {
              if (checked == true) {
                _selectedCandidateFileIds.add(fid);
              } else {
                _selectedCandidateFileIds.remove(fid);
              }
            }),
      title: Text(fname, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          if (source.isNotEmpty) 'Nguồn: $source',
          if (sizeBytes > 0) _formatSize(sizeBytes),
          if (uploader.isNotEmpty) uploader,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      secondary: IconButton(
        tooltip: 'Xem trước minh chứng',
        onPressed: fid > 0
            ? () => showSafeDocumentPreviewSheet(
                context,
                auth: widget.auth,
                fileName: fname,
                contentType: cand['contentType'] as String?,
                safePreviewPath: '/api/v1/files/$fid/safe-preview',
                binaryDownloadPath: '/api/v1/files/$fid/download',
                streamPdfFileId: fid,
              )
            : null,
        icon: const Icon(Icons.visibility_outlined, size: 20),
      ),
    );
  }

  Future<void> _uploadReportAttachment() async {
    final id = _reportId;
    if (id == null || _uploadingEvidence || _saving) return;
    try {
      final picked = await FilePicker.pickFile();
      if (picked == null) return;
      final size = await picked.length();
      final checked = UploadPolicyHelper.validateProjectFile(
        picked.name,
        size ?? 0,
      );
      if (checked.error != null) {
        throw ApiException(checked.error!);
      }
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _uploadingEvidence = true;
        _error = null;
      });
      await widget.auth.request(
        '/api/v1/files',
        method: 'POST',
        body: {'ParentType': 'REPORT', 'ParentId': '$id'},
        upload: ApiUpload(
          picked.name,
          bytes,
          field: 'File',
          contentType: checked.mimeType!,
        ),
      );
      if (!mounted) return;
      setState(() {
        _notice = 'Đã đính kèm tệp "${picked.name}" vào báo cáo.';
      });
      await _loadReportEvidence();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _uploadingEvidence = false);
    }
  }

  void _hydrateExisting(Json existing) {
    _reportId = idOf(existing);
    _reportType = textOf(existing, 'reportType', 'WEEKLY');
    _periodStart = textOf(existing, 'periodStart', _periodStart);
    _periodEnd = textOf(existing, 'periodEnd', _periodEnd);
    _periodId = existing['progressReportPeriodId'] as int?;
    _concurrencyToken = existing['concurrencyToken'] as String?;
    _summary.text = textOf(existing, 'summary', '');
    _completed.text = textOf(existing, 'completedWork', '');
    _inProgress.text = textOf(existing, 'inProgressWork', '');
    _planned.text = textOf(existing, 'plannedWork', '');
    _blockers.text = textOf(existing, 'blockers', '');
    _risks.text = textOf(
      existing,
      'risks',
      textOf(existing, 'issuesAndRisks', ''),
    );
    _nextActions.text = textOf(existing, 'nextActions', '');
    _weeklyFocusComparison = existing['weeklyFocusComparison'] is Map
        ? Json.from(existing['weeklyFocusComparison'] as Map)
        : null;
  }

  Future<void> _reloadExistingAfterConflict() async {
    if (_reportId == null || _saving) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fresh = await widget.auth.getJson(
        '/api/v1/progress-reports/$_reportId',
      );
      if (!mounted) return;
      final serverSummary = textOf(fresh, 'summary', '');
      final serverDiffers = serverSummary != _summary.text.trim();
      setState(() {
        _hydrateExisting(fresh);
        _needsReload = false;
        _dirty = false;
        _notice = serverDiffers
            ? 'Báo cáo đã được tải lại theo phiên bản mới nhất trên máy chủ để tránh ghi đè thay đổi của người khác. Vui lòng kiểm tra trước khi lưu.'
            : 'Đã đồng bộ phiên bản mới nhất của báo cáo. Bạn có thể tiếp tục lưu hoặc nộp.';
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = errorText(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadPrefill() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = _periodId != null
          ? '?progressReportPeriodId=$_periodId'
          : '';
      final data = await widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/progress-reports/prefill$query',
      );
      if (!mounted) return;
      final suggested = data['suggested'] is Json
          ? data['suggested'] as Json
          : const <String, dynamic>{};
      setState(() {
        _reportType = textOf(data, 'reportType', 'WEEKLY');
        _periodStart = textOf(data, 'periodStart', _periodStart);
        _periodEnd = textOf(data, 'periodEnd', _periodEnd);
        _periodId = data['progressReportPeriodId'] as int?;
        _insufficientData = data['insufficientData'] == true;
        _evidence = data['evidence'] is List ? recordsOf(data['evidence']) : [];
        _weeklyFocusComparison = data['weeklyFocusComparison'] is Json
            ? data['weeklyFocusComparison'] as Json
            : null;
        _summary.text = textOf(suggested, 'summary', '');
        _completed.text = textOf(suggested, 'completedWork', '');
        _inProgress.text = textOf(suggested, 'inProgressWork', '');
        _planned.text = textOf(suggested, 'plannedWork', '');
        _blockers.text = textOf(suggested, 'blockers', '');
        _risks.text = textOf(
          suggested,
          'risks',
          textOf(suggested, 'issuesAndRisks', ''),
        );
        _nextActions.text = textOf(suggested, 'nextActions', '');
        _notice = _insufficientData
            ? 'Dữ liệu kỳ này còn ít. Hãy bổ sung tóm tắt trước khi lưu hoặc nộp.'
            : 'Đã tự động điền gợi ý từ tiến độ công việc. Kiểm tra lại trước khi lưu.';
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _notice = error is ApiException && error.statusCode == 409
              ? error.message
              : 'Không tải được dữ liệu tự điền (${errorText(error)}); bạn vẫn có thể nhập thủ công.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _generateAiDraft() async {
    if (_saving || _loading || _draftingAi) return;
    final hasTypedContent =
        _summary.text.trim().isNotEmpty ||
        _completed.text.trim().isNotEmpty ||
        _inProgress.text.trim().isNotEmpty ||
        _planned.text.trim().isNotEmpty;
    if (hasTypedContent) {
      final overwrite = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Ghi đè nội dung bằng bản nháp AI?'),
          content: const Text(
            'Các mục bạn đã nhập trong biểu mẫu sẽ được thay bằng bản nháp AI tổng hợp từ công việc và cuộc họp trong kỳ.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Giữ nguyên'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Ghi đè bằng AI'),
            ),
          ],
        ),
      );
      if (!mounted || overwrite != true) return;
    }
    setState(() {
      _draftingAi = true;
      _error = null;
    });
    try {
      final draft = objectOf(
        await widget.auth.request(
          '/api/v1/ai-suite/projects/${widget.projectId}/progress-reports/draft',
          method: 'POST',
          body: {
            'reportType': _reportType,
            'periodStart': _periodStart,
            'periodEnd': _periodEnd,
          },
          requestTimeout: const Duration(seconds: 90),
        ),
      );
      if (!mounted) return;
      setState(() {
        if (textOf(draft, 'summary', '').isNotEmpty) {
          _summary.text = draft['summary'] as String;
        }
        if (textOf(draft, 'completedWork', '').isNotEmpty) {
          _completed.text = draft['completedWork'] as String;
        }
        if (textOf(draft, 'inProgressWork', '').isNotEmpty) {
          _inProgress.text = draft['inProgressWork'] as String;
        }
        if (textOf(draft, 'plannedWork', '').isNotEmpty) {
          final planned = draft['plannedWork'] as String;
          _planned.text = planned;
          if (textOf(draft, 'nextActions', '').isEmpty) {
            _nextActions.text = planned;
          }
        }
        if (textOf(draft, 'nextActions', '').isNotEmpty) {
          _nextActions.text = draft['nextActions'] as String;
        }
        if (textOf(draft, 'issuesAndRisks', '').isNotEmpty) {
          final issues = draft['issuesAndRisks'] as String;
          _risks.text = issues;
          if (textOf(draft, 'blockers', '').isEmpty) {
            _blockers.text = issues;
          }
        }
        if (textOf(draft, 'blockers', '').isNotEmpty) {
          _blockers.text = draft['blockers'] as String;
        }
        if (draft['evidence'] is List &&
            (draft['evidence'] as List).isNotEmpty) {
          _evidence = recordsOf(draft['evidence']);
        }
        _dirty = true;
        _notice = 'AI đã soạn nháp báo cáo từ dữ liệu task, mốc và cuộc họp trong kỳ. Kiểm tra lại trước khi lưu hoặc nộp.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _draftingAi = false);
    }
  }

  void _selectReportType(String nextType) {
    if (_reportType == nextType || _saving) return;
    final now = DateTime.now();
    setState(() {
      _reportType = nextType;
      _periodId = null;
      _periodEnd = _isoDate(now);
      _periodStart = _isoDate(
        now.subtract(Duration(days: nextType == 'MONTHLY' ? 29 : 6)),
      );
      _dirty = true;
    });
  }

  Future<void> _save({required bool submit}) async {
    if (_saving || _loading || _needsReload) return;
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    if (submit) {
      if (!_canSubmitByRole) {
        setState(() {
          _error = 'Chỉ Trưởng nhóm có quyền nộp báo cáo chính thức. Bạn có thể lưu bản nháp để Trưởng nhóm rà soát.';
        });
        return;
      }
      if (_cycles.isNotEmpty && _periodId == null) {
        setState(() {
          _error = 'Vui lòng chọn kỳ báo cáo trước khi nộp.';
        });
        return;
      }
      if (_isCycleLateBlocked) {
        setState(() {
          _error = 'Kỳ báo cáo này đã quá hạn và đang khóa nộp muộn theo chính sách học vụ.';
        });
        return;
      }
      final missingRequired = <String>[
        if (_summary.text.trim().isEmpty) 'Tóm tắt kỳ báo cáo',
        if (_completed.text.trim().isEmpty) 'Công việc đã hoàn thành',
        if (_inProgress.text.trim().isEmpty) 'Đang thực hiện',
        if (_nextActions.text.trim().isEmpty) 'Bước tiếp theo',
      ];
      if (missingRequired.isNotEmpty) {
        setState(() {
          _error =
              'Trước khi nộp chính thức, vui lòng điền đủ: ${missingRequired.join(', ')}.';
        });
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Nộp báo cáo tiến độ?'),
          content: const Text(
            'Sau khi nộp, báo cáo sẽ gửi cho giảng viên hướng dẫn và có thể bị khóa chỉnh sửa theo quy định kỳ báo cáo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Nộp báo cáo'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    var draftSavedThisCall = false;
    try {
      String? trimOrNull(TextEditingController c) =>
          c.text.trim().isEmpty ? null : c.text.trim();
      final Json saved;
      if (_editing) {
        saved = objectOf(
          await widget.auth.request(
            '/api/v1/progress-reports/$_reportId',
            method: 'PUT',
            body: {
              'summary': _summary.text.trim(),
              'completedWork': trimOrNull(_completed),
              'inProgressWork': trimOrNull(_inProgress),
              'plannedWork': trimOrNull(_planned),
              'issuesAndRisks': null,
              'blockers': trimOrNull(_blockers),
              'risks': trimOrNull(_risks),
              'nextActions': trimOrNull(_nextActions),
              'progressReportPeriodId': _periodId,
              'concurrencyToken': _concurrencyToken,
            },
          ),
        );
      } else {
        saved = objectOf(
          await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/progress-reports',
            method: 'POST',
            body: {
              'reportType': _reportType,
              'periodStart': _periodStart,
              'periodEnd': _periodEnd,
              'summary': _summary.text.trim(),
              'completedWork': trimOrNull(_completed),
              'inProgressWork': trimOrNull(_inProgress),
              'plannedWork': trimOrNull(_planned),
              'issuesAndRisks': null,
              'blockers': trimOrNull(_blockers),
              'risks': trimOrNull(_risks),
              'nextActions': trimOrNull(_nextActions),
              'progressReportPeriodId': _periodId,
            },
          ),
        );
      }
      _reportId = idOf(saved);
      _concurrencyToken = saved['concurrencyToken'] as String?;
      _savedDraft = saved;
      draftSavedThisCall = true;
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.reports,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: widget.projectId);

      Json finalResult = saved;
      if (submit) {
        final tokenQuery =
            _concurrencyToken == null || _concurrencyToken!.isEmpty
            ? ''
            : '?${Uri(queryParameters: {'concurrencyToken': _concurrencyToken!}).query}';
        finalResult = objectOf(
          await widget.auth.request(
            '/api/v1/progress-reports/$_reportId/submit$tokenQuery',
            method: 'POST',
          ),
        );
        _savedDraft = finalResult;
      }
      if (mounted) {
        _dirty = false;
        if (submit) {
          Navigator.pop(context, finalResult);
        } else {
          setState(() {
            _notice = 'Đã lưu bản nháp. Bạn có thể gom minh chứng / biên bản họp bên dưới rồi nộp cho GVHD.';
          });
          await _loadReportEvidence();
        }
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          if (draftSavedThisCall) _dirty = false;
          if (error.requiresReload) _needsReload = true;
          _error = draftSavedThisCall
              ? 'Bản nháp đã được lưu nhưng chưa nộp được: ${error.message}'
              : error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          if (draftSavedThisCall) _dirty = false;
          _error = draftSavedThisCall
              ? 'Bản nháp đã được lưu nhưng chưa nộp được. Vui lòng thử lại.'
              : 'Chưa thể lưu báo cáo tiến độ. Vui lòng thử lại.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _handlePop(bool didPop) async {
    if (didPop || _saving) return;
    if (!_dirty) {
      Navigator.pop(context, _savedDraft);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Hủy thay đổi báo cáo?'),
        content: const Text('Nội dung bạn vừa chỉnh sửa chưa được lưu.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Ở lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Bỏ thay đổi'),
          ),
        ],
      ),
    );
    if (mounted && discard == true) Navigator.pop(context, _savedDraft);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_dirty && !_saving && _savedDraft == null,
    onPopInvokedWithResult: (didPop, _) => _handlePop(didPop),
    child: Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Chỉnh sửa báo cáo' : 'Soạn báo cáo gọn'),
        automaticallyImplyLeading: !_saving,
        actions: [
          if (!_editing)
            IconButton(
              tooltip: 'Tự điền lại từ tiến độ',
              onPressed: _saving || _loading ? null : _loadPrefill,
              icon: const Icon(Icons.auto_fix_high_outlined),
            ),
        ],
      ),
      body: _loading
          ? SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                    children: const [SkeletonList(itemCount: 3)],
                  ),
                ),
              ),
            )
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Form(
                    key: _form,
                    onChanged: () => _dirty = true,
                    child: ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                      children: [
                        if (_notice != null) ...[
                          AttentionBanner(
                            title:
                                '${statusText(_reportType)} · ${displayDate(_periodStart)} – ${displayDate(_periodEnd)}',
                            message: _notice!,
                            icon: Icons.auto_awesome_outlined,
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (_error != null) ...[
                          Notice(
                            _error!,
                            retry: _needsReload && !_saving
                                ? _reloadExistingAfterConflict
                                : null,
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (_weeklyFocusComparison != null) ...[
                          WeeklyFocusComparisonSection(
                            comparison: _weeklyFocusComparison!,
                            onFillUnfinishedToBlockers: (text) {
                              final existing = _blockers.text.trim();
                              setState(() {
                                _blockers.text = existing.isEmpty
                                    ? text
                                    : '$existing\n\n$text';
                                _dirty = true;
                                _notice = 'Đã chèn danh sách việc Trọng tâm tuần chưa xong vào mục Vướng mắc hiện tại.';
                              });
                            },
                          ),
                          const SizedBox(height: 14),
                        ],
                        FormSectionCard(
                          title: 'Thông tin kỳ báo cáo',
                          subtitle:
                              '${displayDate(_periodStart)} – ${displayDate(_periodEnd)}',
                          icon: Icons.summarize_outlined,
                          children: [
                            if (!_editing && _cycles.isNotEmpty) ...[
                              const Text(
                                'Chọn kỳ báo cáo',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.text,
                                ),
                              ),
                              const SizedBox(height: 8),
                              HorizontalChoices(
                                key: const Key('report-cycle-selector'),
                                children: [
                                  for (final cycle in _cycles)
                                    Builder(
                                      builder: (_) {
                                        final cid = idOf(cycle);
                                        final used =
                                            cycle['existingReportId'] != null;
                                        final selected = cid == _periodId;
                                        final label = textOf(
                                          cycle,
                                          'title',
                                          textOf(
                                            cycle,
                                            'label',
                                            '${statusText(cycle['reportType'])} (${displayDate(cycle['periodStart'])})',
                                          ),
                                        );
                                        return ChoiceChip(
                                          key: ValueKey('report-cycle-$cid'),
                                          label: Text(
                                            used ? '$label (Đã tạo)' : label,
                                          ),
                                          selected: selected,
                                          onSelected:
                                              _saving || _draftingAi || used
                                              ? null
                                              : (_) {
                                                  setState(() {
                                                    _applyCycleSelection(
                                                      cycle,
                                                      markDirty: true,
                                                    );
                                                  });
                                                  _loadPrefill();
                                                },
                                        );
                                      },
                                    ),
                                ],
                              ),
                              if (_isCycleLateBlocked) ...[
                                const SizedBox(height: 10),
                                const AcademicNotice(
                                  tone: NoticeTone.problem,
                                  message: 'Kỳ báo cáo này đã quá hạn và khóa nộp muộn (chính sách BLOCK). Bạn chỉ có thể lưu nháp.',
                                ),
                              ] else if (_isCycleLateFlagged) ...[
                                const SizedBox(height: 10),
                                const AcademicNotice(
                                  tone: NoticeTone.waiting,
                                  message: 'Kỳ báo cáo đã qua hạn chót; báo cáo nộp bây giờ sẽ được gắn cờ nộp muộn.',
                                ),
                              ],
                              const SizedBox(height: 12),
                            ] else if (!_editing) ...[
                              HorizontalChoices(
                                children: [
                                  for (final entry in const {
                                    'WEEKLY': 'Báo cáo tuần',
                                    'MONTHLY': 'Báo cáo tháng',
                                  }.entries)
                                    ChoiceChip(
                                      label: Text(entry.value),
                                      selected: _reportType == entry.key,
                                      onSelected: _saving || _draftingAi
                                          ? null
                                          : (_) => _selectReportType(entry.key),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (!_canSubmitByRole) ...[
                              const AcademicNotice(
                                key: Key('report-member-draft-only-notice'),
                                tone: NoticeTone.info,
                                message: 'Bạn đang ở vai trò Thành viên: có thể soạn và lưu bản nháp; Trưởng nhóm sẽ kiểm tra và nộp chính thức.',
                              ),
                              const SizedBox(height: 12),
                            ],
                            Align(
                              alignment: Alignment.centerLeft,
                              child: OutlinedButton.icon(
                                key: const Key('report-ai-draft-btn'),
                                onPressed: _saving || _draftingAi
                                    ? null
                                    : _generateAiDraft,
                                icon: _draftingAi
                                    ? const SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.auto_awesome_outlined,
                                        size: 18,
                                      ),
                                label: Text(
                                  _draftingAi
                                      ? 'AI đang soạn nháp…'
                                      : 'AI soạn nháp báo cáo',
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              key: const Key('report-summary-field'),
                              controller: _summary,
                              enabled: !_saving,
                              minLines: 2,
                              maxLines: 5,
                              maxLength: 2000,
                              decoration: const InputDecoration(
                                labelText: 'Tóm tắt kỳ báo cáo (bắt buộc)',
                                hintText:
                                    'Tóm tắt ngắn tiến độ đạt được trong kỳ…',
                              ),
                              validator: (v) => (v?.trim().isEmpty ?? true)
                                  ? 'Nhập tóm tắt báo cáo tiến độ.'
                                  : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        FormSectionCard(
                          title: 'Tiến độ công việc',
                          icon: Icons.task_alt_outlined,
                          children: [
                            TextFormField(
                              controller: _completed,
                              enabled: !_saving,
                              minLines: 2,
                              maxLines: 5,
                              maxLength: 4000,
                              decoration: const InputDecoration(
                                labelText: 'Công việc đã hoàn thành *',
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _inProgress,
                              enabled: !_saving,
                              minLines: 2,
                              maxLines: 4,
                              maxLength: 4000,
                              decoration: const InputDecoration(
                                labelText: 'Đang thực hiện *',
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _planned,
                              enabled: !_saving,
                              minLines: 2,
                              maxLines: 4,
                              maxLength: 4000,
                              decoration: const InputDecoration(
                                labelText: 'Kế hoạch dự kiến',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        FormSectionCard(
                          title: 'Vướng mắc & Bước tiếp theo',
                          icon: Icons.flag_outlined,
                          children: [
                            TextFormField(
                              controller: _blockers,
                              enabled: !_saving,
                              minLines: 2,
                              maxLines: 4,
                              maxLength: 4000,
                              decoration: const InputDecoration(
                                labelText: 'Vướng mắc hiện tại',
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _risks,
                              enabled: !_saving,
                              minLines: 2,
                              maxLines: 4,
                              maxLength: 4000,
                              decoration: const InputDecoration(
                                labelText: 'Rủi ro & vấn đề cần lưu ý',
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _nextActions,
                              enabled: !_saving,
                              minLines: 2,
                              maxLines: 4,
                              maxLength: 4000,
                              decoration: const InputDecoration(
                                labelText: 'Bước tiếp theo *',
                              ),
                            ),
                          ],
                        ),
                        if (_evidence.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          FormSectionCard(
                            title: 'Công việc hoàn thành trong kỳ',
                            icon: Icons.link_outlined,
                            trailing: StatusBadge('${_evidence.length}'),
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final item in _evidence.take(10))
                                    StatusBadge(
                                      textOf(item, 'title'),
                                      tone: StatusBadge.toneForStatus(
                                        item['status'] as String?,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 14),
                        FormSectionCard(
                          key: const Key('report-evidence-section'),
                          title: 'Minh chứng đính kèm báo cáo',
                          subtitle: _editing
                              ? 'Gom minh chứng từ công việc hoàn thành hoặc tải tệp trực tiếp'
                              : 'Lưu bản nháp trước để gom minh chứng từ các công việc và xem trước tệp',
                          icon: Icons.attach_file_outlined,
                          trailing: _editing
                              ? StatusBadge('${_attachedFiles.length} tệp')
                              : null,
                          children: [
                            if (!_editing)
                              const AcademicNotice(
                                tone: NoticeTone.info,
                                message: 'Hãy bấm "Lưu nháp" ở thanh dưới để mở trình chọn minh chứng từ công việc và đính kèm tệp trực tiếp cho kỳ báo cáo này.',
                              )
                            else if (_loadingEvidence)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            else ...[
                              if (_attachedFiles.isNotEmpty) ...[
                                const Text(
                                  'Tệp đã đính kèm vào báo cáo',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.text,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                for (final file in _attachedFiles)
                                  Builder(
                                    builder: (context) {
                                      final fid = idOf(file);
                                      final fname = textOf(
                                        file,
                                        'fileName',
                                        'Tệp #$fid',
                                      );
                                      final ct = file['contentType'] as String?;
                                      final scan =
                                          file['scanStatus'] as String?;
                                      final canDelete =
                                          file['canDelete'] != false;
                                      return Row(
                                        children: [
                                          Expanded(
                                            child: AcademicFileRow(
                                              fileName: fname,
                                              contentType: ct,
                                              sizeBytes:
                                                  file['sizeBytes'] as num?,
                                              scanStatus: scan,
                                              onTap: fid > 0
                                                  ? () => showSafeDocumentPreviewSheet(
                                                      context,
                                                      auth: widget.auth,
                                                      fileName: fname,
                                                      contentType: ct,
                                                      scanStatus: scan,
                                                      safePreviewPath:
                                                          '/api/v1/files/$fid/safe-preview',
                                                      binaryDownloadPath:
                                                          '/api/v1/files/$fid/download',
                                                      streamPdfFileId: fid,
                                                    )
                                                  : null,
                                            ),
                                          ),
                                          if (canDelete && fid > 0)
                                            IconButton(
                                              key: ValueKey(
                                                'report-delete-file-$fid',
                                              ),
                                              tooltip: 'Xóa tệp đính kèm',
                                              onPressed:
                                                  _uploadingEvidence || _saving
                                                  ? null
                                                  : () => _deleteAttachedFile(
                                                      file,
                                                    ),
                                              icon: const Icon(
                                                Icons.delete_outline,
                                                size: 20,
                                                color: AppColors.danger,
                                              ),
                                            ),
                                        ],
                                      );
                                    },
                                  ),
                                const SizedBox(height: 10),
                              ],
                              if (_bundleWarnings.isNotEmpty) ...[
                                AcademicNotice(
                                  tone: NoticeTone.waiting,
                                  title: 'Lưu ý khi đóng gói minh chứng',
                                  message: _bundleWarnings
                                      .map((w) => '• $w')
                                      .join('\n'),
                                ),
                                const SizedBox(height: 10),
                              ],
                              if (_evidenceCandidates.isNotEmpty) ...[
                                Builder(
                                  builder: (_) {
                                    final inWindow = _evidenceCandidates
                                        .where(
                                          (c) => c['inReportWindow'] != false,
                                        )
                                        .toList();
                                    final outsideWindow = _evidenceCandidates
                                        .where(
                                          (c) => c['inReportWindow'] == false,
                                        )
                                        .toList();
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                'Minh chứng từ công việc (${_selectedCandidateFileIds.length}/${_evidenceCandidates.length})',
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.text,
                                                ),
                                              ),
                                            ),
                                            if (inWindow.isNotEmpty)
                                              TextButton(
                                                key: const Key(
                                                  'report-select-in-window-btn',
                                                ),
                                                onPressed: () => setState(() {
                                                  for (final c in inWindow) {
                                                    final fid =
                                                        (c['fileId'] as num?)
                                                            ?.toInt() ??
                                                        0;
                                                    if (fid > 0) {
                                                      _selectedCandidateFileIds
                                                          .add(fid);
                                                    }
                                                  }
                                                }),
                                                child: Text(
                                                  'Chọn trong kỳ (${inWindow.length})',
                                                ),
                                              ),
                                          ],
                                        ),
                                        if (inWindow.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          const Text(
                                            'Trong kỳ báo cáo',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                          for (final cand in inWindow)
                                            _buildCandidateTile(cand),
                                        ],
                                        if (outsideWindow.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          const Text(
                                            'Ngoài kỳ báo cáo',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                          for (final cand in outsideWindow)
                                            _buildCandidateTile(cand),
                                        ],
                                      ],
                                    );
                                  },
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (_meetingMinutes.isNotEmpty) ...[
                                Text(
                                  'Biên bản họp trong kỳ (${_selectedMeetingIds.length}/${_meetingMinutes.length})',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.text,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                for (final mtg in _meetingMinutes)
                                  Builder(
                                    builder: (context) {
                                      final mid =
                                          (mtg['meetingId'] as num?)?.toInt() ??
                                          idOf(mtg);
                                      final title = textOf(
                                        mtg,
                                        'title',
                                        textOf(
                                          mtg,
                                          'meetingTitle',
                                          'Cuộc họp #$mid',
                                        ),
                                      );
                                      final fullText = textOf(
                                        mtg,
                                        'fullMinutesText',
                                        '',
                                      );
                                      final preview = textOf(
                                        mtg,
                                        'summaryPreview',
                                        '',
                                      );
                                      final isLocked = mtg['isLocked'] == true;
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          CheckboxListTile(
                                            contentPadding: EdgeInsets.zero,
                                            dense: true,
                                            controlAffinity:
                                                ListTileControlAffinity.leading,
                                            value: _selectedMeetingIds.contains(
                                              mid,
                                            ),
                                            onChanged: mid <= 0
                                                ? null
                                                : (checked) => setState(() {
                                                    if (checked == true) {
                                                      _selectedMeetingIds.add(
                                                        mid,
                                                      );
                                                    } else {
                                                      _selectedMeetingIds
                                                          .remove(mid);
                                                    }
                                                  }),
                                            title: Text(
                                              title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            subtitle: Text(
                                              [
                                                if (mtg['startAt'] != null)
                                                  displayDate(mtg['startAt']),
                                                if (isLocked) 'Đã khóa',
                                                if (textOf(
                                                  mtg,
                                                  'sourceLabel',
                                                  '',
                                                ).isNotEmpty)
                                                  textOf(mtg, 'sourceLabel'),
                                              ].join(' · '),
                                            ),
                                            secondary: fullText.isNotEmpty
                                                ? IconButton(
                                                    tooltip:
                                                        'Sao chép biên bản họp',
                                                    onPressed: () {
                                                      Clipboard.setData(
                                                        ClipboardData(
                                                          text: fullText,
                                                        ),
                                                      );
                                                      ScaffoldMessenger.of(
                                                        context,
                                                      ).showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            'Đã sao chép biên bản họp.',
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                    icon: const Icon(
                                                      Icons.copy_outlined,
                                                      size: 18,
                                                    ),
                                                  )
                                                : null,
                                          ),
                                          if (fullText.isNotEmpty ||
                                              preview.isNotEmpty)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                left: 36,
                                                bottom: 6,
                                              ),
                                              child: ExpansionTile(
                                                tilePadding: EdgeInsets.zero,
                                                childrenPadding:
                                                    const EdgeInsets.only(
                                                      bottom: 8,
                                                    ),
                                                title: Text(
                                                  preview.isNotEmpty
                                                      ? preview
                                                      : 'Xem nội dung biên bản',
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 12.5,
                                                    color: AppColors.textSoft,
                                                  ),
                                                ),
                                                children: [
                                                  SelectableBody(
                                                    fullText.isNotEmpty
                                                        ? fullText
                                                        : preview,
                                                  ),
                                                ],
                                              ),
                                            ),
                                        ],
                                      );
                                    },
                                  ),
                                const SizedBox(height: 8),
                              ],
                              if (_evidenceCandidates.isNotEmpty ||
                                  _meetingMinutes.isNotEmpty) ...[
                                if (_selectedTotalBytes > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Text(
                                      'Dung lượng dự kiến đã chọn: ${_formatSize(_selectedTotalBytes)}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  title: const Text(
                                    'Gồm bản tóm tắt báo cáo trong gói ZIP',
                                    style: TextStyle(fontSize: 13),
                                  ),
                                  value: _includeReportSummary,
                                  onChanged: (v) =>
                                      setState(() => _includeReportSummary = v),
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  title: const Text(
                                    'Thay thế gói minh chứng đã gom trước đó',
                                    style: TextStyle(fontSize: 13),
                                  ),
                                  value: _replacePreviousBundles,
                                  onChanged: (v) => setState(
                                    () => _replacePreviousBundles = v,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextField(
                                  key: const Key('report-bundle-name-field'),
                                  controller: _bundleFileNameCtrl,
                                  maxLength: 120,
                                  decoration: const InputDecoration(
                                    labelText: 'Tên gói minh chứng (tùy chọn)',
                                    hintText: 'Ví dụ: MinhChung_Tuan5.zip',
                                    isDense: true,
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (_evidenceCandidates.isNotEmpty ||
                                      _meetingMinutes.isNotEmpty)
                                    FilledButton.icon(
                                      key: const Key(
                                        'report-bundle-evidence-btn',
                                      ),
                                      onPressed:
                                          _bundlingEvidence ||
                                              (_selectedCandidateFileIds
                                                      .isEmpty &&
                                                  _selectedMeetingIds.isEmpty)
                                          ? null
                                          : _bundleSelectedEvidence,
                                      icon: const Icon(
                                        Icons.inventory_2_outlined,
                                        size: 18,
                                      ),
                                      label: Text(
                                        _bundlingEvidence
                                            ? 'Đang gom…'
                                            : 'Gom minh chứng đã chọn',
                                      ),
                                    ),
                                  OutlinedButton.icon(
                                    key: const Key(
                                      'report-upload-evidence-btn',
                                    ),
                                    onPressed: _uploadingEvidence || _saving
                                        ? null
                                        : _uploadReportAttachment,
                                    icon: const Icon(
                                      Icons.upload_file_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _uploadingEvidence
                                          ? 'Đang tải…'
                                          : 'Tải tệp đính kèm',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth < 340 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20;
              final draftBtn = OutlinedButton(
                key: const Key('report-save-draft-btn'),
                onPressed: _saving || _loading || _needsReload
                    ? null
                    : () => _save(submit: false),
                child: const Text('Lưu nháp'),
              );
              final submitBtn = FilledButton.icon(
                key: const Key('report-submit-btn'),
                onPressed:
                    _saving ||
                        _loading ||
                        _needsReload ||
                        !_canSubmitByRole ||
                        _isCycleLateBlocked
                    ? null
                    : () => _save(submit: true),
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.onNavy,
                        ),
                      )
                    : const Icon(Icons.send_outlined, size: 18),
                label: Text(_saving ? 'Đang gửi…' : 'Nộp báo cáo'),
              );
              if (compact) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [draftBtn, const SizedBox(height: 8), submitBtn],
                );
              }
              return Row(
                children: [
                  Expanded(child: draftBtn),
                  const SizedBox(width: 12),
                  Expanded(child: submitBtn),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

String _isoDate(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}
