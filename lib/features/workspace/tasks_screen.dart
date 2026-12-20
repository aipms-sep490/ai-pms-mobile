import '../../ui/preferences.dart';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/network/offline_cache_store.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../core/upload_policy_helper.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../dashboard/dashboard_model.dart';
import 'workspace_models.dart';
import 'task_editor_screen.dart';
import 'task_extras_section.dart';
import 'task_v4_sheets.dart';
import 'tasks_kanban_view.dart';

typedef _TasksLoadResult = ({
  int? projectId,
  String projectTitle,
  String projectStatus,
  DateTime asOfUtc,
  PageData? page,
  Json? boardSummary,
  Json? capability,
  List<Json> sprints,
  List<Json> milestones,
  List<Json> members,
  List<Json> majors,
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
    this.initialFilter = 'all',
  });
  final AuthController auth;
  final VoidCallback onChanged;
  final int revision;
  final int? projectId;
  final String? projectTitle;
  final int? milestoneId;
  final bool showHeading;
  final String initialFilter;
  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  int _page = 1;
  int _kanbanLimit = 60;
  late String _filter = widget.initialFilter;
  int? _sprintId; // -1 means Backlog (unassigned sprint)
  String _priorityFilter = '';
  int? _milestoneFilter;
  int? _assigneeFilter;
  int? _majorFilter;
  String _disciplineRoleFilter = '';
  bool _weeklyFocusOnly = false;
  String _sortBy = 'default';
  String _search = '';
  bool _kanbanMode = false;
  late bool _mine =
      widget.projectId == null && (widget.auth.user?.isStudent ?? false);
  int _revision = 0;
  final _searchController = TextEditingController();

  int get _advancedFilterCount {
    var c = 0;
    if (_priorityFilter.isNotEmpty) c++;
    if (_milestoneFilter != null) c++;
    if (_assigneeFilter != null) c++;
    if (_majorFilter != null) c++;
    if (_disciplineRoleFilter.isNotEmpty) c++;
    if (_weeklyFocusOnly) c++;
    if (_sortBy != 'default') c++;
    if (_sprintId != null) c++;
    return c;
  }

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
                widget.auth.api.serverNowUtc(),
            page: map['page'] is Json ? PageData.fromJson(map['page']) : null,
            boardSummary: map['boardSummary'] is Json
                ? map['boardSummary'] as Json
                : null,
            capability: null,
            sprints: map['sprints'] is List
                ? recordsOf(map['sprints'])
                : const <Json>[],
            milestones: const <Json>[],
            members: const <Json>[],
            majors: const <Json>[],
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
    var asOfUtc = widget.auth.api.serverNowUtc();
    Json? milestone;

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
          boardSummary: null,
          capability: null,
          sprints: const <Json>[],
          milestones: const <Json>[],
          members: const <Json>[],
          majors: const <Json>[],
          offlineSavedAt: null,
        );
      }
      resolvedProjectId = project.id;
      projectTitle = project.title;
      projectStatus = project.status;
    } else {
      if (resolvedProjectId == null && widget.milestoneId != null) {
        milestone = await widget.auth.getJson(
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
          boardSummary: null,
          capability: null,
          sprints: const <Json>[],
          milestones: const <Json>[],
          members: const <Json>[],
          majors: const <Json>[],
          offlineSavedAt: null,
        );
      }
      final project = await widget.auth.getJson(
        '/api/v1/projects/$resolvedProjectId',
      );
      projectTitle = textOf(project, 'title', projectTitle);
      projectStatus = textOf(project, 'status', 'ACTIVE');
    }

    if (widget.milestoneId != null) {
      milestone ??= await widget.auth.getJson(
        '/api/v1/milestones/${widget.milestoneId}',
      );
      if (milestone['projectId'] != resolvedProjectId) {
        throw const ApiException(
          'Mốc tiến độ không thuộc đồ án hiện tại.',
          statusCode: 403,
        );
      }
    }

    final isHandoffFilter = _filter == 'handoff_it' || _filter == 'handoff_mkt';
    final effectiveMilestoneId = widget.milestoneId ?? _milestoneFilter;
    final effectiveAssigneeId =
        _assigneeFilter ??
        (_canFilterMine && _mine && widget.auth.user != null
            ? widget.auth.user!.id
            : null);
    final query = Uri(
      queryParameters: {
        'page': _kanbanMode || isHandoffFilter ? '1' : '$_page',
        'pageSize': _kanbanMode
            ? '$_kanbanLimit'
            : isHandoffFilter
            ? '100'
            : '20',
        if (effectiveAssigneeId != null)
          'assigneeUserId': '$effectiveAssigneeId',
        if (effectiveMilestoneId != null)
          'milestoneId': '$effectiveMilestoneId',
        if (_sprintId != null && _sprintId! > 0) 'sprintId': '$_sprintId',
        if (_priorityFilter.isNotEmpty) 'priority': _priorityFilter,
        if (_majorFilter != null) 'majorId': '$_majorFilter',
        if (_disciplineRoleFilter.isNotEmpty)
          'disciplineRole': _disciplineRoleFilter,
        if (!_kanbanMode && _filter == 'todo') 'status': 'TODO',
        if (!_kanbanMode && _filter == 'progress') 'status': 'IN_PROGRESS',
        if (!_kanbanMode && _filter == 'review') 'status': 'IN_REVIEW',
        if (!_kanbanMode && _filter == 'done') 'status': 'DONE',
        if (!_kanbanMode && _filter == 'cancelled') 'status': 'CANCELLED',
        if (!_kanbanMode && _filter == 'overdue') 'isOverdue': 'true',
        if (!_kanbanMode && _filter == 'blocked') 'isBlocked': 'true',
        if (_filter == 'handoff_it') 'handoffFlag': 'WAITING_FOR_IT',
        if (_filter == 'handoff_mkt') 'handoffFlag': 'WAITING_FOR_MKT',
        if (_search.isNotEmpty) 'search': _search,
      },
    ).query;
    final responses = await Future.wait<Object?>([
      widget.auth.request('/api/v1/tasks/project/$resolvedProjectId?$query'),
      widget.auth
          .getJson('/api/v1/projects/$resolvedProjectId/execution-actions')
          .catchError((_) => <String, dynamic>{}),
      widget.auth
          .request(
            '/api/v1/projects/$resolvedProjectId/sprints?page=1&pageSize=30',
          )
          .catchError((_) => null),
      widget.auth
          .request('/api/v1/projects/$resolvedProjectId/task-board/summary')
          .catchError((_) => null),
      widget.auth
          .request('/api/v1/milestones/project/$resolvedProjectId')
          .catchError((_) => null),
      widget.auth
          .request('/api/v1/projects/$resolvedProjectId')
          .catchError((_) => null),
    ]);
    var result = PageData.fromJson(responses[0]);
    var items = List<Json>.of(result.items);
    if (_sprintId == -1) {
      items = items.where((t) => t['sprintId'] == null).toList();
    }
    if (_weeklyFocusOnly) {
      items = items.where((t) => t['isWeeklyFocus'] == true).toList();
    }
    if (isHandoffFilter) {
      final wanted = _filter == 'handoff_it'
          ? 'WAITING_FOR_IT'
          : 'WAITING_FOR_MKT';
      items = items
          .where((t) => textOf(t, 'handoffFlag', '').toUpperCase() == wanted)
          .toList();
    }
    if (_sortBy != 'default') {
      int prioRank(String? p) => switch ((p ?? '').toUpperCase()) {
        'CRITICAL' => 4,
        'HIGH' => 3,
        'MEDIUM' => 2,
        'LOW' => 1,
        _ => 0,
      };
      items.sort((a, b) {
        return switch (_sortBy) {
          'due_asc' =>
            (parseUtcTimestamp(textOf(a, 'dueAt', '')) ?? DateTime.utc(9999))
                .compareTo(
                  parseUtcTimestamp(textOf(b, 'dueAt', '')) ??
                      DateTime.utc(9999),
                ),
          'priority_desc' => prioRank(
            b['priority'] as String?,
          ).compareTo(prioRank(a['priority'] as String?)),
          'updated_desc' =>
            (parseUtcTimestamp(textOf(b, 'updatedAt', '')) ?? DateTime.utc(0))
                .compareTo(
                  parseUtcTimestamp(textOf(a, 'updatedAt', '')) ??
                      DateTime.utc(0),
                ),
          _ => 0,
        };
      });
    }
    if (_sprintId == -1 || _weeklyFocusOnly || isHandoffFilter) {
      result = PageData(items, 1, 1, items.length);
    } else if (_sortBy != 'default') {
      result = PageData(
        items,
        result.page,
        result.totalPages,
        result.totalCount,
      );
    }
    if (mounted &&
        result.items.isEmpty &&
        _page > 1 &&
        result.totalPages < _page) {
      setState(() => _page = result.totalPages < 1 ? 1 : result.totalPages);
    }
    Json? capability;
    final rawCap = responses[1];
    if (rawCap is Json &&
        rawCap['resourceType'] == 'PROJECT' &&
        rawCap['resourceId'] == resolvedProjectId &&
        rawCap['projectId'] == resolvedProjectId) {
      recordsOf(rawCap['actions']);
      capability = rawCap;
    }
    final rawSprints = responses[2];
    final sprints = rawSprints is Json && rawSprints['items'] is List
        ? recordsOf(rawSprints['items'])
        : rawSprints is List
        ? recordsOf(rawSprints)
        : const <Json>[];
    final boardSummary = responses[3] is Map ? objectOf(responses[3]) : null;
    final milestonesList = responses[4] is List
        ? recordsOf(responses[4])
        : const <Json>[];
    final projDetail = responses[5] is Map ? objectOf(responses[5]) : null;
    final majorsList = projDetail != null && projDetail['majors'] is List
        ? recordsOf(projDetail['majors'])
        : const <Json>[];
    List<Json> membersList = const [];
    final tid = (projDetail?['teamId'] as num?)?.toInt();
    if (tid != null && tid > 0) {
      final tRaw = await widget.auth
          .request('/api/v1/teams/$tid')
          .catchError((_) => null);
      if (tRaw is Map && tRaw['members'] is List) {
        membersList = recordsOf(tRaw['members']);
      }
    }
    if (responses[0] is Json) {
      OfflineCacheStore.instance.save(userId, 'tasks', cacheKey, {
        'projectId': resolvedProjectId,
        'projectTitle': projectTitle,
        'projectStatus': projectStatus,
        'asOfUtc': asOfUtc.toIso8601String(),
        'page': responses[0],
        'boardSummary': ?boardSummary,
        'sprints': sprints,
      });
    }
    return (
      projectId: resolvedProjectId,
      projectTitle: projectTitle,
      projectStatus: projectStatus,
      asOfUtc: asOfUtc,
      page: result,
      boardSummary: boardSummary,
      capability: capability,
      sprints: sprints,
      milestones: milestonesList,
      members: membersList,
      majors: majorsList,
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
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: projectId);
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
    _priorityFilter = '';
    _milestoneFilter = null;
    _assigneeFilter = null;
    _majorFilter = null;
    _disciplineRoleFilter = '';
    _weeklyFocusOnly = false;
    _sortBy = 'default';
    _search = '';
    _page = 1;
    if (restoreScope) _mine = _canFilterMine;
    _searchController.clear();
  });

  String _sprintLabel(List<Json> sprints, int sprintId) {
    if (sprintId == -1) return 'Kho chờ (Backlog)';
    for (final s in sprints) {
      if (idOf(s) == sprintId) {
        final active = s['status'] == 'ACTIVE' ? ' · Đang chạy' : '';
        return '${textOf(s, 'name')}$active';
      }
    }
    return 'Đợt #$sprintId';
  }

  Future<void> _openAdvancedFilterSheet(_TasksLoadResult data) async {
    var nextSprint = _sprintId;
    var nextPriority = _priorityFilter;
    var nextMilestone = _milestoneFilter;
    var nextAssignee = _assigneeFilter;
    var nextMajor = _majorFilter;
    var nextDiscRole = _disciplineRoleFilter;
    var nextFocus = _weeklyFocusOnly;
    var nextSort = _sortBy;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setSheet) => KeyboardSafeSheet(
          title: context.tr('Lọc & sắp xếp công việc'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<int?>(
                initialValue: nextSprint,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Đợt làm việc (Sprint)',
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Tất cả đợt'),
                  ),
                  const DropdownMenuItem<int?>(
                    value: -1,
                    child: Text('Kho chờ (chưa gắn đợt)'),
                  ),
                  for (final s in data.sprints)
                    DropdownMenuItem<int?>(
                      value: idOf(s),
                      child: Text(
                        '${textOf(s, 'name')}${s['status'] == 'ACTIVE' ? ' (Đang chạy)' : ''}',
                      ),
                    ),
                ],
                onChanged: (v) => setSheet(() => nextSprint = v),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: nextPriority,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Độ ưu tiên'),
                items: [
                  DropdownMenuItem(value: '', child: Text('Tất cả độ ưu tiên')),
                  DropdownMenuItem(
                    value: 'CRITICAL',
                    child: Text(context.tr('Khẩn cấp')),
                  ),
                  DropdownMenuItem(
                    value: 'HIGH',
                    child: Text(context.tr('Cao')),
                  ),
                  DropdownMenuItem(
                    value: 'MEDIUM',
                    child: Text(context.tr('Trung bình')),
                  ),
                  DropdownMenuItem(
                    value: 'LOW',
                    child: Text(context.tr('Thấp')),
                  ),
                ],
                onChanged: (v) => setSheet(() => nextPriority = v ?? ''),
              ),
              if (widget.milestoneId == null && data.milestones.isNotEmpty) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int?>(
                  initialValue: nextMilestone,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Mốc tiến độ'),
                  items: [
                    DropdownMenuItem<int?>(
                      value: null,
                      child: Text(context.tr('Tất cả mốc')),
                    ),
                    for (final m in data.milestones)
                      DropdownMenuItem<int?>(
                        value: idOf(m),
                        child: Text(
                          textOf(m, 'title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setSheet(() => nextMilestone = v),
                ),
              ],
              if (data.members.isNotEmpty) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int?>(
                  initialValue: nextAssignee,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Người phụ trách'),
                  ),
                  items: [
                    DropdownMenuItem<int?>(
                      value: null,
                      child: Text(context.tr('Mọi thành viên')),
                    ),
                    for (final m in data.members)
                      DropdownMenuItem<int?>(
                        value: (m['userId'] as num?)?.toInt(),
                        child: Text(textOf(m, 'fullName')),
                      ),
                  ],
                  onChanged: (v) => setSheet(() => nextAssignee = v),
                ),
              ],
              if (data.majors.isNotEmpty) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int?>(
                  initialValue: nextMajor,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Ngành chuyên môn',
                  ),
                  items: [
                    DropdownMenuItem<int?>(
                      value: null,
                      child: Text(context.tr('Tất cả ngành')),
                    ),
                    for (final mj in data.majors)
                      DropdownMenuItem<int?>(
                        value: (mj['majorId'] as num?)?.toInt() ?? idOf(mj),
                        child: Text(
                          textOf(mj, 'majorName', textOf(mj, 'name', '')),
                        ),
                      ),
                  ],
                  onChanged: (v) => setSheet(() => nextMajor = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: nextDiscRole,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Vai trò ngành'),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(context.tr('Tất cả')),
                    ),
                    DropdownMenuItem(
                      value: 'PRIMARY',
                      child: Text(context.tr('Ngành chính')),
                    ),
                    DropdownMenuItem(
                      value: 'SUPPORTING',
                      child: Text(context.tr('Ngành hỗ trợ')),
                    ),
                  ],
                  onChanged: (v) => setSheet(() => nextDiscRole = v ?? ''),
                ),
              ],
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: nextSort,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Sắp xếp theo'),
                items: [
                  DropdownMenuItem(
                    value: 'default',
                    child: Text(context.tr('Mặc định')),
                  ),
                  DropdownMenuItem(
                    value: 'due_asc',
                    child: Text('Hạn gần nhất trước'),
                  ),
                  DropdownMenuItem(
                    value: 'priority_desc',
                    child: Text('Độ ưu tiên cao nhất'),
                  ),
                  DropdownMenuItem(
                    value: 'updated_desc',
                    child: Text('Cập nhật gần nhất'),
                  ),
                ],
                onChanged: (v) => setSheet(() => nextSort = v ?? 'default'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Chỉ hiện việc Trọng tâm tuần (★)'),
                value: nextFocus,
                onChanged: (v) => setSheet(() => nextFocus = v),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => setSheet(() {
                      nextSprint = null;
                      nextPriority = '';
                      nextMilestone = null;
                      nextAssignee = null;
                      nextMajor = null;
                      nextDiscRole = '';
                      nextFocus = false;
                      nextSort = 'default';
                    }),
                    child: Text(context.tr('Đặt lại')),
                  ),
                  FilledButton(
                    key: const Key('tasks-filter-apply-btn'),
                    onPressed: () => Navigator.pop(sheetCtx, true),
                    child: Text(context.tr('Áp dụng')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (applied == true && mounted) {
      setState(() {
        _sprintId = nextSprint;
        _priorityFilter = nextPriority;
        _milestoneFilter = nextMilestone;
        _assigneeFilter = nextAssignee;
        _majorFilter = nextMajor;
        _disciplineRoleFilter = nextDiscRole;
        _weeklyFocusOnly = nextFocus;
        _sortBy = nextSort;
        _page = 1;
      });
    }
  }

  Future<void> _openSprintManagementSheet(
    int projectId,
    List<Json> sprints,
    Future<void> Function() refresh,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _SprintManagementSheet(
        auth: widget.auth,
        projectId: projectId,
        initialSprints: sprints,
        onMutated: () async {
          widget.onChanged();
          await refresh();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => RemotePage<_TasksLoadResult>(
    scopeKey:
        '$_page/$_kanbanLimit/$_filter/$_search/$_mine/$_sprintId/$_priorityFilter/$_milestoneFilter/$_assigneeFilter/$_majorFilter/$_disciplineRoleFilter/$_weeklyFocusOnly/$_sortBy/$_kanbanMode/${widget.projectId}',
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
          label: Text(context.tr('Xóa bộ lọc')),
          onPressed: () => _resetFilters(restoreScope: true),
        ),
    ],
    title: widget.milestoneId == null
        ? (_canFilterMine && _mine
              ? context.tr('Việc của tôi')
              : context.tr('Việc của đồ án'))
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
        Surface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          data.projectTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: context.pmsNavy,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${page.totalCount} công việc',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: context.pmsTextMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (canCreate) ...[
                    const SizedBox(width: 12),
                    Tooltip(
                      message: context.tr('Tạo công việc'),
                      excludeFromSemantics: true,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        icon: const Icon(Icons.add),
                        label: Text(
                          'Tạo',
                          semanticsLabel: context.tr('Tạo công việc'),
                        ),
                        onPressed: () => _create(projectId, refresh),
                      ),
                    ),
                  ],
                ],
              ),
              if (page.items.isNotEmpty || data.boardSummary != null) ...[
                const SizedBox(height: 10),
                Builder(
                  builder: (_) {
                    final bs = data.boardSummary;
                    var todo = 0;
                    var inProg = 0;
                    var review = 0;
                    var done = 0;
                    var blocked = 0;
                    var cancelled = 0;
                    if (bs != null && bs['byStatus'] is Map) {
                      final m = objectOf(bs['byStatus']);
                      todo = (m['TODO'] as num?)?.toInt() ?? 0;
                      inProg = (m['IN_PROGRESS'] as num?)?.toInt() ?? 0;
                      review = (m['IN_REVIEW'] as num?)?.toInt() ?? 0;
                      done = (m['DONE'] as num?)?.toInt() ?? 0;
                      blocked = (m['BLOCKED'] as num?)?.toInt() ?? 0;
                      cancelled = (m['CANCELLED'] as num?)?.toInt() ?? 0;
                    } else if (bs != null &&
                        (bs['doneCount'] is num ||
                            bs['inProgressCount'] is num ||
                            bs['todoCount'] is num)) {
                      todo = (bs['todoCount'] as num?)?.toInt() ?? 0;
                      inProg = (bs['inProgressCount'] as num?)?.toInt() ?? 0;
                      review = (bs['inReviewCount'] as num?)?.toInt() ?? 0;
                      done = (bs['doneCount'] as num?)?.toInt() ?? 0;
                      blocked = (bs['blockedCount'] as num?)?.toInt() ?? 0;
                      cancelled = (bs['cancelledCount'] as num?)?.toInt() ?? 0;
                    } else {
                      for (final item in page.items) {
                        switch (textOf(item, 'status', '').toUpperCase()) {
                          case 'DONE':
                            done++;
                          case 'IN_PROGRESS':
                            inProg++;
                          case 'IN_REVIEW':
                            review++;
                          case 'BLOCKED':
                            blocked++;
                          case 'CANCELLED':
                            cancelled++;
                          case 'TODO':
                          case 'BACKLOG':
                            todo++;
                        }
                      }
                    }
                    final segs = <DistributionSegment>[
                      if (done > 0)
                        DistributionSegment(
                          label: context.tr('Hoàn tất'),
                          count: done,
                          color: AppColors.confirm,
                        ),
                      if (review > 0)
                        DistributionSegment(
                          label: context.tr('Đang duyệt'),
                          count: review,
                          color: AppColors.info,
                        ),
                      if (inProg > 0)
                        DistributionSegment(
                          label: context.tr('Đang làm'),
                          count: inProg,
                          color: AppColors.primary,
                        ),
                      if (blocked > 0)
                        DistributionSegment(
                          label: context.tr('Bị chặn'),
                          count: blocked,
                          color: AppColors.danger,
                        ),
                      if (todo > 0)
                        DistributionSegment(
                          label: context.tr('Cần làm'),
                          count: todo,
                          color: context.pmsTextMuted,
                        ),
                      if (cancelled > 0)
                        DistributionSegment(
                          label: context.tr('Đã hủy'),
                          count: cancelled,
                          color: context.pmsBorderStrong,
                        ),
                    ];
                    if (segs.isEmpty) return const SizedBox.shrink();
                    return SegmentedDistributionBar(
                      key: const Key('tasks-status-distribution-bar'),
                      barHeight: 7,
                      segments: segs,
                    );
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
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
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                for (final mine in [true, false])
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: mine ? 6 : 0,
                        left: mine ? 0 : 6,
                      ),
                      child: ChoiceChip(
                        showCheckmark: false,
                        label: SizedBox(
                          width: double.infinity,
                          child: Text(
                            mine
                                ? context.tr('Việc của tôi')
                                : context.tr('Việc của đồ án'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        selected: _mine == mine,
                        onSelected: (_) => setState(() {
                          _mine = mine;
                          _page = 1;
                        }),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: 'Tìm công việc',
                  hintText: 'Nhập tên công việc…',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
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
            ),
            const SizedBox(width: 8),
            Badge(
              isLabelVisible: _advancedFilterCount > 0,
              label: Text('$_advancedFilterCount'),
              backgroundColor: AppColors.primary,
              child: IconButton.outlined(
                key: const Key('tasks-advanced-filter-btn'),
                tooltip: 'Lọc & sắp xếp nâng cao',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                style: OutlinedButton.styleFrom(
                  backgroundColor: _advancedFilterCount > 0
                      ? context.pmsPrimarySoft
                      : context.pmsSurface,
                  side: BorderSide(
                    color: _advancedFilterCount > 0
                        ? AppColors.primary
                        : context.pmsBorderStrong,
                  ),
                ),
                icon: Icon(
                  Icons.tune_outlined,
                  color: _advancedFilterCount > 0
                      ? AppColors.primary
                      : context.pmsTextSoft,
                ),
                onPressed: () => _openAdvancedFilterSheet(data),
              ),
            ),
            if (data.offlineSavedAt == null) ...[
              const SizedBox(width: 6),
              IconButton.outlined(
                key: const Key('tasks-sprint-manage-btn'),
                tooltip: 'Quản lý Đợt làm việc & Tiến độ',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.directions_run_outlined),
                onPressed: () => _openSprintManagementSheet(
                  projectId,
                  data.sprints,
                  refresh,
                ),
              ),
            ],
          ],
        ),
        if (_sprintId != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: const Icon(
                  Icons.directions_run_outlined,
                  size: 16,
                  color: AppColors.primary,
                ),
                label: Text(_sprintLabel(data.sprints, _sprintId!)),
                onDeleted: () => setState(() {
                  _sprintId = null;
                  _page = 1;
                }),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  key: const Key('tasks-view-list-chip'),
                  showCheckmark: false,
                  label: const SizedBox(
                    width: double.infinity,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.view_list_outlined, size: 17),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Danh sách',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  selected: !_kanbanMode,
                  onSelected: (_) => setState(() {
                    _kanbanMode = false;
                    _page = 1;
                  }),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(
                  key: const Key('tasks-view-kanban-chip'),
                  showCheckmark: false,
                  label: const SizedBox(
                    width: double.infinity,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.view_kanban_outlined, size: 17),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Bảng cột',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  selected: _kanbanMode,
                  onSelected: (_) => setState(() {
                    _kanbanMode = true;
                    _page = 1;
                  }),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (!_kanbanMode) ...[
          HorizontalChoices(
            children: [
              for (final entry in {
                'all': context.tr('Tất cả'),
                'todo': context.tr('Cần làm'),
                'progress': context.tr('Đang làm'),
                'review': context.tr('Chờ duyệt'),
                'overdue': context.tr('Quá hạn'),
                'blocked': context.tr('Bị chặn'),
                'handoff_it': 'Chờ IT',
                'handoff_mkt': 'Chờ MKT',
                'done': context.tr('Hoàn tất'),
                'cancelled': context.tr('Đã hủy'),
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
        ],
        if (_kanbanMode)
          TasksKanbanView(
            auth: widget.auth,
            projectId: projectId,
            tasks: page.items,
            asOfUtc: data.asOfUtc,
            offline: data.offlineSavedAt != null,
            hasMore: page.totalCount > page.items.length,
            onLoadMore: () => setState(() => _kanbanLimit += 60),
            onOpenTask: (taskId) async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => TaskDetailScreen(
                    auth: widget.auth,
                    id: taskId,
                    onChanged: widget.onChanged,
                  ),
                ),
              );
              if (mounted) await refresh();
            },
            onMutated: () async {
              widget.onChanged();
              if (mounted) await refresh();
            },
          )
        else ...[
          if (page.items.isEmpty)
            EmptyStateCard(
              icon: Icons.assignment_turned_in_outlined,
              tone: StatusTone.info,
              title: 'Không có công việc phù hợp bộ lọc.',
              subtitle:
                  _filter != 'all' || _sprintId != null || _search.isNotEmpty
                  ? 'Thử xóa bộ lọc hoặc tìm từ khóa khác.'
                  : 'Công việc mới sẽ xuất hiện tại đây.',
              action:
                  _filter != 'all' || _sprintId != null || _search.isNotEmpty
                  ? TextButton.icon(
                      icon: const Icon(Icons.filter_alt_off_outlined),
                      label: Text(context.tr('Xóa bộ lọc')),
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
                final code = textOf(task, 'taskCode', '');
                final pts = task['storyPoints'] is int
                    ? '${task['storyPoints']} điểm'
                    : '';
                final handoff = textOf(task, 'handoffFlag', '');
                final extras = [
                  if (code.isNotEmpty) code,
                  if (pts.isNotEmpty) pts,
                  if (task['isCoreGateTask'] == true) 'Cốt lõi Chặng',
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
                  badge: statusText(task['status']),
                  badgeTone: StatusBadge.toneForStatus(
                    task['status'] as String?,
                  ),
                  secondaryBadge: overdue
                      ? 'Quá hạn'
                      : (priority != null && priority.isNotEmpty
                            ? 'Ưu tiên ${statusText(priority)}'
                            : null),
                  secondaryBadgeTone: overdue
                      ? StatusTone.danger
                      : StatusBadge.toneForStatus(priority),
                  subtitle:
                      '${extras.isNotEmpty ? '$extras\n' : ''}${overdue ? 'Quá hạn' : 'Hạn'}: ${displayDate(task['dueAt'])}',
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

typedef _TaskDetailData = ({
  TaskAccess access,
  List<Json> history,
  Map<int, Json> depTasks,
  List<Json> evidence,
  int evidenceTotalPages,
  List<Json> disciplines,
  List<Json> dependencyImpacts,
  List<Json> projectMajors,
  Json? weeklyFocusItem,
  ProjectRoleContext? roleContext,
  String? milestoneTitle,
  String? sprintName,
  Json? parentTask,
  String? projectTrack,
  String? projectStatus,
});

class _TaskDetailScreenState extends State<TaskDetailScreen> {
  final _pageKey = GlobalKey<RemotePageState<_TaskDetailData>>();
  int _revision = 0;
  int _evidencePage = 1;
  int _activeTab = 0; // 0: Tổng quan, 1: Minh chứng, 2: Thảo luận, 3: Lịch sử
  bool _saving = false;
  bool _editing = false;
  bool _uploadingEvidence = false;
  bool _needsEvidencePrompt = false;
  String? _message;
  bool _failed = false;

  Future<void> _showActions(
    TaskAccess access, {
    String? projectTrack,
    bool canManageBoard = false,
  }) async {
    if (_saving || _editing) return;
    setState(() => _editing = true);
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => KeyboardSafeSheet(
        title: 'Tùy chọn công việc',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
            if (canManageBoard)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.view_kanban_outlined),
                title: const Text('Đợt làm việc & Điểm độ khó'),
                subtitle: const Text('Gắn đợt làm việc và điểm ước lượng'),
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
              child: Text(context.tr('Đóng')),
            ),
          ],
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
    if (action == 'taxonomy') {
      final updated = await showTaskTaxonomySheet(
        context,
        auth: widget.auth,
        task: access.task,
        concurrencyToken: access.token,
        projectTrack: projectTrack,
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
          _message = 'Đã cập nhật đợt làm việc & điểm độ khó.';
          _revision++;
        });
      }
      return;
    }
    if (action != null) await _edit(access, assignment: action == 'assignment');
  }

  Future<void> _toggleWeeklyFocus(
    TaskAccess access,
    Json? existingFocus,
  ) async {
    final projectId =
        (access.capability['projectId'] as num?)?.toInt() ??
        (access.task['projectId'] as num?)?.toInt();
    if (projectId == null || projectId <= 0 || _saving) return;
    setState(() {
      _saving = true;
      _failed = false;
      _message = null;
    });
    try {
      if (existingFocus != null) {
        await widget.auth.request(
          '/api/v1/projects/$projectId/weekly-focus/${widget.id}',
          method: 'DELETE',
        );
      } else {
        await widget.auth.request(
          '/api/v1/projects/$projectId/weekly-focus',
          method: 'POST',
          body: {'taskId': widget.id},
        );
      }
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _message = existingFocus != null
              ? 'Đã bỏ ghim khỏi Trọng tâm tuần.'
              : 'Đã ghim công việc vào Trọng tâm tuần.';
          _saving = false;
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
          _saving = false;
        });
      }
    }
  }

  Future<void> _quickReviewDecision(
    TaskAccess access, {
    required bool approve,
  }) async {
    if (_saving) return;
    String? note;
    if (!approve) {
      final ctrl = TextEditingController();
      note = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Yêu cầu chỉnh sửa công việc'),
          content: TextField(
            controller: ctrl,
            minLines: 2,
            maxLines: 4,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'Ghi chú phần cần sửa (khuyến nghị)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(context.tr('Hủy')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, ctrl.text.trim()),
              child: const Text('Trả về Đang làm'),
            ),
          ],
        ),
      );
      ctrl.dispose();
      if (!mounted || note == null) return;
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
      await widget.auth.request(
        '/api/v1/tasks/${widget.id}/status',
        method: 'PUT',
        body: {
          'newStatus': approve ? 'DONE' : 'IN_PROGRESS',
          'reason': (note != null && note.isNotEmpty) ? note : null,
          'concurrencyToken': fresh.token,
        },
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = approve
              ? 'Đã duyệt hoàn thành công việc.'
              : 'Đã trả công việc về Đang làm để chỉnh sửa.';
          _revision++;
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
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editDisciplines(
    List<Json> current,
    List<Json> projectMajors,
  ) async {
    if (_saving || projectMajors.isEmpty) return;
    int? primaryId;
    final supporting = <int>{};
    for (final d in current) {
      final mid = (d['majorId'] as num?)?.toInt();
      if (mid == null) continue;
      if (textOf(d, 'role', '').toUpperCase() == 'PRIMARY') {
        primaryId = mid;
      } else {
        supporting.add(mid);
      }
    }
    final saved = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setSheet) => KeyboardSafeSheet(
          title: 'Ngành chuyên môn của công việc',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<int?>(
                key: const Key('task-disciplines-primary-dropdown'),
                initialValue: primaryId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Ngành chính'),
                ),
                items: [
                  DropdownMenuItem<int?>(
                    value: null,
                    child: Text(context.tr('Chưa chọn')),
                  ),
                  for (final m in projectMajors)
                    DropdownMenuItem<int?>(
                      value: (m['majorId'] as num?)?.toInt() ?? idOf(m),
                      child: Text(
                        textOf(m, 'majorName', textOf(m, 'name', '')),
                      ),
                    ),
                ],
                onChanged: (v) => setSheet(() {
                  primaryId = v;
                  supporting.remove(v);
                }),
              ),
              const SizedBox(height: 10),
              for (final m in projectMajors)
                if (((m['majorId'] as num?)?.toInt() ?? idOf(m)) != primaryId)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Hỗ trợ: ${textOf(m, 'majorName', textOf(m, 'name', ''))}',
                    ),
                    value: supporting.contains(
                      (m['majorId'] as num?)?.toInt() ?? idOf(m),
                    ),
                    onChanged: (v) => setSheet(() {
                      final mid = (m['majorId'] as num?)?.toInt() ?? idOf(m);
                      if (v == true) {
                        supporting.add(mid);
                      } else {
                        supporting.remove(mid);
                      }
                    }),
                  ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('task-disciplines-save-btn'),
                onPressed: () => Navigator.pop(sheetCtx, true),
                child: const Text('Lưu ngành chuyên môn'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || saved != true) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/tasks/${widget.id}/disciplines',
        method: 'PUT',
        body: {
          'disciplines': [
            if (primaryId != null) {'majorId': primaryId, 'role': 'PRIMARY'},
            for (final id in supporting) {'majorId': id, 'role': 'SUPPORTING'},
          ],
        },
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã cập nhật ngành chuyên môn cho công việc.';
          _revision++;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(e);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resolveImpact(int impactId, String resolution) async {
    if (_saving || impactId <= 0) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/tasks/${widget.id}/dependency-impacts/$impactId/resolve',
        method: 'POST',
        body: {'resolution': resolution},
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = resolution == 'CONFIRMED_VALID'
              ? 'Đã xác nhận công việc vẫn hợp lệ.'
              : 'Đã đánh dấu cần rà soát / làm lại do tác động phụ thuộc.';
          _revision++;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(e);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _selfAssign(TaskAccess access) async {
    final user = widget.auth.user;
    if (_saving ||
        _editing ||
        user == null ||
        !user.isStudent ||
        !access.allows('assign_task')) {
      return;
    }
    final userId = user.id;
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
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: idOf(access.capability, 'projectId'));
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

  Future<_TaskDetailData> _load() async {
    final data = await Future.wait<Object?>([
      widget.auth.request('/api/v1/tasks/${widget.id}'),
      widget.auth.request('/api/v1/tasks/${widget.id}/execution-actions'),
      widget.auth
          .request('/api/v1/tasks/${widget.id}/history')
          .catchError((_) => <dynamic>[]),
      widget.auth
          .request(
            '/api/v1/tasks/${widget.id}/evidence?page=$_evidencePage&pageSize=30',
          )
          .catchError((_) => null),
      widget.auth
          .request('/api/v1/tasks/${widget.id}/disciplines')
          .catchError((_) => null),
      widget.auth
          .request('/api/v1/tasks/${widget.id}/dependency-impacts')
          .catchError((_) => null),
    ]);
    final task = objectOf(data[0]);
    final access = TaskAccess(task, objectOf(data[1]));
    final rawHistory = data[2] is List ? recordsOf(data[2]) : const <Json>[];
    final history = List<Json>.of(rawHistory)
      ..sort((a, b) {
        final da = parseApiUtcTimestamp(a['changedAt']);
        final db = parseApiUtcTimestamp(b['changedAt']);
        if (da != null && db != null && da != db) return db.compareTo(da);
        final ia = (a['id'] as num?)?.toInt() ?? 0;
        final ib = (b['id'] as num?)?.toInt() ?? 0;
        return ib.compareTo(ia);
      });
    final rawEvidence = data[3];
    final evidence = rawEvidence is Json && rawEvidence['items'] is List
        ? recordsOf(rawEvidence['items'])
        : rawEvidence is List
        ? recordsOf(rawEvidence)
        : const <Json>[];
    final evidenceTotalPages = rawEvidence is Json
        ? (rawEvidence['totalPages'] as num?)?.toInt() ?? 1
        : 1;
    final rawDisc = data[4];
    final disciplines = rawDisc is List
        ? recordsOf(rawDisc)
        : rawDisc is Map && rawDisc['items'] is List
        ? recordsOf(rawDisc['items'])
        : task['disciplines'] is List
        ? recordsOf(task['disciplines'])
        : const <Json>[];
    final rawImpacts = data[5];
    final dependencyImpacts = rawImpacts is List
        ? recordsOf(rawImpacts)
        : rawImpacts is Map && rawImpacts['items'] is List
        ? recordsOf(rawImpacts['items'])
        : const <Json>[];

    // Resolve actual titles of linked dependency tasks cleanly (up to 20, not capped at 5).
    final depTasks = <int, Json>{};
    if (task['dependencies'] is List) {
      final depIds = recordsOf(task['dependencies'])
          .map((d) => d['dependsOnTaskId'])
          .whereType<int>()
          .where((id) => id > 0)
          .toSet()
          .take(20)
          .toList();
      if (depIds.isNotEmpty) {
        final fetched = await Future.wait<Object?>(
          depIds.map(
            (id) => widget.auth
                .request('/api/v1/tasks/$id')
                .catchError((_) => null),
          ),
        );
        for (var i = 0; i < depIds.length; i++) {
          final item = fetched[i];
          if (item is Map) depTasks[depIds[i]] = objectOf(item);
        }
      }
    }

    // Best-effort resolve Milestone name, Sprint name, Parent Task, Weekly Focus & RoleContext.
    String? milestoneTitle = textOf(task, 'milestoneTitle', '').isNotEmpty
        ? textOf(task, 'milestoneTitle')
        : null;
    String? sprintName = textOf(task, 'sprintName', '').isNotEmpty
        ? textOf(task, 'sprintName')
        : null;
    Json? parentTask;

    final projectId =
        (access.capability['projectId'] as num?)?.toInt() ??
        (task['projectId'] as num?)?.toInt() ??
        0;
    final milestoneId = (task['milestoneId'] as num?)?.toInt() ?? 0;
    final sprintId = (task['sprintId'] as num?)?.toInt() ?? 0;
    final parentTaskId = (task['parentTaskId'] as num?)?.toInt() ?? 0;

    final metaFutures = await Future.wait<Object?>([
      if (milestoneTitle == null && projectId > 0 && milestoneId > 0)
        widget.auth
            .request('/api/v1/milestones/project/$projectId')
            .catchError((_) => null)
      else
        Future<Object?>.value(null),
      if (sprintName == null && projectId > 0 && sprintId > 0)
        widget.auth
            .request('/api/v1/projects/$projectId/sprints?page=1&pageSize=50')
            .catchError((_) => null)
      else
        Future<Object?>.value(null),
      if (parentTaskId > 0)
        widget.auth
            .request('/api/v1/tasks/$parentTaskId')
            .catchError((_) => null)
      else
        Future<Object?>.value(null),
      if (projectId > 0)
        widget.auth
            .request('/api/v1/projects/$projectId')
            .catchError((_) => null)
      else
        Future<Object?>.value(null),
      if (projectId > 0)
        widget.auth
            .request('/api/v1/projects/$projectId/weekly-focus')
            .catchError((_) => null)
      else
        Future<Object?>.value(null),
    ]);

    if (milestoneTitle == null && metaFutures[0] != null) {
      final raw = metaFutures[0];
      final list = raw is List
          ? recordsOf(raw)
          : (raw is Map && raw['items'] is List
                ? recordsOf(raw['items'])
                : const <Json>[]);
      for (final m in list) {
        if ((m['id'] as num?)?.toInt() == milestoneId) {
          milestoneTitle = humanizeDisplayText(textOf(m, 'title', ''));
          break;
        }
      }
    }
    if (sprintName == null && metaFutures[1] != null) {
      final raw = metaFutures[1];
      final list = raw is List
          ? recordsOf(raw)
          : (raw is Map && raw['items'] is List
                ? recordsOf(raw['items'])
                : const <Json>[]);
      for (final s in list) {
        if ((s['id'] as num?)?.toInt() == sprintId) {
          sprintName = textOf(s, 'name', '');
          break;
        }
      }
    }
    if (metaFutures[2] is Map) {
      parentTask = objectOf(metaFutures[2]);
    }

    final projMeta = metaFutures[3] is Map ? objectOf(metaFutures[3]) : null;
    final projectTrack = projMeta != null
        ? textOf(projMeta, 'trackCode', '').toUpperCase()
        : null;
    final projectStatus = projMeta != null
        ? textOf(projMeta, 'status', '').toUpperCase()
        : null;
    final projectMajors = projMeta != null && projMeta['majors'] is List
        ? recordsOf(projMeta['majors'])
        : const <Json>[];

    Json? weeklyFocusItem;
    final rawWf = metaFutures[4];
    final wfItems = rawWf is Map && rawWf['items'] is List
        ? recordsOf(rawWf['items'])
        : rawWf is List
        ? recordsOf(rawWf)
        : const <Json>[];
    for (final wf in wfItems) {
      if ((wf['taskId'] as num?)?.toInt() == widget.id) {
        weeklyFocusItem = wf;
        break;
      }
    }

    ProjectRoleContext? roleContext;
    if (projectId > 0) {
      roleContext = await ProjectRoleContext.resolve(
        widget.auth,
        projectId,
        project: projMeta,
      ).catchError((_) => ProjectRoleContext(projectId: projectId));
    }

    return (
      access: access,
      history: history,
      depTasks: depTasks,
      evidence: evidence,
      evidenceTotalPages: evidenceTotalPages,
      disciplines: disciplines,
      dependencyImpacts: dependencyImpacts,
      projectMajors: projectMajors,
      weeklyFocusItem: weeklyFocusItem,
      roleContext: roleContext,
      milestoneTitle: milestoneTitle,
      sprintName: sprintName,
      parentTask: parentTask,
      projectTrack: projectTrack != null && projectTrack.isNotEmpty
          ? projectTrack
          : null,
      projectStatus: projectStatus != null && projectStatus.isNotEmpty
          ? projectStatus
          : null,
    );
  }

  Future<void> _addDependency(TaskAccess access) async {
    if (_saving) return;
    final projectId =
        (access.capability['projectId'] as num?)?.toInt() ??
        (access.task['projectId'] as num?)?.toInt() ??
        0;
    if (projectId <= 0) return;

    setState(() {
      _saving = true;
      _message = null;
    });
    List<Json> candidates = const [];
    try {
      final raw = await widget.auth.request(
        '/api/v1/tasks/project/$projectId?page=1&pageSize=100',
      );
      final all = raw is Json && raw['items'] is List
          ? recordsOf(raw['items'])
          : const <Json>[];
      final existingIds = access.task['dependencies'] is List
          ? recordsOf(access.task['dependencies'])
                .map((d) => (d['dependsOnTaskId'] as num?)?.toInt() ?? 0)
                .toSet()
          : <int>{};
      candidates = all.where((t) {
        final tid = (t['id'] as num?)?.toInt() ?? 0;
        return tid > 0 && tid != widget.id && !existingIds.contains(tid);
      }).toList();
    } catch (e) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(e);
          _saving = false;
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);

    if (candidates.isEmpty) {
      setState(() {
        _failed = false;
        _message = 'Không còn công việc khác trong đồ án để gắn phụ thuộc.';
      });
      return;
    }

    var selectedTaskId = idOf(candidates.first);
    var selectedType = 'FINISH_TO_START';

    final picked = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
          title: 'Thêm công việc phụ thuộc',
          subtitle: 'Chọn công việc cần xử lý trước hoặc song song.',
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
                  key: const Key('task-dependency-confirm-btn'),
                  onPressed: () => Navigator.pop(sheetCtx, {
                    'dependsOnTaskId': selectedTaskId,
                    'dependencyType': selectedType,
                  }),
                  child: const Text('Thêm phụ thuộc'),
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: selectedTaskId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Công việc tiền nhiệm',
                ),
                items: [
                  for (final t in candidates)
                    DropdownMenuItem<int>(
                      value: idOf(t),
                      child: Text(
                        textOf(t, 'title', 'Công việc #${t['id']}'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setSheet(() => selectedTaskId = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Loại phụ thuộc'),
                items: const [
                  DropdownMenuItem(
                    value: 'FINISH_TO_START',
                    child: Text('Hoàn thành trước khi bắt đầu'),
                  ),
                  DropdownMenuItem(
                    value: 'START_TO_START',
                    child: Text('Bắt đầu song song cùng nhau'),
                  ),
                  DropdownMenuItem(
                    value: 'FINISH_TO_FINISH',
                    child: Text('Hoàn thành cùng nhau'),
                  ),
                  DropdownMenuItem(
                    value: 'START_TO_FINISH',
                    child: Text('Bắt đầu trước khi hoàn thành'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setSheet(() => selectedType = v);
                },
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || picked == null) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/tasks/dependency',
        method: 'POST',
        body: {
          'taskId': widget.id,
          'dependsOnTaskId': picked['dependsOnTaskId'],
          'dependencyType': picked['dependencyType'],
          'concurrencyToken': access.token,
        },
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã thêm công việc phụ thuộc.';
          _revision++;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(e);
          if (e is ApiException && e.requiresReload) _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeDependency(TaskAccess access, int depTaskId) async {
    if (_saving || depTaskId <= 0) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final token = access.token;
      final q = token.isEmpty
          ? ''
          : '?${Uri(queryParameters: {'concurrencyToken': token}).query}';
      await widget.auth.request(
        '/api/v1/tasks/${widget.id}/dependency/$depTaskId$q',
        method: 'DELETE',
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã gỡ công việc phụ thuộc.';
          _revision++;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(e);
          if (e is ApiException && e.requiresReload) _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _uploadEvidence(TaskAccess access) async {
    if (_uploadingEvidence || _saving) return;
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
        _message = null;
        _needsEvidencePrompt = false;
      });
      await widget.auth.request(
        '/api/v1/files',
        method: 'POST',
        body: {'ParentType': 'TASK', 'ParentId': '${widget.id}'},
        upload: ApiUpload(
          picked.name,
          bytes,
          field: 'File',
          contentType: checked.mimeType!,
        ),
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.project,
      }, projectId: idOf(access.capability, 'projectId'));
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã tải lên minh chứng "${picked.name}".';
          _activeTab = 1;
          _revision++;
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
      if (mounted) setState(() => _uploadingEvidence = false);
    }
  }

  Future<void> _deleteEvidence(TaskAccess access, Json file) async {
    final fileId = idOf(file);
    if (_uploadingEvidence || _saving || fileId <= 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Xóa tệp minh chứng?'),
        content: Text(
          'Xóa "${textOf(file, 'fileName', 'tệp này')}" khỏi công việc?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(context.tr('Hủy')),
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
      _message = null;
    });
    try {
      await widget.auth.request('/api/v1/files/$fileId', method: 'DELETE');
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã xóa tệp minh chứng.';
          _revision++;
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
      if (mounted) setState(() => _uploadingEvidence = false);
    }
  }

  Future<(String, String)?> _chooseChange(TaskAccess access) async {
    if (_editing) return null;
    setState(() => _editing = true);
    try {
      final currentStatus = textOf(access.task, 'status');
      final transitions = taskTransitions(
        currentStatus,
        isCoreGateTask: access.task['isCoreGateTask'] == true,
      );
      final rawActions = access.capability['actions'] is List
          ? recordsOf(access.capability['actions'])
          : const <Json>[];
      // P0-5 fix: server execution-actions payload uses `code` (not `action`).
      final hasApproveAction = rawActions.any(
        (a) => textOf(a, 'code', textOf(a, 'action', '')) == 'approve_task',
      );
      final canApproveDone = !hasApproveAction || access.allows('approve_task');
      final target = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheet) => KeyboardSafeSheet(
          title: 'Chuyển trạng thái',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!canApproveDone && transitions.contains('DONE'))
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: AttentionBanner(
                    title: 'Quy trình phê duyệt 2 cấp',
                    message: 'Chỉ Trưởng nhóm hoặc GVHD chính được chốt Hoàn thành. Hãy chuyển công việc sang Chờ nghiệm thu để duyệt.',
                    icon: Icons.verified_user_outlined,
                    tone: NoticeTone.info,
                  ),
                ),
              for (final status in transitions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: status != 'DONE' || canApproveDone,
                  title: Text(statusText(status)),
                  subtitle: status == 'DONE' && !canApproveDone
                      ? const Text(
                          'Cần Trưởng nhóm hoặc GVHD chính xác nhận',
                          style: TextStyle(fontSize: 12),
                        )
                      : null,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: status == 'DONE' && !canApproveDone
                      ? null
                      : () => Navigator.pop(sheet, status),
                ),
              TextButton(
                onPressed: () => Navigator.pop(sheet),
                child: Text(context.tr('Đóng')),
              ),
            ],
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
          _needsEvidencePrompt = false;
          _message = 'Đã cập nhật công việc.';
        });
      }
    } catch (error) {
      if (mounted) {
        final evidenceRequired =
            error is ApiException &&
            (error.errorCode == 'EVIDENCE_REQUIRED' ||
                error.statusCode == 422 &&
                    error.message.toLowerCase().contains('minh chứng'));
        setState(() {
          _failed = true;
          _needsEvidencePrompt = evidenceRequired;
          _message = errorText(error);
          if (evidenceRequired) _activeTab = 1;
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
      body: RemotePage<_TaskDetailData>(
        key: _pageKey,
        title: context.tr('Công việc'),
        showHeading: false,
        revision: _revision,
        load: _load,
        content: (context, data, refresh) {
          final access = data.access;
          final history = data.history;
          final depTasks = data.depTasks;
          final evidence = data.evidence;
          final task = access.task;
          final offline = OfflineReadOnlyScope.isOfflineOf(context);
          final isProjectActive =
              data.projectStatus == null || data.projectStatus == 'ACTIVE';
          final resolvedProjectId =
              (access.capability['projectId'] as num?)?.toInt() ??
              (task['projectId'] as num?)?.toInt() ??
              0;
          final rawCapActions = access.capability['actions'] is List
              ? recordsOf(access.capability['actions'])
              : const <Json>[];
          bool hasExplicitAction(String code) => rawCapActions.any(
            (a) => textOf(a, 'code', textOf(a, 'action', '')) == code,
          );
          final canManageEvidenceAction = hasExplicitAction('add_task_evidence')
              ? access.allows('add_task_evidence')
              : (access.canChange ||
                    access.allows('update_task') ||
                    (widget.auth.user?.isStudent ?? false));
          final canUploadEvidence =
              !offline && isProjectActive && canManageEvidenceAction;
          final canManageDeps =
              !offline &&
              (hasExplicitAction('manage_task_dependencies')
                  ? access.allows('manage_task_dependencies')
                  : access.allows('update_task'));
          final roleCtx = data.roleContext;
          final hasResolvedMemberStatus =
              roleCtx != null &&
              roleCtx.resolved &&
              (roleCtx.isTeamMember ||
                  roleCtx.isPrimarySupervisor ||
                  roleCtx.isDisciplineMentor ||
                  roleCtx.isDepartmentStaff);
          // Fix B.7: PUT /tasks/{id}/board requires Manager (Leader / Primary), not regular Member.
          final canManageBoard =
              access.allows('update_task') &&
              (!hasResolvedMemberStatus ||
                  roleCtx.isTeamLeader ||
                  roleCtx.isPrimarySupervisor ||
                  access.allows('approve_task'));
          final canApproveDone =
              !hasExplicitAction('approve_task') ||
              access.allows('approve_task');
          final isInReview =
              textOf(task, 'status', '').toUpperCase() == 'IN_REVIEW';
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
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          textOf(task, 'title'),
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      if (textOf(task, 'taskCode', '').isNotEmpty) ...[
                        const SizedBox(width: 8),
                        StatusBadge(
                          textOf(task, 'taskCode'),
                          tone: StatusTone.neutral,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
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
                      if (task['isCoreGateTask'] == true)
                        const StatusBadge(
                          'Cốt lõi Chặng',
                          tone: StatusTone.primary,
                          icon: Icons.verified_outlined,
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (access.canChange &&
                      taskTransitions(
                        textOf(task, 'status'),
                        isCoreGateTask: task['isCoreGateTask'] == true,
                      ).isNotEmpty)
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed:
                                _saving ||
                                    _editing ||
                                    OfflineReadOnlyScope.isOfflineOf(context)
                                ? null
                                : () => _change(access),
                            icon: const Icon(Icons.sync, size: 18),
                            label: Text(
                              _saving ? 'Đang cập nhật…' : 'Đổi trạng thái',
                            ),
                          ),
                        ),
                        if (access.allows('update_task') ||
                            access.allows('assign_task') ||
                            access.allows('delete_task')) ...[
                          const SizedBox(width: 8),
                          IconButton.outlined(
                            tooltip: 'Tùy chọn công việc',
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 50,
                            ),
                            onPressed:
                                _saving ||
                                    _editing ||
                                    OfflineReadOnlyScope.isOfflineOf(context)
                                ? null
                                : () => _showActions(
                                    access,
                                    projectTrack: data.projectTrack,
                                    canManageBoard: canManageBoard,
                                  ),
                            icon: const Icon(Icons.more_horiz),
                          ),
                        ],
                      ],
                    )
                  else ...[
                    const AttentionBanner(
                      title: 'Chế độ xem',
                      message: 'Hiện bạn có thể xem công việc. Quyền cập nhật do hệ thống quyết định.',
                      icon: Icons.visibility_outlined,
                    ),
                    if (access.allows('update_task') ||
                        access.allows('assign_task') ||
                        access.allows('delete_task')) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed:
                            _saving ||
                                _editing ||
                                OfflineReadOnlyScope.isOfflineOf(context)
                            ? null
                            : () => _showActions(
                                access,
                                projectTrack: data.projectTrack,
                                canManageBoard: canManageBoard,
                              ),
                        icon: const Icon(Icons.more_horiz),
                        label: const Text('Tùy chọn công việc'),
                      ),
                    ],
                  ],
                  if (access.allows('assign_task') &&
                      widget.auth.user?.isStudent == true &&
                      ![
                        'IN_REVIEW',
                        'DONE',
                        'CANCELLED',
                      ].contains(task['status']) &&
                      !assignees.any(
                        (p) => p['userId'] == widget.auth.user!.id,
                      )) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('task-self-assign-btn'),
                      onPressed:
                          _saving ||
                              _editing ||
                              OfflineReadOnlyScope.isOfflineOf(context)
                          ? null
                          : () => _selfAssign(access),
                      icon: const Icon(
                        Icons.person_add_alt_1_outlined,
                        size: 18,
                      ),
                      label: const Text('Tự nhận việc'),
                    ),
                  ],
                  if (isInReview &&
                      access.canChange &&
                      canApproveDone &&
                      !offline) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          key: const Key('task-quick-approve-btn'),
                          style: ActionIntent.confirm.style,
                          onPressed: _saving
                              ? null
                              : () =>
                                    _quickReviewDecision(access, approve: true),
                          icon: const Icon(
                            Icons.check_circle_outline,
                            size: 18,
                          ),
                          label: const Text('Duyệt hoàn thành'),
                        ),
                        OutlinedButton.icon(
                          key: const Key('task-quick-request-changes-btn'),
                          onPressed: _saving
                              ? null
                              : () => _quickReviewDecision(
                                  access,
                                  approve: false,
                                ),
                          icon: const Icon(Icons.replay_outlined, size: 18),
                          label: const Text('Yêu cầu sửa'),
                        ),
                      ],
                    ),
                  ],
                  ...() {
                    final isStudentActor = widget.auth.user?.isStudent == true;
                    final isLecturerActor =
                        widget.auth.user?.isLecturer == true;
                    final canActorPin =
                        isStudentActor ||
                        (isLecturerActor &&
                            (access.canChange || access.allows('update_task')));
                    final pinnedBySup =
                        data.weeklyFocusItem != null &&
                        textOf(
                          data.weeklyFocusItem!,
                          'pinnedByRole',
                          '',
                        ).toUpperCase().contains('SUPERVISOR');
                    final blockedStudentUnpin = isStudentActor && pinnedBySup;
                    if (!canActorPin ||
                        !isProjectActive ||
                        ['DONE', 'CANCELLED'].contains(task['status']) ||
                        resolvedProjectId <= 0) {
                      return const <Widget>[];
                    }
                    return [
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (!blockedStudentUnpin)
                            OutlinedButton.icon(
                              key: const Key('task-pin-weekly-focus-btn'),
                              onPressed:
                                  _saving ||
                                      _editing ||
                                      OfflineReadOnlyScope.isOfflineOf(context)
                                  ? null
                                  : () => _toggleWeeklyFocus(
                                      access,
                                      data.weeklyFocusItem,
                                    ),
                              icon: Icon(
                                data.weeklyFocusItem != null
                                    ? Icons.star_rounded
                                    : Icons.star_outline,
                                size: 18,
                              ),
                              label: Text(
                                data.weeklyFocusItem != null
                                    ? 'Bỏ ghim Trọng tâm tuần'
                                    : 'Ghim Trọng tâm tuần',
                              ),
                            ),
                          if (pinnedBySup)
                            const StatusBadge(
                              'GVHD đã ghim',
                              tone: StatusTone.warning,
                            ),
                        ],
                      ),
                    ];
                  }(),
                ],
              ),
            ),
            ...() {
              final flag = textOf(task, 'handoffFlag', '');
              final flaggedAt = parseUtcTimestamp(
                textOf(task, 'handoffFlaggedAt', ''),
              );
              final overdueHandoff =
                  (flag == 'WAITING_FOR_IT' || flag == 'WAITING_FOR_MKT') &&
                  flaggedAt != null &&
                  widget.auth.api
                          .serverNowUtc()
                          .difference(flaggedAt)
                          .inHours >=
                      48;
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
            if (_needsEvidencePrompt) ...[
              const SizedBox(height: 12),
              const AcademicNotice(
                tone: NoticeTone.problem,
                title: 'Cần đính kèm minh chứng',
                message: 'Công việc này yêu cầu ít nhất 1 tệp minh chứng đã tải lên trước khi chuyển trạng thái hoàn thành.',
              ),
            ],
            const SizedBox(height: 14),
            HorizontalChoices(
              children: [
                ChoiceChip(
                  key: const Key('task-tab-overview'),
                  label: Text(context.tr('Tổng quan')),
                  selected: _activeTab == 0,
                  onSelected: (_) => setState(() => _activeTab = 0),
                ),
                ChoiceChip(
                  key: const Key('task-tab-evidence'),
                  label: Text('Minh chứng (${evidence.length})'),
                  selected: _activeTab == 1,
                  onSelected: (_) => setState(() => _activeTab = 1),
                ),
                ChoiceChip(
                  key: const Key('task-tab-discussion'),
                  label: const Text('Thảo luận'),
                  selected: _activeTab == 2,
                  onSelected: (_) => setState(() => _activeTab = 2),
                ),
                ChoiceChip(
                  key: const Key('task-tab-history'),
                  label: Text('Lịch sử (${history.length})'),
                  selected: _activeTab == 3,
                  onSelected: (_) => setState(() => _activeTab = 3),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_activeTab == 0) ...[
              InfoMetaGrid(
                items: [
                  if ((task['milestoneId'] as num?) != null &&
                      (task['milestoneId'] as num).toInt() > 0)
                    InfoMetaItem(
                      label: 'Mốc tiến độ',
                      value: (data.milestoneTitle?.isNotEmpty == true)
                          ? data.milestoneTitle!
                          : 'Mốc đã gắn',
                      icon: Icons.flag_outlined,
                      tone: StatusTone.primary,
                    ),
                  InfoMetaItem(
                    label: 'Đợt làm việc',
                    value: (data.sprintName?.isNotEmpty == true)
                        ? data.sprintName!
                        : ((task['sprintId'] as num?) != null &&
                              (task['sprintId'] as num).toInt() > 0)
                        ? 'Đợt đang gắn'
                        : 'Kho chờ',
                    icon: Icons.directions_run_outlined,
                    tone: StatusTone.info,
                  ),
                  InfoMetaItem(
                    label: context.tr('Bắt đầu dự kiến'),
                    value: displayDate(task['startAt']),
                    icon: Icons.play_circle_outline,
                    tone: StatusTone.info,
                  ),
                  InfoMetaItem(
                    label: context.tr('Hạn hoàn thành'),
                    value: displayDate(task['dueAt']),
                    icon: Icons.event_outlined,
                    tone: StatusTone.primary,
                  ),
                  if (task['completedAt'] != null)
                    InfoMetaItem(
                      label: 'Hoàn thành lúc',
                      value: displayDate(task['completedAt']),
                      icon: Icons.task_alt_outlined,
                      tone: StatusTone.success,
                    ),
                  if (task['blockedSinceAt'] != null)
                    InfoMetaItem(
                      label: 'Bị chặn từ',
                      value: displayDate(task['blockedSinceAt']),
                      icon: Icons.block_outlined,
                      tone: StatusTone.danger,
                    ),
                  if (textOf(task, 'taskCategory', '').isNotEmpty)
                    InfoMetaItem(
                      label: 'Phân loại công việc',
                      value: taskCategoryLabel(task['taskCategory'] as String?),
                      icon: Icons.category_outlined,
                      tone: StatusTone.neutral,
                    ),
                  if (textOf(task, 'disciplineSubStatus', '').isNotEmpty)
                    InfoMetaItem(
                      label: context.tr('Trạng thái chuyên môn'),
                      value: disciplineSubStatusLabel(
                        task['disciplineSubStatus'] as String?,
                      ),
                      icon: Icons.code_outlined,
                      tone: StatusTone.info,
                    ),
                  if (task['storyPoints'] is int)
                    InfoMetaItem(
                      label: 'Điểm độ khó',
                      value: '${task['storyPoints']} điểm',
                      icon: Icons.speed_outlined,
                      tone: StatusTone.neutral,
                    ),
                  if (textOf(task, 'handoffFlag', '').isNotEmpty &&
                      task['handoffFlag'] != 'NONE')
                    InfoMetaItem(
                      label: 'Bàn giao liên ngành',
                      value: statusText(task['handoffFlag']),
                      icon: Icons.swap_horiz,
                      tone: StatusTone.warning,
                    ),
                  if (textOf(task, 'createdByFullName', '').isNotEmpty)
                    InfoMetaItem(
                      label: 'Người tạo',
                      value:
                          '${textOf(task, 'createdByFullName')} · ${displayDate(task['createdAt'])}',
                      icon: Icons.person_outline,
                      tone: StatusTone.neutral,
                    ),
                  if (task['gateRequirementId'] != null)
                    InfoMetaItem(
                      label: 'Yêu cầu Chặng gắn kết',
                      value: textOf(
                        task,
                        'gateRequirementTitle',
                        'Đính kèm yêu cầu Chặng',
                      ),
                      icon: Icons.flag_circle_outlined,
                      tone: StatusTone.primary,
                    ),
                  if (task['updatedAt'] != null)
                    InfoMetaItem(
                      label: 'Cập nhật gần nhất',
                      value: displayDate(task['updatedAt']),
                      icon: Icons.update_outlined,
                      tone: StatusTone.neutral,
                    ),
                ],
              ),
              if (data.parentTask != null ||
                  ((task['parentTaskId'] as num?)?.toInt() ?? 0) > 0) ...[
                const SizedBox(height: 12),
                () {
                  final pid = (task['parentTaskId'] as num?)?.toInt() ?? 0;
                  final pTitle = data.parentTask != null
                      ? textOf(data.parentTask!, 'title', 'Công việc #$pid')
                      : 'Công việc #$pid';
                  return RecordTile(
                    title: pTitle,
                    icon: Icons.subdirectory_arrow_right_outlined,
                    badge: 'Công việc cha',
                    badgeTone: StatusTone.info,
                    subtitle: data.parentTask != null
                        ? 'Trạng thái: ${statusText(data.parentTask!['status'])}'
                        : 'Chạm để mở công việc cha',
                    onTap: pid > 0
                        ? () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => TaskDetailScreen(
                                  auth: widget.auth,
                                  id: pid,
                                  onChanged: widget.onChanged,
                                ),
                              ),
                            );
                            if (mounted) await refresh();
                          }
                        : null,
                  );
                }(),
              ],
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
                    Text(
                      'Chưa phân công người phụ trách.',
                      style: TextStyle(color: context.pmsTextMuted),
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
                              color: context.pmsSurfaceMuted,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: context.pmsBorder),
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
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: context.pmsText,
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
              if (data.disciplines.isNotEmpty ||
                  (!offline &&
                      access.allows('update_task') &&
                      data.projectMajors.isNotEmpty)) ...[
                const SizedBox(height: 14),
                FormSectionCard(
                  title: 'Ngành chuyên môn của việc',
                  icon: Icons.school_outlined,
                  trailing:
                      !offline &&
                          access.allows('update_task') &&
                          data.projectMajors.isNotEmpty
                      ? TextButton.icon(
                          key: const Key('task-edit-disciplines-btn'),
                          onPressed: _saving
                              ? null
                              : () => _editDisciplines(
                                  data.disciplines,
                                  data.projectMajors,
                                ),
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: const Text('Sửa ngành'),
                        )
                      : null,
                  children: [
                    if (data.disciplines.isEmpty)
                      Text(
                        'Chưa gắn ngành chuyên môn.',
                        style: TextStyle(color: context.pmsTextMuted),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final d in data.disciplines)
                            Builder(
                              builder: (_) {
                                final mId =
                                    int.tryParse('${d['majorId'] ?? ''}') ?? 0;
                                final matchedMajor = mId > 0
                                    ? data.projectMajors.cast<Json?>().firstWhere(
                                        (pm) =>
                                            pm != null &&
                                            (int.tryParse(
                                                      '${pm['majorId'] ?? pm['id'] ?? ''}',
                                                    ) ??
                                                    0) ==
                                                mId,
                                        orElse: () => null,
                                      )
                                    : null;
                                final majorLabel = textOf(
                                  d,
                                  'majorCode',
                                  textOf(
                                    d,
                                    'majorName',
                                    matchedMajor != null
                                        ? textOf(
                                            matchedMajor,
                                            'majorCode',
                                            textOf(
                                              matchedMajor,
                                              'code',
                                              textOf(
                                                matchedMajor,
                                                'majorName',
                                                textOf(
                                                  matchedMajor,
                                                  'name',
                                                  'Chuyên ngành',
                                                ),
                                              ),
                                            ),
                                          )
                                        : 'Chuyên ngành',
                                  ),
                                );
                                final isPrimary =
                                    textOf(d, 'role', '').toUpperCase() ==
                                    'PRIMARY';
                                return StatusBadge(
                                  '$majorLabel · ${isPrimary ? 'Chính' : 'Hỗ trợ'}',
                                  tone: isPrimary
                                      ? StatusTone.primary
                                      : StatusTone.info,
                                );
                              },
                            ),
                        ],
                      ),
                  ],
                ),
              ],
              if (data.dependencyImpacts.isNotEmpty) ...[
                const SizedBox(height: 14),
                SectionHeader(
                  'Cảnh báo tác động phụ thuộc',
                  icon: Icons.warning_amber_rounded,
                  trailing: StatusBadge(
                    '${data.dependencyImpacts.length}',
                    tone: StatusTone.warning,
                  ),
                ),
                const SizedBox(height: 8),
                for (final imp in data.dependencyImpacts)
                  Builder(
                    builder: (_) {
                      final resolved =
                          imp['resolvedAt'] != null ||
                          textOf(imp, 'status', '').toUpperCase() == 'RESOLVED';
                      final impId = idOf(imp);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Surface(
                          accentColor: resolved
                              ? AppColors.confirm
                              : AppColors.warning,
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                textOf(
                                  imp,
                                  'reason',
                                  'Công việc tiền nhiệm vừa thay đổi — cần rà soát tác động.',
                                ),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (!resolved && !offline && impId > 0) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    OutlinedButton(
                                      key: ValueKey(
                                        'resolve-impact-valid-$impId',
                                      ),
                                      onPressed: _saving
                                          ? null
                                          : () => _resolveImpact(
                                              impId,
                                              'CONFIRMED_VALID',
                                            ),
                                      child: const Text('Xác nhận hợp lệ'),
                                    ),
                                    OutlinedButton(
                                      key: ValueKey(
                                        'resolve-impact-rework-$impId',
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppColors.danger,
                                      ),
                                      onPressed: _saving
                                          ? null
                                          : () => _resolveImpact(
                                              impId,
                                              'REWORK_REQUIRED',
                                            ),
                                      child: const Text('Cần làm lại'),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
              if (dependencies.isNotEmpty || canManageDeps) ...[
                const SizedBox(height: 18),
                SectionHeader(
                  'Công việc phụ thuộc',
                  icon: Icons.account_tree_outlined,
                  trailing: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      StatusBadge('${dependencies.length}'),
                      if (canManageDeps)
                        TextButton.icon(
                          key: const Key('task-add-dependency-btn'),
                          onPressed: _saving
                              ? null
                              : () => _addDependency(access),
                          icon: const Icon(Icons.add_link, size: 18),
                          label: const Text('Thêm'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (dependencies.isEmpty)
                  const EmptyStateCard(
                    icon: Icons.account_tree_outlined,
                    title: 'Chưa gắn công việc phụ thuộc.',
                  )
                else
                  for (final dependency in dependencies)
                    Builder(
                      builder: (context) {
                        final depId = dependency['dependsOnTaskId'] is int
                            ? dependency['dependsOnTaskId'] as int
                            : 0;
                        final resolved = depTasks[depId];
                        final resolvedTitle = resolved != null
                            ? textOf(resolved, 'title', '')
                            : textOf(dependency, 'dependsOnTaskTitle', '');
                        final resolvedCode = resolved != null
                            ? textOf(resolved, 'taskCode', '')
                            : textOf(dependency, 'dependsOnTaskCode', '');
                        final resolvedStatus = resolved != null
                            ? textOf(resolved, 'status', '')
                            : '';
                        final displayTitle = resolvedTitle.isNotEmpty
                            ? resolvedTitle
                            : (resolvedCode.isNotEmpty
                                  ? resolvedCode
                                  : 'Công việc #$depId');
                        final subtitleParts = <String>[
                          if (resolvedCode.isNotEmpty &&
                              resolvedTitle.isNotEmpty)
                            resolvedCode,
                          if (resolvedStatus.isNotEmpty)
                            'Trạng thái: ${statusText(resolvedStatus)}',
                        ];
                        final isSatisfied =
                            dependency['isSatisfied'] == true ||
                            resolvedStatus.toUpperCase() == 'DONE';
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: RecordTile(
                                title: displayTitle,
                                icon: Icons.link_outlined,
                                badge: humanizeDependencyType(
                                  textOf(dependency, 'dependencyType'),
                                ),
                                badgeTone: StatusTone.warning,
                                secondaryBadge: isSatisfied
                                    ? 'Đã đáp ứng'
                                    : 'Chưa đáp ứng',
                                secondaryBadgeTone: isSatisfied
                                    ? StatusTone.success
                                    : StatusTone.neutral,
                                subtitle: subtitleParts.isNotEmpty
                                    ? subtitleParts.join(' · ')
                                    : 'Chạm để mở chi tiết công việc tiền nhiệm.',
                                onTap: depId > 0 && !_saving
                                    ? () async {
                                        await Navigator.push(
                                          context,
                                          MaterialPageRoute<void>(
                                            builder: (_) => TaskDetailScreen(
                                              auth: widget.auth,
                                              id: depId,
                                              onChanged: widget.onChanged,
                                            ),
                                          ),
                                        );
                                        if (mounted) await refresh();
                                      }
                                    : null,
                              ),
                            ),
                            if (canManageDeps && depId > 0)
                              IconButton(
                                tooltip: 'Gỡ phụ thuộc',
                                onPressed: _saving
                                    ? null
                                    : () => _removeDependency(access, depId),
                                icon: const Icon(
                                  Icons.link_off_outlined,
                                  color: AppColors.danger,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
              ],
              const SizedBox(height: 18),
              ExcludeFocus(
                excluding: _saving,
                child: AbsorbPointer(
                  absorbing: _saving,
                  child: TaskExtrasSection(
                    auth: widget.auth,
                    task: task,
                    projectId: idOf(access.capability, 'projectId'),
                    canEdit: !offline && access.allows('update_task'),
                    showCriteriaAndLabels: true,
                    showComments: false,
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
              if (history.isNotEmpty) ...[
                const SizedBox(height: 18),
                SectionHeader(
                  'Cập nhật gần nhất',
                  icon: Icons.history_outlined,
                  trailing: TextButton(
                    onPressed: () => setState(() => _activeTab = 3),
                    child: Text('Lịch sử (${history.length})'),
                  ),
                ),
                const SizedBox(height: 8),
                Builder(
                  builder: (_) {
                    final latest = history.first;
                    final oldRaw = textOf(latest, 'oldStatus', '');
                    final label = oldRaw.isEmpty
                        ? 'Khởi tạo · ${statusText(latest['newStatus'])}'
                        : '${statusText(oldRaw)} → ${statusText(latest['newStatus'])}';
                    final reason = textOf(latest, 'reason', '');
                    return RecordTile(
                      title: label,
                      icon: Icons.history_outlined,
                      subtitle: [
                        '${textOf(latest, 'changedByFullName')} · ${displayDate(latest['changedAt'])}',
                        if (reason.isNotEmpty) 'Lý do: $reason',
                      ].join('\n'),
                    );
                  },
                ),
              ],
            ] else if (_activeTab == 1) ...[
              SectionHeader(
                'Minh chứng công việc',
                icon: Icons.attach_file_outlined,
                trailing: canUploadEvidence
                    ? FilledButton.icon(
                        key: const Key('task-upload-evidence-btn'),
                        onPressed: _uploadingEvidence || _saving
                            ? null
                            : () => _uploadEvidence(access),
                        icon: _uploadingEvidence
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.upload_file_outlined, size: 18),
                        label: Text(
                          _uploadingEvidence ? 'Đang tải…' : 'Tải minh chứng',
                        ),
                      )
                    : StatusBadge('${evidence.length} tệp'),
              ),
              const SizedBox(height: 10),
              if (evidence.isEmpty)
                EmptyStateCard(
                  icon: Icons.upload_file_outlined,
                  tone: StatusTone.info,
                  title: 'Chưa có tệp minh chứng cho công việc này.',
                  subtitle: 'Đính kèm tài liệu, ảnh chụp kết quả hoặc báo cáo thử nghiệm để dùng lại khi nộp báo cáo tiến độ tuần.',
                  action: canUploadEvidence
                      ? AcademicAction(
                          key: const Key('task-upload-evidence-empty-btn'),
                          label: 'Đính kèm minh chứng đầu tiên',
                          intent: ActionIntent.primary,
                          glyph: const Icon(
                            Icons.upload_file_outlined,
                            size: 18,
                          ),
                          loading: _uploadingEvidence,
                          onPressed: () => _uploadEvidence(access),
                        )
                      : null,
                )
              else
                for (final file in evidence)
                  Builder(
                    builder: (context) {
                      final fileId = idOf(file);
                      final fileName = textOf(file, 'fileName', 'Tệp #$fileId');
                      final contentType = file['contentType'] as String?;
                      final scanStatus = file['scanStatus'] as String?;
                      final sizeBytes =
                          (file['sizeBytes'] ?? file['fileSizeBytes']) as num?;
                      final uploader = textOf(file, 'uploadedByName', '');
                      final sub = [
                        if (uploader.isNotEmpty) uploader,
                        if (file['createdAt'] != null)
                          displayDate(file['createdAt']),
                      ].join(' · ');
                      return AcademicFileRow(
                        key: ValueKey('task-evidence-file-$fileId'),
                        fileName: fileName,
                        contentType: contentType,
                        sizeBytes: sizeBytes,
                        scanStatus: scanStatus,
                        subtitle: sub.isEmpty ? null : sub,
                        trailing: !offline && file['canDelete'] == true
                            ? IconButton(
                                tooltip: 'Xóa minh chứng',
                                onPressed: _uploadingEvidence
                                    ? null
                                    : () => _deleteEvidence(access, file),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: AppColors.danger,
                                  size: 20,
                                ),
                              )
                            : null,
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
                              )
                            : null,
                      );
                    },
                  ),
              if (data.evidenceTotalPages > 1) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton(
                      onPressed: _evidencePage > 1
                          ? () => setState(() {
                              _evidencePage--;
                              _revision++;
                            })
                          : null,
                      child: const Text('Trang trước'),
                    ),
                    Text(
                      'Trang $_evidencePage/${data.evidenceTotalPages}',
                      style: TextStyle(color: context.pmsTextMuted),
                    ),
                    OutlinedButton(
                      onPressed: _evidencePage < data.evidenceTotalPages
                          ? () => setState(() {
                              _evidencePage++;
                              _revision++;
                            })
                          : null,
                      child: const Text('Trang sau'),
                    ),
                  ],
                ),
              ],
            ] else if (_activeTab == 2) ...[
              ExcludeFocus(
                excluding: _saving,
                child: AbsorbPointer(
                  absorbing: _saving,
                  child: TaskExtrasSection(
                    auth: widget.auth,
                    task: task,
                    projectId: idOf(access.capability, 'projectId'),
                    canEdit: !offline && access.allows('update_task'),
                    showCriteriaAndLabels: false,
                    showComments: true,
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
            ] else ...[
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
                            final item = history[i];
                            final isLast = i == history.length - 1;
                            final reason = textOf(item, 'reason', '');
                            final oldRaw = textOf(item, 'oldStatus', '');
                            final transitionTitle = oldRaw.isEmpty
                                ? 'Khởi tạo · ${statusText(item['newStatus'])}'
                                : '${statusText(oldRaw)} → ${statusText(item['newStatus'])}';
                            return IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(
                                    width: 20,
                                    child: Column(
                                      children: [
                                        const SizedBox(height: 5),
                                        Container(
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(
                                            color: i == 0
                                                ? AppColors.primary
                                                : context.pmsBorderStrong,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        if (!isLast)
                                          Expanded(
                                            child: Container(
                                              width: 2,
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 3,
                                                  ),
                                              color: context.pmsBorder,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        bottom: isLast ? 2 : 16,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            transitionTitle,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: context.pmsNavy,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${textOf(item, 'changedByFullName')} · ${displayDate(item['changedAt'])}',
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              color: context.pmsTextMuted,
                                            ),
                                          ),
                                          if (reason.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              humanizeDisplayText(reason),
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                color: context.pmsTextSoft,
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
            ],
          ];
        },
      ),
    ),
  );
}

class _SprintManagementSheet extends StatefulWidget {
  const _SprintManagementSheet({
    required this.auth,
    required this.projectId,
    required this.initialSprints,
    required this.onMutated,
  });

  final AuthController auth;
  final int projectId;
  final List<Json> initialSprints;
  final Future<void> Function() onMutated;

  @override
  State<_SprintManagementSheet> createState() => _SprintManagementSheetState();
}

class _SprintManagementSheetState extends State<_SprintManagementSheet> {
  late List<Json> _sprints = List<Json>.of(widget.initialSprints);
  bool _saving = false;
  bool _canManage = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _resolveAuthority();
  }

  Future<void> _resolveAuthority() async {
    final ctx = await ProjectRoleContext.resolve(widget.auth, widget.projectId);
    if (!mounted) return;
    setState(() {
      _canManage =
          ctx.isTeamLeader ||
          ctx.isAssignedSupervisor ||
          ctx.isLeadDepartmentStaff ||
          ctx.isAdmin;
    });
  }

  Future<void> _reloadSprints() async {
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/sprints?page=1&pageSize=30',
      );
      if (!mounted) return;
      final list = raw is Map && raw['items'] is List
          ? recordsOf(raw['items'])
          : raw is List
          ? recordsOf(raw)
          : const <Json>[];
      setState(() => _sprints = list);
    } catch (_) {}
  }

  Future<void> _createSprint() async {
    final nameCtrl = TextEditingController();
    final goalCtrl = TextEditingController();
    DateTime start = DateTime.now();
    DateTime end = DateTime.now().add(const Duration(days: 14));
    final payload = await showDialog<Json>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, setDlg) => AlertDialog(
          scrollable: true,
          title: const Text('Tạo đợt làm việc mới'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('sprint-create-name'),
                controller: nameCtrl,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Tên đợt *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: goalCtrl,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Mục tiêu đợt (không bắt buộc)',
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Bắt đầu'),
                subtitle: Text('${start.day}/${start.month}/${start.year}'),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: start,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (d != null && dialog.mounted) setDlg(() => start = d);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Kết thúc'),
                subtitle: Text('${end.day}/${end.month}/${end.year}'),
                onTap: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: end.isAfter(start) ? end : start,
                    firstDate: start,
                    lastDate: DateTime(2100),
                  );
                  if (d != null && dialog.mounted) setDlg(() => end = d);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(context.tr('Hủy')),
            ),
            FilledButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                Navigator.pop<Json>(dialog, {
                  'name': nameCtrl.text.trim(),
                  if (goalCtrl.text.trim().isNotEmpty)
                    'goal': goalCtrl.text.trim(),
                  'startAt': start.toUtc().toIso8601String(),
                  'endAt': end.toUtc().toIso8601String(),
                });
              },
              child: const Text('Tạo đợt'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    goalCtrl.dispose();
    if (!mounted || payload == null) return;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/sprints',
        method: 'POST',
        body: payload,
      );
      await _reloadSprints();
      await widget.onMutated();
      if (mounted) setState(() => _notice = 'Đã tạo đợt làm việc mới.');
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _transitionSprint(Json sprint, String action) async {
    final sprintId = idOf(sprint);
    if (_saving || sprintId <= 0) return;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final token = textOf(sprint, 'concurrencyToken', '');
      final body = action == 'complete'
          ? <String, dynamic>{
              'concurrencyToken': token,
              'carryover': const <Json>[],
            }
          : <String, dynamic>{'concurrencyToken': token};
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/sprints/$sprintId/$action',
        method: 'POST',
        body: body,
      );
      await _reloadSprints();
      await widget.onMutated();
      if (mounted) {
        setState(
          () => _notice = action == 'start'
              ? 'Đã bắt đầu đợt làm việc.'
              : 'Đã hoàn tất đợt làm việc.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openBurndown(Json sprint) async {
    final sid = idOf(sprint);
    Json? data;
    String? err;
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/sprints/$sid/burndown',
      );
      if (raw is Map) data = objectOf(raw);
    } catch (e) {
      err = errorText(e);
    }
    if (!mounted) return;
    final points = data != null && data['points'] is List
        ? recordsOf(data['points'])
        : const <Json>[];
    final totalSp =
        (data?['totalStoryPoints'] as num?)?.toInt() ??
        (points.isNotEmpty
            ? (points.first['scopePoints'] as num?)?.toInt()
            : null);
    final remainingSp =
        (data?['remainingStoryPoints'] as num?)?.toInt() ??
        (points.isNotEmpty
            ? (points.last['remainingPoints'] as num?)?.toInt()
            : null);
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => KeyboardSafeSheet(
        title: 'Biểu đồ tiến độ · ${textOf(sprint, 'name')}',
        child: err != null
            ? Notice(err)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (totalSp != null && totalSp > 0) ...[
                    ProgressBarRow(
                      label:
                          'Đã hoàn thành ${(totalSp - (remainingSp ?? totalSp)).clamp(0, totalSp)}/$totalSp điểm',
                      valueLabel:
                          '${(((totalSp - (remainingSp ?? totalSp)) / totalSp) * 100).round().clamp(0, 100)}%',
                      progress: ((totalSp - (remainingSp ?? totalSp)) / totalSp)
                          .clamp(0.0, 1.0),
                      color: AppColors.primary,
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (points.isEmpty)
                    Text(
                      'Chưa có chuỗi ngày tiến độ cho đợt này.',
                      style: TextStyle(color: context.pmsTextMuted),
                    )
                  else
                    for (final pt in points.take(14))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                displayDate(pt['at'] ?? pt['date']),
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            StatusBadge(
                              'Còn ${pt['remainingPoints'] ?? pt['remainingTasks'] ?? 0} điểm',
                              tone: StatusTone.info,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              pt['scopePoints'] != null
                                  ? 'Phạm vi: ${pt['scopePoints']}'
                                  : 'Mục tiêu: ${pt['idealPoints'] ?? pt['idealRemaining'] ?? '—'}',
                              style: TextStyle(
                                fontSize: 12,
                                color: context.pmsTextMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => KeyboardSafeSheet(
    title: 'Quản lý Đợt làm việc',
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_notice != null) ...[
          FeedbackBanner(_notice!),
          const SizedBox(height: 10),
        ],
        if (_error != null) ...[
          FeedbackBanner(_error!, failed: true),
          const SizedBox(height: 10),
        ],
        if (_canManage) ...[
          FilledButton.icon(
            key: const Key('sprint-create-btn'),
            onPressed: _saving ? null : _createSprint,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Tạo đợt làm việc mới'),
          ),
          const SizedBox(height: 12),
        ],
        if (_sprints.isEmpty)
          Text(
            'Chưa có đợt làm việc nào trong đồ án.',
            style: TextStyle(color: context.pmsTextMuted),
          )
        else
          for (final s in _sprints)
            Builder(
              builder: (_) {
                final st = textOf(s, 'status', 'PLANNED').toUpperCase();
                final canStart =
                    _canManage &&
                    (st == 'PLANNED' || st == 'DRAFT') &&
                    s['canStart'] != false;
                final canComplete =
                    _canManage && st == 'ACTIVE' && s['canComplete'] != false;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Surface(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              textOf(s, 'name'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                              ),
                            ),
                            StatusBadge(
                              statusText(st),
                              tone: StatusBadge.toneForStatus(st),
                            ),
                          ],
                        ),
                        if (textOf(s, 'goal', '').isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            textOf(s, 'goal'),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: context.pmsTextSoft,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _openBurndown(s),
                              icon: const Icon(Icons.show_chart, size: 16),
                              label: const Text('Biểu đồ tiến độ'),
                            ),
                            if (canStart)
                              FilledButton(
                                onPressed: _saving
                                    ? null
                                    : () => _transitionSprint(s, 'start'),
                                child: const Text('Bắt đầu'),
                              ),
                            if (canComplete)
                              OutlinedButton(
                                onPressed: _saving
                                    ? null
                                    : () => _transitionSprint(s, 'complete'),
                                child: const Text('Hoàn tất'),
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
            if (_needsReopenReason && trimmed.isEmpty) {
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
        child: Text(context.tr('Hủy')),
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
