import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../core/web_app_config.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../calendar/lecturer_availability_sheet.dart';
import '../dashboard/dashboard_model.dart';
import '../gates_final/gate_detail_screen.dart';
import '../meetings/video_meeting_screen.dart';
import '../workspace/workspace_models.dart';

/// V5.2 Read-only Lecturer companion for Stage Review (`Phản biện Chặng`) assignments.
/// Uses `/api/v1/reviewers/me/gate-assignments` only (V4 evaluator tab decommissioned).
/// Applies V1 `47_reviewer` layout: week strip + highlighted active session card +
/// compact agenda list + quick access to `Lịch bận` (`71`), while preserving all
/// sessions (including concluded ones), D17 COI isolation, evidence review & Web link.
class LecturerAssignmentsScreen extends StatefulWidget {
  const LecturerAssignmentsScreen({
    super.key,
    required this.auth,
    this.onChanged,
  });

  final AuthController auth;
  final VoidCallback? onChanged;

  @override
  State<LecturerAssignmentsScreen> createState() =>
      _LecturerAssignmentsScreenState();
}

class _LecturerAssignmentsScreenState extends State<LecturerAssignmentsScreen> {
  DateTime? _selectedDayLocal; // null => show ALL sessions (47.03)
  String _statusFilter = 'ALL'; // ALL | ACTIVE | DECIDED | REVOKED
  String _gateFilter = 'ALL'; // ALL | G1 | G2 | G3
  String _searchQuery = '';

  bool get _hasActiveFilters =>
      _statusFilter != 'ALL' ||
      _gateFilter != 'ALL' ||
      _searchQuery.trim().isNotEmpty;

  Future<void> _openFilterSheet() async {
    var status = _statusFilter;
    var gate = _gateFilter;
    final initialSearch = _searchQuery;
    final res =
        await showModalBottomSheet<
          ({String status, String gate, String search})
        >(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (sheetCtx) => TextControllerScope(
            initialValues: [initialSearch],
            builder: (sheetCtx, ctrls) {
              final searchCtrl = ctrls[0];
              return StatefulBuilder(
                builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
                  title: 'Lọc phiên phản biện',
                  footer: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(sheetCtx, (
                            status: 'ALL',
                            gate: 'ALL',
                            search: '',
                          )),
                          child: const Text('Đặt lại'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.pop(sheetCtx, (
                            status: status,
                            gate: gate,
                            search: searchCtrl.text.trim(),
                          )),
                          child: const Text('Áp dụng'),
                        ),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: searchCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Tìm mã hoặc tên đồ án',
                          prefixIcon: Icon(Icons.search, size: 18),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Trạng thái phân công',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final e in const {
                            'ALL': 'Tất cả',
                            'ACTIVE': 'Chờ phản biện',
                            'DECIDED': 'Đã quyết định',
                            'REVOKED': 'Đã thu hồi',
                          }.entries)
                            ChoiceChip(
                              label: Text(e.value),
                              selected: status == e.key,
                              onSelected: (_) => setSheet(() => status = e.key),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Chặng phản biện',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final e in const {
                            'ALL': 'Tất cả',
                            'G1': 'Chặng 1',
                            'G2': 'Chặng 2',
                            'G3': 'Chặng 3',
                          }.entries)
                            ChoiceChip(
                              label: Text(e.value),
                              selected: gate == e.key,
                              onSelected: (_) => setSheet(() => gate = e.key),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
    if (!mounted || res == null) return;
    setState(() {
      _statusFilter = res.status;
      _gateFilter = res.gate;
      _searchQuery = res.search;
    });
  }

  Future<void> _openReviewerActionSheet(
    Json initialRow,
    Future<void> Function() refresh,
  ) async {
    final assignmentId = int.tryParse('${initialRow['id'] ?? ''}') ?? 0;
    if (assignmentId <= 0) return;
    final projectId = _projectId(initialRow);
    final gateCode = _gateCode(initialRow);
    var currentRow = Map<String, dynamic>.from(initialRow);
    var mutating = false;
    String? sheetError;
    String? sheetNotice;
    var mutated = false;
    var selectedDecision =
        textOf(currentRow, 'latestDecision', '').toUpperCase() == 'PASSED'
        ? 'PASSED'
        : 'REVISE_REQUIRED';

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: [textOf(currentRow, 'reviewerNotes', '')],
        builder: (sheetCtx, ctrls) {
          final notesCtrl = ctrls[0];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) {
              final reqs = currentRow['requirements'] is List
                  ? recordsOf(currentRow['requirements'])
                  : const <Json>[];
              final token = textOf(currentRow, 'concurrencyToken', '');
              final pkgId = (currentRow['latestPackageId'] as num?)?.toInt();
              final latestDec = textOf(
                currentRow,
                'latestDecision',
                '',
              ).toUpperCase();
              final offline = OfflineReadOnlyScope.isOfflineOf(sheetCtx);

              Future<void> verifyReq(Json req, String decision) async {
                if (mutating || offline) return;
                final reqId = textOf(
                  req,
                  'id',
                  textOf(req, 'requirementId', ''),
                );
                if (reqId.isEmpty) return;
                String? fb;
                if (decision == 'NEEDS_REVISION') {
                  fb = await showDialog<String>(
                    context: sheetCtx,
                    builder: (dCtx) => TextControllerScope(
                      initialValues: const [''],
                      builder: (dCtx, dCtrls) => AlertDialog(
                        scrollable: true,
                        title: const Text('Ghi chú cần chỉnh sửa'),
                        content: TextField(
                          controller: dCtrls[0],
                          maxLength: 1000,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Nội dung góp ý cho minh chứng',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dCtx),
                            child: const Text('Hủy'),
                          ),
                          FilledButton(
                            onPressed: () =>
                                Navigator.pop(dCtx, dCtrls[0].text.trim()),
                            child: const Text('Gửi'),
                          ),
                        ],
                      ),
                    ),
                  );
                  if (fb == null) return;
                }
                setSheet(() {
                  mutating = true;
                  sheetError = null;
                  sheetNotice = null;
                });
                try {
                  final art = req['latestArtifact'] is Map
                      ? objectOf(req['latestArtifact'])
                      : null;
                  final evId = (art?['evidenceId'] as num?)?.toInt();
                  final evVer = (art?['version'] as num?)?.toInt();
                  final updated = objectOf(
                    await widget.auth.request(
                      '/api/v1/review-gates/assignments/$assignmentId/evidence/$reqId/verify',
                      method: 'POST',
                      body: {
                        'requirementId': reqId,
                        'decision': decision,
                        if (fb != null && fb.isNotEmpty) 'feedback': fb,
                        'concurrencyToken': token,
                        'packageId': ?pkgId,
                        'evidenceId': ?evId,
                        'evidenceVersion': ?evVer,
                      },
                    ),
                  );
                  mutated = true;
                  if (sheetCtx.mounted) {
                    setSheet(() {
                      if (updated.isNotEmpty) currentRow = updated;
                      sheetNotice = decision == 'APPROVED'
                          ? 'Đã xác nhận đạt minh chứng.'
                          : 'Đã ghi nhận yêu cầu chỉnh sửa minh chứng.';
                    });
                  }
                } catch (e) {
                  if (sheetCtx.mounted) {
                    setSheet(() => sheetError = errorText(e));
                  }
                } finally {
                  if (sheetCtx.mounted) {
                    setSheet(() => mutating = false);
                  }
                }
              }

              Future<void> submitDecision() async {
                if (mutating || offline) return;
                final notes = notesCtrl.text.trim();
                if (selectedDecision == 'REVISE_REQUIRED' && notes.length < 5) {
                  setSheet(
                    () => sheetError = 'Nhập nhận xét tối thiểu 5 ký tự khi yêu cầu chỉnh sửa.',
                  );
                  return;
                }
                setSheet(() {
                  mutating = true;
                  sheetError = null;
                  sheetNotice = null;
                });
                try {
                  final updated = objectOf(
                    await widget.auth.request(
                      '/api/v1/review-gates/assignments/$assignmentId/decision',
                      method: 'POST',
                      body: {
                        'decision': selectedDecision,
                        'notes': notes.isEmpty
                            ? (selectedDecision == 'PASSED'
                                  ? 'Đạt yêu cầu Chặng.'
                                  : notes)
                            : notes,
                        'concurrencyToken': token,
                        'packageId': ?pkgId,
                      },
                    ),
                  );
                  mutated = true;
                  WorkspaceSyncBus.instance.emit(const {
                    SyncTopic.gates,
                    SyncTopic.project,
                    SyncTopic.dashboard,
                  }, projectId: projectId > 0 ? projectId : null);
                  widget.onChanged?.call();
                  if (sheetCtx.mounted) {
                    setSheet(() {
                      if (updated.isNotEmpty) currentRow = updated;
                      sheetNotice =
                          'Đã lưu quyết định phản biện: ${statusText(selectedDecision)}.';
                    });
                  }
                } catch (e) {
                  if (sheetCtx.mounted) {
                    setSheet(() => sheetError = errorText(e));
                  }
                } finally {
                  if (sheetCtx.mounted) {
                    setSheet(() => mutating = false);
                  }
                }
              }

              return KeyboardSafeSheet(
                title: 'Phản biện · ${_stageLabel(gateCode)}',
                maxHeightFraction: 0.92,
                footer: FilledButton.icon(
                  key: const Key('reviewer-submit-decision-btn'),
                  style: selectedDecision == 'PASSED'
                      ? ActionIntent.confirm.style
                      : ActionIntent.danger.style,
                  onPressed: mutating || offline ? null : submitDecision,
                  icon: const Icon(Icons.gavel_outlined, size: 18),
                  label: Text(
                    mutating
                        ? 'Đang gửi quyết định…'
                        : selectedDecision == 'PASSED'
                        ? 'Xác nhận Đạt Chặng'
                        : 'Yêu cầu chỉnh sửa',
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${_projectTitle(currentRow)} · ${_scopeLabel(currentRow)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    if (latestDec.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: [
                          StatusBadge(
                            'Quyết định hiện tại: ${statusText(latestDec)}',
                            tone: StatusBadge.toneForStatus(latestDec),
                          ),
                        ],
                      ),
                    ],
                    if (sheetNotice != null) ...[
                      const SizedBox(height: 10),
                      AcademicNotice(
                        message: sheetNotice!,
                        tone: NoticeTone.info,
                      ),
                    ],
                    if (sheetError != null) ...[
                      const SizedBox(height: 10),
                      AcademicNotice(
                        message: sheetError!,
                        tone: NoticeTone.problem,
                      ),
                    ],
                    if (reqs.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Xác minh minh chứng (${reqs.length} mục)',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final req in reqs)
                        Builder(
                          builder: (_) {
                            final reqTitle = textOf(req, 'title', 'Minh chứng');
                            final reqStatus = textOf(
                              req,
                              'verificationStatus',
                              'PENDING',
                            );
                            final art = req['latestArtifact'] is Map
                                ? objectOf(req['latestArtifact'])
                                : null;
                            final fname = textOf(
                              art ?? const {},
                              'filename',
                              '',
                            );
                            final reqIdInt =
                                int.tryParse('${req['id'] ?? ''}') ?? 0;
                            final ver = (art?['version'] as num?)?.toInt() ?? 1;
                            final evBase =
                                '/api/v1/projects/$projectId/review-gates/${Uri.encodeComponent(gateCode)}/requirements/$reqIdInt/evidence/$ver';
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Surface(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          reqTitle,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        StatusBadge(
                                          statusText(reqStatus),
                                          tone: StatusBadge.toneForStatus(
                                            reqStatus,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (fname.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        'Tệp v$ver: $fname',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        if (art != null &&
                                            reqIdInt > 0 &&
                                            projectId > 0)
                                          OutlinedButton.icon(
                                            onPressed: () =>
                                                showSafeDocumentPreviewSheet(
                                                  sheetCtx,
                                                  auth: widget.auth,
                                                  fileName: fname.isNotEmpty
                                                      ? fname
                                                      : reqTitle,
                                                  contentType:
                                                      art['contentType']
                                                          as String?,
                                                  scanStatus:
                                                      art['scanStatus']
                                                          as String?,
                                                  scanDetails:
                                                      art['scanDetails']
                                                          as String?,
                                                  safePreviewPath:
                                                      '$evBase/safe-preview',
                                                  binaryDownloadPath:
                                                      '$evBase/download',
                                                  streamPdfPath:
                                                      '$evBase/stream-pdf',
                                                  streamPdfTokenPath:
                                                      '$evBase/preview-token',
                                                ),
                                            icon: const Icon(
                                              Icons.visibility_outlined,
                                              size: 16,
                                            ),
                                            label: const Text('Xem tệp'),
                                          ),
                                        FilledButton.tonal(
                                          onPressed: mutating || offline
                                              ? null
                                              : () =>
                                                    verifyReq(req, 'APPROVED'),
                                          child: const Text('Đạt mục'),
                                        ),
                                        OutlinedButton(
                                          onPressed: mutating || offline
                                              ? null
                                              : () => verifyReq(
                                                  req,
                                                  'NEEDS_REVISION',
                                                ),
                                          child: const Text('Cần sửa'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                    const SizedBox(height: 12),
                    const Text(
                      'Quyết định phản biện Chặng (Phi chấm điểm)',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('Đạt Chặng'),
                          selected: selectedDecision == 'PASSED',
                          onSelected: mutating
                              ? null
                              : (_) =>
                                    setSheet(() => selectedDecision = 'PASSED'),
                        ),
                        ChoiceChip(
                          label: const Text('Yêu cầu chỉnh sửa'),
                          selected: selectedDecision == 'REVISE_REQUIRED',
                          onSelected: mutating
                              ? null
                              : (_) => setSheet(
                                  () => selectedDecision = 'REVISE_REQUIRED',
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const Key('reviewer-decision-notes-field'),
                      controller: notesCtrl,
                      maxLength: 2000,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Nhận xét tổng hợp của Phản biện',
                        hintText:
                            'Ghi nhận điểm đạt và yêu cầu chỉnh sửa (nếu có)…',
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
    if (mutated && mounted) await refresh();
  }

  Future<List<Json>> _load() async {
    try {
      final raw = await widget.auth.request(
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

  Json? _scheduledSession(Json row) =>
      row['scheduledSession'] is Json ? row['scheduledSession'] as Json : null;

  DateTime? _sessionLocalTime(Json row) {
    final session = _scheduledSession(row);
    final raw =
        '${session?['scheduledStartAt'] ?? row['scheduledAt'] ?? row['dueAt'] ?? ''}';
    final utc = parseUtcTimestamp(raw);
    return utc?.toLocal();
  }

  String _sessionRoomOrMode(Json row) {
    final session = _scheduledSession(row);
    final room = textOf(
      session ?? row,
      'roomCode',
      textOf(row, 'roomName', textOf(row, 'location', '')),
    );
    final mode = textOf(session ?? row, 'mode', '').toUpperCase();
    final modeLabel = switch (mode) {
      'ONLINE' => 'Trực tuyến',
      'OFFLINE' => 'Trực tiếp',
      'HYBRID' => 'Kết hợp',
      _ => '',
    };
    return [
      if (modeLabel.isNotEmpty) modeLabel,
      if (room.isNotEmpty) room,
    ].join(' · ');
  }

  String _scopeLabel(Json row) {
    final raw = textOf(row, 'scope', textOf(row, 'majorName', '')).trim();
    return switch (raw.toUpperCase()) {
      'COMMON' => 'Chung',
      'MAJOR_SPECIFIC' => 'Theo chuyên ngành',
      'INDIVIDUAL' => 'Cá nhân',
      'INTEGRATION' => 'Tích hợp IT & MKT',
      'IT' => 'Kỹ thuật (IT)',
      'MKT' => 'Marketing (MKT)',
      _ => raw,
    };
  }

  String _stageLabel(String gateCode) {
    if (gateCode.isEmpty) return '';
    return gateCode.replaceFirstMapped(
      RegExp(r'^[GR](\d+)$', caseSensitive: false),
      (m) => m.group(1) == '4' ? 'Mốc 4' : 'Chặng ${m.group(1)}',
    );
  }

  String _projectTitle(Json row) => textOf(
    row,
    'projectName',
    textOf(row, 'projectTitle', textOf(row, 'title', 'Đồ án phản biện')),
  );

  int _projectId(Json row) {
    final rawPid = row['projectId'];
    return rawPid is num
        ? rawPid.toInt()
        : int.tryParse('${rawPid ?? ''}') ?? 0;
  }

  String _gateCode(Json row) =>
      textOf(row, 'gateCode', textOf(row, 'stageCode', ''));

  bool _sameLocalDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _shortTime(DateTime? dt) {
    if (dt == null) return 'Chưa xếp';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Phản biện Chặng'),
      actions: [
        IconButton(
          key: const Key('stage-reviews-filter-btn'),
          tooltip: 'Lọc phiên phản biện',
          onPressed: _openFilterSheet,
          icon: Icon(
            _hasActiveFilters ? Icons.filter_alt : Icons.filter_alt_outlined,
            color: _hasActiveFilters ? AppColors.primary : null,
          ),
        ),
        TextButton(
          key: const Key('stage-reviews-availability-btn'),
          onPressed: () =>
              showLecturerAvailabilitySheet(context, auth: widget.auth),
          child: const Text('Lịch bận'),
        ),
        const SizedBox(width: 6),
      ],
    ),
    body: RemotePage<List<Json>>(
      title: 'Phản biện Chặng',
      showHeading: false,
      load: _load,
      content: (context, rows, refresh) {
        final nowLocal = DateTime.now();
        final anchor =
            _sessionLocalTime(
              rows.firstWhere(
                (r) => _sessionLocalTime(r) != null,
                orElse: () => const <String, dynamic>{},
              ),
            ) ??
            nowLocal;
        final monday = DateTime(
          anchor.year,
          anchor.month,
          anchor.day - (anchor.weekday - 1),
        );
        final weekDays = [
          for (var i = 0; i < 7; i++) monday.add(Duration(days: i)),
        ];
        final filtered = rows.where((r) {
          if (_selectedDayLocal != null) {
            final dt = _sessionLocalTime(r);
            if (dt == null || !_sameLocalDay(dt, _selectedDayLocal!)) {
              return false;
            }
          }
          final st = textOf(r, 'status', 'ASSIGNED').toUpperCase();
          final dec = textOf(r, 'latestDecision', '').toUpperCase();
          if (_statusFilter == 'REVOKED' && st != 'REVOKED') return false;
          if (_statusFilter == 'DECIDED' && dec.isEmpty) return false;
          if (_statusFilter == 'ACTIVE' &&
              (st == 'REVOKED' || dec.isNotEmpty)) {
            return false;
          }
          if (_gateFilter != 'ALL' &&
              _gateCode(r).toUpperCase() != _gateFilter) {
            return false;
          }
          final q = _searchQuery.trim().toLowerCase();
          if (q.isNotEmpty) {
            final hay =
                '${_projectTitle(r)} ${textOf(r, 'projectCode', '')} ${_gateCode(r)}'
                    .toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        }).toList();

        // Pick first non-revoked upcoming/active session for the V1 highlight hero card
        Json? heroRow;
        for (final r in filtered) {
          final st = textOf(r, 'status', 'ASSIGNED').toUpperCase();
          if (st != 'REVOKED') {
            heroRow = r;
            break;
          }
        }
        final restRows = heroRow == null
            ? filtered
            : filtered.where((r) => !identical(r, heroRow)).toList();

        return [
          PmsV1HeadingRow(
            title: 'Lịch phản biện',
            trailingLabel: _selectedDayLocal == null
                ? 'Tháng ${anchor.month}/${anchor.year}'
                : 'Tất cả (${rows.length})',
            onTrailingTap: _selectedDayLocal == null
                ? () =>
                      showLecturerAvailabilitySheet(context, auth: widget.auth)
                : () => setState(() => _selectedDayLocal = null),
          ),
          const SizedBox(height: 10),
          // V1 Interactive 7-day Week Strip (T2..CN)
          PmsV1Section(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                for (var i = 0; i < weekDays.length; i++)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final day = weekDays[i];
                        final hasSession = rows.any((r) {
                          final dt = _sessionLocalTime(r);
                          return dt != null && _sameLocalDay(dt, day);
                        });
                        final selected =
                            _selectedDayLocal != null &&
                            _sameLocalDay(day, _selectedDayLocal!);
                        final isToday = _sameLocalDay(day, nowLocal);
                        const dayNames = [
                          'T2',
                          'T3',
                          'T4',
                          'T5',
                          'T6',
                          'T7',
                          'CN',
                        ];
                        return Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            key: ValueKey('stage-review-day-$i'),
                            onTap: () => setState(() {
                              _selectedDayLocal = selected ? null : day;
                            }),
                            borderRadius: BorderRadius.circular(14),
                            child: AnimatedContainer(
                              duration: AcademicTokens.v1Motion(
                                context,
                                AcademicTokens.v1StateMs,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: selected
                                    ? AppColors.primary
                                    : isToday
                                    ? AppColors.primarySoft
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      dayNames[i],
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: selected
                                            ? AppColors.surface
                                            : AppColors.textMuted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '${day.day}',
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: selected
                                            ? AppColors.surface
                                            : isToday
                                            ? AppColors.primary
                                            : AppColors.text,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    width: 5,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: hasSession
                                          ? (selected
                                                ? AppColors.surface
                                                : AppColors.primary)
                                          : Colors.transparent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const AcademicNotice(
            tone: NoticeTone.info,
            title: 'Không gian Phản biện Chặng',
            message: 'Chỉ hiển thị các nhóm không thuộc phạm vi hướng dẫn của bạn. Xem minh chứng, kiểm tra Rubric và gửi quyết định phản biện ngay trên ứng dụng.',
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
          else if (filtered.isEmpty)
            EmptyStateCard(
              icon: Icons.event_available_outlined,
              tone: StatusTone.info,
              title: 'Không có phiên phản biện trong ngày đã chọn.',
              subtitle:
                  'Chạm "Xem tất cả phiên" để xem toàn bộ ${rows.length} phân công.',
              action: OutlinedButton(
                onPressed: () => setState(() => _selectedDayLocal = null),
                child: Text('Xem tất cả (${rows.length})'),
              ),
            )
          else ...[
            if (heroRow != null) ...[
              _buildHeroSessionCard(context, heroRow, refresh),
              const SizedBox(height: 16),
            ],
            if (restRows.isNotEmpty) ...[
              PmsV1HeadingRow(
                title: 'Các phiên phân công khác (${restRows.length})',
              ),
              const SizedBox(height: 8),
              PmsV1Section(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < restRows.length; i++)
                      _buildCompactSessionRow(
                        context,
                        restRows[i],
                        refresh,
                        showDivider: i < restRows.length - 1,
                      ),
                  ],
                ),
              ),
            ],
          ],
        ];
      },
    ),
  );

  Widget _buildHeroSessionCard(
    BuildContext context,
    Json row,
    Future<void> Function() refresh,
  ) {
    final session = _scheduledSession(row);
    final status = textOf(row, 'status', 'ASSIGNED').toUpperCase();
    final gateCode = _gateCode(row);
    final stageLabel = _stageLabel(gateCode);
    final gateTitle = textOf(row, 'gateTitle', '');
    final projectId = _projectId(row);
    final code = textOf(row, 'projectCode', '');
    final scopeText = _scopeLabel(row);
    final whenRaw =
        session?['scheduledStartAt'] ?? row['scheduledAt'] ?? row['dueAt'];
    final whenText = whenRaw != null ? displayDate(whenRaw) : '';
    final room = _sessionRoomOrMode(row);
    final reviewerNames = session?['reviewers'] is List
        ? recordsOf(session!['reviewers'])
              .map((r) => textOf(r, 'fullName', ''))
              .where((s) => s.isNotEmpty)
              .toList()
        : const <String>[];
    final metaLine = [
      if (whenText.isNotEmpty) whenText,
      if (room.isNotEmpty) room,
    ].join(' · ');
    final subLine = [
      if (code.isNotEmpty) code,
      if (gateTitle.isNotEmpty)
        gateTitle
      else if (stageLabel.isNotEmpty)
        stageLabel,
      if (scopeText.isNotEmpty) scopeText,
      if (row['requirements'] is List &&
          (row['requirements'] as List).isNotEmpty)
        () {
          final reqs = recordsOf(row['requirements']);
          final done = reqs.where((q) {
            final s = textOf(q, 'verificationStatus', '').toUpperCase();
            return s == 'APPROVED' || s == 'VERIFIED';
          }).length;
          return 'Minh chứng: $done/${reqs.length}';
        }(),
      if (reviewerNames.isNotEmpty) 'Hội đồng: ${reviewerNames.join(', ')}',
    ].join(' · ');
    final latestDec = textOf(row, 'latestDecision', '').toUpperCase();
    final showPlane = MediaQuery.textScalerOf(context).scale(1.0) <= 1.35;

    return ClipRRect(
      borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.campusSkyStart, AppColors.campusSkyEnd],
          ),
          borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
          border: Border.all(color: AppColors.infoBorder),
        ),
        child: Stack(
          children: [
            if (showPlane)
              Positioned(
                right: 16,
                top: 14,
                child: ExcludeSemantics(
                  child: Image.asset(
                    'assets/pms_v1/graphics/plane.png',
                    width: 44,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(AcademicTokens.v1Gutter),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(right: showPlane ? 54 : 0),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (metaLine.isNotEmpty)
                          Text(
                            metaLine,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        if (stageLabel.isNotEmpty)
                          StatusBadge(stageLabel, tone: StatusTone.primary),
                        StatusBadge(
                          statusText(status),
                          tone: StatusBadge.toneForStatus(status),
                        ),
                        if (latestDec.isNotEmpty)
                          StatusBadge(
                            'KQ: ${statusText(latestDec)}',
                            tone: StatusBadge.toneForStatus(latestDec),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: EdgeInsets.only(right: showPlane ? 50 : 0),
                    child: Text(
                      _projectTitle(row),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 20,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                  if (subLine.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subLine,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: AppColors.textSoft,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (projectId > 0 && gateCode.isNotEmpty)
                        FilledButton.icon(
                          key: Key(
                            'stage-review-inspect-btn-${row['id'] ?? projectId}',
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.surface,
                            foregroundColor: AppColors.primary,
                          ),
                          onPressed: () async {
                            await Navigator.push(
                              context,
                              AppPageRoute<void>(
                                builder: (_) => GateDetailScreen(
                                  auth: widget.auth,
                                  projectId: projectId,
                                  gateCode: gateCode,
                                  onChanged: widget.onChanged ?? () {},
                                ),
                              ),
                            );
                            if (mounted) await refresh();
                          },
                          icon: const Icon(Icons.fact_check_outlined, size: 17),
                          label: const Text('Xem minh chứng & góp ý'),
                        ),
                      if ((int.tryParse('${row['id'] ?? ''}') ?? 0) > 0 &&
                          status != 'REVOKED')
                        FilledButton.icon(
                          key: Key(
                            'stage-review-decide-btn-${row['id'] ?? projectId}',
                          ),
                          onPressed: () =>
                              _openReviewerActionSheet(row, refresh),
                          icon: const Icon(Icons.gavel_outlined, size: 17),
                          label: const Text('Phản biện & Quyết định'),
                        ),
                      OutlinedButton.icon(
                        key: Key(
                          'stage-review-web-btn-${row['id'] ?? row['projectId']}',
                        ),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: AppColors.surface.withAlpha(220),
                        ),
                        onPressed: _openStageReviewsWeb,
                        icon: const Icon(Icons.open_in_new, size: 17),
                        label: const Text('Mở Phản biện trên Web'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactSessionRow(
    BuildContext context,
    Json row,
    Future<void> Function() refresh, {
    required bool showDivider,
  }) {
    final status = textOf(row, 'status', 'ASSIGNED').toUpperCase();
    final revoked = status == 'REVOKED';
    final gateCode = _gateCode(row);
    final stageLabel = _stageLabel(gateCode);
    final projectId = _projectId(row);
    final dt = _sessionLocalTime(row);
    final roomOrMode = _sessionRoomOrMode(row);
    final scopeText = _scopeLabel(row);
    final latestDec = textOf(row, 'latestDecision', '').toUpperCase();
    final reqs = row['requirements'] is List
        ? recordsOf(row['requirements'])
        : const <Json>[];
    final session = _scheduledSession(row);
    final sessionMeetingId =
        (session?['meetingId'] as num?)?.toInt() ??
        int.tryParse('${session?['meetingId'] ?? ''}') ??
        0;
    final subtitle = [
      if (textOf(row, 'projectCode', '').isNotEmpty) textOf(row, 'projectCode'),
      if (stageLabel.isNotEmpty) stageLabel,
      if (scopeText.isNotEmpty) scopeText,
      if (latestDec.isNotEmpty)
        'Kết quả: ${statusText(latestDec)}'
      else
        statusText(status),
      if (reqs.isNotEmpty)
        '${reqs.where((q) => const {'APPROVED', 'VERIFIED'}.contains(textOf(q, 'verificationStatus', '').toUpperCase())).length}/${reqs.length} minh chứng',
      if (roomOrMode.isNotEmpty) roomOrMode,
    ].join(' · ');

    Future<void> openDetail() async {
      if (revoked || projectId <= 0 || gateCode.isEmpty) return;
      await Navigator.push(
        context,
        AppPageRoute<void>(
          builder: (_) => GateDetailScreen(
            auth: widget.auth,
            projectId: projectId,
            gateCode: gateCode,
            onChanged: widget.onChanged ?? () {},
          ),
        ),
      );
      if (mounted) await refresh();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PmsV1AgendaRow(
          timeLabel: _shortTime(dt),
          title: _projectTitle(row),
          subtitle: subtitle,
          barColor: revoked ? AppColors.danger : AppColors.primary,
          urgent: revoked,
          showDivider: false,
          onTap: revoked ? null : openDetail,
        ),
        if (revoked)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: AcademicNotice(
              tone: NoticeTone.problem,
              message: 'Phân công đã bị thu hồi.',
            ),
          )
        else
          Padding(
            padding: EdgeInsets.only(
              left: MediaQuery.textScalerOf(context).scale(1.0) > 1.35 ? 0 : 66,
              bottom: 10,
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (stageLabel.isNotEmpty)
                  StatusBadge(stageLabel, tone: StatusTone.primary),
                if (projectId > 0 && gateCode.isNotEmpty)
                  TextButton.icon(
                    key: Key(
                      'stage-review-inspect-btn-${row['id'] ?? projectId}',
                    ),
                    onPressed: openDetail,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(AcademicTokens.minTouch, 40),
                    ),
                    icon: const Icon(Icons.fact_check_outlined, size: 16),
                    label: const Text('Xem minh chứng & góp ý'),
                  ),
                if (sessionMeetingId > 0)
                  TextButton.icon(
                    key: Key(
                      'stage-review-video-btn-${row['id'] ?? projectId}',
                    ),
                    onPressed: () => Navigator.push(
                      context,
                      AppPageRoute<void>(
                        builder: (_) => VideoMeetingScreen(
                          auth: widget.auth,
                          meetingId: sessionMeetingId,
                          projectId: projectId,
                          meetingTitle: 'Phản biện $stageLabel',
                        ),
                      ),
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(AcademicTokens.minTouch, 40),
                    ),
                    icon: const Icon(Icons.video_call_outlined, size: 16),
                    label: const Text('Vào phòng họp'),
                  ),
                if ((int.tryParse('${row['id'] ?? ''}') ?? 0) > 0)
                  TextButton.icon(
                    key: Key(
                      'stage-review-decide-btn-${row['id'] ?? projectId}',
                    ),
                    onPressed: () => _openReviewerActionSheet(row, refresh),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(AcademicTokens.minTouch, 40),
                    ),
                    icon: const Icon(Icons.gavel_outlined, size: 16),
                    label: const Text('Phản biện'),
                  ),
                TextButton.icon(
                  key: Key(
                    'stage-review-web-btn-${row['id'] ?? row['projectId']}',
                  ),
                  onPressed: _openStageReviewsWeb,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(AcademicTokens.minTouch, 40),
                    foregroundColor: AppColors.textSoft,
                  ),
                  icon: const Icon(Icons.open_in_new, size: 15),
                  label: const Text('Mở Phản biện trên Web'),
                ),
              ],
            ),
          ),
        if (showDivider)
          const Divider(height: 1, thickness: 1, color: AppColors.border),
      ],
    );
  }
}
