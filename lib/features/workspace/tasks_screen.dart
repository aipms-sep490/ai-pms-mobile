import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../dashboard/dashboard_model.dart';
import 'workspace_models.dart';
import 'task_editor_screen.dart';
import 'task_extras_section.dart';

typedef _TasksPageData = ({
  int? projectId,
  String projectTitle,
  DateTime asOfUtc,
  PageData? page,
  Json? capability,
});

class TasksScreen extends StatefulWidget {
  const TasksScreen({
    super.key,
    required this.auth,
    required this.onChanged,
    this.revision = 0,
    this.projectId,
    this.projectTitle,
    this.milestoneId,
    this.showHeading = true,
  });
  final AuthController auth;
  final VoidCallback onChanged;
  final int revision;
  final int? projectId;
  final String? projectTitle;
  final int? milestoneId;
  final bool showHeading;
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  int _page = 1;
  String _filter = 'all';
  String _search = '';
  late bool _mine =
      widget.projectId == null && (widget.auth.user?.isStudent ?? false);
  int _revision = 0;
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<_TasksPageData> _load() async {
    final isStudent = widget.auth.user?.isStudent ?? false;
    int? projectId = widget.projectId;
    var projectTitle = widget.projectTitle ?? '';
    var asOfUtc = widget.auth.api.serverNowUtc();
    Json? milestone;

    if (projectId == null && isStudent) {
      final dashboard = StudentDashboard.fromJson(
        await widget.auth.getJson('/api/v1/dashboards/student'),
      );
      asOfUtc = dashboard.asOfUtc;
      projectId = dashboard.project?.id;
      projectTitle = dashboard.project?.title ?? '';
    } else if (projectId == null && widget.milestoneId != null) {
      milestone = await widget.auth.getJson(
        '/api/v1/milestones/${widget.milestoneId}',
      );
      final rawPid = milestone['projectId'];
      if (rawPid is int && rawPid > 0) projectId = rawPid;
    }

    if (projectId == null) {
      return (
        projectId: null,
        projectTitle: '',
        asOfUtc: asOfUtc,
        page: null,
        capability: null,
      );
    }

    if (projectTitle.isEmpty) {
      final project = await widget.auth.getJson('/api/v1/projects/$projectId');
      projectTitle = textOf(project, 'title', 'Đồ án #$projectId');
    }

    if (widget.milestoneId != null) {
      milestone ??= await widget.auth.getJson(
        '/api/v1/milestones/${widget.milestoneId}',
      );
      if (milestone['projectId'] != projectId) {
        throw const ApiException(
          'Mốc tiến độ không thuộc đồ án hiện tại.',
          statusCode: 403,
        );
      }
    }

    final query = Uri(
      queryParameters: {
        'page': '$_page',
        'pageSize': '20',
        if (widget.milestoneId == null && _mine && widget.auth.user != null)
          'assigneeUserId': '${widget.auth.user!.id}',
        if (widget.milestoneId != null) 'milestoneId': '${widget.milestoneId}',
        if (_filter == 'progress') 'status': 'IN_PROGRESS',
        if (_filter == 'done') 'status': 'DONE',
        if (_filter == 'overdue') 'isOverdue': 'true',
        if (_filter == 'blocked') 'isBlocked': 'true',
        if (_search.isNotEmpty) 'search': _search,
      },
    ).query;

    final result = PageData.fromJson(
      await widget.auth.request('/api/v1/tasks/project/$projectId?$query'),
    );
    if (mounted &&
        result.items.isEmpty &&
        _page > 1 &&
        result.totalPages < _page) {
      setState(() => _page = result.totalPages < 1 ? 1 : result.totalPages);
    }

    Json? capability;
    try {
      final cap = await widget.auth.getJson(
        '/api/v1/projects/$projectId/execution-actions',
      );
      recordsOf(cap['actions']);
      if (cap['resourceType'] == 'PROJECT' &&
          cap['resourceId'] == projectId &&
          cap['projectId'] == projectId) {
        capability = cap;
      }
    } catch (_) {
      // Read-only roles (e.g. supervisors viewing milestone tasks) still browse tasks cleanly.
    }

    return (
      projectId: projectId,
      projectTitle: projectTitle,
      asOfUtc: asOfUtc,
      page: result,
      capability: capability,
    );
  }

  Future<void> _create(int projectId, Future<void> Function() refresh) async {
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskEditorScreen(
          auth: widget.auth,
          projectId: projectId,
          milestoneId: widget.milestoneId,
        ),
      ),
    );
    if (!mounted) return;
    if (result != null) {
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: projectId);
      setState(() {
        _mine = false;
        _filter = 'all';
        _search = '';
        _page = 1;
        _searchController.clear();
        _revision++;
      });
    } else {
      await refresh();
    }
  }

  void _resetFilters({bool restoreScope = false}) => setState(() {
    _filter = 'all';
    _search = '';
    _page = 1;
    if (restoreScope) {
      _mine =
          widget.projectId == null && (widget.auth.user?.isStudent ?? false);
    }
    _searchController.clear();
  });

  @override
  Widget build(BuildContext context) => RemotePage<_TasksPageData>(
    scopeKey: '$_page/$_filter/$_search/$_mine/${widget.projectId}',
    revision: widget.revision + _revision,
    showHeading: widget.showHeading,
    errorActions: [
      if (_filter != 'all' || _search.isNotEmpty || !_mine)
        TextButton.icon(
          key: const Key('task-error-clear'),
          icon: const Icon(Icons.filter_alt_off_outlined),
          label: const Text('Xóa bộ lọc'),
          onPressed: () => _resetFilters(restoreScope: true),
        ),
    ],
    title: widget.milestoneId == null
        ? (_mine ? 'Việc của tôi' : 'Việc của đồ án')
        : 'Việc trong mốc',
    load: _load,
    content: (context, data, refresh) {
      final page = data.page;
      final projectId = data.projectId;
      final capability = data.capability;
      if (page == null || projectId == null) {
        return const [
          EmptyStateCard(
            icon: Icons.assignment_outlined,
            tone: StatusTone.primary,
            title: 'Bạn chưa có đồ án. Tham gia nhóm và đăng ký đồ án trên web để bắt đầu.',
          ),
        ];
      }
      final canCreate =
          capability != null &&
          executionAllowed(
            capability,
            type: 'PROJECT',
            id: projectId,
            projectId: projectId,
            action: 'create_task',
          );
      return [
        Surface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.projectTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${page.totalCount} công việc',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (canCreate) ...[
                const SizedBox(width: 12),
                Tooltip(
                  message: 'Tạo công việc',
                  excludeFromSemantics: true,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('Tạo', semanticsLabel: 'Tạo công việc'),
                    onPressed: () => _create(projectId, refresh),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (widget.milestoneId == null &&
            (widget.auth.user?.isStudent ?? false))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: HorizontalChoices(
              children: [
                for (final mine in [true, false])
                  ChoiceChip(
                    label: Text(mine ? 'Việc của tôi' : 'Việc của đồ án'),
                    selected: _mine == mine,
                    onSelected: (_) => setState(() {
                      _mine = mine;
                      _page = 1;
                    }),
                  ),
              ],
            ),
          ),
        TextField(
          controller: _searchController,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Tìm công việc',
            hintText: 'Nhập tên rồi nhấn tìm',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _search.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Xóa tìm kiếm',
                    icon: const Icon(Icons.clear),
                    onPressed: () => setState(() {
                      _searchController.clear();
                      _search = '';
                      _page = 1;
                    }),
                  ),
          ),
          onSubmitted: (value) => setState(() {
            _search = value.trim();
            _page = 1;
          }),
        ),
        const SizedBox(height: 8),
        HorizontalChoices(
          children: [
            for (final entry in const {
              'all': 'Tất cả',
              'progress': 'Đang làm',
              'overdue': 'Quá hạn',
              'blocked': 'Bị chặn',
              'done': 'Hoàn tất',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _filter == entry.key,
                onSelected: (_) => setState(() {
                  _filter = entry.key;
                  _page = 1;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (page.items.isEmpty)
          EmptyStateCard(
            icon: Icons.assignment_turned_in_outlined,
            tone: StatusTone.info,
            title: 'Không có công việc phù hợp bộ lọc.',
            subtitle: _filter != 'all' || _search.isNotEmpty
                ? 'Thử xóa bộ lọc hoặc tìm từ khóa khác.'
                : 'Công việc mới sẽ xuất hiện tại đây.',
            action: _filter != 'all' || _search.isNotEmpty
                ? TextButton.icon(
                    icon: const Icon(Icons.filter_alt_off_outlined),
                    label: const Text('Xóa bộ lọc'),
                    onPressed: _resetFilters,
                  )
                : null,
          ),
        for (final task in page.items)
          Builder(
            builder: (context) {
              final due = parseUtcTimestamp(textOf(task, 'dueAt', ''));
              final overdue =
                  due != null &&
                  due.isBefore(data.asOfUtc) &&
                  !['DONE', 'CANCELLED'].contains(task['status']);
              final priority = task['priority'] as String?;
              return RecordTile(
                title: textOf(task, 'title'),
                icon: switch (task['status']) {
                  'DONE' => Icons.task_alt,
                  'BLOCKED' => Icons.block_outlined,
                  'IN_PROGRESS' => Icons.timelapse,
                  _ => Icons.assignment_outlined,
                },
                urgent: overdue,
                badge: statusText(task['status']),
                badgeTone: StatusBadge.toneForStatus(task['status'] as String?),
                secondaryBadge: overdue
                    ? 'Quá hạn'
                    : (priority != null && priority.isNotEmpty
                          ? 'Ưu tiên ${statusText(priority)}'
                          : null),
                secondaryBadgeTone: overdue
                    ? StatusTone.danger
                    : StatusBadge.toneForStatus(priority),
                subtitle:
                    '${overdue ? 'Quá hạn' : 'Hạn'}: ${displayDate(task['dueAt'])}',
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TaskDetailScreen(
                        auth: widget.auth,
                        id: idOf(task),
                        onChanged: widget.onChanged,
                      ),
                    ),
                  );
                  if (mounted) await refresh();
                },
              );
            },
          ),
        if (page.totalCount > 0) ...[
          const SizedBox(height: 8),
          Pagination(
            data: page,
            change: (value) => setState(() => _page = value),
          ),
        ],
        const SizedBox(height: 12),
        const Text(
          'Thời gian theo múi giờ thiết bị.',
          textAlign: TextAlign.center,
        ),
      ];
    },
  );
}

class TaskDetailScreen extends StatefulWidget {
  const TaskDetailScreen({
    super.key,
    required this.auth,
    required this.id,
    required this.onChanged,
  });
  final AuthController auth;
  final int id;
  final VoidCallback onChanged;
  @override
  State<TaskDetailScreen> createState() => _TaskDetailScreenState();
}

class _TaskDetailScreenState extends State<TaskDetailScreen> {
  final _pageKey = GlobalKey<RemotePageState<(TaskAccess, List<Json>)>>();
  int _revision = 0;
  bool _saving = false;
  bool _editing = false;
  String? _message;
  bool _failed = false;

  Future<void> _showActions(TaskAccess access) async {
    if (_saving || _editing) return;
    setState(() => _editing = true);
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Tùy chọn công việc',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (access.allows('update_task'))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Sửa nội dung'),
                  subtitle: const Text('Tên, mô tả và thời gian'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheet, 'content'),
                ),
              if (access.allows('assign_task'))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.people_outline),
                  title: const Text('Phân công'),
                  subtitle: const Text('Chọn người phụ trách công việc'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheet, 'assignment'),
                ),
              if (access.allows('delete_task'))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.delete_outline,
                    color: AppColors.danger,
                  ),
                  title: const Text(
                    'Xóa công việc',
                    style: TextStyle(color: AppColors.danger),
                  ),
                  subtitle: const Text('Có thể hoàn tác trong 5 giây'),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: AppColors.danger,
                  ),
                  onTap: () => Navigator.pop(sheet, 'delete'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(sheet),
                child: const Text('Đóng'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _editing = false);
    if (action == 'delete') {
      setState(() {
        _saving = true;
        _message = null;
      });
      var deleted = false;
      try {
        deleted = await deleteTaskWithUndo(
          context,
          auth: widget.auth,
          taskId: widget.id,
          concurrencyToken: access.token,
          onChanged: widget.onChanged,
        );
        if (deleted && mounted) {
          setState(() => _saving = false);
          Navigator.pop(context);
          return;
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
        if (mounted && !deleted) setState(() => _saving = false);
      }
      return;
    }
    if (action != null) await _edit(access, assignment: action == 'assignment');
  }

  Future<void> _edit(TaskAccess access, {bool assignment = false}) async {
    if (_saving || _editing) return;
    setState(() => _editing = true);
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskEditorScreen(
          auth: widget.auth,
          projectId: idOf(access.capability, 'projectId'),
          taskId: widget.id,
          assignmentOnly: assignment,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _editing = false);
    if (result != null) {
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: idOf(access.capability, 'projectId'));
    }
    setState(() => _revision++);
  }

  Future<(TaskAccess, List<Json>)> _load() async {
    final data = await Future.wait<Object?>([
      widget.auth.request('/api/v1/tasks/${widget.id}'),
      widget.auth.request('/api/v1/tasks/${widget.id}/execution-actions'),
      widget.auth
          .request('/api/v1/tasks/${widget.id}/history')
          .catchError((_) => <dynamic>[]),
    ]);
    return (
      TaskAccess(objectOf(data[0]), objectOf(data[1])),
      data[2] is List ? recordsOf(data[2]) : const <Json>[],
    );
  }

  Future<(String, String)?> _chooseChange(TaskAccess access) async {
    if (_editing) return null;
    setState(() => _editing = true);
    try {
      final currentStatus = textOf(access.task, 'status');
      final target = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Chuyển trạng thái',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  for (final status in taskTransitions(currentStatus))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(statusText(status)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(sheet, status),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(sheet),
                    child: const Text('Đóng'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (!mounted || target == null) return null;
      final reason = await showDialog<String>(
        context: context,
        builder: (_) =>
            _ChangeReasonDialog(target: target, currentStatus: currentStatus),
      );
      return reason == null ? null : (target, reason);
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> _change(TaskAccess access) async {
    if (_saving || _editing || !access.canChange) return;
    final change = await _chooseChange(access);
    if (!mounted || change == null) return;
    final (target, note) = change;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final latest = await widget.auth.getJson(
        '/api/v1/tasks/${widget.id}/execution-actions',
      );
      if (latest['projectId'] != access.capability['projectId'] ||
          !recordsOf(latest['actions']).any(
            (action) =>
                action['code'] == 'change_task_status' &&
                action['allowed'] == true,
          )) {
        throw const ApiException(
          'Quyền cập nhật đã thay đổi. Hãy tải lại công việc.',
          statusCode: 403,
        );
      }
      final freshAccess = TaskAccess(access.task, latest);
      if (!freshAccess.canChange) {
        throw const ApiException(
          'Công việc vừa thay đổi. Hãy kiểm tra trạng thái mới trước khi cập nhật.',
          statusCode: 409,
        );
      }
      await widget.auth.request(
        '/api/v1/tasks/${widget.id}/status',
        method: 'PUT',
        body: {
          'newStatus': target,
          'reason': note.isEmpty ? null : note,
          'concurrencyToken': freshAccess.token,
        },
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: idOf(access.capability, 'projectId'));
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã cập nhật công việc.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _revision++;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Chi tiết công việc'),
        automaticallyImplyLeading: !_saving,
        actions: [
          IconButton(
            tooltip: 'Làm mới công việc',
            onPressed: _saving || _editing
                ? null
                : () => _pageKey.currentState?.refresh(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RemotePage<(TaskAccess, List<Json>)>(
        key: _pageKey,
        title: 'Công việc',
        showHeading: false,
        revision: _revision,
        load: _load,
        content: (context, data, refresh) {
          final (access, history) = data;
          final task = access.task;
          final statusTone = StatusBadge.toneForStatus(
            task['status'] as String?,
          );
          final (accentColor, _, _) = statusTonePalette(statusTone);
          final assignees = task['assignees'] is List
              ? recordsOf(task['assignees'])
              : const <Json>[];
          final dependencies = task['dependencies'] is List
              ? recordsOf(task['dependencies'])
              : const <Json>[];
          final description = textOf(task, 'description', '');
          return [
            if (_message != null) ...[
              FeedbackBanner(_message!, failed: _failed),
              const SizedBox(height: 14),
            ],
            Surface(
              accentColor: accentColor,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      StatusBadge(statusText(task['status']), tone: statusTone),
                      StatusBadge(
                        'Ưu tiên ${statusText(task['priority'])}',
                        tone: StatusBadge.toneForStatus(
                          task['priority'] as String?,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    textOf(task, 'title'),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 14),
                  if (access.canChange &&
                      taskTransitions(textOf(task, 'status')).isNotEmpty)
                    FilledButton.icon(
                      onPressed: _saving || _editing
                          ? null
                          : () => _change(access),
                      icon: const Icon(Icons.sync),
                      label: Text(
                        _saving ? 'Đang cập nhật…' : 'Đổi trạng thái',
                      ),
                    )
                  else
                    const AttentionBanner(
                      title: 'Chế độ xem',
                      message: 'Hiện bạn có thể xem công việc. Quyền cập nhật do hệ thống quyết định.',
                      icon: Icons.visibility_outlined,
                    ),
                  if (access.allows('update_task') ||
                      access.allows('assign_task') ||
                      access.allows('delete_task')) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _saving || _editing
                            ? null
                            : () => _showActions(access),
                        icon: const Icon(Icons.more_horiz),
                        label: const Text('Tùy chọn công việc'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            InfoMetaGrid(
              items: [
                InfoMetaItem(
                  label: 'Bắt đầu dự kiến',
                  value: displayDate(task['startAt']),
                  icon: Icons.play_circle_outline,
                  tone: StatusTone.info,
                ),
                InfoMetaItem(
                  label: 'Hạn hoàn thành (giờ thiết bị)',
                  value: displayDate(task['dueAt']),
                  icon: Icons.event_outlined,
                  tone: StatusTone.primary,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Surface(
              child: ContentSection(
                'Mô tả',
                description.isEmpty ? 'Chưa có mô tả.' : description,
              ),
            ),
            const SizedBox(height: 14),
            FormSectionCard(
              title: 'Người thực hiện',
              icon: Icons.people_outline,
              trailing: StatusBadge('${assignees.length}'),
              children: [
                if (assignees.isEmpty)
                  const Text(
                    'Chưa phân công người phụ trách.',
                    style: TextStyle(color: AppColors.textMuted),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final person in assignees)
                        Container(
                          padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceMuted,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InitialsAvatar(
                                name: textOf(person, 'userFullName'),
                                size: 28,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  textOf(person, 'userFullName'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            if (dependencies.isNotEmpty) ...[
              const SizedBox(height: 18),
              SectionHeader(
                'Công việc phụ thuộc',
                icon: Icons.account_tree_outlined,
                trailing: StatusBadge('${dependencies.length}'),
              ),
              const SizedBox(height: 10),
              for (final dependency in dependencies)
                RecordTile(
                  title: 'Công việc #${dependency['dependsOnTaskId']}',
                  icon: Icons.link_outlined,
                  badge: textOf(dependency, 'dependencyType'),
                  badgeTone: StatusTone.warning,
                  subtitle: 'Kiểm tra tiến độ công việc cần hoàn tất trước.',
                  onTap:
                      dependency['dependsOnTaskId'] is int &&
                          dependency['dependsOnTaskId'] > 0 &&
                          !_saving
                      ? () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => TaskDetailScreen(
                                auth: widget.auth,
                                id: dependency['dependsOnTaskId'] as int,
                                onChanged: widget.onChanged,
                              ),
                            ),
                          );
                          if (mounted) await refresh();
                        }
                      : null,
                ),
            ],
            const SizedBox(height: 18),
            SectionHeader(
              'Lịch sử trạng thái',
              icon: Icons.history,
              trailing: StatusBadge('${history.length}'),
            ),
            const SizedBox(height: 10),
            if (history.isEmpty)
              const EmptyStateCard(
                icon: Icons.history,
                title: 'Chưa có thay đổi trạng thái.',
              )
            else
              Surface(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < history.length; i++)
                      Builder(
                        builder: (context) {
                          final item = history[history.length - 1 - i];
                          final isLast = i == history.length - 1;
                          final reason = textOf(item, 'reason', '');
                          return IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  width: 22,
                                  child: Column(
                                    children: [
                                      Container(
                                        width: 10,
                                        height: 10,
                                        margin: const EdgeInsets.only(top: 5),
                                        decoration: BoxDecoration(
                                          color: i == 0
                                              ? AppColors.primary
                                              : AppColors.borderStrong,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      if (!isLast)
                                        Expanded(
                                          child: Container(
                                            width: 2,
                                            margin: const EdgeInsets.symmetric(
                                              vertical: 4,
                                            ),
                                            color: AppColors.border,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      bottom: isLast ? 0 : 14,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${statusText(item['oldStatus'])} → ${statusText(item['newStatus'])}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navy,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${textOf(item, 'changedByFullName')} · ${displayDate(item['changedAt'])}',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                        if (reason.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            reason,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              color: AppColors.textSoft,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 20),
            ExcludeFocus(
              excluding: _saving,
              child: AbsorbPointer(
                absorbing: _saving,
                child: TaskExtrasSection(
                  auth: widget.auth,
                  task: task,
                  projectId: idOf(access.capability, 'projectId'),
                  canEdit: access.allows('update_task'),
                  onChanged: () {
                    widget.onChanged();
                    WorkspaceSyncBus.instance.emit(const {
                      SyncTopic.tasks,
                      SyncTopic.dashboard,
                    }, projectId: idOf(access.capability, 'projectId'));
                  },
                  onTaskMetadataChanged: () {
                    widget.onChanged();
                    if (mounted) setState(() => _revision++);
                  },
                ),
              ),
            ),
          ];
        },
      ),
    ),
  );
}

class _ChangeReasonDialog extends StatefulWidget {
  const _ChangeReasonDialog({
    required this.target,
    required this.currentStatus,
  });
  final String target;
  final String currentStatus;
  @override
  State<_ChangeReasonDialog> createState() => _ChangeReasonDialogState();
}

class _ChangeReasonDialogState extends State<_ChangeReasonDialog> {
  final _reason = TextEditingController();
  final _form = GlobalKey<FormState>();

  bool get _needsReopenReason =>
      widget.currentStatus == 'DONE' || widget.currentStatus == 'CANCELLED';

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Chuyển sang ${statusText(widget.target).toLowerCase()}?'),
    content: SingleChildScrollView(
      child: Form(
        key: _form,
        child: TextFormField(
          controller: _reason,
          maxLength: 1000,
          minLines: 2,
          maxLines: 5,
          decoration: InputDecoration(
            labelText: widget.target == 'BLOCKED'
                ? 'Lý do bị chặn (tối thiểu 15 ký tự)'
                : _needsReopenReason
                ? 'Lý do mở lại công việc (bắt buộc)'
                : 'Ghi chú (không bắt buộc)',
            helperText: widget.target == 'BLOCKED'
                ? 'Nêu rõ vướng mắc cần hỗ trợ (≥ 15 ký tự).'
                : _needsReopenReason
                ? 'Ghi rõ lý do thay đổi công việc đã hoàn thành hoặc đã hủy.'
                : null,
          ),
          validator: (value) {
            final trimmed = value?.trim() ?? '';
            if (widget.target == 'BLOCKED') {
              if (trimmed.isEmpty) return 'Nhập lý do công việc bị chặn.';
              if (trimmed.length < 15) {
                return 'Lý do bị chặn cần tối thiểu 15 ký tự.';
              }
              return null;
            }
            if (_needsReopenReason && trimmed.isEmpty) {
              return 'Nhập lý do mở lại công việc.';
            }
            return null;
          },
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, _reason.text.trim());
          }
        },
        child: const Text('Cập nhật'),
      ),
    ],
  );
}
