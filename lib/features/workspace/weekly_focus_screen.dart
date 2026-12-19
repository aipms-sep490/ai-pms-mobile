import 'package:material_ui/material_ui.dart';

import '../../core/auth/project_role_context.dart';
import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import 'tasks_screen.dart';
import 'workspace_models.dart';

/// V5.3 Pillar 4: Weekly Focus screen (`Trọng tâm tuần`).
///
/// Backed by:
/// - `GET /api/v1/projects/{projectId}/weekly-focus`
/// - `POST /api/v1/projects/{projectId}/weekly-focus`
/// - `DELETE /api/v1/projects/{projectId}/weekly-focus/{taskId}`
class WeeklyFocusScreen extends StatefulWidget {
  const WeeklyFocusScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback? onChanged;

  @override
  State<WeeklyFocusScreen> createState() => _WeeklyFocusScreenState();
}

class _WeeklyFocusScreenState extends State<WeeklyFocusScreen>
    with SyncBusMixin<WeeklyFocusScreen> {
  int _revision = 0;
  bool _mutating = false;
  bool _failed = false;
  String? _notice;
  bool _projectActive = true;
  bool _isStageReviewer = false;
  bool _isAssignedSupervisor = true;
  String? _selectedWeekStart;
  int? _selectedPeriodId;
  List<Json> _cycles = const <Json>[];

  bool get _isStudent => widget.auth.user?.isStudent ?? false;
  bool get _isLecturer => widget.auth.user?.isLecturer ?? false;
  bool get _canPin =>
      _projectActive &&
      !_isStageReviewer &&
      (_isStudent || (_isLecturer && _isAssignedSupervisor));

  static String _formatIsoDate(String raw) {
    final dt = DateTime.tryParse(raw.trim());
    if (dt == null) return raw;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year}';
  }

  static String _isoDateOnly(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)}';
  }

  static String _pinnedByRoleLabel(String raw) => switch (raw.toUpperCase()) {
    'PRIMARY' || 'SUPERVISOR' => 'GVHD Chính',
    'DISCIPLINE_MENTOR' || 'MENTOR' => 'Cố vấn',
    'STUDENT' || 'TEAM' => 'Nhóm',
    final other => other.isEmpty ? 'Nhóm' : roleDisplayName(other),
  };

  void _shiftWeek(String currentWeekStart, int deltaDays) {
    final parsed = DateTime.tryParse(currentWeekStart.trim());
    final base = parsed ?? DateTime.now();
    final shifted = base.add(Duration(days: deltaDays));
    setState(() {
      _selectedPeriodId = null;
      _selectedWeekStart = _isoDateOnly(shifted);
      _revision++;
    });
  }

  @override
  Set<SyncTopic> get syncTopics => const {SyncTopic.tasks, SyncTopic.project};

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted) setState(() => _revision++);
  }

  Future<Json> _load() async {
    final qp = <String, String>{
      if (_selectedPeriodId != null)
        'progressReportPeriodId': '$_selectedPeriodId'
      else if (_selectedWeekStart != null && _selectedWeekStart!.isNotEmpty)
        'weekStartDate': _selectedWeekStart!,
    };
    final q = qp.isEmpty ? '' : '?${Uri(queryParameters: qp).query}';
    final results = await Future.wait<Object?>([
      widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/weekly-focus$q',
      ),
      widget.auth
          .request('/api/v1/projects/${widget.projectId}')
          .catchError((_) => null),
      if (_isLecturer)
        ProjectRoleContext.resolve(widget.auth, widget.projectId)
      else
        Future<ProjectRoleContext?>.value(null),
      widget.auth
          .request('/api/v1/projects/${widget.projectId}/reporting-cycles')
          .catchError((_) => null),
    ]);
    final proj = results[1] is Map ? objectOf(results[1]) : null;
    final roleCtx = results[2] as ProjectRoleContext?;
    final rawCycles = results[3];
    final cycles = rawCycles is Json && rawCycles['items'] is List
        ? recordsOf(rawCycles['items'])
        : rawCycles is List
        ? recordsOf(rawCycles)
        : const <Json>[];
    final st = proj != null ? textOf(proj, 'status', '').toUpperCase() : '';
    if (mounted) {
      setState(() {
        _projectActive = st.isEmpty || st == 'ACTIVE';
        _isStageReviewer = roleCtx?.isStageReviewer ?? false;
        _isAssignedSupervisor =
            roleCtx == null ||
            !roleCtx.resolved ||
            roleCtx.isAssignedSupervisor;
        if (cycles.isNotEmpty) _cycles = cycles;
      });
    }
    return results[0] as Json;
  }

  Future<void> _openPinSheet(Json week) async {
    if (_mutating) return;
    final items = week['items'] is List
        ? recordsOf(week['items'])
        : const <Json>[];
    final pinnedIds = items.map((e) => idOf(e, 'taskId')).toSet();

    List<Json> candidates;
    try {
      final raw = await widget.auth.request(
        '/api/v1/tasks/project/${widget.projectId}?page=1&pageSize=60',
      );
      final page = PageData.fromJson(raw);
      candidates = page.items.where((t) {
        final st = textOf(t, 'status', '').toUpperCase();
        return st != 'DONE' &&
            st != 'CANCELLED' &&
            !pinnedIds.contains(idOf(t));
      }).toList();
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
      return;
    }

    if (!mounted) return;
    if (candidates.isEmpty) {
      setState(() {
        _failed = false;
        _notice = 'Hiện không còn công việc đang mở nào chưa được ghim trọng tâm tuần.';
      });
      return;
    }

    int selectedTaskId = idOf(candidates.first);
    final submitted = await showModalBottomSheet<({int taskId, String note})>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: const [''],
        builder: (sheetCtx, ctrls) {
          final noteCtrl = ctrls[0];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Ghim công việc trọng tâm tuần',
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
                      key: const Key('weekly-focus-pin-submit-btn'),
                      onPressed: () => Navigator.pop(sheetCtx, (
                        taskId: selectedTaskId,
                        note: noteCtrl.text.trim(),
                      )),
                      child: const Text('Ghim vào tuần này'),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Chọn công việc cần tập trung hoàn thành trong tuần hiện tại:',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final task in candidates) ...[
                    Material(
                      color: idOf(task) == selectedTaskId
                          ? AppColors.infoBg
                          : AppColors.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          AcademicTokens.radiusControl,
                        ),
                        side: BorderSide(
                          color: idOf(task) == selectedTaskId
                              ? AppColors.primary
                              : AppColors.border,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () =>
                            setSheet(() => selectedTaskId = idOf(task)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                idOf(task) == selectedTaskId
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_unchecked,
                                size: 20,
                                color: idOf(task) == selectedTaskId
                                    ? AppColors.primary
                                    : AppColors.textMuted,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      textOf(task, 'title'),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.text,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      statusText(task['status']),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('weekly-focus-note-field'),
                    controller: noteCtrl,
                    maxLength: 500,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú ưu tiên (tùy chọn)',
                      hintText: 'Ví dụ: Hoàn tất để kịp buổi review thứ 6',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || submitted == null) return;

    setState(() {
      _mutating = true;
      _notice = null;
    });
    try {
      final weekStart = textOf(week, 'weekStartDate', '');
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/weekly-focus',
        method: 'POST',
        body: {
          'taskId': submitted.taskId,
          if (weekStart.isNotEmpty) 'weekStartDate': weekStart,
          if (submitted.note.isNotEmpty) 'note': submitted.note,
        },
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã ghim công việc vào Trọng tâm tuần.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _unpin(Json item, String weekStart) async {
    if (_mutating) return;
    final taskId = idOf(item, 'taskId');
    setState(() {
      _mutating = true;
      _notice = null;
    });
    try {
      final query = weekStart.isNotEmpty ? '?weekStartDate=$weekStart' : '';
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/weekly-focus/$taskId$query',
        method: 'DELETE',
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã bỏ ghim công việc khỏi Trọng tâm tuần.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Trọng tâm tuần')),
    body: RemotePage<Json>(
      title: 'Trọng tâm tuần',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, week, refresh) {
        final items = week['items'] is List
            ? recordsOf(week['items'])
            : const <Json>[];
        final totalCount =
            (week['totalCount'] as num?)?.toInt() ?? items.length;
        final completedCount = (week['completedCount'] as num?)?.toInt() ?? 0;
        final studentPinned =
            (week['studentPinnedCount'] as num?)?.toInt() ?? 0;
        final supervisorPinned =
            (week['supervisorPinnedCount'] as num?)?.toInt() ?? 0;
        final studentLimit = (week['studentLimit'] as num?)?.toInt() ?? 5;
        final totalLimit = (week['totalLimit'] as num?)?.toInt() ?? 7;
        final weekStart = textOf(week, 'weekStartDate', '');
        final atLimit = _isStudent
            ? (studentPinned >= studentLimit || totalCount >= totalLimit)
            : totalCount >= totalLimit;

        return [
          AcademicHeroCard(
            key: const Key('weekly-focus-hero'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'MỤC TIÊU TRỌNG TÂM TUẦN',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: AppColors.primary,
                      ),
                    ),
                    if (weekStart.isNotEmpty)
                      StatusBadge(
                        'Tuần từ ${_formatIsoDate(weekStart)}',
                        tone: StatusTone.info,
                        icon: Icons.calendar_today_outlined,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('weekly-focus-prev-week-btn'),
                      onPressed: _mutating
                          ? null
                          : () => _shiftWeek(weekStart, -7),
                      icon: const Icon(Icons.chevron_left, size: 18),
                      label: const Text('Tuần trước'),
                    ),
                    if (_selectedWeekStart != null || _selectedPeriodId != null)
                      TextButton(
                        key: const Key('weekly-focus-current-week-btn'),
                        onPressed: _mutating
                            ? null
                            : () => setState(() {
                                _selectedWeekStart = null;
                                _selectedPeriodId = null;
                                _revision++;
                              }),
                        child: const Text('Tuần hiện tại'),
                      ),
                    OutlinedButton.icon(
                      key: const Key('weekly-focus-next-week-btn'),
                      onPressed: _mutating
                          ? null
                          : () => _shiftWeek(weekStart, 7),
                      icon: const Icon(Icons.chevron_right, size: 18),
                      label: const Text('Tuần sau'),
                    ),
                  ],
                ),
                if (_cycles.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  HorizontalChoices(
                    children: [
                      for (final cycle in _cycles.take(8))
                        ChoiceChip(
                          label: Text(
                            textOf(
                              cycle,
                              'title',
                              textOf(
                                cycle,
                                'label',
                                'Kỳ ${_formatIsoDate(textOf(cycle, 'periodStart', ''))}',
                              ),
                            ),
                          ),
                          selected:
                              _selectedPeriodId != null &&
                              _selectedPeriodId == idOf(cycle),
                          onSelected: (_) => setState(() {
                            _selectedPeriodId = idOf(cycle);
                            _selectedWeekStart = null;
                            _revision++;
                          }),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                if (totalCount > 0) ...[
                  ProgressBarRow(
                    label: 'Tiến độ cam kết tuần',
                    valueLabel: '$completedCount/$totalCount hoàn thành',
                    progress: (completedCount / totalCount).clamp(0.0, 1.0),
                    color: completedCount == totalCount
                        ? AppColors.confirm
                        : AppColors.primary,
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusBadge(
                      'Nhóm: $studentPinned/$studentLimit',
                      tone: StatusTone.primary,
                    ),
                    StatusBadge(
                      'GVHD ghim: $supervisorPinned',
                      tone: StatusTone.warning,
                    ),
                    StatusBadge(
                      'Tổng: $totalCount/$totalLimit',
                      tone: totalCount >= totalLimit
                          ? StatusTone.warning
                          : StatusTone.neutral,
                    ),
                  ],
                ),
                if (_canPin) ...[
                  const SizedBox(height: 14),
                  AcademicAction(
                    buttonKey: const Key('weekly-focus-pin-open-btn'),
                    label: atLimit
                        ? (_isStudent &&
                                  studentPinned >= studentLimit &&
                                  totalCount < totalLimit
                              ? 'Nhóm đã đạt hạn mức tuần ($studentPinned/$studentLimit)'
                              : 'Đã đạt giới hạn tuần ($totalCount/$totalLimit)')
                        : 'Ghim công việc trọng tâm',
                    intent: ActionIntent.primary,
                    glyph: const Icon(Icons.star_outline, size: 18),
                    loading: _mutating,
                    onPressed: atLimit || _mutating
                        ? null
                        : () => _openPinSheet(week),
                  ),
                ],
              ],
            ),
          ),
          if (_notice != null) ...[
            const SizedBox(height: 12),
            FeedbackBanner(_notice!, failed: _failed),
          ],
          const SizedBox(height: 16),
          SectionHeader(
            'Danh sách cam kết tuần này',
            icon: Icons.star_outline,
            trailing: StatusBadge('$totalCount việc', tone: StatusTone.primary),
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            const EmptyStateCard(
              icon: Icons.star_border,
              tone: StatusTone.primary,
              title: 'Chưa có công việc trọng tâm nào trong tuần này.',
              subtitle: 'Ghim tối đa 5 việc ưu tiên của nhóm để tập trung hoàn thành và đối chiếu tự động vào báo cáo tuần.',
            )
          else
            for (final item in items) ...[
              Builder(
                builder: (context) {
                  final pinnedByRole = textOf(
                    item,
                    'pinnedByRole',
                    'STUDENT',
                  ).toUpperCase();
                  final isSupPin = pinnedByRole != 'STUDENT';
                  final taskStatus = textOf(item, 'status', '').toUpperCase();
                  final canUnpin =
                      _projectActive &&
                      !_isStageReviewer &&
                      ((_isLecturer && _isAssignedSupervisor) ||
                          (_isStudent && !isSupPin));
                  final note = textOf(item, 'note', '');
                  final taskId = idOf(item, 'taskId');
                  final evidenceCount = (item['evidenceCount'] as num?)
                      ?.toInt();

                  return Surface(
                    key: ValueKey('weekly-focus-item-$taskId'),
                    accentColor: isSupPin
                        ? AppColors.warning
                        : taskStatus == 'DONE'
                        ? AppColors.confirm
                        : AppColors.primary,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: taskId > 0
                              ? () async {
                                  await Navigator.push(
                                    context,
                                    AppPageRoute<void>(
                                      builder: (_) => TaskDetailScreen(
                                        auth: widget.auth,
                                        id: taskId,
                                        onChanged: () {
                                          widget.onChanged?.call();
                                          refresh();
                                        },
                                      ),
                                    ),
                                  );
                                  if (mounted) refresh();
                                }
                              : null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (textOf(item, 'taskCode', '').isNotEmpty)
                                    StatusBadge(
                                      textOf(item, 'taskCode'),
                                      tone: StatusTone.neutral,
                                    ),
                                  StatusBadge(
                                    statusText(taskStatus),
                                    tone: StatusBadge.toneForStatus(taskStatus),
                                  ),
                                  if (textOf(item, 'priority', '').isNotEmpty)
                                    StatusBadge(
                                      statusText(item['priority']),
                                      tone: StatusBadge.toneForStatus(
                                        item['priority'] as String?,
                                      ),
                                    ),
                                  StatusBadge(
                                    '${_pinnedByRoleLabel(pinnedByRole)} ghim',
                                    tone: isSupPin
                                        ? StatusTone.warning
                                        : StatusTone.info,
                                    icon: isSupPin
                                        ? Icons.star
                                        : Icons.push_pin_outlined,
                                  ),
                                  if (evidenceCount != null &&
                                      evidenceCount > 0)
                                    StatusBadge(
                                      '$evidenceCount minh chứng',
                                      tone: StatusTone.success,
                                      icon: Icons.attach_file,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                textOf(item, 'title'),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.text,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  'Ghim bởi ${textOf(item, 'pinnedByName')}',
                                  if (item['dueAt'] != null)
                                    'Hạn ${displayDate(item['dueAt'])}',
                                ].join(' · '),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                              if (note.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  note,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textSoft,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (canUnpin) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              key: ValueKey('weekly-focus-unpin-$taskId'),
                              onPressed: _mutating
                                  ? null
                                  : () => _unpin(item, weekStart),
                              icon: const Icon(
                                Icons.star_border,
                                size: 18,
                                color: AppColors.textMuted,
                              ),
                              label: const Text('Bỏ ghim'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
            ],
        ];
      },
    ),
  );
}

/// Read-only comparison block (`WeeklyFocusComparisonDto`) embedded inside
/// Progress Report detail & editor screens whenever BE supplies real data.
class WeeklyFocusComparisonSection extends StatelessWidget {
  const WeeklyFocusComparisonSection({
    super.key,
    required this.comparison,
    this.frozen = false,
    this.onFillUnfinishedToBlockers,
  });

  final Json comparison;
  final bool frozen;
  final ValueChanged<String>? onFillUnfinishedToBlockers;

  static String _roleLabel(String raw) => switch (raw.toUpperCase()) {
    'PRIMARY' || 'SUPERVISOR' => 'GVHD Chính',
    'DISCIPLINE_MENTOR' || 'MENTOR' => 'Cố vấn',
    'STUDENT' || 'TEAM' => 'Nhóm',
    final other => other.isEmpty ? '' : roleDisplayName(other),
  };

  @override
  Widget build(BuildContext context) {
    final items = comparison['items'] is List
        ? recordsOf(comparison['items'])
        : const <Json>[];
    final total =
        (comparison['totalCommitted'] as num?)?.toInt() ?? items.length;
    final completed = (comparison['completedCount'] as num?)?.toInt() ?? 0;
    final carryOver = (comparison['carryOverCount'] as num?)?.toInt() ?? 0;
    final isFrozen = frozen || comparison['frozen'] == true;
    final unfinished = items.where((e) => e['isCompleted'] != true).toList();
    if (total == 0 && items.isEmpty) return const SizedBox.shrink();

    return Surface(
      key: const Key('weekly-focus-comparison-section'),
      accentColor: AppColors.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Đối chiếu cam kết Trọng tâm tuần',
            icon: Icons.star_outline,
            trailing: isFrozen
                ? const StatusBadge(
                    'Đã đóng băng lúc nộp',
                    tone: StatusTone.neutral,
                    icon: Icons.lock_outline,
                  )
                : null,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusBadge(
                'Hoàn thành: $completed/$total',
                tone: completed == total
                    ? StatusTone.success
                    : StatusTone.primary,
              ),
              if (carryOver > 0)
                StatusBadge(
                  'Chuyển tiếp: $carryOver',
                  tone: StatusTone.warning,
                ),
            ],
          ),
          if (total > 0) ...[
            const SizedBox(height: 10),
            ProgressBarRow(
              label: 'Tỷ lệ hoàn thành cam kết',
              valueLabel: '${((completed / total) * 100).round()}%',
              progress: (completed / total).clamp(0.0, 1.0),
              color: completed == total ? AppColors.confirm : AppColors.primary,
            ),
          ],
          if (items.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final item in items) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      item['isCompleted'] == true
                          ? Icons.check_circle
                          : Icons.schedule_outlined,
                      size: 18,
                      color: item['isCompleted'] == true
                          ? AppColors.confirm
                          : AppColors.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (textOf(item, 'taskCode', '').isNotEmpty)
                                StatusBadge(
                                  textOf(item, 'taskCode'),
                                  tone: StatusTone.neutral,
                                ),
                              Text(
                                textOf(item, 'title'),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.text,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              statusText(item['statusAtSnapshot']),
                              '${(item['evidenceCount'] as num?)?.toInt() ?? 0} minh chứng',
                              if (_roleLabel(textOf(item, 'pinnedByRole', ''))
                                  .isNotEmpty)
                                '${_roleLabel(textOf(item, 'pinnedByRole', ''))}${textOf(item, 'pinnedByName', '').isNotEmpty ? ': ${textOf(item, 'pinnedByName')}' : ''}',
                            ].join(' · '),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                          if (textOf(item, 'pinNote', '').isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Ghi chú ghim: ${textOf(item, 'pinNote')}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSoft,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
          if (onFillUnfinishedToBlockers != null && unfinished.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('weekly-focus-fill-blockers-btn'),
                onPressed: () {
                  final lines = unfinished
                      .map((item) {
                        final code = textOf(item, 'taskCode', '');
                        final title = textOf(item, 'title');
                        final st = statusText(item['statusAtSnapshot']);
                        return '- ${code.isNotEmpty ? '[$code] ' : ''}$title ($st)';
                      })
                      .join('\n');
                  onFillUnfinishedToBlockers!(
                    'Công việc Trọng tâm tuần chưa hoàn thành:\n$lines',
                  );
                },
                icon: const Icon(Icons.playlist_add_outlined, size: 18),
                label: Text(
                  'Điền ${unfinished.length} việc chưa xong vào Vướng mắc',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
