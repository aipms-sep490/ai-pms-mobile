import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/paged_records.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../gates_final/document_annotations_sheet.dart';
import 'workspace_models.dart';

export '../peer_eval/champion_box_voting_screen.dart' show PeerEvaluationScreen;

/// 1-tap team Working Agreement view and member consent screen.
class WorkingAgreementScreen extends StatefulWidget {
  const WorkingAgreementScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback onChanged;

  @override
  State<WorkingAgreementScreen> createState() => _WorkingAgreementScreenState();
}

class _WorkingAgreementScreenState extends State<WorkingAgreementScreen> {
  int _revision = 0;
  bool _saving = false;
  String? _message;
  bool _failed = false;

  Future<void> _accept(Json agreement) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/working-agreement/acceptances',
        method: 'POST',
        body: {
          'agreementId': idOf(agreement),
          'concurrencyToken': textOf(agreement, 'concurrencyToken', ''),
        },
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Bạn đã xác nhận đồng thuận quy ước làm việc.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
          if (error is ApiException && error.requiresReload) {
            _revision++;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<Json> _parseSections(Json agreement) {
    final raw = agreement['contentJson'];
    if (raw is! String || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return recordsOf(decoded);
      if (decoded is Json && decoded['sections'] is List) {
        return recordsOf(decoded['sections']);
      }
    } catch (_) {}
    return [
      {'title': 'Nội dung quy ước', 'body': raw},
    ];
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Quy ước làm việc'),
        automaticallyImplyLeading: !_saving,
      ),
      body: RemotePage<Json?>(
        title: 'Quy ước làm việc',
        showHeading: false,
        revision: _revision,
        load: () async {
          final result = await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/working-agreement',
          );
          return result == null ? null : objectOf(result);
        },
        content: (context, agreement, refresh) {
          if (agreement == null) {
            return const [
              EmptyStateCard(
                icon: Icons.handshake_outlined,
                tone: StatusTone.info,
                title: 'Nhóm chưa phát hành quy ước làm việc. Trưởng nhóm có thể tạo trên web.',
              ),
            ];
          }
          final acceptedByMe = agreement['acceptedByMe'] == true;
          final acceptances = agreement['acceptances'] is List
              ? recordsOf(agreement['acceptances'])
              : const <Json>[];
          final memberCount = (agreement['memberCount'] as num?)?.toInt() ?? 0;
          final sections = _parseSections(agreement);
          final status = textOf(agreement, 'status').toUpperCase();
          final actions = agreement['actions'] is List
              ? recordsOf(agreement['actions'])
              : const <Json>[];
          Json? acceptAction;
          for (final action in actions) {
            if (textOf(action, 'code', '').toLowerCase() ==
                'accept_working_agreement') {
              acceptAction = action;
              break;
            }
          }
          final readiness = agreement['readiness'] is Map
              ? objectOf(agreement['readiness'])
              : null;
          final readinessReasons =
              readiness != null && readiness['reasons'] is List
              ? (readiness['reasons'] as List)
                    .map((r) => '$r'.trim())
                    .where((r) => r.isNotEmpty)
                    .toList()
              : const <String>[];
          final canAccept = acceptAction != null
              ? acceptAction['allowed'] == true && !acceptedByMe
              : !acceptedByMe &&
                    (status == 'ACTIVE' || status == 'PUBLISHED') &&
                    agreement['canAccept'] != false &&
                    (widget.auth.user?.isStudent ?? false);

          return [
            if (_message != null) ...[
              FeedbackBanner(_message!, failed: _failed),
              const SizedBox(height: 14),
            ],
            AcademicHeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Text(
                          'Phiên bản v${agreement['version'] ?? 1}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                        StatusBadge(
                          statusText(status),
                          tone: StatusBadge.toneForStatus(status),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  ProgressBarRow(
                    label:
                        'Đã đồng thuận: ${acceptances.length}/$memberCount thành viên',
                    valueLabel: memberCount > 0
                        ? '${((acceptances.length / memberCount) * 100).round()}%'
                        : '0%',
                    progress: memberCount > 0
                        ? acceptances.length / memberCount
                        : 0.0,
                    color: AppColors.confirm,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (canAccept) ...[
              AcademicAction(
                buttonKey: const Key('accept-agreement-button'),
                label: _saving ? 'Đang xác nhận…' : 'Đồng ý quy ước làm việc',
                intent: ActionIntent.confirm,
                loading: _saving,
                onPressed: () => _accept(agreement),
              ),
              const SizedBox(height: 18),
            ] else if (acceptedByMe) ...[
              const AcademicNotice(
                tone: NoticeTone.success,
                title: 'Bạn đã xác nhận đồng thuận',
                message: 'Phiên bản hiện hành đã ghi nhận sự đồng ý của bạn.',
              ),
              const SizedBox(height: 18),
            ] else if (readinessReasons.isNotEmpty) ...[
              AcademicNotice(
                tone: NoticeTone.info,
                title: 'Trạng thái quy ước nhóm',
                message: readinessReasons.map(statusText).join(' · '),
              ),
              const SizedBox(height: 18),
            ],
            if (acceptances.isNotEmpty) ...[
              SectionHeader(
                'Thành viên đã xác nhận',
                icon: Icons.how_to_reg_outlined,
                trailing: StatusBadge(
                  '${acceptances.length}/$memberCount',
                  tone: acceptances.length >= memberCount && memberCount > 0
                      ? StatusTone.success
                      : StatusTone.info,
                ),
              ),
              const SizedBox(height: 8),
              for (final acc in acceptances)
                RecordTile(
                  title: textOf(
                    acc,
                    'fullName',
                    textOf(
                      acc,
                      'userName',
                      'Thành viên #${acc['userId'] ?? ''}',
                    ),
                  ),
                  leadingWidget: InitialsAvatar(
                    name: textOf(
                      acc,
                      'fullName',
                      textOf(acc, 'userName', 'TV'),
                    ),
                    size: 36,
                  ),
                  badge: 'Đã đồng thuận',
                  badgeTone: StatusTone.success,
                  subtitle: acc['acceptedAt'] != null
                      ? 'Xác nhận lúc ${displayDate(acc['acceptedAt'])}'
                      : 'Đã ký quy ước nhóm',
                ),
              const SizedBox(height: 14),
            ],
            for (final section in sections)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Surface(
                  child: ContentSection(
                    textOf(section, 'title', 'Điều khoản'),
                    textOf(section, 'body', ''),
                  ),
                ),
              ),
          ];
        },
      ),
    ),
  );
}

/// Project Action Items list with valid V4 source selection and terminal-state protection.
class ActionItemsScreen extends StatefulWidget {
  const ActionItemsScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.onChanged,
    this.meetingId,
    this.progressReportId,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback onChanged;
  final int? meetingId;
  final int? progressReportId;

  @override
  State<ActionItemsScreen> createState() => _ActionItemsScreenState();
}

class _ActionItemsScreenState extends State<ActionItemsScreen>
    with SyncBusMixin<ActionItemsScreen> {
  String _statusFilter = '';
  int _revision = 0;
  bool _saving = false;
  bool _openingCreate = false;

  @override
  Set<SyncTopic> get syncTopics => const {
    SyncTopic.tasks,
    SyncTopic.meetings,
    SyncTopic.reports,
    SyncTopic.project,
  };

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted && !_saving) setState(() => _revision++);
  }

  /// Exact BE transition matrix from `UpdateProjectActionItemStatusCommandHandler`.
  static List<String> _allowedNextStatuses(String raw) =>
      switch (raw.toUpperCase()) {
        'TODO' || 'OPEN' => const ['IN_PROGRESS', 'BLOCKED', 'CANCELLED'],
        'IN_PROGRESS' => const ['DONE', 'BLOCKED', 'TODO', 'CANCELLED'],
        'BLOCKED' => const ['IN_PROGRESS', 'TODO', 'CANCELLED'],
        'DONE' => const ['IN_PROGRESS'],
        'CANCELLED' => const ['TODO'],
        _ => const ['IN_PROGRESS', 'BLOCKED', 'CANCELLED'],
      };

  static String _transitionSubtitle(String from, String to) {
    if (from == 'DONE' && to == 'IN_PROGRESS') {
      return 'Mở lại việc đã hoàn thành (Trưởng nhóm / GVHD / Bộ môn)';
    }
    if (from == 'CANCELLED' && to == 'TODO') {
      return 'Khôi phục việc đã hủy (Trưởng nhóm / GVHD / Bộ môn)';
    }
    return switch (to) {
      'IN_PROGRESS' => 'Chuyển sang đang thực hiện',
      'DONE' => 'Xác nhận đã hoàn thành',
      'BLOCKED' => 'Đánh dấu đang gặp vướng mắc',
      'TODO' => 'Đưa về danh sách cần thực hiện',
      'CANCELLED' => 'Hủy mục hành động này',
      _ => statusText(to),
    };
  }

  Future<void> _changeStatus(Json item) async {
    if (_saving) return;
    final current = textOf(item, 'status', 'TODO').toUpperCase();
    final options = _allowedNextStatuses(current);
    final nextStatus = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => KeyboardSafeSheet(
        title: 'Cập nhật trạng thái',
        subtitle: textOf(item, 'title'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final target in options)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  target == 'DONE'
                      ? Icons.check_circle_outline
                      : target == 'CANCELLED'
                      ? Icons.cancel_outlined
                      : target == 'BLOCKED'
                      ? Icons.block_outlined
                      : target == 'IN_PROGRESS'
                      ? Icons.play_circle_outline
                      : Icons.radio_button_unchecked,
                  color: statusTonePalette(StatusBadge.toneForStatus(target))
                      .$1,
                ),
                title: Text(statusText(target)),
                subtitle: Text(_transitionSubtitle(current, target)),
                onTap: () => Navigator.pop(sheet, target),
              ),
          ],
        ),
      ),
    );
    if (!mounted || nextStatus == null) return;

    if (nextStatus == 'DONE' || nextStatus == 'CANCELLED') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(
            nextStatus == 'DONE'
                ? 'Đánh dấu hoàn thành?'
                : 'Hủy mục hành động?',
          ),
          content: Text(
            nextStatus == 'DONE'
                ? 'Mục hành động sẽ chuyển sang Đã hoàn thành. Chỉ Trưởng nhóm hoặc GVHD mới có thể mở lại.'
                : 'Mục hành động sẽ chuyển sang Đã hủy. Chỉ Trưởng nhóm hoặc GVHD mới có thể khôi phục.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(nextStatus == 'DONE' ? 'Hoàn thành' : 'Xác nhận hủy'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }

    setState(() => _saving = true);
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/action-items/${idOf(item)}/status',
        method: 'POST',
        body: {
          'status': nextStatus,
          'concurrencyToken': item['concurrencyToken'],
        },
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.meetings,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) setState(() => _revision++);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
        if (error is ApiException && error.requiresReload) {
          setState(() => _revision++);
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _create() async {
    if (_saving || _openingCreate) return;
    _openingCreate = true;
    List<Json> meetings = const [];
    List<Json> reports = const [];
    try {
      if (widget.meetingId == null && widget.progressReportId == null) {
        final sources = await Future.wait<Object?>([
          widget.auth
              .request(
                '/api/v1/projects/${widget.projectId}/meetings?page=1&pageSize=20',
              )
              .catchError((_) => null),
          widget.auth
              .request(
                '/api/v1/projects/${widget.projectId}/progress-reports?page=1&pageSize=20',
              )
              .catchError((_) => null),
        ]);
        if (!mounted) return;
        if (sources[0] is Json && (sources[0] as Json)['items'] is List) {
          meetings = recordsOf((sources[0] as Json)['items'])
              .where((m) => m['status'] != 'CANCELLED')
              .toList();
        }
        if (sources[1] is Json && (sources[1] as Json)['items'] is List) {
          reports = recordsOf((sources[1] as Json)['items']);
        }
        if (meetings.isEmpty && reports.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Cần có ít nhất một cuộc họp hoặc báo cáo tiến độ để gắn mục hành động.',
              ),
            ),
          );
          return;
        }
      }

      final payload = await showDialog<Json>(
        context: context,
        builder: (_) => _CreateActionItemDialog(
          fixedMeetingId: widget.meetingId,
          fixedReportId: widget.progressReportId,
          meetings: meetings,
          reports: reports,
        ),
      );
      if (!mounted || payload == null) return;
      setState(() => _saving = true);
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/action-items',
        method: 'POST',
        body: payload,
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.meetings,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) setState(() => _revision++);
    } catch (error) {
      if (mounted) {
        showAppFeedbackSnackBar(
          context,
          errorText(error),
          tone: NoticeTone.problem,
        );
      }
    } finally {
      _openingCreate = false;
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final queryMap = <String, String>{
      if (widget.meetingId != null) 'meetingId': '${widget.meetingId}',
      if (widget.progressReportId != null)
        'progressReportId': '${widget.progressReportId}',
      if (_statusFilter.isNotEmpty) 'status': _statusFilter,
    };
    final query = queryMap.isEmpty
        ? ''
        : '?${Uri(queryParameters: queryMap).query}';
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Việc cần làm sau họp'),
          automaticallyImplyLeading: !_saving,
          actions: [
            IconButton(
              tooltip: 'Thêm việc cần làm',
              onPressed: _saving ? null : _create,
              icon: const Icon(Icons.add_task_outlined),
            ),
          ],
        ),
        body: PagedRecords(
          auth: widget.auth,
          title: 'Việc cần làm',
          showHeading: false,
          revision: _revision,
          path: '/api/v1/projects/${widget.projectId}/action-items$query',
          emptyText: _statusFilter.isEmpty
              ? 'Chưa có việc cần làm nào.'
              : 'Không có việc cần làm ở trạng thái "${statusText(_statusFilter)}".',
          leading: [
            HorizontalChoices(
              children: [
                for (final entry in const {
                  '': 'Tất cả',
                  'TODO': 'Cần làm',
                  'IN_PROGRESS': 'Đang làm',
                  'BLOCKED': 'Bị chặn',
                  'DONE': 'Đã xong',
                  'CANCELLED': 'Đã hủy',
                }.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _statusFilter == entry.key,
                    onSelected: (_) => setState(() {
                      _statusFilter = entry.key;
                      _revision++;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          item: (context, item, refresh) {
            final status = textOf(item, 'status', 'TODO').toUpperCase();
            if (_statusFilter.isNotEmpty && status != _statusFilter) {
              return const SizedBox.shrink();
            }
            final terminal = status == 'DONE' || status == 'CANCELLED';
            final sourceType = textOf(item, 'sourceType', '').toUpperCase();
            final sourceBadge = switch (sourceType) {
              'DOCUMENT_ANNOTATION' => (
                'Từ Nhận xét tài liệu',
                StatusTone.danger,
              ),
              'SUPERVISOR_BROADCAST' => (
                'Từ Mốc kiểm tra chung',
                StatusTone.warning,
              ),
              'MEETING' => ('Từ Cuộc họp', StatusTone.info),
              'PROGRESS_REPORT' => ('Từ Báo cáo tuần', StatusTone.primary),
              _ => null,
            };
            return RecordTile(
              title: textOf(item, 'title'),
              icon: status == 'DONE'
                  ? Icons.check_circle_outline
                  : status == 'CANCELLED'
                  ? Icons.cancel_outlined
                  : status == 'BLOCKED'
                  ? Icons.block_outlined
                  : status == 'IN_PROGRESS'
                  ? Icons.play_circle_outline
                  : Icons.radio_button_unchecked,
              badge: statusText(status),
              badgeTone: StatusBadge.toneForStatus(status),
              secondaryBadge: sourceBadge?.$1,
              secondaryBadgeTone: sourceBadge?.$2 ?? StatusTone.neutral,
              subtitle:
                  '${textOf(item, 'ownerName', 'Chưa phân công')}${item['dueAt'] != null ? ' · Hạn ${displayDate(item['dueAt'])}' : ''}${terminal ? ' · Chạm để mở lại nếu có quyền' : ' · Chạm để đổi trạng thái'}',
              onTap: _saving ? null : () => _changeStatus(item),
            );
          },
        ),
      ),
    );
  }
}

class _CreateActionItemDialog extends StatefulWidget {
  const _CreateActionItemDialog({
    this.fixedMeetingId,
    this.fixedReportId,
    required this.meetings,
    required this.reports,
  });

  final int? fixedMeetingId;
  final int? fixedReportId;
  final List<Json> meetings;
  final List<Json> reports;

  @override
  State<_CreateActionItemDialog> createState() =>
      _CreateActionItemDialogState();
}

class _CreateActionItemDialogState extends State<_CreateActionItemDialog> {
  final _titleCtrl = TextEditingController();
  late String _sourceType;
  int? _meetingId;
  int? _reportId;
  String? _error;

  bool get _hasFixedSource =>
      widget.fixedMeetingId != null || widget.fixedReportId != null;

  @override
  void initState() {
    super.initState();
    if (widget.fixedMeetingId != null) {
      _sourceType = 'MEETING';
      _meetingId = widget.fixedMeetingId;
    } else if (widget.fixedReportId != null) {
      _sourceType = 'PROGRESS_REPORT';
      _reportId = widget.fixedReportId;
    } else if (widget.meetings.isNotEmpty) {
      _sourceType = 'MEETING';
      _meetingId = idOf(widget.meetings.first);
    } else {
      _sourceType = 'PROGRESS_REPORT';
      _reportId = widget.reports.isNotEmpty ? idOf(widget.reports.first) : null;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Nhập nội dung việc cần làm.');
      return;
    }
    if (_sourceType == 'MEETING' && _meetingId == null) {
      setState(() => _error = 'Chọn cuộc họp liên quan.');
      return;
    }
    if (_sourceType == 'PROGRESS_REPORT' && _reportId == null) {
      setState(() => _error = 'Chọn báo cáo tiến độ liên quan.');
      return;
    }
    Navigator.pop<Json>(context, {
      'sourceType': _sourceType,
      if (_sourceType == 'MEETING') 'meetingId': _meetingId,
      if (_sourceType == 'PROGRESS_REPORT') 'progressReportId': _reportId,
      'title': title,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Thêm việc cần làm'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_hasFixedSource) ...[
          if (widget.meetings.isNotEmpty && widget.reports.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Từ cuộc họp'),
                  selected: _sourceType == 'MEETING',
                  onSelected: (_) => setState(() {
                    _sourceType = 'MEETING';
                    _meetingId ??= idOf(widget.meetings.first);
                    _error = null;
                  }),
                ),
                ChoiceChip(
                  label: const Text('Từ báo cáo'),
                  selected: _sourceType == 'PROGRESS_REPORT',
                  onSelected: (_) => setState(() {
                    _sourceType = 'PROGRESS_REPORT';
                    _reportId ??= idOf(widget.reports.first);
                    _error = null;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (_sourceType == 'MEETING' && widget.meetings.isNotEmpty)
            DropdownButtonFormField<int>(
              initialValue: _meetingId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Cuộc họp nguồn'),
              items: [
                for (final m in widget.meetings)
                  DropdownMenuItem(
                    value: idOf(m),
                    child: Text(
                      textOf(m, 'title', 'Cuộc họp #${idOf(m)}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _meetingId = v),
            ),
          if (_sourceType == 'PROGRESS_REPORT' && widget.reports.isNotEmpty)
            DropdownButtonFormField<int>(
              initialValue: _reportId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Báo cáo nguồn'),
              items: [
                for (final r in widget.reports)
                  DropdownMenuItem(
                    value: idOf(r),
                    child: Text(
                      '${statusText(r['reportType'])} · ${displayDate(r['periodStart'])}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _reportId = v),
            ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _titleCtrl,
          maxLength: 200,
          decoration: InputDecoration(
            labelText: 'Nội dung việc cần làm',
            errorText: _error,
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Tạo')),
    ],
  );
}

/// Read-only hub tracking: Health Pulse (lecturer), Pinned Resources, Deliverables & Reference Documents.
class ProjectTrackingScreen extends StatefulWidget {
  const ProjectTrackingScreen({
    super.key,
    required this.auth,
    required this.projectId,
  });

  final AuthController auth;
  final int projectId;

  @override
  State<ProjectTrackingScreen> createState() => _ProjectTrackingScreenState();
}

class _ProjectTrackingScreenState extends State<ProjectTrackingScreen>
    with SyncBusMixin<ProjectTrackingScreen> {
  String _tab = 'hub';
  int _revision = 0;

  @override
  Set<SyncTopic> get syncTopics => const {
    SyncTopic.project,
    SyncTopic.gates,
    SyncTopic.results,
  };

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted) setState(() => _revision++);
  }

  bool get _canViewHealthPulse =>
      (widget.auth.user?.isLecturer ?? false) ||
      (widget.auth.user?.isDepartmentStaff ?? false);

  Future<Json> _load() async {
    final errors = <String, String>{};
    Future<Object?> safeGet(
      String key,
      String path, {
      bool silent = false,
    }) async {
      try {
        return await widget.auth.request(path);
      } catch (error) {
        if (silent ||
            (error is ApiException &&
                (error.statusCode == 404 ||
                    error.statusCode == 403 ||
                    error.statusCode == 410))) {
          return null;
        }
        errors[key] = errorText(error);
        return null;
      }
    }

    final results = await Future.wait<Object?>([
      _canViewHealthPulse
          ? safeGet(
              'pulse',
              '/api/v1/projects/${widget.projectId}/hub/health-pulse',
            )
          : Future<Object?>.value(null),
      safeGet(
        'pins',
        '/api/v1/projects/${widget.projectId}/hub/pinned-resources',
      ),
      safeGet(
        'deliverables',
        '/api/v1/projects/${widget.projectId}/deliverables',
      ),
      safeGet(
        'projectFiles',
        '/api/v1/projects/${widget.projectId}/files?page=1&pageSize=20',
        silent: true,
      ),
      safeGet(
        'projectDetail',
        '/api/v1/projects/${widget.projectId}',
        silent: true,
      ),
      safeGet(
        'portals',
        '/api/v1/projects/${widget.projectId}/external-portals',
        silent: true,
      ),
    ]);

    List<Json> deptDocs = const <Json>[];
    final projectDetail = results[4] is Json ? results[4] as Json : null;
    final majorIds = <int>[];
    if (projectDetail != null) {
      if (projectDetail['majors'] is List) {
        for (final m in recordsOf(projectDetail['majors'])) {
          final mid = (m['majorId'] ?? m['id']) as num?;
          if (mid != null &&
              mid.toInt() > 0 &&
              !majorIds.contains(mid.toInt())) {
            majorIds.add(mid.toInt());
          }
        }
      }
      if (majorIds.isEmpty && projectDetail['majorId'] is num) {
        final id = (projectDetail['majorId'] as num).toInt();
        if (id > 0) majorIds.add(id);
      }
    }
    if (majorIds.isNotEmpty) {
      final rawDocsList = await Future.wait<Object?>(
        majorIds
            .take(4)
            .map(
              (mid) => safeGet(
                'departmentDocuments_$mid',
                '/api/v1/academic/department-documents?majorId=$mid',
                silent: true,
              ),
            ),
      );
      final seenDocIds = <int>{};
      final mergedDocs = <Json>[];
      for (final rawDocs in rawDocsList) {
        if (rawDocs is List) {
          for (final d in recordsOf(rawDocs)) {
            if (textOf(d, 'status', 'PUBLISHED').toUpperCase() != 'PUBLISHED') {
              continue;
            }
            final did = idOf(d);
            if (did > 0 && !seenDocIds.add(did)) continue;
            mergedDocs.add(d);
          }
        }
      }
      deptDocs = mergedDocs;
    }

    final portals = results[5] is Json ? results[5] as Json : null;
    final flmRaw = portals == null ? '' : textOf(portals, 'flmUrl', '');

    final rawFiles = results[3];
    final loadedFiles = rawFiles is Json && rawFiles['items'] is List
        ? recordsOf(rawFiles['items'])
        : rawFiles is List
        ? recordsOf(rawFiles)
        : const <Json>[];
    final fileAnnotationSummaries = loadedFiles.isNotEmpty
        ? await fetchDocumentAnnotationSummary(
            widget.auth,
            widget.projectId,
            targetType: 'PROJECT_FILE',
            targetIds: loadedFiles.map(idOf).where((id) => id > 0).toList(),
          )
        : const <int, Json>{};

    return {
      'pulse': results[0],
      'pins': results[1],
      'deliverables': results[2],
      'projectFiles': results[3],
      'fileAnnotationSummaries': fileAnnotationSummaries,
      'departmentDocuments': deptDocs,
      'flmUrl': externalUri(flmRaw) != null ? flmRaw : null,
      'errors': errors,
    };
  }

  Future<void> _openUrl(String raw) async {
    final uri = externalUri(raw);
    if (uri == null) return;
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không thể mở liên kết này trên thiết bị.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không thể mở liên kết này trên thiết bị.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        _canViewHealthPulse
            ? 'Theo dõi hồ sơ & sức khỏe'
            : 'Theo dõi hồ sơ & tài nguyên',
      ),
    ),
    body: RemotePage<Json>(
      title: 'Theo dõi đồ án',
      showHeading: false,
      revision: _revision,
      load: _load,
      leading: [
        HorizontalChoices(
          children: [
            for (final entry in {
              'hub': _canViewHealthPulse
                  ? 'Sức khỏe & ghim'
                  : 'Tài nguyên ghim',
              'deliverables': 'Sản phẩm & Tài liệu',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _tab == entry.key,
                onSelected: (_) => setState(() => _tab = entry.key),
              ),
          ],
        ),
        const SizedBox(height: 16),
      ],
      content: (context, data, refresh) {
        final errors = data['errors'] is Map<String, String>
            ? data['errors'] as Map<String, String>
            : const <String, String>{};
        if (_tab == 'hub') {
          final pulse = data['pulse'] is Json ? data['pulse'] as Json : null;
          final pins = data['pins'] is List
              ? recordsOf(data['pins'])
              : const <Json>[];
          final tabError = errors['pulse'] ?? errors['pins'];
          return [
            if (tabError != null) ...[
              Notice(tabError, retry: refresh),
              const SizedBox(height: 14),
            ],
            if (pulse != null) ...[
              AcademicHeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          const Text(
                            'Sức khỏe đồ án',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text,
                            ),
                          ),
                          StatusBadge(
                            statusText(pulse['status']),
                            tone: StatusBadge.toneForStatus(
                              pulse['status'] as String?,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      textOf(pulse, 'summary', 'Chưa có tóm tắt sức khỏe.'),
                      style: const TextStyle(
                        color: AppColors.textSoft,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
            const SectionHeader(
              'Tài nguyên đã ghim',
              icon: Icons.push_pin_outlined,
            ),
            const SizedBox(height: 10),
            if (pins.isEmpty)
              const EmptyStateCard(
                icon: Icons.push_pin_outlined,
                title: 'Nhóm chưa ghim tài nguyên nào.',
              )
            else
              for (final pin in pins)
                Builder(
                  builder: (context) {
                    final rawUrl = textOf(pin, 'url', '');
                    final validUrl = externalUri(rawUrl) != null;
                    final rawType = textOf(
                      pin,
                      'resourceType',
                      'LINK',
                    ).toUpperCase();
                    final typeLabel = switch (rawType) {
                      'FIGMA' => 'Figma',
                      'DRIVE' => 'Drive',
                      'DOC' => 'Tài liệu',
                      'REPO_LINK' => 'Kho mã nguồn',
                      'OTHER' => 'Liên kết khác',
                      _ => 'Liên kết',
                    };
                    return RecordTile(
                      title: textOf(pin, 'title'),
                      icon: Icons.push_pin_outlined,
                      badge: typeLabel,
                      subtitle: rawUrl.isEmpty ? 'Chưa có liên kết' : rawUrl,
                      onTap: validUrl ? () => _openUrl(rawUrl) : null,
                    );
                  },
                ),
          ];
        }
        final rawDeliverables = data['deliverables'];
        final deliverables = rawDeliverables is List
            ? recordsOf(rawDeliverables)
            : rawDeliverables is Json && rawDeliverables['items'] is List
            ? recordsOf(rawDeliverables['items'])
            : const <Json>[];
        final flmUrl = data['flmUrl'] as String?;
        final tabError = errors['deliverables'];
        return [
          if (tabError != null) ...[
            Notice(tabError, retry: refresh),
            const SizedBox(height: 14),
          ],
          if (flmUrl != null) ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.info,
                backgroundColor: AppColors.infoBg,
                side: const BorderSide(color: AppColors.infoBorder),
              ),
              onPressed: () => _openUrl(flmUrl),
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('Tải biểu mẫu FLM chuẩn ↗'),
            ),
            const SizedBox(height: 14),
          ],
          const SectionHeader(
            'Danh mục sản phẩm (chế độ đọc)',
            icon: Icons.inventory_2_outlined,
          ),
          const SizedBox(height: 10),
          if (deliverables.isEmpty)
            const EmptyStateCard(
              icon: Icons.inventory_2_outlined,
              title: 'Chưa có sản phẩm nào.',
              subtitle: 'Tải lên gói hồ sơ dung lượng lớn được thực hiện trên web AI-PMS.',
            )
          else
            for (final item in deliverables)
              RecordTile(
                title: textOf(item, 'title', textOf(item, 'name')),
                icon: Icons.inventory_2_outlined,
                badge: statusText(item['status']),
                badgeTone: StatusBadge.toneForStatus(item['status'] as String?),
                subtitle:
                    'Hạn: ${displayDate(item['dueAt'] ?? item['dueDate'])}',
              ),
          ...() {
            final rawFiles = data['projectFiles'];
            final files = rawFiles is Json && rawFiles['items'] is List
                ? recordsOf(rawFiles['items'])
                : rawFiles is List
                ? recordsOf(rawFiles)
                : const <Json>[];
            final deptDocs = data['departmentDocuments'] is List
                ? recordsOf(data['departmentDocuments'])
                : const <Json>[];
            return <Widget>[
              if (files.isNotEmpty) ...[
                const SizedBox(height: 18),
                SectionHeader(
                  'Tệp hồ sơ & minh chứng (Xem trước an toàn)',
                  icon: Icons.description_outlined,
                  trailing: StatusBadge('${files.length} tệp'),
                ),
                const SizedBox(height: 10),
                for (final file in files)
                  Builder(
                    builder: (context) {
                      final fId = idOf(file);
                      final fName = textOf(
                        file,
                        'fileName',
                        textOf(file, 'name', 'Tệp #$fId'),
                      );
                      final scanStatus = file['scanStatus'] as String?;
                      final annSummaries =
                          data['fileAnnotationSummaries'] is Map<int, Json>
                          ? data['fileAnnotationSummaries'] as Map<int, Json>
                          : const <int, Json>{};
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AcademicFileRow(
                          fileName: fName,
                          contentType: file['contentType'] as String?,
                          sizeBytes:
                              (file['sizeBytes'] ?? file['fileSizeBytes'])
                                  as num?,
                          scanStatus: scanStatus,
                          annotationBadge: buildAnnotationSummaryBadge(
                            annSummaries[fId],
                          ),
                          subtitle:
                              file['uploadedAt'] != null ||
                                  file['createdAt'] != null
                              ? 'Tải lên: ${displayDate(file['uploadedAt'] ?? file['createdAt'])}'
                              : null,
                          onTap: () => showSafeDocumentPreviewSheet(
                            context,
                            auth: widget.auth,
                            fileName: fName,
                            contentType: file['contentType'] as String?,
                            scanStatus: scanStatus,
                            safePreviewPath: '/api/v1/files/$fId/safe-preview',
                            binaryDownloadPath: '/api/v1/files/$fId/download',
                            streamPdfFileId: fId,
                            onOpenDocumentAnnotations: () async {
                              final changed =
                                  await showDocumentAnnotationsSheet(
                                    context,
                                    auth: widget.auth,
                                    projectId: widget.projectId,
                                    targetType: 'PROJECT_FILE',
                                    targetId: fId,
                                    documentTitle: fName,
                                  );
                              if (changed && mounted) await refresh();
                            },
                          ),
                        ),
                      );
                    },
                  ),
              ],
              if (deptDocs.isNotEmpty) ...[
                const SizedBox(height: 18),
                SectionHeader(
                  'Tài liệu gợi ý tham khảo',
                  icon: Icons.menu_book_outlined,
                  trailing: StatusBadge('${deptDocs.length}'),
                ),
                const SizedBox(height: 10),
                for (final doc in deptDocs)
                  Builder(
                    builder: (context) {
                      final docId = idOf(doc);
                      final docTitle = textOf(
                        doc,
                        'title',
                        textOf(doc, 'fileName', 'Tài liệu #$docId'),
                      );
                      final fName = textOf(doc, 'fileName', docTitle);
                      return RecordTile(
                        title: docTitle,
                        icon: Icons.article_outlined,
                        badge: 'v${doc['version'] ?? 1}',
                        badgeTone: StatusTone.primary,
                        subtitle: [
                          if (textOf(doc, 'code', '').isNotEmpty)
                            textOf(doc, 'code'),
                          fName,
                        ].join(' · '),
                        onTap: () => showSafeDocumentPreviewSheet(
                          context,
                          auth: widget.auth,
                          fileName: fName,
                          contentType: doc['contentType'] as String?,
                          scanStatus: 'READY',
                          safePreviewPath:
                              '/api/v1/academic/department-documents/$docId/safe-preview',
                          binaryDownloadPath:
                              '/api/v1/academic/department-documents/$docId/download',
                        ),
                      );
                    },
                  ),
              ],
            ];
          }(),
        ];
      },
    ),
  );
}
