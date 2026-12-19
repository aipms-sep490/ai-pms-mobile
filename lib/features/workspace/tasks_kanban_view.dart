import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import 'workspace_models.dart';

const _kanbanColumns = <({String status, String label, StatusTone tone})>[
  (status: 'TODO', label: 'Cần làm', tone: StatusTone.neutral),
  (status: 'IN_PROGRESS', label: 'Đang làm', tone: StatusTone.primary),
  (status: 'IN_REVIEW', label: 'Chờ duyệt', tone: StatusTone.info),
  (status: 'DONE', label: 'Hoàn thành', tone: StatusTone.success),
  (status: 'BLOCKED', label: 'Bị chặn', tone: StatusTone.danger),
  (status: 'CANCELLED', label: 'Đã hủy', tone: StatusTone.neutral),
];

/// Mobile-first interactive Kanban board view for [TasksScreen].
///
/// Uses a thumb-friendly 5-column selector + single-column focused card stream
/// so tasks never clip or lose text on 320dp–430dp viewports, while supporting
/// capability-verified 1-tap column transitions (`PATCH /api/v1/tasks/{id}/status`).
class TasksKanbanView extends StatefulWidget {
  const TasksKanbanView({
    super.key,
    required this.auth,
    required this.projectId,
    required this.tasks,
    required this.asOfUtc,
    required this.onOpenTask,
    required this.onMutated,
    this.offline = false,
    this.hasMore = false,
    this.onLoadMore,
  });

  final AuthController auth;
  final int projectId;
  final List<Json> tasks;
  final DateTime asOfUtc;
  final Future<void> Function(int taskId) onOpenTask;
  final Future<void> Function() onMutated;
  final bool offline;
  final bool hasMore;
  final VoidCallback? onLoadMore;

  @override
  State<TasksKanbanView> createState() => _TasksKanbanViewState();
}

class _TasksKanbanViewState extends State<TasksKanbanView> {
  String _selectedStatus = 'TODO';
  int? _movingTaskId;
  String? _notice;
  bool _failed = false;

  Map<String, List<Json>> _groupByStatus() {
    final map = <String, List<Json>>{
      for (final col in _kanbanColumns) col.status: <Json>[],
    };
    for (final task in widget.tasks) {
      final st = textOf(task, 'status', 'TODO').toUpperCase();
      if (map.containsKey(st)) {
        map[st]!.add(task);
      } else {
        map['TODO']!.add(task);
      }
    }
    return map;
  }

  Future<void> _moveTaskColumn(Json task) async {
    final taskId = idOf(task);
    if (_movingTaskId != null || widget.offline) return;
    setState(() {
      _movingTaskId = taskId;
      _notice = null;
      _failed = false;
    });
    try {
      final results = await Future.wait<Json>([
        widget.auth.getJson('/api/v1/tasks/$taskId'),
        widget.auth.getJson('/api/v1/tasks/$taskId/execution-actions'),
      ]);
      if (!mounted) return;
      final access = TaskAccess(results[0], results[1]);
      if (!access.canChange) {
        setState(() {
          _failed = true;
          _notice = 'Bạn hiện không có quyền chuyển trạng thái công việc này hoặc đồ án chưa hoạt động.';
          _movingTaskId = null;
        });
        return;
      }

      final currentStatus = textOf(access.task, 'status', 'TODO').toUpperCase();
      final isCoreGate = access.task['isCoreGateTask'] == true;
      final rawActions = access.capability['actions'] is List
          ? recordsOf(access.capability['actions'])
          : const <Json>[];
      final hasApproveAction = rawActions.any(
        (a) => textOf(a, 'code', textOf(a, 'action', '')) == 'approve_task',
      );
      final canApproveDone = !hasApproveAction || access.allows('approve_task');
      final allTransitions = taskTransitions(
        currentStatus,
        isCoreGateTask: isCoreGate,
      );
      final allowed = allTransitions
          .where((st) => st != 'DONE' || canApproveDone)
          .toList();
      if (allowed.isEmpty) {
        setState(() {
          _failed = false;
          _notice = !canApproveDone && allTransitions.contains('DONE')
              ? 'Chỉ Trưởng nhóm hoặc GVHD chính mới được chốt Hoàn thành.'
              : 'Công việc này không còn cột trạng thái kế tiếp hợp lệ.';
          _movingTaskId = null;
        });
        return;
      }

      setState(() => _movingTaskId = null);

      final picked =
          await showModalBottomSheet<({String status, String? reason})>(
            context: context,
            useSafeArea: true,
            isScrollControlled: true,
            builder: (sheetCtx) => TextControllerScope(
              initialValues: const [''],
              builder: (sheetCtx, ctrls) {
                final reasonCtrl = ctrls[0];
                String chosenStatus = allowed.first;
                String? formError;
                return StatefulBuilder(
                  builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
                    title: 'Chuyển cột trạng thái',
                    subtitle: textOf(access.task, 'title'),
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
                            key: const Key('kanban-move-confirm-btn'),
                            style: chosenStatus == 'DONE'
                                ? ActionIntent.confirm.style
                                : chosenStatus == 'BLOCKED' ||
                                      chosenStatus == 'CANCELLED'
                                ? ActionIntent.danger.style
                                : ActionIntent.primary.style,
                            onPressed: () {
                              final reason = reasonCtrl.text.trim();
                              final needsReopenReason =
                                  (currentStatus == 'DONE' ||
                                      currentStatus == 'CANCELLED') &&
                                  chosenStatus != currentStatus;
                              if (chosenStatus == 'BLOCKED' &&
                                  reason.length < 15) {
                                setSheet(
                                  () => formError = 'Vui lòng nhập lý do bị chặn tối thiểu 15 ký tự để nhóm và GVHD hỗ trợ.',
                                );
                                return;
                              }
                              if (needsReopenReason && reason.isEmpty) {
                                setSheet(
                                  () => formError = 'Cần nhập lý do khi mở lại hoặc thay đổi công việc đã hoàn thành/đã hủy.',
                                );
                                return;
                              }
                              Navigator.pop(sheetCtx, (
                                status: chosenStatus,
                                reason: reason.isEmpty ? null : reason,
                              ));
                            },
                            child: Text(
                              'Chuyển sang ${statusText(chosenStatus)}',
                            ),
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
                          const SizedBox(height: 10),
                        ],
                        if (!canApproveDone &&
                            allTransitions.contains('DONE')) ...[
                          const AcademicNotice(
                            tone: NoticeTone.info,
                            message: 'Quy trình duyệt 2 cấp: chỉ Trưởng nhóm hoặc GVHD chính mới chốt Hoàn thành.',
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (isCoreGate) ...[
                          const AcademicNotice(
                            tone: NoticeTone.info,
                            message: 'Công việc gắn mốc Chặng cốt lõi được bảo vệ không thể hủy.',
                          ),
                          const SizedBox(height: 10),
                        ],
                        for (final st in allowed) ...[
                          Material(
                            color: st == chosenStatus
                                ? AppColors.infoBg
                                : AppColors.surface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AcademicTokens.radiusControl,
                              ),
                              side: BorderSide(
                                color: st == chosenStatus
                                    ? AppColors.primary
                                    : AppColors.border,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: Key('kanban-target-$st'),
                              onTap: () => setSheet(() {
                                chosenStatus = st;
                                formError = null;
                              }),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 11,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      st == chosenStatus
                                          ? Icons.radio_button_checked
                                          : Icons.radio_button_unchecked,
                                      size: 20,
                                      color: st == chosenStatus
                                          ? AppColors.primary
                                          : AppColors.textMuted,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        statusText(st),
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.text,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: statusTonePalette(
                                          StatusBadge.toneForStatus(st),
                                        ).$1,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (chosenStatus == 'BLOCKED' ||
                            ((currentStatus == 'DONE' ||
                                    currentStatus == 'CANCELLED') &&
                                chosenStatus != currentStatus)) ...[
                          const SizedBox(height: 4),
                          TextField(
                            key: const Key('kanban-blocked-reason-field'),
                            controller: reasonCtrl,
                            maxLength: 1000,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: chosenStatus == 'BLOCKED'
                                  ? 'Lý do bị chặn (tối thiểu 15 ký tự) *'
                                  : 'Lý do mở lại / thay đổi *',
                              hintText: chosenStatus == 'BLOCKED'
                                  ? 'Mô tả rõ vướng mắc (tối thiểu 15 ký tự)...'
                                  : 'Ghi rõ lý do mở lại hoặc thay đổi công việc...',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          );
      if (!mounted || picked == null) return;

      setState(() => _movingTaskId = taskId);
      await widget.auth.request(
        '/api/v1/tasks/$taskId/status',
        method: 'PUT',
        body: {
          'newStatus': picked.status,
          'concurrencyToken': access.token,
          if (picked.reason != null) 'reason': picked.reason,
        },
      );
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _movingTaskId = null;
          _failed = false;
          _notice =
              'Đã chuyển công việc sang cột ${statusText(picked.status)}.';
          if (_kanbanColumns.any((c) => c.status == picked.status)) {
            _selectedStatus = picked.status;
          }
        });
      }
      await widget.onMutated();
    } catch (error) {
      if (mounted) {
        final shouldReload = error is ApiException && error.requiresReload;
        setState(() {
          _movingTaskId = null;
          _failed = true;
          _notice = shouldReload
              ? 'Công việc vừa được cập nhật bởi thành viên khác. Đã tự động tải lại trạng thái mới nhất.'
              : errorText(error);
        });
        if (shouldReload) await widget.onMutated();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final grouped = _groupByStatus();
    final visibleCols = [
      for (final col in _kanbanColumns)
        if (col.status != 'CANCELLED' ||
            (grouped['CANCELLED']?.isNotEmpty ?? false))
          col,
    ];
    final activeCol = visibleCols.firstWhere(
      (c) => c.status == _selectedStatus,
      orElse: () => visibleCols.first,
    );
    final columnTasks = grouped[activeCol.status] ?? const <Json>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_notice != null) ...[
          AcademicNotice(
            message: _notice!,
            tone: _failed ? NoticeTone.problem : NoticeTone.info,
          ),
          const SizedBox(height: 12),
        ],
        HorizontalChoices(
          children: [
            for (final col in visibleCols)
              Builder(
                builder: (_) {
                  final count = grouped[col.status]?.length ?? 0;
                  final selected = _selectedStatus == col.status;
                  return ChoiceChip(
                    key: Key('kanban-col-${col.status}'),
                    label: Text('${col.label} ($count)'),
                    selected: selected,
                    onSelected: (_) =>
                        setState(() => _selectedStatus = col.status),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                'Cột: ${activeCol.label}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
            ),
            StatusBadge('${columnTasks.length} việc', tone: activeCol.tone),
          ],
        ),
        const SizedBox(height: 10),
        if (columnTasks.isEmpty)
          EmptyStateCard(
            icon: Icons.view_kanban_outlined,
            tone: activeCol.tone,
            title: 'Chưa có công việc trong cột "${activeCol.label}".',
            subtitle: 'Chuyển cột khác bằng thanh phía trên hoặc bấm "Chuyển cột" trên một công việc để kéo sang đây.',
          )
        else
          for (final task in columnTasks) ...[
            RepaintBoundary(
              child: _KanbanTaskCard(
                task: task,
                columnTone: activeCol.tone,
                asOfUtc: widget.asOfUtc,
                moving: _movingTaskId == idOf(task),
                offline: widget.offline,
                onTap: () => widget.onOpenTask(idOf(task)),
                onMove: () => _moveTaskColumn(task),
              ),
            ),
            const SizedBox(height: 10),
          ],
        if (widget.hasMore && widget.onLoadMore != null) ...[
          const SizedBox(height: 4),
          OutlinedButton.icon(
            key: const Key('kanban-load-more-btn'),
            onPressed: widget.onLoadMore,
            icon: const Icon(Icons.expand_more, size: 18),
            label: const Text('Tải thêm công việc vào bảng cột'),
          ),
        ],
      ],
    );
  }
}

class _KanbanTaskCard extends StatelessWidget {
  const _KanbanTaskCard({
    required this.task,
    required this.columnTone,
    required this.asOfUtc,
    required this.moving,
    required this.offline,
    required this.onTap,
    required this.onMove,
  });

  final Json task;
  final StatusTone columnTone;
  final DateTime asOfUtc;
  final bool moving;
  final bool offline;
  final VoidCallback onTap;
  final VoidCallback onMove;

  @override
  Widget build(BuildContext context) {
    final taskId = idOf(task);
    final code = textOf(task, 'taskCode', textOf(task, 'code', '#$taskId'));
    final priority = textOf(task, 'priority', '').toUpperCase();
    final isCoreGate = task['isCoreGateTask'] == true;
    final isWeeklyFocus = task['isWeeklyFocus'] == true;
    final milestoneTitle = textOf(task, 'milestoneTitle', '').trim();
    final storyPoints = (task['storyPoints'] as num?)?.toInt();
    final handoff = textOf(task, 'handoffFlag', '').toUpperCase();
    final labels = (task['labels'] is List)
        ? (task['labels'] as List)
              .map((e) => '$e'.trim())
              .where((s) => s.isNotEmpty)
              .toList()
        : const <String>[];
    final dueRaw = task['dueAt'];
    final dueDt = parseApiUtcTimestamp(dueRaw);
    final overdue =
        dueDt != null &&
        dueDt.isBefore(asOfUtc) &&
        !const {
          'DONE',
          'CANCELLED',
        }.contains(textOf(task, 'status', '').toUpperCase());
    final assignees = task['assignees'] is List
        ? recordsOf(task['assignees'])
              .map(
                (a) => textOf(
                  a,
                  'userFullName',
                  textOf(a, 'fullName', textOf(a, 'name', '')),
                ),
              )
              .where((s) => s.isNotEmpty)
              .toList()
        : const <String>[];

    final accentColor = switch (columnTone) {
      StatusTone.success => AppColors.confirm,
      StatusTone.danger => AppColors.danger,
      StatusTone.warning => AppColors.warning,
      StatusTone.info || StatusTone.primary => AppColors.primary,
      StatusTone.neutral => AppColors.borderStrong,
    };

    return Surface(
      key: Key('kanban-card-$taskId'),
      accentColor: accentColor,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(code, tone: StatusTone.neutral),
                    if (priority.isNotEmpty)
                      StatusBadge(
                        statusText(priority),
                        tone: StatusBadge.toneForStatus(priority),
                      ),
                    if (overdue)
                      const StatusBadge(
                        'Quá hạn',
                        tone: StatusTone.danger,
                        icon: Icons.schedule,
                      ),
                    if (isCoreGate)
                      const StatusBadge(
                        'Mốc Chặng',
                        tone: StatusTone.info,
                        icon: Icons.lock_outline,
                      ),
                    if (isWeeklyFocus)
                      const StatusBadge(
                        '★ Trọng tâm',
                        tone: StatusTone.warning,
                      ),
                    if (storyPoints != null)
                      StatusBadge('$storyPoints SP', tone: StatusTone.neutral),
                    if (handoff.isNotEmpty && handoff != 'NONE')
                      StatusBadge(
                        statusText(handoff),
                        tone: StatusTone.warning,
                      ),
                    if (milestoneTitle.isNotEmpty)
                      StatusBadge(
                        milestoneTitle,
                        tone: StatusTone.primary,
                        icon: Icons.flag_outlined,
                      ),
                    for (final lbl in labels.take(3))
                      StatusBadge('#$lbl', tone: StatusTone.neutral),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  textOf(task, 'title'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    if (assignees.isNotEmpty)
                      Text(
                        assignees.join(', '),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    if (dueRaw != null)
                      Text(
                        'Hạn: ${displayDate(dueRaw)}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: overdue
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: overdue
                              ? AppColors.danger
                              : AppColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              OutlinedButton.icon(
                key: Key('kanban-move-$taskId'),
                onPressed: moving || offline ? null : onMove,
                icon: moving
                    ? const SizedBox.square(
                        dimension: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.swap_horiz_rounded, size: 18),
                label: Text(moving ? 'Đang chuyển…' : 'Chuyển cột'),
              ),
              TextButton(onPressed: onTap, child: const Text('Chi tiết →')),
            ],
          ),
        ],
      ),
    );
  }
}
