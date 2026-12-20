import '../../ui/preferences.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/task_v4_sheets.dart';
import '../workspace/tasks_screen.dart';
import '../workspace/workspace_models.dart';

String _annotationSeverityLabel(String? raw) {
  return switch ((raw ?? '').trim().toUpperCase()) {
    'MUST_FIX' => 'Bắt buộc sửa',
    'CLARIFY' => 'Cần làm rõ',
    'SUGGESTION' => 'Gợi ý cải thiện',
    final other => statusText(other),
  };
}

StatusTone _annotationSeverityTone(String? raw) {
  return switch ((raw ?? '').trim().toUpperCase()) {
    'MUST_FIX' => StatusTone.danger,
    'CLARIFY' => StatusTone.warning,
    'SUGGESTION' => StatusTone.info,
    _ => StatusTone.neutral,
  };
}

String _annotationStatusLabel(String? raw) {
  return switch ((raw ?? '').trim().toUpperCase()) {
    'OPEN' => 'Đang mở',
    'RESOLVED_BY_STUDENT' => 'SV báo đã sửa',
    'VERIFIED' => 'Đã xác nhận sửa',
    'REOPENED' => 'Mở lại',
    final other => statusText(other),
  };
}

StatusTone _annotationStatusTone(String? raw) {
  return switch ((raw ?? '').trim().toUpperCase()) {
    'VERIFIED' => StatusTone.success,
    'RESOLVED_BY_STUDENT' => StatusTone.info,
    'REOPENED' => StatusTone.danger,
    'OPEN' => StatusTone.warning,
    _ => StatusTone.neutral,
  };
}

String _authorRoleLabel(String? raw) {
  return switch ((raw ?? '').trim().toUpperCase()) {
    'PRIMARY' => 'GVHD Chính',
    'DISCIPLINE_MENTOR' => 'Cố vấn chuyên ngành',
    'STAGE_REVIEWER' => 'Phản biện Chặng',
    final other => other.isEmpty ? 'Giảng viên' : roleDisplayName(other),
  };
}

/// Fetches V5.3 (`571f366`) per-target annotation counts via
/// `GET /api/v1/projects/{projectId}/document-annotations/summary`.
/// Fail-silent: returns an empty map if the endpoint is unavailable.
Future<Map<int, Json>> fetchDocumentAnnotationSummary(
  AuthController auth,
  int projectId, {
  required String targetType,
  required List<int> targetIds,
}) async {
  final ids = targetIds.where((id) => id > 0).toSet().toList();
  if (projectId <= 0 || ids.isEmpty) return const {};
  try {
    final query = Uri(
      queryParameters: {'targetType': targetType, 'targetIds': ids.join(',')},
    ).query;
    final raw = await auth.getJson(
      '/api/v1/projects/$projectId/document-annotations/summary?$query',
    );
    final targets = raw['targets'] is List
        ? recordsOf(raw['targets'])
        : const <Json>[];
    final map = <int, Json>{};
    for (final t in targets) {
      final tid = (t['targetId'] as num?)?.toInt() ?? 0;
      if (tid > 0) map[tid] = t;
    }
    return map;
  } catch (_) {
    return const {};
  }
}

/// Builds a compact live annotation badge (`BE 571f366`) for file/evidence rows.
Widget? buildAnnotationSummaryBadge(Json? summary) {
  if (summary == null) return null;
  final mustFix = (summary['mustFixOpenCount'] as num?)?.toInt() ?? 0;
  final open = (summary['openCount'] as num?)?.toInt() ?? 0;
  final resolved = (summary['resolvedCount'] as num?)?.toInt() ?? 0;
  final verified = (summary['verifiedCount'] as num?)?.toInt() ?? 0;
  final draft = (summary['draftCount'] as num?)?.toInt() ?? 0;
  final total = (summary['totalCount'] as num?)?.toInt() ?? 0;
  if (total == 0 && open == 0 && draft == 0 && resolved == 0 && verified == 0) {
    return null;
  }
  if (mustFix > 0) {
    return StatusBadge(
      '$mustFix bắt buộc sửa',
      tone: StatusTone.danger,
      icon: Icons.rate_review_outlined,
    );
  }
  if (open > 0) {
    return StatusBadge(
      '$open góp ý mở',
      tone: StatusTone.warning,
      icon: Icons.rate_review_outlined,
    );
  }
  if (resolved > 0) {
    return StatusBadge(
      '$resolved chờ xác nhận',
      tone: StatusTone.info,
      icon: Icons.rate_review_outlined,
    );
  }
  if (draft > 0) {
    return StatusBadge(
      '$draft nháp',
      tone: StatusTone.neutral,
      icon: Icons.edit_note_outlined,
    );
  }
  if (verified > 0) {
    return StatusBadge(
      '$verified đã xác nhận',
      tone: StatusTone.success,
      icon: Icons.check_circle_outline,
    );
  }
  return null;
}

/// Opens V5.3 Pillar 1 Inline Document Annotations sheet for a Gate Evidence,
/// Deliverable Version, or Project File.
Future<bool> showDocumentAnnotationsSheet(
  BuildContext context, {
  required AuthController auth,
  required int projectId,
  required String targetType,
  required int targetId,
  required String documentTitle,
  int fileVersion = 1,
  String? gateCode,
  void Function(int, String)? onJump,
  bool readOnly = false,
}) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => DocumentAnnotationsSheet(
      auth: auth,
      projectId: projectId,
      targetType: targetType,
      targetId: targetId,
      documentTitle: documentTitle,
      fileVersion: fileVersion,
      gateCode: gateCode,
      onJump: onJump,
      readOnly: readOnly,
    ),
  );
  return changed == true;
}

class DocumentAnnotationsSheet extends StatefulWidget {
  const DocumentAnnotationsSheet({
    super.key,
    required this.auth,
    required this.projectId,
    required this.targetType,
    required this.targetId,
    required this.documentTitle,
    this.fileVersion = 1,
    this.gateCode,
    this.onJump,
    this.readOnly = false,
  });

  final AuthController auth;
  final int projectId;
  final String targetType;
  final int targetId;
  final String documentTitle;
  final int fileVersion;
  final String? gateCode;
  final void Function(int, String)? onJump;
  final bool readOnly;

  @override
  State<DocumentAnnotationsSheet> createState() =>
      _DocumentAnnotationsSheetState();
}

class _DocumentAnnotationsSheetState extends State<DocumentAnnotationsSheet> {
  bool _loading = true;
  bool _mutating = false;
  bool _changed = false;
  bool _autoCreateActionItems = true;
  String _filter = 'ALL';
  String? _error;
  String? _notice;
  Json? _data;
  Json? _revisionChecklist;
  ProjectRoleContext? _roleCtx;

  bool get _isStudent => widget.auth.user?.isStudent ?? false;
  bool get _isLecturer => widget.auth.user?.isLecturer ?? false;
  bool get _canAuthor {
    if (widget.readOnly) return false;
    final ctx = _roleCtx;
    if (ctx != null && ctx.lecturerAuthorityResolved) {
      return ctx.canAuthorAnnotations;
    }
    if (ctx != null && (ctx.isDepartmentStaff || ctx.isAdmin)) {
      return ctx.canAuthorAnnotations;
    }
    return _isLecturer;
  }

  int get _currentUserId => widget.auth.user?.id ?? 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = Uri(
        queryParameters: {
          'targetType': widget.targetType,
          'targetId': '${widget.targetId}',
          'fileVersion': '${widget.fileVersion}',
        },
      ).query;
      final futures = <Future<Object?>>[
        widget.auth.getJson(
          '/api/v1/projects/${widget.projectId}/document-annotations?$query',
        ),
        if (widget.fileVersion > 1)
          widget.auth
              .getJson(
                '/api/v1/projects/${widget.projectId}/document-annotations/revision-checklist?${Uri(queryParameters: {'targetType': widget.targetType, 'targetId': '${widget.targetId}', 'previousVersion': '${widget.fileVersion - 1}'}).query}',
              )
              .then<Object?>((v) => v)
              .catchError((_) => null)
        else
          Future<Object?>.value(null),
        if (_isLecturer && widget.projectId > 0)
          ProjectRoleContext.resolve(
            widget.auth,
            widget.projectId,
          ).then<Object?>((v) => v).catchError((_) => null)
        else
          Future<Object?>.value(null),
      ];
      final results = await Future.wait<Object?>(futures);
      if (!mounted) return;
      setState(() {
        _data = results[0] is Json ? results[0] as Json : null;
        _revisionChecklist = results[1] is Json ? results[1] as Json : null;
        _roleCtx = results[2] is ProjectRoleContext
            ? results[2] as ProjectRoleContext
            : null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = errorText(error);
        _loading = false;
      });
    }
  }

  Future<void> _createAnnotation() async {
    if (_mutating) return;
    String severity = 'MUST_FIX';
    String? formError;

    final payload = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: const ['1', '', ''],
        builder: (sheetCtx, ctrls) {
          final pageCtrl = ctrls[0];
          final quoteCtrl = ctrls[1];
          final bodyCtrl = ctrls[2];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Thêm nhận xét trên tài liệu',
              footer: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      child: Text(context.tr('Hủy')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('annotation-create-submit-btn'),
                      onPressed: () {
                        final page = int.tryParse(pageCtrl.text.trim()) ?? 0;
                        final body = bodyCtrl.text.trim();
                        final quote = quoteCtrl.text.trim();
                        if (page < 1) {
                          setSheet(
                            () => formError = 'Số trang phải từ 1 trở lên.',
                          );
                          return;
                        }
                        if (body.isEmpty || body.length > 2000) {
                          setSheet(
                            () => formError =
                                'Nội dung góp ý cần từ 1 đến 2000 ký tự.',
                          );
                          return;
                        }
                        if (quote.length > 1000) {
                          setSheet(
                            () =>
                                formError = 'Đoạn trích dẫn tối đa 1000 ký tự.',
                          );
                          return;
                        }
                        Navigator.pop(sheetCtx, <String, dynamic>{
                          'targetType': widget.targetType,
                          'targetId': widget.targetId,
                          'fileVersion': widget.fileVersion,
                          'pageNumber': page,
                          'anchorType': 'AREA_BOX',
                          'rects': const [
                            {'x': 0.08, 'y': 0.12, 'w': 0.84, 'h': 0.12},
                          ],
                          'commentBody': body,
                          if (quote.isNotEmpty) 'quoteText': quote,
                          'severity': severity,
                          if (widget.gateCode != null &&
                              widget.gateCode!.isNotEmpty)
                            'gateCode': widget.gateCode,
                        });
                      },
                      child: const Text('Lưu bản nháp'),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (formError != null) ...[
                    AcademicNotice(
                      message: formError!,
                      tone: NoticeTone.problem,
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: TextField(
                          key: const Key('annotation-page-field'),
                          controller: pageCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Trang *',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: severity,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Mức độ',
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'MUST_FIX',
                              child: Text(context.tr('Bắt buộc sửa')),
                            ),
                            DropdownMenuItem(
                              value: 'CLARIFY',
                              child: Text('Cần làm rõ'),
                            ),
                            DropdownMenuItem(
                              value: 'SUGGESTION',
                              child: Text('Gợi ý cải thiện'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setSheet(() => severity = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('annotation-quote-field'),
                    controller: quoteCtrl,
                    maxLength: 1000,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Đoạn trích dẫn (tùy chọn)',
                      hintText: 'Trích câu/mục cần góp ý trên trang...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('annotation-body-field'),
                    controller: bodyCtrl,
                    maxLength: 2000,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Nội dung nhận xét *',
                      hintText: 'Ghi rõ điểm cần chỉnh sửa hoặc làm rõ...',
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Nhận xét mới được lưu ở chế độ Nháp. Bấm "Công bố" để gửi đồng loạt cho nhóm sinh viên.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: context.pmsTextMuted,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || payload == null) return;

    setState(() {
      _mutating = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/document-annotations',
        method: 'POST',
        body: payload,
      );
      _changed = true;
      if (mounted) {
        setState(() => _notice = 'Đã lưu bản nháp nhận xét trên tài liệu.');
      }
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _publishBatch() async {
    if (_mutating) return;
    setState(() {
      _mutating = true;
      _error = null;
      _notice = null;
    });
    try {
      final res = objectOf(
        await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/document-annotations/publish-batch',
          method: 'POST',
          body: {
            'targetType': widget.targetType,
            'targetId': widget.targetId,
            'fileVersion': widget.fileVersion,
            'autoCreateActionItems': _autoCreateActionItems,
          },
        ),
      );
      final published = (res['publishedCount'] as num?)?.toInt() ?? 0;
      final createdActions =
          (res['createdActionItemsCount'] as num?)?.toInt() ?? 0;
      _changed = true;
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(
          () => _notice = createdActions > 0
              ? 'Đã công bố $published nhận xét và tạo tự động $createdActions việc cần làm cho nhóm.'
              : 'Đã công bố $published nhận xét trực tiếp tới nhóm sinh viên.',
        );
      }
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _editDraft(Json item) async {
    if (_mutating) return;
    final id = idOf(item);
    final token = textOf(item, 'concurrencyToken', '');
    String severity = textOf(item, 'severity', 'MUST_FIX').toUpperCase();
    String? formError;

    final payload = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: [
          textOf(item, 'quoteText', ''),
          textOf(item, 'commentBody', ''),
        ],
        builder: (sheetCtx, ctrls) {
          final quoteCtrl = ctrls[0];
          final bodyCtrl = ctrls[1];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Sửa bản nháp nhận xét',
              footer: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      child: Text(context.tr('Hủy')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('annotation-edit-submit-btn'),
                      onPressed: () {
                        final body = bodyCtrl.text.trim();
                        final quote = quoteCtrl.text.trim();
                        if (body.isEmpty || body.length > 2000) {
                          setSheet(
                            () => formError =
                                'Nội dung góp ý cần từ 1 đến 2000 ký tự.',
                          );
                          return;
                        }
                        if (quote.length > 1000) {
                          setSheet(
                            () =>
                                formError = 'Đoạn trích dẫn tối đa 1000 ký tự.',
                          );
                          return;
                        }
                        Navigator.pop(sheetCtx, <String, dynamic>{
                          'concurrencyToken': token,
                          'commentBody': body,
                          'severity': severity,
                          'quoteText': quote,
                        });
                      },
                      child: Text(context.tr('Lưu thay đổi')),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (formError != null) ...[
                    AcademicNotice(
                      message: formError!,
                      tone: NoticeTone.problem,
                    ),
                    const SizedBox(height: 12),
                  ],
                  DropdownButtonFormField<String>(
                    initialValue: severity,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Mức độ'),
                    items: [
                      DropdownMenuItem(
                        value: 'MUST_FIX',
                        child: Text(context.tr('Bắt buộc sửa')),
                      ),
                      DropdownMenuItem(
                        value: 'CLARIFY',
                        child: Text('Cần làm rõ'),
                      ),
                      DropdownMenuItem(
                        value: 'SUGGESTION',
                        child: Text('Gợi ý cải thiện'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheet(() => severity = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('annotation-edit-quote-field'),
                    controller: quoteCtrl,
                    maxLength: 1000,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Đoạn trích dẫn (tùy chọn)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('annotation-edit-body-field'),
                    controller: bodyCtrl,
                    maxLength: 2000,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Nội dung nhận xét *',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || payload == null) return;

    setState(() {
      _mutating = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/document-annotations/$id',
        method: 'PATCH',
        body: payload,
      );
      _changed = true;
      if (mounted) setState(() => _notice = 'Đã cập nhật bản nháp nhận xét.');
      await _load();
    } catch (error) {
      if (mounted) {
        final isConflict = error is ApiException && error.statusCode == 409;
        setState(() => _error = errorText(error));
        if (isConflict) await _load();
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _deleteDraft(int id) async {
    if (_mutating) return;
    setState(() {
      _mutating = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/document-annotations/$id',
        method: 'DELETE',
      );
      _changed = true;
      if (mounted) setState(() => _notice = 'Đã xóa bản nháp nhận xét.');
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _updateStatus(Json item, String nextStatus) async {
    if (_mutating) return;
    final id = idOf(item);
    final token = textOf(item, 'concurrencyToken', '');
    final isResolve = nextStatus == 'RESOLVED_BY_STUDENT';
    final isReopen = nextStatus == 'REOPENED';

    String? resolutionNote;
    if (isResolve || isReopen) {
      String? formError;
      final note = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheetCtx) => TextControllerScope(
          initialValues: const [''],
          builder: (sheetCtx, ctrls) {
            final noteCtrl = ctrls[0];
            return StatefulBuilder(
              builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
                title: isResolve
                    ? 'Báo đã khắc phục nhận xét'
                    : 'Mở lại nhận xét cần sửa',
                footer: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(sheetCtx),
                        child: Text(context.tr('Hủy')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const Key('annotation-status-submit-btn'),
                        style: isReopen
                            ? ActionIntent.danger.style
                            : ActionIntent.primary.style,
                        onPressed: () {
                          final trimmed = noteCtrl.text.trim();
                          if (isResolve &&
                              (trimmed.length < 5 || trimmed.length > 1000)) {
                            setSheet(
                              () => formError = 'Giải trình khắc phục cần từ 5 đến 1000 ký tự.',
                            );
                            return;
                          }
                          Navigator.pop(sheetCtx, trimmed);
                        },
                        child: Text(isResolve ? 'Gửi báo đã sửa' : 'Mở lại'),
                      ),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (formError != null) ...[
                      AcademicNotice(
                        message: formError!,
                        tone: NoticeTone.problem,
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      key: const Key('annotation-resolution-field'),
                      controller: noteCtrl,
                      maxLength: 1000,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: isResolve
                            ? 'Giải trình cách nhóm đã khắc phục * (tối thiểu 5 ký tự)'
                            : 'Lý do mở lại (tùy chọn)',
                        hintText: isResolve
                            ? 'Ví dụ: Đã bổ sung sơ đồ sequence trang 12 ở phiên bản v2.'
                            : 'Ví dụ: Phần mục 3.2 vẫn chưa cập nhật sơ đồ mới.',
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
      if (!mounted || note == null) return;
      resolutionNote = note;
    }

    setState(() {
      _mutating = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/document-annotations/$id',
        method: 'PATCH',
        body: {
          'concurrencyToken': token,
          'status': nextStatus,
          if (resolutionNote != null && resolutionNote.isNotEmpty)
            'resolutionNote': resolutionNote,
        },
      );
      _changed = true;
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(
          () => _notice = switch (nextStatus) {
            'RESOLVED_BY_STUDENT' =>
              'Đã báo khắc phục thành công và gửi giảng viên xác nhận.',
            'VERIFIED' => 'Đã xác nhận nhóm đã khắc phục đạt yêu cầu.',
            'REOPENED' => 'Đã mở lại nhận xét để nhóm tiếp tục chỉnh sửa.',
            _ => 'Đã cập nhật trạng thái nhận xét.',
          },
        );
      }
      await _load();
    } catch (error) {
      if (mounted) {
        final shouldReload = error is ApiException && error.requiresReload;
        setState(() => _error = errorText(error));
        if (shouldReload) await _load();
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _addReply(int id) async {
    if (_mutating) return;
    String? formError;
    final body = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: const [''],
        builder: (sheetCtx, ctrls) {
          final ctrl = ctrls[0];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Trả lời nhận xét',
              footer: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      child: Text(context.tr('Hủy')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('annotation-reply-submit-btn'),
                      onPressed: () {
                        final trimmed = ctrl.text.trim();
                        if (trimmed.isEmpty || trimmed.length > 2000) {
                          setSheet(
                            () => formError =
                                'Nội dung trả lời cần từ 1 đến 2000 ký tự.',
                          );
                          return;
                        }
                        Navigator.pop(sheetCtx, trimmed);
                      },
                      child: const Text('Gửi trả lời'),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (formError != null) ...[
                    AcademicNotice(
                      message: formError!,
                      tone: NoticeTone.problem,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    key: const Key('annotation-reply-field'),
                    controller: ctrl,
                    maxLength: 2000,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Nội dung trao đổi *',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || body == null) return;

    setState(() {
      _mutating = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/document-annotations/$id/replies',
        method: 'POST',
        body: {'body': body},
      );
      _changed = true;
      if (mounted) setState(() => _notice = 'Đã gửi trả lời.');
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _convertToTask(Json item) async {
    if (_mutating) return;
    final id = idOf(item);
    final boundMilestoneId = (_data?['boundMilestoneId'] as num?)?.toInt();
    final boundMilestoneTitle = textOf(
      _data ?? const {},
      'boundMilestoneTitle',
      '',
    );
    final hasBoundMilestone = boundMilestoneId != null && boundMilestoneId > 0;

    List<Json> milestones = const [];
    List<Json> majors = const [];
    List<Json> members = const [];
    List<String> projectLabels = const [];
    bool lockMajorToOwn = false;
    int? ownMajorId;
    try {
      final results = await Future.wait<Object?>([
        widget.auth
            .request('/api/v1/milestones/project/${widget.projectId}')
            .catchError((_) => const <Json>[]),
        widget.auth
            .getJson('/api/v1/projects/${widget.projectId}')
            .then<Object?>((v) => v)
            .catchError((_) => null),
        widget.auth
            .request('/api/v1/projects/${widget.projectId}/labels')
            .catchError((_) => const <Json>[]),
      ]);
      milestones = results[0] is List ? recordsOf(results[0]) : const <Json>[];
      final rawLabels = results[2];
      final labelList = rawLabels is List
          ? recordsOf(rawLabels)
          : rawLabels is Json && rawLabels['items'] is List
          ? recordsOf(rawLabels['items'])
          : const <Json>[];
      projectLabels = labelList
          .map((l) => textOf(l, 'name', textOf(l, 'label', '')).trim())
          .where((s) => s.isNotEmpty)
          .toSet()
          .toList();
      if (results[1] is Json) {
        final proj = results[1] as Json;
        if (proj['majors'] is List) majors = recordsOf(proj['majors']);
        final team = proj['team'];
        if (team is Json && team['members'] is List) {
          members = recordsOf(team['members']);
        } else {
          final teamId = (proj['teamId'] as num?)?.toInt() ?? 0;
          if (teamId > 0) {
            final rawTeam = await widget.auth
                .request('/api/v1/teams/$teamId')
                .catchError((_) => null);
            if (rawTeam is Json && rawTeam['members'] is List) {
              members = recordsOf(rawTeam['members']);
            }
          }
        }
        if (_isStudent && members.isNotEmpty && _currentUserId > 0) {
          for (final mem in members) {
            final uid = ((mem['userId'] ?? mem['id']) as num?)?.toInt() ?? 0;
            if (uid == _currentUserId) {
              final role = textOf(mem, 'role', '').toUpperCase();
              final isLeader = mem['isLeader'] == true || role == 'LEADER';
              ownMajorId = (mem['majorId'] as num?)?.toInt();
              if (!isLeader &&
                  role == 'MEMBER' &&
                  ownMajorId != null &&
                  ownMajorId > 0) {
                lockMajorToOwn = true;
              }
              break;
            }
          }
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
      return;
    }
    if (!mounted) return;
    if (!hasBoundMilestone && milestones.isEmpty) {
      setState(
        () => _error =
            'Đồ án chưa có Mốc tiến độ nào để chuyển nhận xét thành công việc.',
      );
      return;
    }

    final page = (item['pageNumber'] as num?)?.toInt() ?? 1;
    final comment = textOf(item, 'commentBody', '').trim();
    final rawTitle = '[Trang $page] $comment';
    final initialTitle = rawTitle.runes.length > 140
        ? String.fromCharCodes(rawTitle.runes.take(140))
        : rawTitle;
    int selectedMilestoneId = hasBoundMilestone
        ? boundMilestoneId
        : idOf(milestones.first);
    String priority = textOf(item, 'severity', '').toUpperCase() == 'MUST_FIX'
        ? 'HIGH'
        : 'MEDIUM';
    String? taskCategory;
    DateTime? startAt;
    DateTime? dueAt;
    bool pinWeeklyFocus = true;
    final selectedAssignees = <int>{};
    final targetMajorId = (item['targetMajorId'] as num?)?.toInt();
    final selectedMajorIds = <int>{
      if (lockMajorToOwn && ownMajorId != null)
        ownMajorId
      else if (targetMajorId != null && targetMajorId > 0)
        targetMajorId,
    };

    final payload = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: [initialTitle, ''],
        builder: (sheetCtx, ctrls) {
          final titleCtrl = ctrls[0];
          final labelsCtrl = ctrls[1];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Chuyển nhận xét thành Công việc',
              footer: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      child: Text(context.tr('Hủy')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('annotation-convert-submit-btn'),
                      onPressed: () {
                        final labels = labelsCtrl.text
                            .split(',')
                            .map((s) => s.trim())
                            .where((s) => s.isNotEmpty)
                            .toSet()
                            .toList();
                        final disciplines = selectedMajorIds.isEmpty
                            ? null
                            : [
                                for (
                                  var i = 0;
                                  i < selectedMajorIds.length;
                                  i++
                                )
                                  {
                                    'majorId': selectedMajorIds.elementAt(i),
                                    'role': i == 0 ? 'PRIMARY' : 'SUPPORTING',
                                  },
                              ];
                        Navigator.pop(sheetCtx, <String, dynamic>{
                          'milestoneId': selectedMilestoneId,
                          if (titleCtrl.text.trim().isNotEmpty)
                            'title': titleCtrl.text.trim(),
                          'priority': priority,
                          if (taskCategory != null && taskCategory!.isNotEmpty)
                            'taskCategory': taskCategory,
                          if (startAt != null)
                            'startAt': startAt!.toUtc().toIso8601String(),
                          if (dueAt != null)
                            'dueAt': dueAt!.toUtc().toIso8601String(),
                          if (selectedAssignees.isNotEmpty)
                            'assigneeUserIds': selectedAssignees.toList(),
                          'disciplines': ?disciplines,
                          if (labels.isNotEmpty) 'labels': labels,
                          'pinWeeklyFocus': pinWeeklyFocus,
                        });
                      },
                      child: const Text('Tạo Công việc'),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('annotation-convert-title-field'),
                    controller: titleCtrl,
                    maxLength: 250,
                    decoration: InputDecoration(
                      labelText: context.tr('Tên công việc'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (hasBoundMilestone)
                    Container(
                      key: const Key('annotation-bound-milestone-lock'),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: context.pmsInfoBg,
                        borderRadius: BorderRadius.circular(
                          AcademicTokens.radiusControl,
                        ),
                        border: Border.all(color: AppColors.infoBorder),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.lock_outline,
                            size: 18,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Mốc tiến độ tự động gắn theo tài liệu',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                                Text(
                                  boundMilestoneTitle.isNotEmpty
                                      ? boundMilestoneTitle
                                      : 'Mốc tiến độ gắn theo tài liệu',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: context.pmsText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    DropdownButtonFormField<int>(
                      initialValue: selectedMilestoneId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Thuộc Mốc tiến độ *',
                      ),
                      items: [
                        for (final m in milestones)
                          DropdownMenuItem<int>(
                            value: idOf(m),
                            child: Text(
                              textOf(m, 'title', 'Mốc tiến độ'),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setSheet(() => selectedMilestoneId = v);
                      },
                    ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: priority,
                    decoration: const InputDecoration(labelText: 'Độ ưu tiên'),
                    items: [
                      DropdownMenuItem(
                        value: 'LOW',
                        child: Text(context.tr('Thấp')),
                      ),
                      DropdownMenuItem(
                        value: 'MEDIUM',
                        child: Text(context.tr('Trung bình')),
                      ),
                      DropdownMenuItem(
                        value: 'HIGH',
                        child: Text(context.tr('Cao')),
                      ),
                      DropdownMenuItem(
                        value: 'CRITICAL',
                        child: Text(context.tr('Khẩn cấp')),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheet(() => priority = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    initialValue: taskCategory,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Phân loại công việc (tùy chọn)',
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(context.tr('Mặc định')),
                      ),
                      for (final cat in v4TaskCategories)
                        DropdownMenuItem<String?>(
                          value: cat,
                          child: Text(
                            taskCategoryLabel(cat),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setSheet(() => taskCategory = v),
                  ),
                  Builder(
                    builder: (_) {
                      final matched = milestones
                          .where((m) => idOf(m) == selectedMilestoneId)
                          .toList();
                      if (matched.isEmpty) return const SizedBox.shrink();
                      final m = matched.first;
                      final msStart = m['startAt'];
                      final msEnd = m['endAt'] ?? m['dueAt'];
                      if (msStart == null && msEnd == null) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Khung thời gian Mốc: ${msStart != null ? displayDate(msStart) : '—'} → ${msEnd != null ? displayDate(msEnd) : '—'}',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.pmsTextMuted,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final now = DateTime.now();
                            final matched = milestones
                                .where((m) => idOf(m) == selectedMilestoneId)
                                .toList();
                            final m = matched.isNotEmpty ? matched.first : null;
                            final msStart = parseApiUtcTimestamp(
                              textOf(
                                m ?? const {},
                                'startAt',
                                textOf(m ?? const {}, 'startDate', ''),
                              ),
                            )?.toLocal();
                            final msEnd = parseApiUtcTimestamp(
                              textOf(
                                m ?? const {},
                                'endAt',
                                textOf(
                                  m ?? const {},
                                  'dueAt',
                                  textOf(m ?? const {}, 'dueDate', ''),
                                ),
                              ),
                            )?.toLocal();
                            final minD =
                                msStart ??
                                now.subtract(const Duration(days: 30));
                            final maxD =
                                (msEnd != null && !msEnd.isBefore(minD))
                                ? msEnd
                                : now.add(const Duration(days: 365));
                            var initD = startAt ?? now;
                            if (initD.isBefore(minD)) initD = minD;
                            if (initD.isAfter(maxD)) initD = maxD;
                            final picked = await showDatePicker(
                              context: sheetCtx,
                              initialDate: initD,
                              firstDate: minD,
                              lastDate: maxD,
                            );
                            if (picked != null && sheetCtx.mounted) {
                              setSheet(
                                () => startAt = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                  8,
                                  0,
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.play_arrow_outlined, size: 18),
                          label: Text(
                            startAt == null
                                ? 'Bắt đầu (tùy chọn)'
                                : 'Bắt đầu: ${startAt!.day.toString().padLeft(2, '0')}/${startAt!.month.toString().padLeft(2, '0')}/${startAt!.year}',
                          ),
                        ),
                      ),
                      if (startAt != null)
                        IconButton(
                          tooltip: 'Bỏ ngày bắt đầu',
                          onPressed: () => setSheet(() => startAt = null),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final now = DateTime.now();
                            final matched = milestones
                                .where((m) => idOf(m) == selectedMilestoneId)
                                .toList();
                            final m = matched.isNotEmpty ? matched.first : null;
                            final msStart = parseApiUtcTimestamp(
                              textOf(
                                m ?? const {},
                                'startAt',
                                textOf(m ?? const {}, 'startDate', ''),
                              ),
                            )?.toLocal();
                            final msEnd = parseApiUtcTimestamp(
                              textOf(
                                m ?? const {},
                                'endAt',
                                textOf(
                                  m ?? const {},
                                  'dueAt',
                                  textOf(m ?? const {}, 'dueDate', ''),
                                ),
                              ),
                            )?.toLocal();
                            final baseMin = startAt ?? now;
                            final minD =
                                (msStart != null && msStart.isAfter(baseMin))
                                ? msStart
                                : baseMin;
                            final maxD =
                                (msEnd != null && !msEnd.isBefore(minD))
                                ? msEnd
                                : now.add(const Duration(days: 365));
                            var initD =
                                dueAt ?? now.add(const Duration(days: 3));
                            if (initD.isBefore(minD)) initD = minD;
                            if (initD.isAfter(maxD)) initD = maxD;
                            final picked = await showDatePicker(
                              context: sheetCtx,
                              initialDate: initD,
                              firstDate: minD,
                              lastDate: maxD,
                            );
                            if (picked != null && sheetCtx.mounted) {
                              setSheet(
                                () => dueAt = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                  23,
                                  59,
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.event_outlined, size: 18),
                          label: Text(
                            dueAt == null
                                ? 'Hạn hoàn thành (tùy chọn)'
                                : 'Hạn: ${dueAt!.day.toString().padLeft(2, '0')}/${dueAt!.month.toString().padLeft(2, '0')}/${dueAt!.year}',
                          ),
                        ),
                      ),
                      if (dueAt != null)
                        IconButton(
                          tooltip: 'Bỏ hạn',
                          onPressed: () => setSheet(() => dueAt = null),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                    ],
                  ),
                  if (majors.length > 1) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Chuyên ngành thực hiện',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: context.pmsText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final mj in majors)
                          Builder(
                            builder: (_) {
                              final mid = (mj['majorId'] ?? mj['id']) as num?;
                              if (mid == null) return const SizedBox.shrink();
                              final majorId = mid.toInt();
                              final selected = selectedMajorIds.contains(
                                majorId,
                              );
                              return FilterChip(
                                label: Text(
                                  textOf(
                                    mj,
                                    'majorName',
                                    textOf(mj, 'name', 'Chuyên ngành'),
                                  ),
                                ),
                                selected: selected,
                                onSelected: lockMajorToOwn
                                    ? null
                                    : (v) => setSheet(() {
                                        if (v) {
                                          selectedMajorIds.add(majorId);
                                        } else {
                                          selectedMajorIds.remove(majorId);
                                        }
                                      }),
                              );
                            },
                          ),
                      ],
                    ),
                  ],
                  if (members.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Người phụ trách (tùy chọn)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: context.pmsText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final mem in members)
                          Builder(
                            builder: (_) {
                              final uid = (mem['userId'] ?? mem['id']) as num?;
                              if (uid == null) return const SizedBox.shrink();
                              final userId = uid.toInt();
                              final selected = selectedAssignees.contains(
                                userId,
                              );
                              return FilterChip(
                                label: Text(
                                  textOf(
                                    mem,
                                    'fullName',
                                    textOf(mem, 'name', 'Thành viên nhóm'),
                                  ),
                                ),
                                selected: selected,
                                onSelected: (v) => setSheet(() {
                                  if (v) {
                                    selectedAssignees.add(userId);
                                  } else {
                                    selectedAssignees.remove(userId);
                                  }
                                }),
                              );
                            },
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('annotation-convert-labels-field'),
                    controller: labelsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nhãn công việc (phân cách dấu phẩy)',
                      hintText: 'Ví dụ: tài liệu, cần sửa gấp, bảo mật',
                    ),
                  ),
                  if (projectLabels.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final lbl in projectLabels.take(10))
                          ActionChip(
                            label: Text(lbl),
                            onPressed: () {
                              final cur = labelsCtrl.text
                                  .split(',')
                                  .map((s) => s.trim())
                                  .where((s) => s.isNotEmpty)
                                  .toSet();
                              if (cur.contains(lbl)) {
                                cur.remove(lbl);
                              } else {
                                cur.add(lbl);
                              }
                              labelsCtrl.text = cur.join(', ');
                            },
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Ghim vào Trọng tâm tuần',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: pinWeeklyFocus,
                    onChanged: (v) => setSheet(() => pinWeeklyFocus = v),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || payload == null) return;

    setState(() {
      _mutating = true;
      _error = null;
      _notice = null;
    });
    try {
      final res = objectOf(
        await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/document-annotations/$id/convert-to-task',
          method: 'POST',
          body: payload,
        ),
      );
      _changed = true;
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        final taskCode = textOf(res, 'taskCode', '');
        setState(
          () => _notice = taskCode.isNotEmpty
              ? 'Đã tạo công việc $taskCode từ nhận xét tài liệu.'
              : 'Đã tạo công việc mới từ nhận xét tài liệu.',
        );
      }
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dto = _data;
    final items = dto != null && dto['items'] is List
        ? recordsOf(dto['items'])
        : const <Json>[];
    final draftCount = (dto?['draftCount'] as num?)?.toInt() ?? 0;
    final openCount = (dto?['openCount'] as num?)?.toInt() ?? 0;
    final resolvedCount = (dto?['resolvedCount'] as num?)?.toInt() ?? 0;
    final verifiedCount = (dto?['verifiedCount'] as num?)?.toInt() ?? 0;
    final reopenedCount = (dto?['reopenedCount'] as num?)?.toInt() ?? 0;

    final filtered = items.where((a) {
      final sev = textOf(a, 'severity', '').toUpperCase();
      final st = textOf(a, 'status', '').toUpperCase();
      final vis = textOf(a, 'visibility', 'PUBLISHED').toUpperCase();
      return switch (_filter) {
        'MUST_FIX' => sev == 'MUST_FIX',
        'OPEN' => st == 'OPEN' || st == 'REOPENED',
        'DRAFT' => vis == 'DRAFT',
        _ => true,
      };
    }).toList();

    final offline = OfflineReadOnlyScope.isOfflineOf(context);
    final canAuthorNow = _canAuthor && !offline;

    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: KeyboardSafeSheet(
        title: context.tr('Nhận xét tài liệu'),
        maxHeightFraction: 0.92,
        footer: canAuthorNow
            ? SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('annotation-add-btn'),
                  onPressed: _mutating ? null : _createAnnotation,
                  icon: const Icon(Icons.rate_review_outlined, size: 18),
                  label: const Text('Thêm nhận xét nháp'),
                ),
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.documentTitle} · Phiên bản v${widget.fileVersion}',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: context.pmsTextMuted,
              ),
            ),
            const SizedBox(height: 10),
            if (_notice != null) ...[
              AcademicNotice(message: _notice!, tone: NoticeTone.info),
              const SizedBox(height: 10),
            ],
            if (_error != null) ...[
              AcademicNotice(message: _error!, tone: NoticeTone.problem),
              const SizedBox(height: 10),
            ],
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: AipmsMascotLoader(
                    message: 'Đang tải danh sách nhận xét tài liệu…',
                  ),
                ),
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!_isStudent && draftCount > 0)
                    StatusBadge('Nháp: $draftCount', tone: StatusTone.warning),
                  if (openCount + reopenedCount > 0)
                    StatusBadge(
                      'Đang mở: ${openCount + reopenedCount}',
                      tone: (openCount + reopenedCount) > 0
                          ? StatusTone.danger
                          : StatusTone.neutral,
                    ),
                  if (resolvedCount > 0)
                    StatusBadge(
                      'SV báo sửa: $resolvedCount',
                      tone: StatusTone.info,
                    ),
                  if (verifiedCount > 0)
                    StatusBadge(
                      'Đã xác nhận: $verifiedCount',
                      tone: StatusTone.success,
                    ),
                ],
              ),
              if (_revisionChecklist != null &&
                  ((_revisionChecklist!['totalItems'] as num?)?.toInt() ?? 0) >
                      0) ...[
                const SizedBox(height: 12),
                Builder(
                  builder: (_) {
                    final totalPrev =
                        (_revisionChecklist!['totalItems'] as num?)?.toInt() ??
                        0;
                    final resolvedPrev =
                        (_revisionChecklist!['resolvedOrVerifiedCount'] as num?)
                            ?.toInt() ??
                        0;
                    final prevVer =
                        (_revisionChecklist!['previousVersion'] as num?)
                            ?.toInt() ??
                        (widget.fileVersion - 1);
                    final ratio = totalPrev > 0
                        ? (resolvedPrev / totalPrev).clamp(0.0, 1.0)
                        : 0.0;
                    final prevItems = _revisionChecklist!['items'] is List
                        ? recordsOf(_revisionChecklist!['items'])
                        : const <Json>[];
                    return Surface(
                      key: const Key('annotation-revision-checklist-card'),
                      color: context.pmsInfoBg,
                      borderColor: AppColors.infoBorder,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              Text(
                                'Đối chiếu bản trước (v$prevVer → v${widget.fileVersion})',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                              StatusBadge(
                                '$resolvedPrev/$totalPrev đã khắc phục',
                                tone: resolvedPrev == totalPrev
                                    ? StatusTone.success
                                    : StatusTone.warning,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ProgressBarRow(
                            label: 'Tỷ lệ xử lý góp ý bản trước',
                            valueLabel: '${(ratio * 100).round()}%',
                            progress: ratio,
                            color: resolvedPrev == totalPrev
                                ? AppColors.confirm
                                : AppColors.primary,
                          ),
                          if (prevItems.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            for (final prev in prevItems)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      const {
                                            'VERIFIED',
                                            'RESOLVED_BY_STUDENT',
                                          }.contains(
                                            textOf(
                                              prev,
                                              'status',
                                              '',
                                            ).toUpperCase(),
                                          )
                                          ? Icons.check_circle_outline
                                          : Icons.radio_button_unchecked,
                                      size: 15,
                                      color:
                                          const {
                                            'VERIFIED',
                                            'RESOLVED_BY_STUDENT',
                                          }.contains(
                                            textOf(
                                              prev,
                                              'status',
                                              '',
                                            ).toUpperCase(),
                                          )
                                          ? AppColors.confirm
                                          : AppColors.warning,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'Tr.${prev['pageNumber'] ?? 1}: ${textOf(prev, 'commentBody', textOf(prev, 'commentText', textOf(prev, 'body', 'Nhận xét')))}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: context.pmsTextSoft,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ],
              if (canAuthorNow && draftCount > 0) ...[
                const SizedBox(height: 12),
                Surface(
                  color: context.pmsInfoBg,
                  borderColor: AppColors.infoBorder,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Bạn đang có $draftCount nhận xét ở trạng thái Nháp chưa gửi cho nhóm.',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.pmsText,
                        ),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Tự động tạo việc cần làm cho nhóm',
                          style: TextStyle(fontSize: 13),
                        ),
                        value: _autoCreateActionItems,
                        onChanged: _mutating
                            ? null
                            : (v) => setState(() => _autoCreateActionItems = v),
                      ),
                      FilledButton.icon(
                        key: const Key('annotation-publish-batch-btn'),
                        style: ActionIntent.confirm.style,
                        onPressed: _mutating ? null : _publishBatch,
                        icon: const Icon(Icons.publish_outlined, size: 18),
                        label: Text(
                          'Công bố ($draftCount)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in [
                    MapEntry('ALL', context.tr('Tất cả')),
                    MapEntry('MUST_FIX', context.tr('Bắt buộc sửa')),
                    MapEntry('OPEN', context.tr('Chưa xong')),
                    if (!_isStudent && draftCount > 0)
                      const MapEntry('DRAFT', 'Nháp'),
                  ])
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: _filter == entry.key,
                      onSelected: (_) => setState(() => _filter = entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                const EmptyStateCard(
                  icon: Icons.rate_review_outlined,
                  title: 'Chưa có nhận xét nào',
                  subtitle: 'Các điểm góp ý theo từng trang tài liệu và giải trình khắc phục sẽ hiển thị tại đây.',
                )
              else
                for (final item in filtered) ...[
                  _AnnotationCard(
                    auth: widget.auth,
                    projectId: widget.projectId,
                    item: item,
                    isStudent: _isStudent && !offline && !widget.readOnly,
                    isLecturer: canAuthorNow,
                    currentUserId: _currentUserId,
                    mutating: _mutating,
                    onResolve: () => _updateStatus(item, 'RESOLVED_BY_STUDENT'),
                    onVerify: () => _updateStatus(item, 'VERIFIED'),
                    onReopen: () => _updateStatus(item, 'REOPENED'),
                    onEditDraft: () => _editDraft(item),
                    onDeleteDraft: () => _deleteDraft(idOf(item)),
                    onConvertToTask: () => _convertToTask(item),
                    onReply: () => _addReply(idOf(item)),
                    onJump: widget.onJump == null
                        ? null
                        : (page, quote) {
                            Navigator.pop(context, _changed);
                            widget.onJump!(page, quote);
                          },
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          ],
        ),
      ),
    );
  }
}

class _AnnotationCard extends StatelessWidget {
  const _AnnotationCard({
    required this.auth,
    required this.projectId,
    required this.item,
    required this.isStudent,
    required this.isLecturer,
    required this.currentUserId,
    required this.mutating,
    required this.onResolve,
    required this.onVerify,
    required this.onReopen,
    required this.onEditDraft,
    required this.onDeleteDraft,
    required this.onConvertToTask,
    required this.onReply,
    this.onJump,
  });

  final AuthController auth;
  final int projectId;
  final Json item;
  final bool isStudent;
  final bool isLecturer;
  final int currentUserId;
  final bool mutating;
  final VoidCallback onResolve;
  final VoidCallback onVerify;
  final VoidCallback onReopen;
  final VoidCallback onEditDraft;
  final VoidCallback onDeleteDraft;
  final VoidCallback onConvertToTask;
  final VoidCallback onReply;
  final void Function(int, String)? onJump;

  @override
  Widget build(BuildContext context) {
    final id = idOf(item);
    final page = (item['pageNumber'] as num?)?.toInt() ?? 1;
    final severity = textOf(item, 'severity', 'MUST_FIX').toUpperCase();
    final visibility = textOf(item, 'visibility', 'PUBLISHED').toUpperCase();
    final status = textOf(item, 'status', 'OPEN').toUpperCase();
    final jump = onJump;
    final quote = textOf(item, 'quoteText', '');
    final resolutionNote = textOf(item, 'resolutionNote', '');
    final linkedTaskId = (item['linkedTaskId'] as num?)?.toInt();
    final authorUserId = (item['authorUserId'] as num?)?.toInt() ?? 0;
    final replies = item['replies'] is List
        ? recordsOf(item['replies'])
        : const <Json>[];

    final isDraft = visibility == 'DRAFT';
    final canStudentResolve =
        isStudent && !isDraft && (status == 'OPEN' || status == 'REOPENED');
    final canStudentConvert = isStudent && !isDraft && linkedTaskId == null;
    final canLecturerVerify =
        isLecturer && !isDraft && status == 'RESOLVED_BY_STUDENT';
    final canDeleteDraft =
        isLecturer && isDraft && authorUserId == currentUserId;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                StatusBadge('Trang $page', tone: StatusTone.neutral),
                StatusBadge(
                  _annotationSeverityLabel(severity),
                  tone: _annotationSeverityTone(severity),
                ),
                if (isDraft)
                  const StatusBadge('Bản nháp', tone: StatusTone.warning)
                else
                  StatusBadge(
                    _annotationStatusLabel(status),
                    tone: _annotationStatusTone(status),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${textOf(item, 'authorName', 'Giảng viên')} · ${_authorRoleLabel(item['authorRole'] as String?)}',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: context.pmsTextMuted,
              ),
            ),
            if (jump != null)
              TextButton.icon(
                icon: const Icon(Icons.my_location_outlined),
                label: Text(
                  '${context.tr('Xem vị trí')} · ${context.tr('Trang')} $page',
                ),
                onPressed: () {
                  jump(page, quote);
                },
              ),
            if (quote.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: context.pmsSurfaceMuted,
                  borderRadius: BorderRadius.circular(8),
                  border: const Border(
                    left: BorderSide(color: AppColors.primary, width: 3),
                  ),
                ),
                child: Text(
                  '“$quote”',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontStyle: FontStyle.italic,
                    color: context.pmsTextMuted,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              textOf(item, 'commentBody'),
              style: TextStyle(fontSize: 14, color: context.pmsText),
            ),
            if (resolutionNote.isNotEmpty) ...[
              const SizedBox(height: 8),
              AcademicNotice(
                message: 'Giải trình khắc phục: $resolutionNote',
                tone: status == 'VERIFIED'
                    ? NoticeTone.info
                    : NoticeTone.waiting,
              ),
            ],
            if (textOf(item, 'resolvedByName', '').isNotEmpty ||
                item['resolvedAt'] != null) ...[
              const SizedBox(height: 4),
              Text(
                'SV báo sửa: ${textOf(item, 'resolvedByName', 'Sinh viên')}${item['resolvedAt'] != null ? ' · ${displayDate(item['resolvedAt'])}' : ''}',
                style: TextStyle(fontSize: 12, color: context.pmsTextMuted),
              ),
            ],
            if (textOf(item, 'verifiedByName', '').isNotEmpty ||
                item['verifiedAt'] != null) ...[
              const SizedBox(height: 2),
              Text(
                'GV xác nhận: ${textOf(item, 'verifiedByName', 'Giảng viên')}${item['verifiedAt'] != null ? ' · ${displayDate(item['verifiedAt'])}' : ''}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.confirm,
                ),
              ),
            ],
            if (replies.isNotEmpty) ...[
              const Divider(height: 16),
              for (final reply in replies)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.subdirectory_arrow_right,
                        size: 16,
                        color: context.pmsTextMuted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${textOf(reply, 'authorName', '')}: ${textOf(reply, 'body', '')}',
                          style: TextStyle(
                            fontSize: 13,
                            color: context.pmsText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (canStudentResolve)
                  FilledButton(
                    key: Key('annotation-resolve-$id'),
                    onPressed: mutating ? null : onResolve,
                    child: Text(context.tr('Báo đã khắc phục')),
                  ),
                if (canStudentConvert)
                  OutlinedButton.icon(
                    key: Key('annotation-convert-$id'),
                    onPressed: mutating ? null : onConvertToTask,
                    icon: const Icon(Icons.add_task_outlined, size: 16),
                    label: Text(context.tr('Tạo công việc')),
                  ),
                if (canLecturerVerify) ...[
                  FilledButton(
                    key: Key('annotation-verify-$id'),
                    style: ActionIntent.confirm.style,
                    onPressed: mutating ? null : onVerify,
                    child: const Text('Xác nhận đã sửa'),
                  ),
                  OutlinedButton(
                    key: Key('annotation-reopen-$id'),
                    onPressed: mutating ? null : onReopen,
                    child: const Text('Mở lại'),
                  ),
                ],
                if (canDeleteDraft) ...[
                  OutlinedButton.icon(
                    key: Key('annotation-edit-$id'),
                    onPressed: mutating ? null : onEditDraft,
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Sửa nháp'),
                  ),
                  TextButton.icon(
                    key: Key('annotation-delete-$id'),
                    onPressed: mutating ? null : onDeleteDraft,
                    icon: const Icon(
                      Icons.delete_outline,
                      size: 16,
                      color: AppColors.danger,
                    ),
                    label: const Text(
                      'Xóa nháp',
                      style: TextStyle(color: AppColors.danger),
                    ),
                  ),
                ],
                if (!isDraft)
                  TextButton.icon(
                    key: Key('annotation-reply-$id'),
                    onPressed: mutating ? null : onReply,
                    icon: const Icon(Icons.reply_outlined, size: 16),
                    label: Text(context.tr('Trả lời')),
                  ),
                if (linkedTaskId != null && linkedTaskId > 0)
                  TextButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => TaskDetailScreen(
                          auth: auth,
                          id: linkedTaskId,
                          onChanged: () {},
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.task_alt_outlined, size: 16),
                    label: Text(context.tr('Mở công việc liên kết')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
