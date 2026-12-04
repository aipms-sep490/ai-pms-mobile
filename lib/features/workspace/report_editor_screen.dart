import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import 'workspace_models.dart';

/// Quick progress report composer backed by `/progress-reports/prefill`,
/// create/update draft, and submit with concurrency & 409 lock handling.
class ReportEditorScreen extends StatefulWidget {
  const ReportEditorScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.existingReport,
  });

  final AuthController auth;
  final int projectId;
  final Json? existingReport;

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
  List<Json> _evidence = [];
  String? _error;
  String? _notice;

  bool get _editing => _reportId != null;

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
    super.dispose();
  }

  Future<void> _init() async {
    final existing = widget.existingReport;
    if (existing != null) {
      _hydrateExisting(existing);
      setState(() => _loading = false);
      return;
    }
    await _loadPrefill();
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
      final data = await widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/progress-reports/prefill',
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
          _planned.text = draft['plannedWork'] as String;
        }
        if (textOf(draft, 'issuesAndRisks', '').isNotEmpty) {
          _risks.text = draft['issuesAndRisks'] as String;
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
        Navigator.pop(context, finalResult);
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
                        FormSectionCard(
                          title: 'Thông tin kỳ báo cáo',
                          subtitle:
                              '${displayDate(_periodStart)} – ${displayDate(_periodEnd)}',
                          icon: Icons.summarize_outlined,
                          children: [
                            if (!_editing) ...[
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
                              decoration: const InputDecoration(
                                labelText: 'Công việc đã hoàn thành',
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _inProgress,
                              enabled: !_saving,
                              minLines: 2,
                              maxLines: 4,
                              decoration: const InputDecoration(
                                labelText: 'Đang thực hiện',
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _planned,
                              enabled: !_saving,
                              minLines: 2,
                              maxLines: 4,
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
                              decoration: const InputDecoration(
                                labelText: 'Bước tiếp theo',
                              ),
                            ),
                          ],
                        ),
                        if (_evidence.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          FormSectionCard(
                            title: 'Dữ liệu tham chiếu',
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
                onPressed: _saving || _loading || _needsReload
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
