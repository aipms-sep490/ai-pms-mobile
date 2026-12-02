import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/network/offline_cache_store.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../dashboard/dashboard_model.dart';
import 'workspace_models.dart';
import 'task_editor_screen.dart';
import 'task_extras_section.dart';
import 'task_v4_sheets.dart';

typedef _TasksLoadResult = ({
  int? projectId,
  String projectTitle,
  String projectStatus,
  DateTime asOfUtc,
  PageData? page,
  Json? capability,
  List<Json> sprints,
  DateTime? offlineSavedAt,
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
  int? _sprintId;
  String _search = '';
  late bool _mine =
      widget.projectId == null && (widget.auth.user?.isStudent ?? true);
  int _revision = 0;
  final _searchController = TextEditingController();

  bool get _canFilterMine =>
      widget.milestoneId == null &&
      widget.projectId == null &&
      (widget.auth.user?.isStudent ?? false);

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<_TasksLoadResult> _load() async {
    final userId = widget.auth.user?.id;
    final cacheKey =
        '${widget.projectId ?? 0}/${widget.milestoneId ?? 0}/$_page/$_filter/$_mine/${_sprintId ?? 0}/$_search';
    try {
      return await _loadRemote(userId, cacheKey);
    } catch (error) {
      if (OfflineCacheStore.isNetworkOfflineError(error)) {
        final cached = OfflineCacheStore.instance.read(
          userId,
          'tasks',
          cacheKey,
        );
        if (cached != null && cached.data is Json) {
          final map = cached.data as Json;
          return (
            projectId: map['projectId'] as int?,
            projectTitle: textOf(map, 'projectTitle', ''),
            projectStatus: textOf(map, 'projectStatus', 'ACTIVE'),
            asOfUtc:
                parseUtcTimestamp(textOf(map, 'asOfUtc', '')) ??
                DateTime.now().toUtc(),
            page: map['page'] is Json ? PageData.fromJson(map['page']) : null,
            capability: null,
            sprints: map['sprints'] is List
                ? recordsOf(map['sprints'])
                : const <Json>[],
            offlineSavedAt: cached.savedAtUtc,
          );
        }
      }
      rethrow;
    }
  }

  Future<_TasksLoadResult> _loadRemote(int? userId, String cacheKey) async {
    int? resolvedProjectId = widget.projectId;
    var projectTitle = widget.projectTitle ?? '';
    var projectStatus = 'ACTIVE';
    var asOfUtc = DateTime.now().toUtc();

    final isStudent = widget.auth.user?.isStudent ?? false;
    if (resolvedProjectId == null && isStudent) {
      final dashboard = StudentDashboard.fromJson(
        await widget.auth.getJson('/api/v1/dashboards/student'),
      );
      asOfUtc = dashboard.asOfUtc;
      final project = dashboard.project;
      if (project == null) {
        return (
          projectId: null,
          projectTitle: '',
          projectStatus: '',
          asOfUtc: asOfUtc,
          page: null,
          capability: null,
          sprints: const <Json>[],
          offlineSavedAt: null,
        );
      }
      resolvedProjectId = project.id;
      projectTitle = project.title;
      projectStatus = project.status;
      if (widget.milestoneId != null) {
        final milestone = await widget.auth.getJson(
          '/api/v1/milestones/${widget.milestoneId}',
        );
        if (milestone['projectId'] != resolvedProjectId) {
          throw const ApiException(
            'Mốc tiến độ không thuộc đồ án hiện tại.',
            statusCode: 403,
          );
        }
      }
    } else {
      if (resolvedProjectId == null && widget.milestoneId != null) {
        final milestone = await widget.auth.getJson(
          '/api/v1/milestones/${widget.milestoneId}',
        );
        resolvedProjectId = idOf(milestone, 'projectId');
      }
      if (resolvedProjectId == null) {
        return (
          projectId: null,
          projectTitle: '',
          projectStatus: '',
          asOfUtc: asOfUtc,
          page: null,
          capability: null,
          sprints: const <Json>[],
          offlineSavedAt: null,
        );
      }
      final project = await widget.auth.getJson(
        '/api/v1/projects/$resolvedProjectId',
      );
      projectTitle = textOf(project, 'title', projectTitle);
      projectStatus = textOf(project, 'status', 'ACTIVE');
      if (widget.milestoneId != null) {
        final milestone = await widget.auth.getJson(
          '/api/v1/milestones/${widget.milestoneId}',
        );
        if (milestone['projectId'] != resolvedProjectId) {
          throw const ApiException(
            'Mốc tiến độ không thuộc đồ án hiện tại.',
            statusCode: 403,
          );
        }
      }
    }

    final query = Uri(
      queryParameters: {
        'page': '$_page',
        'pageSize': '20',
        if (_canFilterMine && _mine && widget.auth.user != null)
          'assigneeUserId': '${widget.auth.user!.id}',
        if (widget.milestoneId != null) 'milestoneId': '${widget.milestoneId}',
        if (_sprintId != null) 'sprintId': '$_sprintId',
        if (_filter == 'progress') 'status': 'IN_PROGRESS',
        if (_filter == 'done') 'status': 'DONE',
        if (_filter == 'overdue') 'isOverdue': 'true',
        if (_filter == 'blocked') 'isBlocked': 'true',
        if (_search.isNotEmpty) 'search': _search,
      },
    ).query;
    final responses = await Future.wait<Object?>([
      widget.auth.request('/api/v1/tasks/project/$resolvedProjectId?$query'),
      widget.auth.getJson(
        '/api/v1/projects/$resolvedProjectId/execution-actions',
      ),
      widget.auth
          .request(
            '/api/v1/projects/$resolvedProjectId/sprints?page=1&pageSize=20',
          )
          .catchError((_) => null),
    ]);
    final result = PageData.fromJson(responses[0]);
    final capability = objectOf(responses[1]);
    recordsOf(capability['actions']);
    if (capability['resourceType'] != 'PROJECT' ||
        capability['resourceId'] != resolvedProjectId ||
        capability['projectId'] != resolvedProjectId) {
      throw const FormatException('Invalid project capability');
    }
    final rawSprints = responses[2];
    final sprints = rawSprints is Json && rawSprints['items'] is List
        ? recordsOf(rawSprints['items'])
        : rawSprints is List
        ? recordsOf(rawSprints)
        : const <Json>[];
    if (responses[0] is Json) {
      OfflineCacheStore.instance.save(userId, 'tasks', cacheKey, {
        'projectId': resolvedProjectId,
        'projectTitle': projectTitle,
        'projectStatus': projectStatus,
        'asOfUtc': asOfUtc.toIso8601String(),
        'page': responses[0],
        'sprints': sprints,
      });
    }
    return (
      projectId: resolvedProjectId,
      projectTitle: projectTitle,
      projectStatus: projectStatus,
      asOfUtc: asOfUtc,
      page: result,
      capability: capability,
      sprints: sprints,
      offlineSavedAt: null,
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
      setState(() {
        _mine = false;
        _filter = 'all';
        _sprintId = null;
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
    _sprintId = null;
    _search = '';
    _page = 1;
    if (restoreScope) _mine = _canFilterMine;
    _searchController.clear();
  });

  @override
  Widget build(BuildContext context) => RemotePage<_TasksLoadResult>(
    key: ValueKey('$_page/$_filter/$_search/$_mine/$_sprintId'),
    revision: widget.revision + _revision,
    showHeading: widget.showHeading,
    errorActions: [
      if (_filter != 'all' ||
          _sprintId != null ||
          _search.isNotEmpty ||
          (_canFilterMine && !_mine))
        TextButton.icon(
          key: const Key('task-error-clear'),
          icon: const Icon(Icons.filter_alt_off_outlined),
          label: const Text('Xóa bộ lọc'),
          onPressed: () => _resetFilters(restoreScope: true),
        ),
    ],
    title: widget.milestoneId == null
        ? (_canFilterMine && _mine ? 'Việc của tôi' : 'Việc của đồ án')
        : 'Việc trong mốc',
    load: _load,
    content: (context, data, refresh) {
      final page = data.page;
      final projectId = data.projectId;
      final capability = data.capability;
      if (page == null || projectId == null) {
        return const [
          Surface(
            child: Text(
              'Bạn chưa có đồ án. Tham gia nhóm và đăng ký đồ án trên web để bắt đầu.',
            ),
          ),
        ];
      }
      final canCreate =
          data.offlineSavedAt == null &&
          capability != null &&
          executionAllowed(
            capability,
            type: 'PROJECT',
            id: projectId,
            projectId: projectId,
            action: 'create_task',
          );
      return [
        if (data.offlineSavedAt != null) ...[
          OfflineCacheBanner(
            savedAtUtc: data.offlineSavedAt!,
            onRetry: refresh,
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                data.projectTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium,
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
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Tạo', semanticsLabel: 'Tạo công việc'),
                  onPressed: () => _create(projectId, refresh),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (data.projectStatus.isNotEmpty && data.projectStatus != 'ACTIVE')
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AttentionBanner(
              title: 'Đồ án chưa ở trạng thái Đang thực hiện',
              message:
                  'Trạng thái hiện tại: ${statusText(data.projectStatus)}. Bạn chỉ có thể xem công việc cho đến khi đồ án được kích hoạt.',
              icon: Icons.lock_outline,
            ),
          ),
        if (_canFilterMine)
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
        if (data.sprints.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: HorizontalChoices(
              children: [
                ChoiceChip(
                  label: const Text('Tất cả Sprint'),
                  selected: _sprintId == null,
                  onSelected: (_) => setState(() {
                    _sprintId = null;
                    _page = 1;
                  }),
                ),
                for (final sprint in data.sprints)
                  ChoiceChip(
                    label: Text(
                      '${textOf(sprint, 'name')}${sprint['status'] == 'ACTIVE' ? ' · Đang chạy' : ''}',
                    ),
                    selected: _sprintId == idOf(sprint),
                    onSelected: (_) => setState(() {
                      _sprintId = idOf(sprint);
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
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Không có công việc phù hợp bộ lọc.'),
                if (_filter != 'all' ||
                    _sprintId != null ||
                    _search.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    icon: const Icon(Icons.filter_alt_off_outlined),
                    label: const Text('Xóa bộ lọc'),
                    onPressed: _resetFilters,
                  ),
                ],
              ],
            ),
          ),
        for (final task in page.items)
          Builder(
            builder: (context) {
              final due = parseUtcTimestamp(textOf(task, 'dueAt', ''));
              final overdue =
                  due != null &&
                  due.isBefore(data.asOfUtc) &&
                  !['DONE', 'CANCELLED'].contains(task['status']);
              final code = textOf(task, 'taskCode', '');
              final pts = task['storyPoints'] is int
                  ? '${task['storyPoints']} SP'
                  : '';
              final handoff = textOf(task, 'handoffFlag', '');
              final extras = [
                if (code.isNotEmpty) code,
                if (pts.isNotEmpty) pts,
                if (task['isCoreGateTask'] == true) 'Cốt lõi Gate',
                if (handoff.isNotEmpty && handoff != 'NONE')
                  statusText(handoff),
              ].join(' · ');
              return RecordTile(
                title: textOf(task, 'title'),
                icon: switch (task['status']) {
                  'DONE' => Icons.task_alt,
                  'BLOCKED' => Icons.block_outlined,
                  'IN_PROGRESS' => Icons.timelapse,
                  _ => Icons.assignment_outlined,
                },
                urgent: overdue,
                subtitle:
                    '${statusText(task['status'])} · Ưu tiên ${statusText(task['priority'])}${extras.isNotEmpty ? ' · $extras' : ''}\n${overdue ? 'Quá hạn' : 'Hạn'}: ${displayDate(task['dueAt'])}',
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
        const SizedBox(height: 8),
        Pagination(
          data: page,
          change: (value) => setState(() => _page = value),
        ),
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
              if (access.allows('update_task'))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.category_outlined),
                  title: const Text('Phân loại 5 trục & bàn giao'),
                  subtitle: const Text(
                    'Danh mục, trạng thái chuyên môn, cờ bàn giao',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheet, 'taxonomy'),
                ),
              if (access.allows('update_task'))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.view_kanban_outlined),
                  title: const Text('Sprint & Story Points'),
                  subtitle: const Text('Gắn Sprint và điểm ước lượng'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheet, 'board'),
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
      try {
        final deleted = await deleteTaskWithUndo(
          context,
          auth: widget.auth,
          taskId: widget.id,
          concurrencyToken: access.token,
          onChanged: widget.onChanged,
        );
        if (deleted && mounted) Navigator.pop(context);
      } catch (error) {
        if (mounted) {
          setState(() {
            _failed = true;
            _message = errorText(error);
          });
        }
      }
      return;
    }
    if (action == 'taxonomy') {
      final updated = await showTaskTaxonomySheet(
        context,
        auth: widget.auth,
        task: access.task,
        concurrencyToken: access.token,
      );
      if (mounted && updated != null) {
        widget.onChanged();
        setState(() {
          _failed = false;
          _message = 'Đã cập nhật phân loại 5 trục & cờ bàn giao.';
          _revision++;
        });
      }
      return;
    }
    if (action == 'board') {
      final updated = await showTaskBoardSheet(
        context,
        auth: widget.auth,
        projectId: idOf(access.capability, 'projectId'),
        task: access.task,
        concurrencyToken: access.token,
      );
      if (mounted && updated != null) {
        widget.onChanged();
        setState(() {
          _failed = false;
          _message = 'Đã cập nhật Sprint & Story Points.';
          _revision++;
        });
      }
      return;
    }
    if (action != null) await _edit(access, assignment: action == 'assignment');
  }

  Future<void> _selfAssign(TaskAccess access) async {
    final userId = widget.auth.user?.id;
    if (_saving ||
        _editing ||
        userId == null ||
        !access.allows('assign_task')) {
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final latest = await widget.auth.getJson(
        '/api/v1/tasks/${widget.id}/execution-actions',
      );
      final fresh = TaskAccess(access.task, latest);
      if (!fresh.allows('assign_task')) {
        throw const ApiException(
          'Quyền phân công đã thay đổi. Hãy tải lại công việc.',
          statusCode: 403,
        );
      }
      final ids = {
        for (final row in recordsOf(access.task['assignees']))
          idOf(row, 'userId'),
        userId,
      }.toList();
      final query = Uri(queryParameters: {'concurrencyToken': fresh.token})
          .query;
      await widget.auth.request(
        '/api/v1/tasks/${widget.id}/assignees?$query',
        method: 'POST',
        body: ids,
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã tự nhận công việc này.';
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
    if (result != null) widget.onChanged();
    setState(() => _revision++);
  }

  Future<(TaskAccess, List<Json>)> _load() async {
    final data = await Future.wait([
      widget.auth.request('/api/v1/tasks/${widget.id}'),
      widget.auth.request('/api/v1/tasks/${widget.id}/execution-actions'),
      widget.auth.request('/api/v1/tasks/${widget.id}/history'),
    ]);
    return (
      TaskAccess(objectOf(data[0]), objectOf(data[1])),
      recordsOf(data[2]),
    );
  }

  Future<(String, String)?> _chooseChange(TaskAccess access) async {
    if (_editing) return null;
    setState(() => _editing = true);
    try {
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
                  for (final status in taskTransitions(
                    textOf(access.task, 'status'),
                  ))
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
        builder: (_) => _ChangeReasonDialog(
          currentStatus: textOf(access.task, 'status'),
          target: target,
        ),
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
          return [
            if (_message != null) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  _message!,
                  style: TextStyle(
                    color: _failed ? AppColors.danger : AppColors.success,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            Text(
              textOf(task, 'title'),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                StatusBadge(
                  statusText(task['status']),
                  tone: StatusBadge.toneForStatus(task['status'] as String?),
                ),
                StatusBadge(
                  'Ưu tiên ${statusText(task['priority'])}',
                  tone: StatusBadge.toneForStatus(task['priority'] as String?),
                ),
                if (textOf(task, 'taskCode', '').isNotEmpty)
                  StatusBadge(
                    textOf(task, 'taskCode'),
                    tone: StatusTone.neutral,
                  ),
                if (task['storyPoints'] is int)
                  StatusBadge(
                    '${task['storyPoints']} SP',
                    tone: StatusTone.info,
                  ),
                if (task['isCoreGateTask'] == true)
                  const StatusBadge(
                    'Cốt lõi Gate',
                    tone: StatusTone.primary,
                    icon: Icons.verified_outlined,
                  ),
                if (textOf(task, 'taskCategory', '').isNotEmpty)
                  StatusBadge(
                    taskCategoryLabel(task['taskCategory'] as String?),
                    tone: StatusTone.neutral,
                  ),
                if (textOf(task, 'disciplineSubStatus', '').isNotEmpty)
                  StatusBadge(
                    textOf(task, 'disciplineSubStatus'),
                    tone: StatusTone.info,
                  ),
                if (textOf(task, 'handoffFlag', '').isNotEmpty &&
                    task['handoffFlag'] != 'NONE')
                  StatusBadge(
                    statusText(task['handoffFlag']),
                    tone: StatusTone.warning,
                    icon: Icons.swap_horiz,
                  ),
              ],
            ),
            ...() {
              final flag = textOf(task, 'handoffFlag', '');
              final flaggedAt = parseUtcTimestamp(
                textOf(task, 'handoffFlaggedAt', ''),
              );
              final overdueHandoff =
                  (flag == 'WAITING_FOR_IT' || flag == 'WAITING_FOR_MKT') &&
                  flaggedAt != null &&
                  DateTime.now().toUtc().difference(flaggedAt).inHours >= 48;
              final blockerReason = textOf(task, 'blockerReason', '');
              return [
                if (overdueHandoff) ...[
                  const SizedBox(height: 12),
                  AttentionBanner(
                    title: 'Bàn giao liên ngành đã chờ trên 48 giờ',
                    message:
                        'Cờ hiện tại: ${statusText(flag)} từ ${displayDate(task['handoffFlaggedAt'])}. Hãy trao đổi trực tiếp trên kênh liên ngành.',
                    icon: Icons.schedule_send_outlined,
                  ),
                ],
                if (task['status'] == 'BLOCKED' &&
                    blockerReason.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Surface(
                    color: AppColors.dangerSoft,
                    borderColor: AppColors.dangerBorder,
                    child: ContentSection('Lý do bị chặn', blockerReason),
                  ),
                ],
              ];
            }(),
            const SizedBox(height: 16),
            if (access.allows('update_task') ||
                access.allows('assign_task') ||
                access.allows('delete_task')) ...[
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (access.allows('assign_task') &&
                      widget.auth.user != null &&
                      ![
                        'IN_REVIEW',
                        'DONE',
                        'CANCELLED',
                      ].contains(task['status']) &&
                      !recordsOf(task['assignees'])
                          .any((p) => p['userId'] == widget.auth.user!.id))
                    OutlinedButton.icon(
                      key: const Key('task-self-assign-btn'),
                      onPressed: _saving || _editing
                          ? null
                          : () => _selfAssign(access),
                      icon: const Icon(
                        Icons.person_add_alt_1_outlined,
                        size: 18,
                      ),
                      label: const Text('Tự nhận việc'),
                    ),
                  TextButton.icon(
                    onPressed: _saving || _editing
                        ? null
                        : () => _showActions(access),
                    icon: const Icon(Icons.more_horiz),
                    label: const Text('Tùy chọn công việc'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            if (access.canChange &&
                taskTransitions(textOf(task, 'status')).isNotEmpty)
              FilledButton.icon(
                onPressed: _saving || _editing ? null : () => _change(access),
                icon: const Icon(Icons.sync),
                label: Text(_saving ? 'Đang cập nhật…' : 'Đổi trạng thái'),
              )
            else
              const Surface(
                child: Text(
                  'Hiện bạn có thể xem công việc. Quyền cập nhật do hệ thống quyết định.',
                ),
              ),
            const SizedBox(height: 20),
            ContentSection('Mô tả', textOf(task, 'description', '')),
            ContentSection(
              'Thời gian',
              'Bắt đầu: ${displayDate(task['startAt'])}\nHạn: ${displayDate(task['dueAt'])}\nGiờ theo thiết bị.',
            ),
            ContentSection(
              'Người thực hiện',
              recordsOf(task['assignees'])
                  .map((person) => textOf(person, 'userFullName'))
                  .join('\n'),
            ),
            if (recordsOf(task['dependencies']).isNotEmpty) ...[
              const ContentSection(
                'Công việc phụ thuộc',
                'Kiểm tra tiến độ các việc cần hoàn tất trước.',
              ),
              for (final dependency in recordsOf(task['dependencies']))
                RecordTile(
                  title: 'Công việc #${dependency['dependsOnTaskId']}',
                  subtitle: textOf(dependency, 'dependencyType'),
                  onTap:
                      dependency['dependsOnTaskId'] is int &&
                          dependency['dependsOnTaskId'] > 0 &&
                          !_saving
                      ? () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => TaskDetailScreen(
                              auth: widget.auth,
                              id: dependency['dependsOnTaskId'] as int,
                              onChanged: widget.onChanged,
                            ),
                          ),
                        )
                      : null,
                ),
            ],
            const ContentSection(
              'Lịch sử trạng thái',
              'Các cập nhật gần đây của công việc.',
            ),
            if (history.isEmpty) const Text('Chưa có thay đổi trạng thái.'),
            for (final item in history.reversed)
              RecordTile(
                title:
                    '${statusText(item['oldStatus'])} → ${statusText(item['newStatus'])}',
                subtitle:
                    '${textOf(item, 'changedByFullName')} · ${displayDate(item['changedAt'])}\n${textOf(item, 'reason', '')}',
                icon: Icons.history,
              ),
            const SizedBox(height: 20),
            TaskExtrasSection(
              auth: widget.auth,
              task: task,
              projectId: idOf(access.capability, 'projectId'),
              canEdit: access.allows('update_task'),
              onChanged: () {
                widget.onChanged();
                if (mounted) setState(() => _revision++);
              },
            ),
          ];
        },
      ),
    ),
  );
}

class _ChangeReasonDialog extends StatefulWidget {
  const _ChangeReasonDialog({
    required this.currentStatus,
    required this.target,
  });
  final String currentStatus;
  final String target;
  @override
  State<_ChangeReasonDialog> createState() => _ChangeReasonDialogState();
}

class _ChangeReasonDialogState extends State<_ChangeReasonDialog> {
  final _reason = TextEditingController();
  final _form = GlobalKey<FormState>();

  bool get _isReopenFromDone =>
      widget.currentStatus == 'DONE' &&
      (widget.target == 'IN_PROGRESS' || widget.target == 'CANCELLED');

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
                : _isReopenFromDone
                ? 'Lý do mở lại / hủy việc đã xong (bắt buộc)'
                : 'Ghi chú (không bắt buộc)',
            helperText: widget.target == 'BLOCKED'
                ? 'Nêu rõ vướng mắc cần hỗ trợ (≥ 15 ký tự).'
                : _isReopenFromDone
                ? 'Cần ghi rõ lý do mở lại hoặc hủy công việc đã hoàn thành.'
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
            if (_isReopenFromDone && trimmed.isEmpty) {
              return 'Cần nhập lý do khi mở lại hoặc hủy công việc đã hoàn thành.';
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
