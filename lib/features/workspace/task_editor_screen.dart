import '../../ui/preferences.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../ai/ai_suite_screens.dart';
import '../auth/auth_controller.dart';
import '../dashboard/dashboard_model.dart';
import 'task_v4_sheets.dart';
import 'workspace_models.dart';

const _vnOffset = Duration(hours: 7);
DateTime vietnamTime(DateTime instant) => instant.toUtc().add(_vnOffset);
String vietnamDisplay(DateTime? instant) {
  if (instant == null) return 'Chọn ngày & giờ';
  final t = vietnamTime(instant);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} · ${two(t.hour)}:${two(t.minute)}';
}

List<Json> taskCreationMajors(Json project, Json requirements) {
  final scope = project['academicScope'];
  if (project['academicScopeProvenance'] != 'FROZEN_REGISTRATION_SNAPSHOT' ||
      scope is! Json ||
      !['SINGLE_MAJOR', 'INTERDISCIPLINARY'].contains(scope['projectMode'])) {
    throw const ApiException(
      'Chưa có phạm vi học thuật đã xác minh để tạo công việc.',
    );
  }
  final frozen = recordsOf(scope['requirements']);
  final current = recordsOf(requirements['requirements']);
  final ids = (current.isEmpty ? frozen : current)
      .map((row) => idOf(row, 'majorId'))
      .toList();
  final frozenIds = frozen.map((row) => idOf(row, 'majorId')).toSet();
  if (ids.isEmpty ||
      frozenIds.length != frozen.length ||
      ids.toSet().length != ids.length ||
      !ids.every(frozenIds.contains)) {
    throw const ApiException(
      'Phạm vi ngành chưa khớp hồ sơ đăng ký. Hãy tải lại dữ liệu đồ án.',
    );
  }
  final names = {
    for (final row in recordsOf(project['majors']))
      idOf(row, 'majorId'): textOf(row, 'majorName'),
  };
  return [
    for (final id in ids) {'id': id, 'name': names[id] ?? 'Ngành #$id'},
  ];
}

/// Content and assignment are separate saves because the backend gives each its
/// own capability and concurrency token. No multi-request partial save.
class TaskEditorScreen extends StatefulWidget {
  const TaskEditorScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.taskId,
    this.milestoneId,
    this.assignmentOnly = false,
    this.initialDraft,
  });
  final AuthController auth;
  final int projectId;
  final int? taskId;
  final int? milestoneId;
  final bool assignmentOnly;
  final Json? initialDraft;
  @override
  State<TaskEditorScreen> createState() => _TaskEditorScreenState();
}

class _TaskEditorScreenState extends State<TaskEditorScreen> {
  final _form = GlobalKey<FormState>();
  final _scroll = ScrollController();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _initialCriteria = TextEditingController();
  final _labels = TextEditingController();
  bool _pinWeeklyFocus = false;
  Json? _project;
  Json? _capability;
  Json? _task;
  List<Json> _milestones = [];
  List<Json> _sprints = [];
  List<Json> _members = [];
  List<Json> _majors = [];
  List<Json> _projectLabels = [];
  List<Json> _parentCandidates = [];
  final _assignees = <int>{};
  final _supporting = <int>{};
  int? _milestone;
  int? _sprintId;
  int? _storyPoints;
  int? _primary;
  int? _parentTaskId;
  bool _primaryMajorLocked = false;
  String? _taskCategory;
  String? _disciplineSubStatus;
  String _handoffFlag = 'NONE';
  String? _priority = 'MEDIUM';
  String _initialStatus = 'TODO';
  DateTime? _start;
  DateTime? _due;
  bool _loading = true;
  bool _saving = false;
  bool _breakingDown = false;
  bool _pickingDate = false;
  bool _initialized = false;
  bool _dirty = false;
  bool _needsReload = false;
  bool _uncertainCreate = false;
  int _loadVersion = 0;
  String? _error;
  String? _notice;
  bool get _creating => widget.taskId == null;
  String get _action => widget.assignmentOnly
      ? 'assign_task'
      : _creating
      ? 'create_task'
      : 'update_task';
  String get _capPath => _creating
      ? '/api/v1/projects/${widget.projectId}/execution-actions'
      : '/api/v1/tasks/${widget.taskId}/execution-actions';
  bool get _allowed =>
      _project?['status'] == 'ACTIVE' &&
      _capability != null &&
      executionAllowed(
        _capability!,
        type: _creating ? 'PROJECT' : 'TASK',
        id: widget.taskId ?? widget.projectId,
        projectId: widget.projectId,
        action: _action,
      ) &&
      (_creating || TaskAccess(_task!, _capability!).allows(_action));
  bool get _interdisciplinary =>
      _project?['academicScope'] is Json &&
      (_project!['academicScope'] as Json)['projectMode'] ==
          'INTERDISCIPLINARY';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _title.dispose();
    _description.dispose();
    _initialCriteria.dispose();
    _labels.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_saving) return;
    final loadVersion = ++_loadVersion;
    setState(() => _loading = true);
    try {
      final first = await Future.wait([
        widget.auth.getJson('/api/v1/projects/${widget.projectId}'),
        widget.auth.getJson(_capPath),
        _creating
            ? Future.value(<String, dynamic>{})
            : widget.auth.getJson('/api/v1/tasks/${widget.taskId}'),
      ]);
      final project = first[0];
      final capability = first[1];
      final task = first[2];
      if (idOf(project) != widget.projectId ||
          !executionAllowed(
            capability,
            type: _creating ? 'PROJECT' : 'TASK',
            id: widget.taskId ?? widget.projectId,
            projectId: widget.projectId,
            action: _action,
          ) ||
          project['status'] != 'ACTIVE') {
        throw const ApiException(
          'Bạn hiện không có quyền thực hiện thao tác công việc này.',
          statusCode: 403,
        );
      }
      if (!_creating && !TaskAccess(task, capability).allows(_action)) {
        throw const ApiException(
          'Công việc vừa thay đổi. Hãy tải lại trước khi chỉnh sửa.',
          statusCode: 409,
        );
      }
      final rest = await Future.wait([
        widget.assignmentOnly
            ? Future<Object?>.value([])
            : widget.auth.request(
                '/api/v1/milestones/project/${widget.projectId}',
              ),
        (_creating || widget.assignmentOnly)
            ? widget.auth.request('/api/v1/teams/${idOf(project, 'teamId')}')
            : Future<Object?>.value({'members': []}),
        _creating
            ? widget.auth.request(
                '/api/v1/projects/${widget.projectId}/major-requirements',
              )
            : Future<Object?>.value({}),
        _creating
            ? widget.auth
                  .request(
                    '/api/v1/projects/${widget.projectId}/sprints?page=1&pageSize=20',
                  )
                  .catchError((_) => null)
            : Future<Object?>.value(null),
        _creating
            ? widget.auth
                  .request('/api/v1/projects/${widget.projectId}/labels')
                  .catchError((_) => null)
            : Future<Object?>.value(null),
        _creating
            ? widget.auth
                  .request(
                    '/api/v1/tasks/project/${widget.projectId}?page=1&pageSize=30',
                  )
                  .catchError((_) => null)
            : Future<Object?>.value(null),
      ]);
      final milestones = recordsOf(rest[0]);
      for (final row in milestones) {
        if (row['projectId'] != widget.projectId) {
          throw const FormatException('Milestone project mismatch');
        }
      }
      final members = recordsOf(objectOf(rest[1])['members']);
      final majors = _creating
          ? taskCreationMajors(project, objectOf(rest[2]))
          : <Json>[];
      final rawSprints = rest[3];
      final sprints = rawSprints is Json && rawSprints['items'] is List
          ? recordsOf(rawSprints['items'])
          : rawSprints is List
          ? recordsOf(rawSprints)
          : const <Json>[];
      final projectLabels = rest[4] is List
          ? recordsOf(rest[4])
          : const <Json>[];
      final rawParents = rest[5];
      final parentCandidates = rawParents is Json && rawParents['items'] is List
          ? recordsOf(rawParents['items'])
          : const <Json>[];
      if (!mounted || loadVersion != _loadVersion) return;
      setState(() {
        _project = project;
        _capability = capability;
        _task = _creating ? null : task;
        _milestones = milestones;
        _sprints = sprints;
        _members = members;
        _majors = majors;
        _projectLabels = projectLabels;
        _parentCandidates = parentCandidates;
        _needsReload = false;
        _error = null;
        if (!_initialized) {
          _hydrate();
          _initialized = true;
        } else {
          _notice = 'Đã tải dữ liệu mới. Bản đang soạn được giữ lại; kiểm tra thông tin trước khi lưu.';
        }
        if (!widget.assignmentOnly &&
            _milestone != null &&
            !_milestones.any((row) => row['id'] == _milestone)) {
          _milestone = null;
          _notice = 'Mốc đồ án đã chọn không còn tồn tại. Vui lòng chọn lại mốc trước khi lưu.';
        }
        if (_creating || widget.assignmentOnly) {
          final memberIds = _members.map((row) => idOf(row, 'userId')).toSet();
          if (!_assignees.every(memberIds.contains)) {
            _notice = 'Một số người không còn trong nhóm và đã được bỏ khỏi lựa chọn. Kiểm tra phân công trước khi lưu.';
          }
          _assignees.retainWhere(memberIds.contains);
        }
        if (_creating) {
          if (!_sprints.any((r) => r['id'] == _sprintId)) _sprintId = null;
          if (!_parentCandidates.any((r) => r['id'] == _parentTaskId)) {
            _parentTaskId = null;
          }
          final majorIds = _majors.map((row) => idOf(row)).toSet();
          if ((_primary != null && !majorIds.contains(_primary)) ||
              !_supporting.every(majorIds.contains)) {
            _notice = 'Phạm vi ngành vừa thay đổi. Các ngành không còn hợp lệ đã được bỏ; kiểm tra lại trước khi lưu.';
            if (!majorIds.contains(_primary)) _primary = null;
            _supporting.retainWhere(majorIds.contains);
          }
        }
      });
    } catch (error) {
      if (mounted && loadVersion == _loadVersion) {
        setState(() {
          _error = errorText(error);
          _needsReload = true;
          if (error is ApiException &&
              [401, 403, 404].contains(error.statusCode)) {
            _capability = null;
          }
        });
      }
    } finally {
      if (mounted && loadVersion == _loadVersion) {
        setState(() => _loading = false);
      }
    }
  }

  Json? _unique(List<Json> rows, String key, String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final matches = rows
        .where(
          (row) =>
              textOf(row, key, '').trim().toLowerCase() ==
              value.trim().toLowerCase(),
        )
        .toList();
    return matches.length == 1 ? matches.single : null;
  }

  void _hydrate() {
    const validPriorities = {'LOW', 'MEDIUM', 'HIGH', 'CRITICAL'};
    if (!_creating) {
      final task = _task!;
      _title.text = textOf(task, 'title', '');
      _description.text = textOf(task, 'description', '');
      final rawPriority = task['priority'] is String
          ? (task['priority'] as String).trim().toUpperCase()
          : null;
      _priority = validPriorities.contains(rawPriority) ? rawPriority : null;
      final rawMilestone = task['milestoneId'];
      _milestone = rawMilestone is int && rawMilestone > 0
          ? rawMilestone
          : (widget.assignmentOnly ? null : idOf(task, 'milestoneId'));
      _start = parseUtcTimestamp(textOf(task, 'startAt', ''));
      _due = parseUtcTimestamp(textOf(task, 'dueAt', ''));
      _assignees.addAll(
        (task['assignees'] is List
                ? recordsOf(task['assignees'])
                : const <Json>[])
            .map((row) => idOf(row, 'userId')),
      );
      return;
    }
    _milestone = _milestones.any((row) => row['id'] == widget.milestoneId)
        ? widget.milestoneId
        : (_milestones.length == 1 ? idOf(_milestones.single) : null);

    // Fix B.9: Lock primary major on Create for non-leader STUDENT_MEMBER in interdisciplinary projects
    // when their own majorId is known and present in the project's majors.
    final me = widget.auth.user;
    if (_creating &&
        _interdisciplinary &&
        me != null &&
        me.isStudent &&
        !me.isLecturer) {
      Json? myMemberRow;
      for (final m in _members) {
        if ((m['userId'] as num?)?.toInt() == me.id) {
          myMemberRow = m;
          break;
        }
      }
      final isLeader = myMemberRow?['isLeader'] == true;
      final myMajorId =
          (myMemberRow?['majorId'] as num?)?.toInt() ?? me.majorId;
      if (myMemberRow != null &&
          !isLeader &&
          myMajorId != null &&
          _majors.any((row) => idOf(row) == myMajorId)) {
        _primary = myMajorId;
        _primaryMajorLocked = true;
      }
    }

    if (_majors.length == 1 && !_interdisciplinary) {
      _primary = idOf(_majors.single);
    }
    final draft = widget.initialDraft;
    if (draft == null) return;
    _title.text = textOf(draft, 'title', '');
    _description.text = textOf(draft, 'description', '');
    final input = draft['task'] is Json
        ? draft['task'] as Json
        : <String, dynamic>{};
    final milestone = _unique(
      _milestones,
      'title',
      input['milestoneTitle'] as String?,
    );
    if (milestone != null) _milestone = idOf(milestone);
    if (!_primaryMajorLocked) {
      final primary = _unique(
        _majors,
        'name',
        input['primaryMajorName'] as String?,
      );
      if (primary != null) _primary = idOf(primary);
    }
    for (final name
        in (input['assigneeNames'] as List? ?? []).whereType<String>()) {
      final person = _unique(_members, 'fullName', name);
      if (person != null) _assignees.add(idOf(person, 'userId'));
    }
    if (['LOW', 'MEDIUM', 'HIGH', 'CRITICAL'].contains(input['priority'])) {
      _priority = input['priority'] as String;
    }
    if (input['storyPoints'] is num) {
      _storyPoints = (input['storyPoints'] as num).toInt();
    }
    final rawCat = (input['taskCategory'] as String?)?.trim();
    if (rawCat != null && v4TaskCategories.contains(rawCat)) {
      _taskCategory = rawCat;
    }
    if (input['labels'] is List) {
      final lbls = (input['labels'] as List)
          .whereType<String>()
          .map((s) => s.trim().toLowerCase())
          .where((s) => s.isNotEmpty)
          .toList();
      if (lbls.isNotEmpty) _labels.text = lbls.join(', ');
    }
    if (input['initialCriteria'] is List) {
      final crits = (input['initialCriteria'] as List)
          .whereType<String>()
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      if (crits.isNotEmpty) _initialCriteria.text = crits.join('\n');
    }
    _due = parseUtcTimestamp(textOf(input, 'dueAt', ''));
    _notice = 'Đã điền gợi ý AI. Kiểm tra tên, mốc, ngành và người phụ trách; các tên không khớp duy nhất cần chọn lại.';
    _dirty = true;
  }

  Future<void> _pickDate(bool start) async {
    if (_pickingDate || _saving) return;
    _pickingDate = true;
    try {
      final existing = vietnamTime((start ? _start : _due) ?? DateTime.now());
      final date = await showDatePicker(
        context: context,
        initialDate: existing,
        firstDate: DateTime(1970),
        lastDate: DateTime(2100),
      );
      if (date == null || !mounted) return;
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(existing),
      );
      if (time == null || !mounted) return;
      setState(() {
        final value = DateTime.utc(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        ).subtract(_vnOffset);
        if (start) {
          _start = value;
        } else {
          _due = value;
        }
        _dirty = true;
      });
    } finally {
      _pickingDate = false;
    }
  }

  Future<void> _save() async {
    if (_loading || _saving || _needsReload || _uncertainCreate || !_allowed) {
      return;
    }
    FocusScope.of(context).unfocus();
    final invalid = _form.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && invalid.first.mounted) {
          Scrollable.ensureVisible(invalid.first.context, alignment: 0.1);
        }
      });
      return;
    }
    if (!widget.assignmentOnly &&
        _start != null &&
        _due != null &&
        _due!.isBefore(_start!)) {
      setState(
        () => _error = context.tr(
          'Hạn hoàn thành phải từ thời gian bắt đầu trở đi.',
        ),
      );
      _revealError();
      return;
    }
    if (_creating &&
        (_interdisciplinary || _supporting.isNotEmpty) &&
        _primary == null) {
      setState(() => _error = 'Chọn ngành chính cho công việc liên ngành.');
      _revealError();
      return;
    }
    if (_creating) {
      final crits = _parsedCriteria();
      if (crits.length > 30) {
        setState(
          () => _error = context.tr('Tối đa 30 tiêu chí hoàn thành ban đầu.'),
        );
        _revealError();
        return;
      }
      if (crits.any((c) => c.length > 500)) {
        setState(() => _error = 'Mỗi tiêu chí hoàn thành tối đa 500 ký tự.');
        _revealError();
        return;
      }
    }
    if (!widget.assignmentOnly &&
        !_milestones.any((m) => m['id'] == _milestone)) {
      setState(() => _error = 'Chọn mốc thuộc đồ án hiện tại.');
      _revealError();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    var posted = false;
    try {
      final latest = await widget.auth.getJson(_capPath);
      if (!executionAllowed(
        latest,
        type: _creating ? 'PROJECT' : 'TASK',
        id: widget.taskId ?? widget.projectId,
        projectId: widget.projectId,
        action: _action,
      )) {
        throw const ApiException(
          'Quyền thao tác đã thay đổi. Hãy tải lại dữ liệu.',
          statusCode: 403,
        );
      }
      if (!_creating && !TaskAccess(_task!, latest).allows(_action)) {
        throw const ApiException(
          'Công việc vừa được cập nhật ở nơi khác. Tải dữ liệu mới để đối chiếu.',
          statusCode: 409,
        );
      }
      if (!mounted) return;
      final Object body = widget.assignmentOnly
          ? _assignees.toList()
          : {
              'milestoneId': _milestone,
              'parentTaskId': _creating
                  ? _parentTaskId
                  : _task?['parentTaskId'],
              'title': _title.text.trim(),
              'description': _description.text.trim().isEmpty
                  ? null
                  : _description.text.trim(),
              'priority': _priority,
              'startAt': _start?.toUtc().toIso8601String(),
              'dueAt': _due?.toUtc().toIso8601String(),
              if (_creating) 'assigneeUserIds': _assignees.toList(),
              if (_creating)
                'disciplines': [
                  if (_primary != null)
                    {'majorId': _primary, 'role': 'PRIMARY'},
                  for (final id in _supporting)
                    if (id != _primary) {'majorId': id, 'role': 'SUPPORTING'},
                ],
              if (_creating && _initialStatus != 'TODO')
                'initialStatus': _initialStatus,
              if (_creating && _sprintId != null) 'sprintId': _sprintId,
              if (_creating && _storyPoints != null)
                'storyPoints': _storyPoints,
              if (_creating && _taskCategory != null)
                'taskCategory': _taskCategory,
              if (_creating && _disciplineSubStatus != null)
                'disciplineSubStatus': _disciplineSubStatus,
              if (_creating && _handoffFlag != 'NONE')
                'handoffFlag': _handoffFlag,
              if (_creating && _parsedCriteria().isNotEmpty)
                'initialCriteria': _parsedCriteria(),
              if (_creating && _parsedLabels().isNotEmpty)
                'labels': _parsedLabels(),
              if (!_creating)
                'concurrencyToken': TaskAccess(_task!, latest).token,
            };
      final path = _creating
          ? '/api/v1/tasks'
          : widget.assignmentOnly
          ? '/api/v1/tasks/${widget.taskId}/assignees?${Uri(queryParameters: {'concurrencyToken': TaskAccess(_task!, latest).token}).query}'
          : '/api/v1/tasks/${widget.taskId}';
      posted = true;
      final result = objectOf(
        await widget.auth.request(
          path,
          method: _creating || widget.assignmentOnly ? 'POST' : 'PUT',
          body: body,
        ),
      );
      if (idOf(result) <= 0 || (!_creating && idOf(result) != widget.taskId)) {
        throw const ApiException(
          'Chưa xác nhận được kết quả lưu. Quay lại danh sách để kiểm tra.',
        );
      }
      String? pinWarning;
      if (_creating && _pinWeeklyFocus) {
        try {
          await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/weekly-focus',
            method: 'POST',
            body: {'taskId': idOf(result)},
          );
        } catch (pinErr) {
          // Task creation succeeded; surface non-fatal warning if weekly focus quota failed.
          pinWarning = errorText(pinErr);
        }
      }
      if (mounted) {
        WorkspaceSyncBus.instance.emit(const {
          SyncTopic.tasks,
          SyncTopic.dashboard,
          SyncTopic.project,
        }, projectId: widget.projectId);
        if (pinWarning != null) {
          showAppFeedbackSnackBar(
            context,
            'Đã tạo công việc, nhưng chưa ghim Trọng tâm tuần: $pinWarning',
            tone: NoticeTone.waiting,
          );
        }
        setState(() {
          _dirty = false;
          _saving = false;
        });
        Navigator.pop(context, result);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = errorText(error);
          if (error is ApiException &&
              [401, 403, 404, 409].contains(error.statusCode)) {
            _needsReload = true;
          }
          if (error is ApiException &&
              [401, 403, 404].contains(error.statusCode)) {
            _capability = null;
          }
          if (_creating &&
              posted &&
              (error is! ApiException ||
                  error.statusCode == 0 ||
                  error.statusCode >= 500)) {
            _uncertainCreate = true;
            _error = 'Chưa xác nhận được kết quả tạo. Quay lại danh sách và kiểm tra trước khi tạo lại để tránh trùng công việc.';
          }
        });
        _revealError();
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _runAiBreakdown() async {
    if (_breakingDown || _saving || _loading) return;
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Nhập tên công việc trước khi dùng AI chia nhỏ.');
      _revealError();
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _breakingDown = true;
      _error = null;
    });
    try {
      final result = await showTaskBreakdownAiSheet(
        context,
        auth: widget.auth,
        projectId: widget.projectId,
        taskId: widget.taskId,
        title: title,
        description: _description.text.trim(),
        milestoneId: _milestone,
      );
      if (!mounted || result == null) return;
      final criteria = result['criteria'] is List
          ? recordsOf(result['criteria'])
                .map((c) => textOf(c, 'title', ''))
                .where((t) => t.isNotEmpty)
                .toList()
          : const <String>[];
      final prio = textOf(result, 'suggestedPriority', '').toUpperCase();
      setState(() {
        if (const {'LOW', 'MEDIUM', 'HIGH', 'CRITICAL'}.contains(prio)) {
          _priority = prio;
        }
        if (_creating && criteria.isNotEmpty) {
          final existing = _parsedCriteria();
          final merged = <String>[
            ...existing,
            for (final line in criteria)
              if (!existing.contains(line)) line,
          ];
          _initialCriteria.text = merged.join('\n');
        } else if (!_creating &&
            textOf(result, 'implementationSummary', '').isNotEmpty &&
            _description.text.trim().isEmpty) {
          _description.text = result['implementationSummary'] as String;
        }
        _dirty = true;
        _notice = criteria.isNotEmpty && _creating
            ? 'Đã thêm ${criteria.length} tiêu chí hoàn thành từ AI.'
            : 'Đã áp dụng gợi ý chia nhỏ từ AI.';
      });
    } finally {
      if (mounted) setState(() => _breakingDown = false);
    }
  }

  List<String> _parsedCriteria() => _initialCriteria.text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  static final RegExp _labelSlugPattern = RegExp(r'^[a-z0-9][a-z0-9-]{0,31}$');

  List<String> _parsedLabels() => _labels.text
      .split(',')
      .map((s) => s.trim().toLowerCase())
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();

  void _revealError() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _discard(bool didPop) async {
    if (didPop || _saving) return;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Bỏ bản đang soạn?'),
        content: const Text('Nội dung chưa lưu sẽ bị bỏ.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Tiếp tục soạn'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Bỏ bản soạn'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      setState(() => _dirty = false);
      Navigator.pop(context);
    }
  }

  Widget _section(String title, String? description, List<Widget> children) {
    final icon = switch (title) {
      'Chi tiết' => Icons.tune,
      'Nội dung' => Icons.edit_note_outlined,
      'Thời gian' => Icons.event_note_outlined,
      'Phạm vi ngành' => Icons.category_outlined,
      _ => Icons.people_outline,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: FormSectionCard(
        title: context.tr(title),
        subtitle: description,
        icon: icon,
        children: children,
      ),
    );
  }

  Widget _saveAction() {
    if (_uncertainCreate) {
      return FilledButton(
        onPressed: _saving
            ? null
            : () {
                setState(() => _dirty = false);
                Navigator.pop(context);
              },
        child: const Text('Quay về danh sách để kiểm tra'),
      );
    }
    if (_needsReload) {
      return FilledButton(
        onPressed: _loading || _saving ? null : _load,
        child: const Text('Tải dữ liệu mới'),
      );
    }
    return FilledButton(
      onPressed: _loading || _saving || !_allowed ? null : _save,
      child: Text(
        _saving
            ? context.tr('Đang lưu…')
            : widget.assignmentOnly
            ? context.tr('Lưu phân công')
            : _creating
            ? context.tr('Tạo công việc')
            : context.tr('Lưu nội dung'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving && !_dirty,
    onPopInvokedWithResult: (didPop, _) => _discard(didPop),
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          widget.assignmentOnly
              ? context.tr('Phân công')
              : _creating
              ? context.tr('Tạo công việc')
              : context.tr('Sửa công việc'),
        ),
        automaticallyImplyLeading: !_saving,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_loading || _saving)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Đang xử lý công việc',
                  ),
                Expanded(
                  child: Form(
                    key: _form,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: Notice(
                                _error!,
                                retry:
                                    _saving ||
                                        _loading ||
                                        _uncertainCreate ||
                                        _initialized
                                    ? null
                                    : _load,
                              ),
                            ),
                          if (_notice != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: FeedbackBanner(
                                _notice!,
                                tone: StatusTone.info,
                              ),
                            ),
                          if (!_initialized && _loading)
                            const SkeletonList(itemCount: 3),
                          if (_initialized && _capability != null) ...[
                            Text(
                              textOf(_project!, 'title'),
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 16),
                            if (!_creating && _needsReload)
                              const Padding(
                                padding: EdgeInsets.only(bottom: 16),
                                child: Text(
                                  'Tải dữ liệu mới trước khi lưu tiếp. Bản đang soạn được giữ lại.',
                                ),
                              ),
                            if (!_creating && _notice != null)
                              ContentSection(
                                'Bản hiện có trên hệ thống',
                                '${textOf(_task!, 'title')}\nCập nhật: ${displayDate(_task!['updatedAt'])}',
                              ),
                            AbsorbPointer(
                              absorbing: _saving || _loading || !_allowed,
                              child: ExcludeFocus(
                                excluding: _saving || _loading || !_allowed,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (!widget.assignmentOnly) ...[
                                      _section('Nội dung', null, [
                                        TextFormField(
                                          controller: _title,
                                          maxLength: 255,
                                          textCapitalization:
                                              TextCapitalization.sentences,
                                          textInputAction: TextInputAction.next,
                                          onChanged: (_) =>
                                              setState(() => _dirty = true),
                                          decoration: InputDecoration(
                                            labelText: context.tr(
                                              'Tên công việc',
                                            ),
                                          ),
                                          validator: (v) =>
                                              v == null || v.trim().isEmpty
                                              ? context.tr(
                                                  'Nhập tên công việc.',
                                                )
                                              : v.trim().length > 255
                                              ? 'Tên tối đa 255 ký tự.'
                                              : null,
                                        ),
                                        const SizedBox(height: 16),
                                        DropdownButtonFormField<int>(
                                          key: ValueKey(
                                            'milestone/$_milestone',
                                          ),
                                          initialValue:
                                              _milestones.any(
                                                (m) => m['id'] == _milestone,
                                              )
                                              ? _milestone
                                              : null,
                                          isExpanded: true,
                                          itemHeight: null,
                                          decoration: InputDecoration(
                                            labelText: context.tr('Mốc đồ án'),
                                          ),
                                          items: [
                                            for (final row in _milestones)
                                              DropdownMenuItem(
                                                value: idOf(row),
                                                child: Text(
                                                  textOf(row, 'title'),
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                          ],
                                          onChanged: (v) => setState(() {
                                            _milestone = v;
                                            _dirty = true;
                                          }),
                                          validator: (v) => v == null
                                              ? context.tr('Chọn mốc đồ án.')
                                              : null,
                                        ),
                                      ]),
                                    ],
                                    if (_creating)
                                      _section(
                                        'Phạm vi ngành',
                                        context.tr(
                                          'Chọn ngành trong phạm vi đăng ký của đồ án.',
                                        ),
                                        [
                                          DropdownButtonFormField<int>(
                                            key: ValueKey('major/$_primary'),
                                            initialValue: _primary,
                                            isExpanded: true,
                                            itemHeight: null,
                                            decoration: InputDecoration(
                                              labelText: _interdisciplinary
                                                  ? context.tr(
                                                      'Ngành chính (bắt buộc)',
                                                    )
                                                  : context.tr('Ngành chính'),
                                              helperText: _primaryMajorLocked
                                                  ? 'Khóa theo ngành của bạn (chỉ Trưởng nhóm / GVHD được tạo việc cho ngành khác).'
                                                  : null,
                                            ),
                                            items: [
                                              DropdownMenuItem(
                                                value: null,
                                                child: Text(
                                                  context.tr('Chưa phân loại'),
                                                ),
                                              ),
                                              for (final row in _majors)
                                                DropdownMenuItem(
                                                  value: idOf(row),
                                                  child: Text(
                                                    textOf(row, 'name'),
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                            ],
                                            onChanged: _primaryMajorLocked
                                                ? null
                                                : (v) => setState(() {
                                                    _primary = v;
                                                    _supporting.remove(v);
                                                    _dirty = true;
                                                  }),
                                            validator: (v) =>
                                                (_interdisciplinary ||
                                                        _supporting
                                                            .isNotEmpty) &&
                                                    v == null
                                                ? context.tr(
                                                    'Chọn một ngành chính.',
                                                  )
                                                : null,
                                          ),
                                          const SizedBox(height: 20),
                                          ContentSection(
                                            context.tr('Ngành hỗ trợ'),
                                            null,
                                          ),
                                          for (final row in _majors)
                                            if (idOf(row) != _primary)
                                              CheckboxListTile(
                                                contentPadding: EdgeInsets.zero,
                                                controlAffinity:
                                                    ListTileControlAffinity
                                                        .leading,
                                                title: Text(
                                                  textOf(row, 'name'),
                                                ),
                                                value: _supporting.contains(
                                                  idOf(row),
                                                ),
                                                onChanged: (v) => setState(() {
                                                  if (v == true) {
                                                    _supporting.add(idOf(row));
                                                  } else {
                                                    _supporting.remove(
                                                      idOf(row),
                                                    );
                                                  }
                                                  _dirty = true;
                                                }),
                                              ),
                                        ],
                                      ),
                                    if (_creating || widget.assignmentOnly)
                                      _section(
                                        'Người phụ trách',
                                        context.tr(
                                          'Có thể chọn nhiều người hoặc để trống.',
                                        ),
                                        [
                                          if (widget.assignmentOnly)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 12,
                                              ),
                                              child: Text(
                                                textOf(_task!, 'title'),
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .titleMedium,
                                              ),
                                            ),
                                          if (_members.isEmpty)
                                            const Text(
                                              'Chưa có thành viên để phân công.',
                                            ),
                                          for (final row in _members)
                                            CheckboxListTile(
                                              contentPadding: EdgeInsets.zero,
                                              controlAffinity:
                                                  ListTileControlAffinity
                                                      .leading,
                                              title: Text(
                                                textOf(row, 'fullName'),
                                              ),
                                              subtitle:
                                                  textOf(
                                                    row,
                                                    'majorName',
                                                    '',
                                                  ).isNotEmpty
                                                  ? Text(
                                                      textOf(row, 'majorName'),
                                                    )
                                                  : null,
                                              value: _assignees.contains(
                                                idOf(row, 'userId'),
                                              ),
                                              onChanged: (v) => setState(() {
                                                if (v == true) {
                                                  _assignees.add(
                                                    idOf(row, 'userId'),
                                                  );
                                                } else {
                                                  _assignees.remove(
                                                    idOf(row, 'userId'),
                                                  );
                                                }
                                                _dirty = true;
                                              }),
                                            ),
                                        ],
                                      ),
                                    if (!widget.assignmentOnly) ...[
                                      _section(
                                        'Thời gian',
                                        context.tr('Giờ Việt Nam (UTC+7)'),
                                        [
                                          const SizedBox(height: 12),
                                          if (_milestone != null)
                                            ...() {
                                              final m = _milestones
                                                  .cast<Json?>()
                                                  .firstWhere(
                                                    (row) =>
                                                        row != null &&
                                                        row['id'] == _milestone,
                                                    orElse: () => null,
                                                  );
                                              if (m == null ||
                                                  (m['startDate'] == null &&
                                                      m['dueDate'] == null)) {
                                                return const <Widget>[];
                                              }
                                              return [
                                                Text(
                                                  'Khung thời gian mốc: ${displayDate(m['startDate'])} → ${displayDate(m['dueDate'])}',
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    color: context.pmsTextMuted,
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                              ];
                                            }(),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: [
                                              for (final preset in [
                                                (context.tr('Hôm nay'), 0),
                                                (context.tr('+3 ngày'), 3),
                                                (context.tr('+7 ngày'), 7),
                                              ])
                                                ActionChip(
                                                  label: Text(
                                                    '${context.tr('Hạn')}: ${preset.$1}',
                                                  ),
                                                  onPressed: () {
                                                    final base =
                                                        vietnamTime(
                                                          DateTime.now(),
                                                        ).add(
                                                          Duration(
                                                            days: preset.$2,
                                                          ),
                                                        );
                                                    setState(() {
                                                      _due = DateTime.utc(
                                                        base.year,
                                                        base.month,
                                                        base.day,
                                                        23,
                                                        59,
                                                      ).subtract(_vnOffset);
                                                      _dirty = true;
                                                    });
                                                  },
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          for (final start in [true, false])
                                            ListTile(
                                              contentPadding: EdgeInsets.zero,
                                              leading: const Icon(
                                                Icons.calendar_today_outlined,
                                              ),
                                              title: Text(
                                                start
                                                    ? context.tr(
                                                        'Bắt đầu dự kiến',
                                                      )
                                                    : context.tr(
                                                        'Hạn hoàn thành',
                                                      ),
                                              ),
                                              subtitle: Text(
                                                context.tr(
                                                  vietnamDisplay(
                                                    start ? _start : _due,
                                                  ),
                                                ),
                                              ),
                                              onTap: () => _pickDate(start),
                                              trailing:
                                                  (start ? _start : _due) ==
                                                      null
                                                  ? const Icon(
                                                      Icons.chevron_right,
                                                    )
                                                  : IconButton(
                                                      tooltip: start
                                                          ? context.tr(
                                                              'Bỏ thời gian bắt đầu',
                                                            )
                                                          : context.tr(
                                                              'Bỏ hạn hoàn thành',
                                                            ),
                                                      onPressed: () =>
                                                          setState(() {
                                                            if (start) {
                                                              _start = null;
                                                            } else {
                                                              _due = null;
                                                            }
                                                            _dirty = true;
                                                          }),
                                                      icon: const Icon(
                                                        Icons.clear,
                                                      ),
                                                    ),
                                            ),
                                        ],
                                      ),
                                      _section('Chi tiết', null, [
                                        DropdownButtonFormField<String>(
                                          initialValue: _priority,
                                          isExpanded: true,
                                          itemHeight: null,
                                          decoration: InputDecoration(
                                            labelText: context.tr('Ưu tiên'),
                                          ),
                                          items: [
                                            DropdownMenuItem(
                                              value: null,
                                              child: Text(
                                                context.tr('Chưa chọn'),
                                              ),
                                            ),
                                            for (final v in [
                                              'LOW',
                                              'MEDIUM',
                                              'HIGH',
                                              'CRITICAL',
                                            ])
                                              DropdownMenuItem(
                                                value: v,
                                                child: Text(
                                                  context.tr(statusText(v)),
                                                ),
                                              ),
                                          ],
                                          onChanged: (v) => setState(() {
                                            _priority = v;
                                            _dirty = true;
                                          }),
                                        ),
                                        const SizedBox(height: 16),
                                        TextFormField(
                                          controller: _description,
                                          minLines: 3,
                                          maxLines: 8,
                                          maxLength: 10000,
                                          textCapitalization:
                                              TextCapitalization.sentences,
                                          onChanged: (_) =>
                                              setState(() => _dirty = true),
                                          decoration: InputDecoration(
                                            labelText: context.tr(
                                              'Mô tả (không bắt buộc)',
                                            ),
                                            alignLabelWithHint: true,
                                          ),
                                          validator: (v) =>
                                              (v?.length ?? 0) > 10000
                                              ? 'Mô tả tối đa 10000 ký tự.'
                                              : null,
                                        ),
                                        const SizedBox(height: 12),
                                        Align(
                                          alignment: Alignment.centerLeft,
                                          child: OutlinedButton.icon(
                                            key: const Key(
                                              'task-ai-breakdown-btn',
                                            ),
                                            onPressed: _saving || _breakingDown
                                                ? null
                                                : _runAiBreakdown,
                                            icon: _breakingDown
                                                ? const SizedBox.square(
                                                    dimension: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                        ),
                                                  )
                                                : const Icon(
                                                    Icons.auto_awesome_outlined,
                                                    size: 18,
                                                  ),
                                            label: Text(
                                              _breakingDown
                                                  ? 'AI đang chia nhỏ…'
                                                  : context.tr(
                                                      'AI chia nhỏ tiêu chí',
                                                    ),
                                            ),
                                          ),
                                        ),
                                        if (_creating) ...[
                                          const SizedBox(height: 12),
                                          Surface(
                                            padding: EdgeInsets.zero,
                                            color: context.pmsSurfaceMuted,
                                            child: ExpansionTile(
                                              key: const ValueKey(
                                                'task-editor-advanced',
                                              ),
                                              tilePadding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 14,
                                                  ),
                                              childrenPadding:
                                                  const EdgeInsets.fromLTRB(
                                                    14,
                                                    0,
                                                    14,
                                                    14,
                                                  ),
                                              title: Text(
                                                context.tr('Tùy chọn nâng cao'),
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color: context.pmsText,
                                                ),
                                              ),
                                              subtitle: Text(
                                                context.tr(
                                                  'Điểm khối lượng, phân loại, nhãn, bàn giao và tiêu chí',
                                                ),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: context.pmsTextMuted,
                                                ),
                                              ),
                                              children: [
                                                const SizedBox(height: 8),
                                                DropdownButtonFormField<String>(
                                                  initialValue: _initialStatus,
                                                  isExpanded: true,
                                                  itemHeight: null,
                                                  decoration: InputDecoration(
                                                    labelText: context.tr(
                                                      'Trạng thái khởi tạo',
                                                    ),
                                                  ),
                                                  items: [
                                                    DropdownMenuItem(
                                                      value: 'TODO',
                                                      child: Text(
                                                        context.tr('Cần làm'),
                                                      ),
                                                    ),
                                                    DropdownMenuItem(
                                                      value: 'IN_PROGRESS',
                                                      child: Text(
                                                        context.tr(
                                                          'Đang làm ngay',
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                  onChanged: (v) =>
                                                      setState(() {
                                                        _initialStatus =
                                                            v ?? 'TODO';
                                                        _dirty = true;
                                                      }),
                                                ),
                                                if (_sprints.isNotEmpty) ...[
                                                  const SizedBox(height: 14),
                                                  DropdownButtonFormField<int?>(
                                                    key: ValueKey(
                                                      'sprint/$_sprintId',
                                                    ),
                                                    initialValue:
                                                        _sprints.any(
                                                          (s) =>
                                                              s['id'] ==
                                                              _sprintId,
                                                        )
                                                        ? _sprintId
                                                        : null,
                                                    isExpanded: true,
                                                    itemHeight: null,
                                                    decoration: InputDecoration(
                                                      labelText: context.tr(
                                                        'Đợt làm việc (không bắt buộc)',
                                                      ),
                                                    ),
                                                    items: [
                                                      DropdownMenuItem<int?>(
                                                        value: null,
                                                        child: Text(
                                                          context.tr(
                                                            'Chưa gắn đợt làm việc',
                                                          ),
                                                        ),
                                                      ),
                                                      for (final s in _sprints)
                                                        DropdownMenuItem<int?>(
                                                          value: idOf(s),
                                                          child: Text(
                                                            textOf(s, 'name'),
                                                            maxLines: 2,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                          ),
                                                        ),
                                                    ],
                                                    onChanged: (v) =>
                                                        setState(() {
                                                          _sprintId = v;
                                                          _dirty = true;
                                                        }),
                                                  ),
                                                ],
                                                const SizedBox(height: 14),
                                                Align(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: Text(
                                                    context.tr(
                                                      'Điểm độ khó (không bắt buộc)',
                                                    ),
                                                    style: TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(height: 6),
                                                HorizontalChoices(
                                                  key: const PageStorageKey(
                                                    'task-editor-sp-choices',
                                                  ),
                                                  children: [
                                                    ChoiceChip(
                                                      label: Text(
                                                        context.tr('Chưa đặt'),
                                                      ),
                                                      selected:
                                                          _storyPoints == null,
                                                      onSelected: (_) =>
                                                          setState(() {
                                                            _storyPoints = null;
                                                            _dirty = true;
                                                          }),
                                                    ),
                                                    for (final pts in const [
                                                      1,
                                                      2,
                                                      3,
                                                      5,
                                                      8,
                                                      13,
                                                    ])
                                                      ChoiceChip(
                                                        label: Text('$pts SP'),
                                                        selected:
                                                            _storyPoints == pts,
                                                        onSelected: (_) =>
                                                            setState(() {
                                                              _storyPoints =
                                                                  pts;
                                                              _dirty = true;
                                                            }),
                                                      ),
                                                  ],
                                                ),
                                                const SizedBox(height: 14),
                                                TextFormField(
                                                  controller: _initialCriteria,
                                                  minLines: 2,
                                                  maxLines: 5,
                                                  onChanged: (_) => setState(
                                                    () => _dirty = true,
                                                  ),
                                                  decoration: InputDecoration(
                                                    labelText: context.tr(
                                                      'Tiêu chí hoàn thành ban đầu (mỗi dòng 1 mục)',
                                                    ),
                                                    helperText: context.tr(
                                                      'Tối đa 30 mục · mỗi mục tối đa 500 ký tự.',
                                                    ),
                                                    alignLabelWithHint: true,
                                                  ),
                                                ),
                                                const SizedBox(height: 14),
                                                DropdownButtonFormField<
                                                  String?
                                                >(
                                                  key: const Key(
                                                    'task-editor-category-field',
                                                  ),
                                                  initialValue: _taskCategory,
                                                  isExpanded: true,
                                                  itemHeight: null,
                                                  decoration: InputDecoration(
                                                    labelText: context.tr(
                                                      'Nhóm hạng mục',
                                                    ),
                                                  ),
                                                  items: [
                                                    DropdownMenuItem<String?>(
                                                      value: null,
                                                      child: Text(
                                                        context.tr(
                                                          'Chưa phân loại',
                                                        ),
                                                      ),
                                                    ),
                                                    for (final c
                                                        in v4TaskCategories)
                                                      DropdownMenuItem<String?>(
                                                        value: c,
                                                        child: Text(
                                                          taskCategoryLabel(c),
                                                        ),
                                                      ),
                                                  ],
                                                  onChanged: (v) =>
                                                      setState(() {
                                                        _taskCategory = v;
                                                        _dirty = true;
                                                      }),
                                                ),
                                                const SizedBox(height: 12),
                                                DropdownButtonFormField<
                                                  String?
                                                >(
                                                  key: const Key(
                                                    'task-editor-substatus-field',
                                                  ),
                                                  initialValue:
                                                      _disciplineSubStatus,
                                                  isExpanded: true,
                                                  itemHeight: null,
                                                  decoration: InputDecoration(
                                                    labelText: context.tr(
                                                      'Trạng thái chuyên môn',
                                                    ),
                                                  ),
                                                  items: [
                                                    const DropdownMenuItem<
                                                      String?
                                                    >(
                                                      value: null,
                                                      child: Text('Không đặt'),
                                                    ),
                                                    for (final s
                                                        in v4AllSubStatuses)
                                                      DropdownMenuItem<String?>(
                                                        value: s,
                                                        child: Text(
                                                          disciplineSubStatusLabel(
                                                            s,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                  onChanged: (v) => setState(
                                                    () {
                                                      _disciplineSubStatus = v;
                                                      _dirty = true;
                                                    },
                                                  ),
                                                ),
                                                const SizedBox(height: 12),
                                                DropdownButtonFormField<String>(
                                                  key: const Key(
                                                    'task-editor-handoff-field',
                                                  ),
                                                  initialValue: _handoffFlag,
                                                  isExpanded: true,
                                                  decoration: InputDecoration(
                                                    labelText: context.tr(
                                                      'Cờ bàn giao liên ngành',
                                                    ),
                                                  ),
                                                  items: [
                                                    for (final f
                                                        in v4HandoffFlags)
                                                      DropdownMenuItem(
                                                        value: f,
                                                        child: Text(
                                                          f == 'NONE'
                                                              ? context.tr(
                                                                  'Không chờ bàn giao',
                                                                )
                                                              : statusText(f),
                                                        ),
                                                      ),
                                                  ],
                                                  onChanged: (v) =>
                                                      setState(() {
                                                        _handoffFlag =
                                                            v ?? 'NONE';
                                                        _dirty = true;
                                                      }),
                                                ),
                                                if (_parentCandidates
                                                    .isNotEmpty) ...[
                                                  const SizedBox(height: 12),
                                                  DropdownButtonFormField<int?>(
                                                    key: const Key(
                                                      'task-editor-parent-field',
                                                    ),
                                                    initialValue:
                                                        _parentCandidates.any(
                                                          (t) =>
                                                              idOf(t) ==
                                                              _parentTaskId,
                                                        )
                                                        ? _parentTaskId
                                                        : null,
                                                    isExpanded: true,
                                                    decoration: InputDecoration(
                                                      labelText: context.tr(
                                                        'Công việc cha (tùy chọn)',
                                                      ),
                                                    ),
                                                    items: [
                                                      const DropdownMenuItem<
                                                        int?
                                                      >(
                                                        value: null,
                                                        child: Text(
                                                          'Không có việc cha',
                                                        ),
                                                      ),
                                                      for (final p
                                                          in _parentCandidates)
                                                        DropdownMenuItem<int?>(
                                                          value: idOf(p),
                                                          child: Text(
                                                            textOf(
                                                              p,
                                                              'title',
                                                              'Việc #${idOf(p)}',
                                                            ),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                          ),
                                                        ),
                                                    ],
                                                    onChanged: (v) =>
                                                        setState(() {
                                                          _parentTaskId = v;
                                                          _dirty = true;
                                                        }),
                                                  ),
                                                ],
                                                if (_projectLabels
                                                    .isNotEmpty) ...[
                                                  const SizedBox(height: 12),
                                                  Wrap(
                                                    spacing: 6,
                                                    runSpacing: 6,
                                                    children: [
                                                      for (final pl
                                                          in _projectLabels)
                                                        Builder(
                                                          builder: (_) {
                                                            final slug = textOf(
                                                              pl,
                                                              'slug',
                                                            );
                                                            final current =
                                                                _parsedLabels();
                                                            final active =
                                                                current
                                                                    .contains(
                                                                      slug,
                                                                    );
                                                            return FilterChip(
                                                              label: Text(
                                                                textOf(
                                                                  pl,
                                                                  'name',
                                                                  slug,
                                                                ),
                                                              ),
                                                              selected: active,
                                                              onSelected: (checked) {
                                                                final next =
                                                                    List<
                                                                      String
                                                                    >.of(
                                                                      current,
                                                                    );
                                                                if (checked &&
                                                                    !next
                                                                        .contains(
                                                                          slug,
                                                                        ) &&
                                                                    next.length <
                                                                        10) {
                                                                  next.add(
                                                                    slug,
                                                                  );
                                                                } else if (!checked) {
                                                                  next.remove(
                                                                    slug,
                                                                  );
                                                                }
                                                                setState(() {
                                                                  _labels.text =
                                                                      next.join(
                                                                        ', ',
                                                                      );
                                                                  _dirty = true;
                                                                });
                                                              },
                                                            );
                                                          },
                                                        ),
                                                    ],
                                                  ),
                                                ],
                                                const SizedBox(height: 14),
                                                TextFormField(
                                                  key: const Key(
                                                    'task-editor-labels-field',
                                                  ),
                                                  controller: _labels,
                                                  onChanged: (_) => setState(
                                                    () => _dirty = true,
                                                  ),
                                                  decoration: InputDecoration(
                                                    labelText: context.tr(
                                                      'Nhãn / Tags (tùy chọn, phân cách dấu phẩy)',
                                                    ),
                                                    hintText: 'Ví dụ: backend, dot-3, tai-lieu',
                                                    helperText: 'Chỉ dùng chữ thường không dấu, số, dấu "-" (tối đa 10 nhãn).',
                                                  ),
                                                  validator: (_) {
                                                    final tags =
                                                        _parsedLabels();
                                                    if (tags.length > 10) {
                                                      return context.tr(
                                                        'Tối đa 10 nhãn cho mỗi công việc.',
                                                      );
                                                    }
                                                    for (final tag in tags) {
                                                      if (!_labelSlugPattern
                                                          .hasMatch(tag)) {
                                                        return 'Nhãn "$tag" không hợp lệ (chỉ a–z, 0–9 và "-", tối đa 32 ký tự).';
                                                      }
                                                    }
                                                    return null;
                                                  },
                                                ),
                                                const SizedBox(height: 6),
                                                SwitchListTile(
                                                  key: const Key(
                                                    'task-editor-pin-focus-switch',
                                                  ),
                                                  contentPadding:
                                                      EdgeInsets.zero,
                                                  title: Text(
                                                    context.tr(
                                                      'Ghim ngay vào Trọng tâm tuần',
                                                    ),
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                  subtitle: Text(
                                                    context.tr(
                                                      'Tự động đưa vào danh sách ưu tiên tuần hiện tại sau khi tạo.',
                                                    ),
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color:
                                                          context.pmsTextMuted,
                                                    ),
                                                  ),
                                                  value: _pinWeeklyFocus,
                                                  onChanged: (v) =>
                                                      setState(() {
                                                        _pinWeeklyFocus = v;
                                                        _dirty = true;
                                                      }),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ]),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (_initialized)
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    decoration: BoxDecoration(
                      color: context.pmsSurface,
                      border: Border(top: BorderSide(color: context.pmsBorder)),
                    ),
                    child: _saveAction(),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
