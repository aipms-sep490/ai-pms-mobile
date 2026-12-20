import '../../ui/preferences.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/auth/project_role_context.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/realtime_hub_manager.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../ai/ai_screen.dart';
import '../ai/ai_suite_screens.dart';
import '../auth/auth_controller.dart';
import '../broadcasts/supervisor_broadcasts_screen.dart';
import '../chat/chat_controller.dart';
import '../chat/chat_screen.dart';
import '../collaboration/project_channels_screen.dart';
import '../dashboard/dashboard_model.dart';
import '../gates_final/document_annotations_sheet.dart';
import '../gates_final/final_lock_screen.dart';
import '../gates_final/gate_timeline_screen.dart';
import '../results/student_result_screen.dart';
import 'activity_screen.dart';
import 'pinned_resources_screen.dart';
import 'project_decisions_screen.dart';
import 'project_quick_actions_screen.dart';
import 'tasks_screen.dart';
import 'weekly_focus_screen.dart';
import 'workspace_models.dart';

typedef _ProjectData = ({
  StudentDashboard? overview,
  Json? project,
  Json? team,
  List<Json> milestones,
  List<Json> progress,
  List<Json> recentFiles,
  Map<int, Json> fileAnnotationSummaries,
  List<Json> supervisorAssignments,
  Json? gateTimeline,
  ProjectRoleContext? roleContext,
});

class ProjectScreen extends StatefulWidget {
  const ProjectScreen({
    super.key,
    required this.auth,
    required this.onChanged,
    this.realtime,
    this.revision = 0,
    this.id,
    this.showHeading = true,
  });
  final AuthController auth;
  final VoidCallback onChanged;
  final RealtimeHubManager? realtime;
  final int revision;
  final int? id;
  final bool showHeading;

  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  bool _openingChat = false;
  int _hubTab = 0;
  String _milestoneStatusFilter = '';

  List<PmsV1StepItem> _buildStageSteps(
    String projectStatus,
    List<Json> milestones,
    Json? gateTimeline,
    VoidCallback openGates,
  ) {
    final stages = gateTimeline != null && gateTimeline['stages'] is List
        ? recordsOf(gateTimeline['stages'])
        : gateTimeline != null && gateTimeline['gates'] is List
        ? recordsOf(gateTimeline['gates'])
        : const <Json>[];
    if (stages.isNotEmpty) {
      final items = <PmsV1StepItem>[];
      for (var i = 0; i < stages.length && i < 4; i++) {
        final s = stages[i];
        final st = textOf(s, 'status', '').toUpperCase();
        final code = textOf(s, 'gateCode', textOf(s, 'code', ''));
        final upperCode = code.toUpperCase();
        final label = () {
          final m = RegExp(r'^(?:GATE_|STAGE_|G|R)(\d+)$')
              .firstMatch(upperCode);
          if (m != null) {
            final n = int.tryParse(m.group(1)!) ?? (i + 1);
            return n <= 3 ? 'Chặng $n' : 'Mốc $n';
          }
          return i < 3 ? 'Chặng ${i + 1}' : 'Mốc ${i + 1}';
        }();
        final stepState = (st == 'PASSED' || st == 'APPROVED' || st == 'DONE')
            ? PmsV1StepState.completed
            : (st == 'IN_REVIEW' ||
                  st == 'ACTIVE' ||
                  st == 'SUBMITTED' ||
                  st == 'OPEN' ||
                  st == 'REVISE_REQUIRED' ||
                  st == 'REVISION_REQUIRED')
            ? PmsV1StepState.active
            : PmsV1StepState.upcoming;
        items.add(
          PmsV1StepItem(
            label: label,
            badgeNumber: '${i + 1}',
            state: stepState,
            onTap: openGates,
          ),
        );
      }
      if (items.isNotEmpty) return items;
    }

    final normalized = projectStatus.toUpperCase();
    final allPassed =
        normalized == 'FINAL_SUBMISSION' ||
        normalized == 'COMPLETED' ||
        normalized == 'ARCHIVED';
    final completedMilestones = milestones.where((m) {
      final st = textOf(m, 'status', '').toUpperCase();
      return st == 'DONE' || st == 'COMPLETED' || st == 'PASSED';
    }).length;
    final activeStage = allPassed
        ? 4
        : (completedMilestones >= 3
              ? 3
              : completedMilestones >= 1
              ? 2
              : 1);
    return [
      for (var i = 1; i <= 3; i++)
        PmsV1StepItem(
          label: 'Chặng $i',
          badgeNumber: '$i',
          state: i < activeStage
              ? PmsV1StepState.completed
              : i == activeStage
              ? PmsV1StepState.active
              : PmsV1StepState.upcoming,
          onTap: openGates,
        ),
    ];
  }

  Future<_ProjectData> _load() async {
    StudentDashboard? overview;
    if (widget.id == null || (widget.auth.user?.isStudent ?? false)) {
      try {
        overview = StudentDashboard.fromJson(
          await widget.auth.getJson('/api/v1/dashboards/student'),
        );
      } catch (_) {
        if (widget.id == null) rethrow;
      }
    }
    final projectId = widget.id ?? overview?.project?.id;
    final project = projectId == null
        ? null
        : await widget.auth.getJson('/api/v1/projects/$projectId');
    if (project != null) idOf(project);
    final rawTeamId = project == null ? overview?.teamId : project['teamId'];
    final teamId = rawTeamId is int && rawTeamId > 0 ? rawTeamId : null;
    final data = await Future.wait<Object?>([
      teamId == null
          ? Future<Object?>.value(null)
          : widget.auth
                .request('/api/v1/teams/$teamId')
                .catchError((_) => null),
      projectId == null
          ? Future<Object?>.value(<dynamic>[])
          : widget.auth.request('/api/v1/milestones/project/$projectId'),
      projectId == null
          ? Future<Object?>.value(<dynamic>[])
          : widget.auth
                .request('/api/v1/milestones/project/$projectId/progress')
                .catchError((_) => <dynamic>[]),
      projectId == null
          ? Future<Object?>.value(null)
          : widget.auth
                .request('/api/v1/projects/$projectId/files?page=1&pageSize=3')
                .catchError((_) => null),
      projectId == null
          ? Future<Object?>.value(null)
          : widget.auth
                .request(
                  '/api/v1/projects/$projectId/supervisor-assignments?page=1&pageSize=30',
                )
                .catchError((_) => null),
      projectId == null
          ? Future<Object?>.value(null)
          : widget.auth
                .request('/api/v1/projects/$projectId/review-gates/timeline')
                .catchError((_) => null),
    ]);
    final milestones = recordsOf(data[1]);
    Json? team;
    if (data[0] is Json) {
      final candidate = data[0] as Json;
      if (candidate['members'] is List) {
        recordsOf(candidate['members']);
      }
      team = candidate;
    }
    for (final milestone in milestones) {
      idOf(milestone);
    }
    milestones.sort(
      (a, b) => ((a['sortOrder'] as num?) ?? 0).compareTo(
        (b['sortOrder'] as num?) ?? 0,
      ),
    );
    final progress = data[2] is List ? recordsOf(data[2]) : const <Json>[];
    final rawFiles = data[3];
    final recentFiles = rawFiles is Json && rawFiles['items'] is List
        ? recordsOf(rawFiles['items'])
        : rawFiles is List
        ? recordsOf(rawFiles)
        : const <Json>[];
    final rawSupAssigns = data[4];
    final supervisorAssignments =
        rawSupAssigns is Json && rawSupAssigns['items'] is List
        ? recordsOf(rawSupAssigns['items'])
        : rawSupAssigns is List
        ? recordsOf(rawSupAssigns)
        : const <Json>[];
    final gateTimeline = data[5] is Map ? objectOf(data[5]) : null;
    final fileAnnotationSummaries = projectId != null && recentFiles.isNotEmpty
        ? await fetchDocumentAnnotationSummary(
            widget.auth,
            projectId,
            targetType: 'PROJECT_FILE',
            targetIds: recentFiles.map(idOf).where((id) => id > 0).toList(),
          )
        : const <int, Json>{};
    ProjectRoleContext? roleContext;
    if (projectId != null && projectId > 0) {
      roleContext = await ProjectRoleContext.resolve(
        widget.auth,
        projectId,
        project: project,
        team: team,
      );
    }
    return (
      overview: overview,
      project: project,
      team: team,
      milestones: milestones,
      progress: progress,
      recentFiles: recentFiles,
      fileAnnotationSummaries: fileAnnotationSummaries,
      supervisorAssignments: supervisorAssignments,
      gateTimeline: gateTimeline,
      roleContext: roleContext,
    );
  }

  Future<void> _openProjectHistorySheet(int projectId) async {
    List<Json> items = const [];
    String? error;
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/$projectId/history',
      );
      items = raw is Map && raw['items'] is List
          ? recordsOf(raw['items'])
          : raw is List
          ? recordsOf(raw)
          : const <Json>[];
    } catch (e) {
      error = errorText(e);
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => KeyboardSafeSheet(
        title: 'Lịch sử trạng thái đồ án',
        child: error != null
            ? Notice(error)
            : items.isEmpty
            ? const Text('Chưa có lịch sử chuyển trạng thái.')
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final h in items)
                    RecordTile(
                      title: textOf(h, 'oldStatus', '').isEmpty
                          ? statusText(h['newStatus'] ?? h['status'])
                          : '${statusText(h['oldStatus'])} → ${statusText(h['newStatus'] ?? h['status'])}',
                      icon: Icons.history_outlined,
                      subtitle: [
                        if (textOf(h, 'changedByFullName', '').isNotEmpty)
                          textOf(h, 'changedByFullName'),
                        if (h['changedAt'] != null) displayDate(h['changedAt']),
                        if (textOf(h, 'reason', '').isNotEmpty)
                          'Lý do: ${textOf(h, 'reason')}',
                      ].join(' · '),
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _openDefenseEligibilitySheet(
    Json project,
    Future<void> Function() refresh,
  ) async {
    final projectId = idOf(project);
    var status = textOf(
      project,
      'defenseEligibilityStatus',
      textOf(project, 'defenseEligibility', 'ELIGIBLE'),
    ).toUpperCase();
    if (!const {
      'ELIGIBLE',
      'NOT_ELIGIBLE',
      'SECOND_DEFENSE',
      'PENDING',
    }.contains(status)) {
      status = 'ELIGIBLE';
    }
    final noteCtrl = TextEditingController();
    final saved = await showModalBottomSheet<({String status, String note})>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setSheet) => KeyboardSafeSheet(
          title: 'Cập nhật điều kiện bảo vệ',
          subtitle: 'Quyền Bộ môn chủ trì (${textOf(project, 'code')})',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                key: const Key('defense-eligibility-dropdown'),
                initialValue: status,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Trạng thái điều kiện bảo vệ',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'ELIGIBLE',
                    child: Text('Đủ điều kiện bảo vệ'),
                  ),
                  DropdownMenuItem(
                    value: 'SECOND_DEFENSE',
                    child: Text('Bảo vệ đợt 2'),
                  ),
                  DropdownMenuItem(
                    value: 'NOT_ELIGIBLE',
                    child: Text('Chưa đủ điều kiện'),
                  ),
                  DropdownMenuItem(
                    value: 'PENDING',
                    child: Text('Đang chờ xét'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setSheet(() => status = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                minLines: 2,
                maxLines: 4,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú / Lý do (không bắt buộc)',
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(sheetCtx),
                    child: Text(context.tr('Hủy')),
                  ),
                  FilledButton(
                    key: const Key('defense-eligibility-save-btn'),
                    onPressed: () => Navigator.pop(sheetCtx, (
                      status: status,
                      note: noteCtrl.text.trim(),
                    )),
                    child: const Text('Lưu cập nhật'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    noteCtrl.dispose();
    if (!mounted || saved == null) return;
    try {
      await widget.auth.request(
        '/api/v1/projects/$projectId/defense-eligibility',
        method: 'PATCH',
        body: {
          'eligibility': saved.status,
          'note': saved.note.isEmpty ? null : saved.note,
        },
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: projectId);
      if (mounted) {
        showAppFeedbackSnackBar(
          context,
          'Đã cập nhật trạng thái điều kiện bảo vệ.',
          tone: NoticeTone.success,
        );
        await refresh();
      }
    } catch (e) {
      if (mounted) {
        showAppFeedbackSnackBar(
          context,
          errorText(e),
          tone: NoticeTone.problem,
        );
      }
    }
  }

  Future<void> _openCreateMilestoneSheet(
    int projectId,
    Future<void> Function() refresh,
  ) async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    DateTime dueDate = DateTime.now().add(const Duration(days: 14));
    final created = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setSheet) => KeyboardSafeSheet(
          title: 'Tạo mốc tiến độ mới',
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('milestone-create-title'),
                  controller: titleCtrl,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: 'Tên mốc tiến độ *',
                  ),
                  validator: (v) =>
                      (v?.trim().isEmpty ?? true) ? 'Nhập tên mốc.' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: descCtrl,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 2000,
                  decoration: InputDecoration(
                    labelText: context.tr('Mô tả (không bắt buộc)'),
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined),
                  title: Text(context.tr('Hạn hoàn thành')),
                  subtitle: Text(
                    '${dueDate.day.toString().padLeft(2, '0')}/${dueDate.month.toString().padLeft(2, '0')}/${dueDate.year}',
                  ),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: dueDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null && sheetCtx.mounted) {
                      setSheet(() => dueDate = picked);
                    }
                  },
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      child: Text(context.tr('Hủy')),
                    ),
                    FilledButton(
                      key: const Key('milestone-create-submit'),
                      onPressed: () {
                        if (formKey.currentState!.validate()) {
                          final isoDate =
                              '${dueDate.year.toString().padLeft(4, '0')}-${dueDate.month.toString().padLeft(2, '0')}-${dueDate.day.toString().padLeft(2, '0')}';
                          Navigator.pop<Json>(sheetCtx, {
                            'projectId': projectId,
                            'title': titleCtrl.text.trim(),
                            'description': descCtrl.text.trim().isEmpty
                                ? null
                                : descCtrl.text.trim(),
                            'dueDate': isoDate,
                          });
                        }
                      },
                      child: const Text('Tạo mốc'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    titleCtrl.dispose();
    descCtrl.dispose();
    if (!mounted || created == null) return;
    try {
      await widget.auth.request(
        '/api/v1/milestones',
        method: 'POST',
        body: created,
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: projectId);
      if (mounted) await refresh();
    } catch (e) {
      if (mounted) {
        showAppFeedbackSnackBar(
          context,
          errorText(e),
          tone: NoticeTone.problem,
        );
      }
    }
  }

  Future<void> _openGroupChat(
    int projectId,
    Future<void> Function() refresh,
  ) async {
    if (_openingChat) return;
    setState(() => _openingChat = true);
    try {
      final conv = objectOf(
        await widget.auth.request(
          '/api/v1/chat/projects/$projectId/conversation',
          method: 'POST',
        ),
      );
      final convId = chatId(conv);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ChatThreadScreen(
            auth: widget.auth,
            id: convId,
            realtime: widget.realtime,
          ),
        ),
      );
      if (mounted) await refresh();
    } catch (error) {
      if (mounted) {
        showAppFeedbackSnackBar(
          context,
          errorText(error),
          tone: NoticeTone.problem,
        );
      }
    } finally {
      if (mounted) setState(() => _openingChat = false);
    }
  }

  @override
  Widget build(BuildContext context) => RemotePage<_ProjectData>(
    title: context.tr('Đồ án'),
    showHeading: widget.showHeading,
    revision: widget.revision,
    load: _load,
    content: (context, data, refresh) {
      final project = data.project;
      final team = data.team;
      final current =
          project != null && data.overview?.project?.id == idOf(project)
          ? data.overview?.project
          : null;
      final majors = project != null && project['majors'] is List
          ? recordsOf(project['majors'])
          : const <Json>[];
      final activeSupAssigns = data.supervisorAssignments.where((a) {
        final st = textOf(a, 'status', '').toUpperCase();
        return a['endedAt'] == null && st != 'ENDED' && st != 'REVOKED';
      }).toList();
      String primarySupFromAssign = '';
      String mentorFromAssign = '';
      for (final a in activeSupAssigns) {
        final type = textOf(a, 'assignmentType', '').toUpperCase();
        final name = textOf(a, 'supervisorName', '');
        if (name.isEmpty) continue;
        if (type == 'DISCIPLINE_MENTOR' || a['isPrimary'] == false) {
          mentorFromAssign = name;
        } else {
          primarySupFromAssign = name;
        }
      }
      final resolvedSupervisor =
          (primarySupFromAssign.isNotEmpty ? primarySupFromAssign : null) ??
          current?.supervisorName ??
          (project != null
              ? textOf(
                  project,
                  'supervisorName',
                  textOf(
                    project,
                    'primarySupervisorName',
                    project['supervisor'] is Json
                        ? textOf(project['supervisor'] as Json, 'name', '')
                        : '',
                  ),
                )
              : '');
      final resolvedMentor = mentorFromAssign.isNotEmpty
          ? mentorFromAssign
          : (data.roleContext?.disciplineMentorName ?? '');
      final majorById = <int, String>{
        for (final m in majors)
          if (((m['majorId'] ?? m['id']) as num?) != null)
            ((m['majorId'] ?? m['id']) as num).toInt():
                textOf(m, 'majorCode', textOf(m, 'code', '')).isNotEmpty
                ? '${textOf(m, 'majorCode', textOf(m, 'code', ''))} · ${textOf(m, 'majorName', textOf(m, 'name', ''))}'
                : textOf(m, 'majorName', textOf(m, 'name', '')),
      };
      double? resolvedProgress = current?.progressPercentage;
      if (resolvedProgress == null && project != null) {
        final rawPct = project['progressPercentage'];
        if (rawPct is num && rawPct.isFinite) {
          resolvedProgress = rawPct.clamp(0, 100).toDouble();
        } else if (data.progress.isNotEmpty) {
          var done = 0;
          var total = 0;
          for (final row in data.progress) {
            done += (row['doneTasks'] as num?)?.toInt() ?? 0;
            total += (row['totalTasks'] as num?)?.toInt() ?? 0;
          }
          if (total > 0) resolvedProgress = (done * 100.0) / total;
        }
      }
      final projectStatus = project == null
          ? ''
          : textOf(project, 'status', '').toUpperCase();
      final isPreActive =
          projectStatus.isNotEmpty &&
          !const {
            'ACTIVE',
            'FINAL_SUBMISSION',
            'COMPLETED',
            'ARCHIVED',
          }.contains(projectStatus);
      Future<void> open(Widget screen, String title) async {
        await Navigator.push(
          context,
          AppPageRoute<void>(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(title)),
              body: screen,
            ),
          ),
        );
        if (mounted) await refresh();
      }

      final members = team != null && team['members'] is List
          ? recordsOf(team['members'])
          : const <Json>[];
      Future<void> openGates() async {
        if (project == null) return;
        await Navigator.push(
          context,
          AppPageRoute<void>(
            builder: (_) => GateTimelineScreen(
              auth: widget.auth,
              projectId: idOf(project),
              onChanged: widget.onChanged,
            ),
          ),
        );
        if (mounted) await refresh();
      }

      return [
        if (project == null) ...[
          const EmptyStateCard(
            icon: Icons.folder_open_outlined,
            tone: StatusTone.primary,
            title: 'Chưa có đồ án. Hoàn tất đăng ký trên web; dữ liệu sẽ được cập nhật tại đây.',
            subtitle: 'Sau khi được phê duyệt đề tài, các mốc tiến độ, lịch họp và công việc sẽ đồng bộ tự động.',
          ),
          const SizedBox(height: 20),
          const SectionHeader('Nhóm thực hiện', icon: Icons.groups_outlined),
          const SizedBox(height: 10),
          if (team == null)
            const EmptyStateCard(
              icon: Icons.group_add_outlined,
              tone: StatusTone.info,
              title: 'Bạn chưa có nhóm trong học kỳ hiện tại. Xem lời mời trong Hộp thư.',
            )
          else
            ..._buildTeamWidgets(context, team, members, majorById),
        ] else ...[
          // V1 Compact Project Hub Header (08_project)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusBadge(
                    textOf(project, 'code'),
                    tone: StatusTone.primary,
                  ),
                  StatusBadge(
                    statusText(project['status']),
                    tone: StatusBadge.toneForStatus(
                      project['status'] as String?,
                    ),
                  ),
                  for (final major in majors)
                    Builder(
                      builder: (_) {
                        final mCode = textOf(
                          major,
                          'majorCode',
                          textOf(major, 'code', ''),
                        );
                        final mLabel = mCode.isNotEmpty
                            ? mCode
                            : textOf(
                                major,
                                'majorName',
                                textOf(major, 'name', ''),
                              );
                        if (mLabel.isEmpty) return const SizedBox.shrink();
                        return MajorTag(mLabel, code: mCode);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                textOf(project, 'title'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.35,
                  color: context.pmsText,
                ),
              ),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: context.pmsSurface,
                  borderRadius: BorderRadius.circular(
                    AcademicTokens.radiusCard,
                  ),
                  border: Border.all(color: context.pmsBorder),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      InitialsAvatar(
                        name: resolvedSupervisor.trim().isNotEmpty
                            ? resolvedSupervisor
                            : textOf(project, 'code', 'GV'),
                        size: 40,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              resolvedSupervisor.trim().isNotEmpty
                                  ? resolvedSupervisor
                                  : 'Chưa phân công GVHD',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: context.pmsText,
                              ),
                            ),
                            Text(
                              [
                                'GVHD chính',
                                if (resolvedMentor.isNotEmpty)
                                  '${textOf(project, 'trackCode', '').toUpperCase() == 'IT_MKT' ? 'Mentor MKT' : 'Mentor phụ'}: $resolvedMentor',
                                if (members.isNotEmpty)
                                  '${members.length} thành viên',
                              ].join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: context.pmsTextMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (members.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        SizedBox(
                          width: (members.take(3).length * 22 + 14).toDouble(),
                          height: 32,
                          child: Stack(
                            children: [
                              for (var i = 0; i < members.take(3).length; i++)
                                Positioned(
                                  left: i * 20.0,
                                  child: InitialsAvatar(
                                    name: textOf(members[i], 'fullName', 'SV'),
                                    size: 30,
                                    highlighted: members[i]['isLeader'] == true,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        key: const Key('project-hero-chat-btn'),
                        tooltip: 'Mở chat nhóm đồ án',
                        onPressed: _openingChat
                            ? null
                            : () => _openGroupChat(idOf(project), refresh),
                        icon: _openingChat
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.chat_bubble_outline, size: 19),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (isPreActive) ...[
            const SizedBox(height: 12),
            const AcademicNotice(
              tone: NoticeTone.waiting,
              title: 'Đồ án chưa kích hoạt thực thi',
              message: 'Các thao tác Đợt làm việc, Công việc, Cuộc họp và Báo cáo sẽ tự động mở khóa ngay khi đồ án chuyển sang trạng thái Đang thực hiện.',
            ),
          ],
          const SizedBox(height: 14),
          // V1 3-Tab Project Hub Switcher (Tiến độ | Hồ sơ | Nhóm)
          PmsV1UnderlineTabs(
            key: const Key('project-hub-v1-tabs'),
            labels: const ['Tiến độ', 'Hồ sơ', 'Nhóm'],
            selectedIndex: _hubTab,
            badgeCounts: [
              null,
              data.recentFiles.isNotEmpty ? data.recentFiles.length : null,
              members.isNotEmpty ? members.length : null,
            ],
            onSelected: (index) => setState(() => _hubTab = index),
          ),
          const SizedBox(height: 16),
          if (_hubTab == 0) ...[
            // TAB 0: TIẾN ĐỘ (Roadmap stepper + execution list + milestones)
            PmsV1Section(
              title: 'Lộ trình đồ án',
              action: TextButton(
                onPressed: openGates,
                style: TextButton.styleFrom(
                  minimumSize: const Size(AcademicTokens.minTouch, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(context.tr('Chi tiết')),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PmsV1Stepper(
                    steps: _buildStageSteps(
                      projectStatus,
                      data.milestones,
                      data.gateTimeline,
                      openGates,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: context.pmsBorder),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (resolvedProgress != null) ...[
                        AcademicProgressRing(
                          key: const Key('project-hero-progress-ring'),
                          progress: resolvedProgress / 100,
                          size: 56,
                          strokeWidth: 5.5,
                          color: resolvedProgress >= 100
                              ? AppColors.confirm
                              : AppColors.primary,
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: resolvedProgress == null
                            ? Text(
                                'Chưa đủ dữ liệu tiến độ.',
                                style: TextStyle(color: context.pmsTextMuted),
                              )
                            : ProgressBarRow(
                                label: 'Hoàn thành công việc',
                                valueLabel: '${resolvedProgress.round()}%',
                                progress: resolvedProgress / 100,
                                color: resolvedProgress >= 100
                                    ? AppColors.confirm
                                    : AppColors.primary,
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            PmsV1Section(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  PmsV1HairlineRow(
                    title: 'Báo cáo & phản hồi',
                    subtitle: 'Nộp gọn & xem nhận xét GVHD',
                    leadingIcon: Icons.fact_check_outlined,
                    onTap: () => open(
                      ActivityScreen(
                        auth: widget.auth,
                        projectId: idOf(project),
                        meetings: false,
                        onChanged: widget.onChanged,
                      ),
                      'Báo cáo & phản hồi',
                    ),
                  ),
                  PmsV1HairlineRow(
                    title: context.tr('Lịch họp'),
                    subtitle: 'Điểm danh & phòng video',
                    leadingIcon: Icons.event_outlined,
                    onTap: () => open(
                      ActivityScreen(
                        auth: widget.auth,
                        projectId: idOf(project),
                        meetings: true,
                        onChanged: widget.onChanged,
                      ),
                      context.tr('Lịch họp'),
                    ),
                  ),
                  PmsV1HairlineRow(
                    key: const Key('project-weekly-focus-action'),
                    title: 'Trọng tâm tuần',
                    subtitle: 'Ghim đầu việc ưu tiên',
                    leadingIcon: Icons.star_outline_rounded,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => WeeklyFocusScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  PmsV1HairlineRow(
                    key: const Key('project-broadcasts-action'),
                    title: 'Mốc kiểm tra chung',
                    subtitle: 'Yêu cầu từ GVHD & cố vấn',
                    leadingIcon: Icons.campaign_outlined,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => ProjectBroadcastsScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  PmsV1HairlineRow(
                    title: 'Hành động sau họp',
                    subtitle: 'Việc cần chốt sau cuộc họp',
                    leadingIcon: Icons.checklist_outlined,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => ActionItemsScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  PmsV1HairlineRow(
                    title: 'Bàn giao cuối kỳ',
                    subtitle: 'Xác nhận & nộp EduNext',
                    leadingIcon: Icons.verified_user_outlined,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => FinalLockScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  PmsV1HairlineRow(
                    title: 'Kết quả đồ án (FAP)',
                    subtitle: 'Tra cứu trên cổng FAP chính thức',
                    leadingIcon: Icons.school_outlined,
                    showDivider: false,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => StudentResultScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SectionHeader(
              'Mốc tiến độ',
              icon: Icons.flag_outlined,
              trailing: Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusBadge('${data.milestones.length} mốc'),
                  if (projectStatus == 'ACTIVE' &&
                      (data.roleContext?.isPrimarySupervisor == true ||
                          data.roleContext?.isLeadDepartmentStaff == true))
                    TextButton.icon(
                      key: const Key('project-create-milestone-btn'),
                      onPressed: () =>
                          _openCreateMilestoneSheet(idOf(project), refresh),
                      icon: const Icon(Icons.add, size: 17),
                      label: const Text('Tạo mốc'),
                    ),
                ],
              ),
            ),
            if (data.milestones.isNotEmpty) ...[
              const SizedBox(height: 8),
              Material(
                type: MaterialType.transparency,
                child: HorizontalChoices(
                  children: [
                    for (final entry in {
                      '': context.tr('Tất cả'),
                      'READY_TO_CLOSE': 'Chờ chốt mốc',
                      'IN_PROGRESS': 'Đang chạy',
                      'COMPLETED': 'Đã xong',
                    }.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: _milestoneStatusFilter == entry.key,
                        onSelected: (_) =>
                            setState(() => _milestoneStatusFilter = entry.key),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            if (data.milestones.isEmpty)
              const EmptyStateCard(
                icon: Icons.flag_outlined,
                title: 'Đồ án chưa có mốc tiến độ.',
                subtitle: 'Các mốc kiểm tra sẽ hiển thị sau khi được khởi tạo.',
              ),
            for (final milestone in data.milestones.where((m) {
              if (_milestoneStatusFilter.isEmpty) return true;
              final st = textOf(m, 'status', '').toUpperCase();
              final mp = _milestoneProgressRow(data.progress, idOf(m));
              final totalT = (mp?['totalTasks'] as num?)?.toInt() ?? 0;
              final doneT = (mp?['doneTasks'] as num?)?.toInt() ?? 0;
              final readyToClose =
                  totalT > 0 &&
                  doneT >= totalT &&
                  st != 'COMPLETED' &&
                  st != 'DONE';
              if (_milestoneStatusFilter == 'READY_TO_CLOSE') {
                return readyToClose || st == 'READY_TO_CLOSE';
              }
              return st == _milestoneStatusFilter;
            }))
              Builder(
                builder: (context) {
                  final mProgress = _milestoneProgressRow(
                    data.progress,
                    idOf(milestone),
                  );
                  final pct = mProgress?['progressPercentage'] as num?;
                  final totalT =
                      (mProgress?['totalTasks'] as num?)?.toInt() ?? 0;
                  final doneT = (mProgress?['doneTasks'] as num?)?.toInt() ?? 0;
                  final st = textOf(milestone, 'status', '').toUpperCase();
                  final readyToClose =
                      totalT > 0 &&
                      doneT >= totalT &&
                      st != 'COMPLETED' &&
                      st != 'DONE';
                  return RecordTile(
                    title: textOf(milestone, 'title'),
                    icon: Icons.flag_outlined,
                    badge: statusText(milestone['status']),
                    badgeTone: StatusBadge.toneForStatus(
                      milestone['status'] as String?,
                    ),
                    secondaryBadge: readyToClose
                        ? 'Đã xong việc · Chưa chốt mốc'
                        : null,
                    secondaryBadgeTone: StatusTone.warning,
                    subtitle: 'Hạn: ${displayDate(milestone['dueDate'])}',
                    progress: pct == null ? null : (pct / 100).clamp(0.0, 1.0),
                    progressLabel: mProgress == null
                        ? null
                        : '$doneT/$totalT việc hoàn tất',
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => MilestoneScreen(
                            auth: widget.auth,
                            id: idOf(milestone),
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  );
                },
              ),
          ] else if (_hubTab == 1) ...[
            // TAB 1: HỒ SƠ (Recent files + Deliverables/Pinned + Gates + Handover + FAP + Description)
            if (data.recentFiles.isNotEmpty) ...[
              PmsV1HeadingRow(
                title: 'Tài liệu gần đây',
                trailingLabel: context.tr('Xem tất cả'),
                onTrailingTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ProjectTrackingScreen(
                        auth: widget.auth,
                        projectId: idOf(project),
                      ),
                    ),
                  );
                  if (mounted) await refresh();
                },
              ),
              const SizedBox(height: 8),
              for (final file in data.recentFiles)
                Builder(
                  builder: (context) {
                    final fid = idOf(file);
                    final fname = textOf(file, 'fileName', 'Tài liệu đính kèm');
                    final ct = file['contentType'] as String?;
                    final scan = file['scanStatus'] as String?;
                    return AcademicFileRow(
                      fileName: fname,
                      contentType: ct,
                      sizeBytes: file['sizeBytes'] as num?,
                      scanStatus: scan,
                      annotationBadge: buildAnnotationSummaryBadge(
                        data.fileAnnotationSummaries[fid],
                      ),
                      onTap: fid > 0
                          ? () => showSafeDocumentPreviewSheet(
                              context,
                              auth: widget.auth,
                              fileName: fname,
                              contentType: ct,
                              scanStatus: scan,
                              safePreviewPath:
                                  '/api/v1/files/$fid/safe-preview',
                              binaryDownloadPath: '/api/v1/files/$fid/download',
                              streamPdfFileId: fid,
                              onOpenDocumentAnnotations: (jump) async {
                                final changed =
                                    await showDocumentAnnotationsSheet(
                                      context,
                                      onJump: jump,
                                      auth: widget.auth,
                                      projectId: idOf(project),
                                      targetType: 'PROJECT_FILE',
                                      targetId: fid,
                                      documentTitle: fname,
                                    );
                                if (changed && mounted) await refresh();
                              },
                            )
                          : null,
                    );
                  },
                ),
              const SizedBox(height: 14),
            ],
            PmsV1Section(
              title: 'Kho hồ sơ & Cổng học vụ',
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
              child: Column(
                children: [
                  PmsV1HairlineRow(
                    title: 'Kho sản phẩm & Tài liệu',
                    subtitle: 'Tệp đồ án, biểu mẫu FLM & xem trước',
                    leadingIcon: Icons.folder_special_outlined,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => ProjectTrackingScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            initialTab: 'deliverables',
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  PmsV1HairlineRow(
                    title: 'Tài nguyên ghim',
                    subtitle: 'FLM, EduNext, Figma, Drive',
                    leadingIcon: Icons.push_pin_outlined,
                    onTap: () => Navigator.push(
                      context,
                      AppPageRoute<void>(
                        builder: (_) => PinnedResourcesScreen(
                          auth: widget.auth,
                          projectId: idOf(project),
                          readOnly: projectStatus != 'ACTIVE',
                        ),
                      ),
                    ),
                  ),
                  PmsV1HairlineRow(
                    title: 'Tiến trình Chặng 1–3',
                    subtitle: 'Minh chứng, rubric & nhận xét',
                    leadingIcon: Icons.flag_circle_outlined,
                    onTap: openGates,
                  ),
                  PmsV1HairlineRow(
                    title: 'Bàn giao cuối kỳ',
                    subtitle: 'Xác nhận phiên bản cuối & nộp EduNext',
                    leadingIcon: Icons.verified_user_outlined,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => FinalLockScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  PmsV1HairlineRow(
                    title: 'Kết quả đồ án (FAP)',
                    subtitle: 'Tra cứu trên cổng FAP chính thức',
                    leadingIcon: Icons.school_outlined,
                    showDivider: false,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => StudentResultScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Surface(
              padding: EdgeInsets.zero,
              child: ExpansionTile(
                key: const PageStorageKey('project-description'),
                leading: const Icon(
                  Icons.description_outlined,
                  color: AppColors.primary,
                ),
                title: const Text(
                  'Nội dung đồ án',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Mô tả, mục tiêu và kết quả dự kiến',
                  style: TextStyle(fontSize: 12.5, color: context.pmsTextMuted),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (textOf(project, 'trackCode', '').isNotEmpty)
                        StatusBadge(
                          'Tuyến ${statusText(project['trackCode'])}',
                          tone: StatusTone.primary,
                        ),
                      if (project['academicScope'] is Map &&
                          textOf(
                            objectOf(project['academicScope']),
                            'projectMode',
                            '',
                          ).isNotEmpty)
                        StatusBadge(
                          textOf(
                                    objectOf(project['academicScope']),
                                    'projectMode',
                                    '',
                                  ).toUpperCase() ==
                                  'INTERDISCIPLINARY'
                              ? 'Đồ án Liên ngành'
                              : 'Đồ án Đơn ngành',
                          tone: StatusTone.info,
                        ),
                      if (textOf(
                        project,
                        'defenseEligibilityStatus',
                        textOf(project, 'defenseEligibility', ''),
                      ).isNotEmpty)
                        StatusBadge(
                          'Điều kiện bảo vệ: ${statusText(project['defenseEligibilityStatus'] ?? project['defenseEligibility'])}',
                          tone: StatusBadge.toneForStatus(
                            (project['defenseEligibilityStatus'] ??
                                    project['defenseEligibility'])
                                as String?,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ContentSection('Tên đồ án', textOf(project, 'title')),
                  if (project['selectedTopic'] is Map) ...[
                    ContentSection(
                      'Đề tài gốc đã chọn',
                      '${textOf(objectOf(project['selectedTopic']), 'code', '')} ${textOf(objectOf(project['selectedTopic']), 'title', '')}'
                          .trim(),
                    ),
                  ],
                  for (final entry in const {
                    'description': 'Mô tả',
                    'objectives': 'Mục tiêu',
                    'problemStatement': 'Vấn đề cần giải quyết',
                    'expectedOutput': 'Kết quả dự kiến',
                    'integrationDeliverableSummary':
                        'Sản phẩm tích hợp liên ngành',
                    'mktAttributionLimits':
                        'Phạm vi & giới hạn đóng góp Marketing',
                  }.entries)
                    if (textOf(project, entry.key, '').trim().isNotEmpty)
                      ContentSection(
                        entry.value,
                        textOf(project, entry.key, ''),
                      ),
                  if (project['tags'] is List &&
                      (project['tags'] as List).isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in (project['tags'] as List))
                          StatusBadge(
                            t is Map ? textOf(objectOf(t), 'name', '') : '$t',
                            tone: StatusTone.neutral,
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('project-status-history-btn'),
                        onPressed: () =>
                            _openProjectHistorySheet(idOf(project)),
                        icon: const Icon(Icons.history_outlined, size: 17),
                        label: const Text('Lịch sử trạng thái'),
                      ),
                      if (data.roleContext?.isLeadDepartmentStaff == true)
                        OutlinedButton.icon(
                          key: const Key('project-defense-eligibility-btn'),
                          onPressed: () =>
                              _openDefenseEligibilitySheet(project, refresh),
                          icon: const Icon(
                            Icons.verified_user_outlined,
                            size: 17,
                          ),
                          label: const Text('Cập nhật điều kiện bảo vệ'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ] else ...[
            // TAB 2: NHÓM (Collaboration, Box Voting, Octo-AI, Team Roster)
            PmsV1Section(
              title: 'Cộng tác & Đánh giá nhóm',
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
              child: Column(
                children: [
                  PmsV1HairlineRow(
                    title: 'Kênh thảo luận',
                    subtitle: 'Kênh Chung, Kỹ thuật & Marketing',
                    leadingIcon: Icons.forum_outlined,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => ProjectChannelsScreen(
                          auth: widget.auth,
                          projectId: idOf(project),
                          projectTitle: textOf(project, 'title'),
                        ),
                      ),
                    ),
                  ),
                  PmsV1HairlineRow(
                    title: 'Quy ước nhóm',
                    subtitle: 'Cam kết & đồng thuận thành viên',
                    leadingIcon: Icons.handshake_outlined,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => WorkingAgreementScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  PmsV1HairlineRow(
                    key: const Key('project-decisions-action'),
                    title: 'Quyết định đồ án',
                    subtitle: 'Nhật ký bất biến từ họp & kênh chat',
                    leadingIcon: Icons.gavel_outlined,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => ProjectDecisionsScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            realtime: widget.realtime,
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  PmsV1HairlineRow(
                    title: 'Đánh giá chéo (Box Voting)',
                    subtitle: 'Phiếu kín 100 điểm & bầu Champion',
                    leadingIcon: Icons.star_half_outlined,
                    showDivider: false,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => PeerEvaluationScreen(
                            auth: widget.auth,
                            projectId: idOf(project),
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Surface(
              color: AppColors.assistantSubtle.withAlpha(140),
              borderColor: AppColors.assistantBorder,
              accentColor: AppColors.assistantPrimary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      OctoAiMascot(variant: OctoMascotVariant.header),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Trợ lý Octo-AI cho đồ án',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppColors.assistantDeep,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Soát hồ sơ, luyện bảo vệ & xem công bằng đóng góp.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: context.pmsTextSoft,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.assistantPrimary,
                            foregroundColor: AppColors.onNavy,
                            minimumSize: const Size(0, 44),
                          ),
                          onPressed: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => AiHomeScreen(
                                  auth: widget.auth,
                                  projectId: idOf(project),
                                ),
                              ),
                            );
                            if (mounted) await refresh();
                          },
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 17,
                          ),
                          label: const Text('Mở Octo-AI'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                          ),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => ContributionFairnessScreen(
                                auth: widget.auth,
                                projectId: idOf(project),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.balance_outlined, size: 17),
                          label: const Text('Đóng góp'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (data.supervisorAssignments.isNotEmpty) ...[
              const SizedBox(height: 18),
              SectionHeader(
                'Đội ngũ hướng dẫn & Cố vấn',
                icon: Icons.school_outlined,
                trailing: StatusBadge('${data.supervisorAssignments.length}'),
              ),
              const SizedBox(height: 10),
              for (final sup in data.supervisorAssignments)
                Builder(
                  builder: (_) {
                    final sName = textOf(sup, 'supervisorName', 'Giảng viên');
                    final isMentor =
                        textOf(sup, 'assignmentType', '').toUpperCase() ==
                            'DISCIPLINE_MENTOR' ||
                        sup['isPrimary'] == false;
                    final ended = sup['endedAt'] != null;
                    final majorLabel =
                        majorById[(sup['majorId'] as num?)?.toInt()];
                    return RecordTile(
                      title: sName,
                      leadingWidget: InitialsAvatar(
                        name: sName,
                        size: 38,
                        highlighted: !isMentor && !ended,
                      ),
                      badge: ended
                          ? 'Đã kết thúc'
                          : isMentor
                          ? (textOf(project, 'trackCode', '').toUpperCase() ==
                                    'IT_MKT'
                                ? 'Mentor MKT'
                                : 'Mentor chuyên ngành')
                          : 'GVHD Chính',
                      badgeTone: ended
                          ? StatusTone.neutral
                          : isMentor
                          ? StatusTone.info
                          : StatusTone.primary,
                      subtitle: [
                        if (majorLabel != null && majorLabel.isNotEmpty)
                          majorLabel,
                        if (sup['assignedAt'] != null)
                          'Từ ${displayDate(sup['assignedAt'])}',
                        if (ended) 'Đến ${displayDate(sup['endedAt'])}',
                        if (textOf(sup, 'endReason', '').isNotEmpty)
                          'Lý do: ${textOf(sup, 'endReason')}',
                      ].join(' · '),
                    );
                  },
                ),
            ],
            const SizedBox(height: 18),
            const SectionHeader('Nhóm thực hiện', icon: Icons.groups_outlined),
            const SizedBox(height: 10),
            if (team == null)
              const EmptyStateCard(
                icon: Icons.group_add_outlined,
                tone: StatusTone.info,
                title: 'Bạn chưa có nhóm trong học kỳ hiện tại. Xem lời mời trong Hộp thư.',
              )
            else
              ..._buildTeamWidgets(context, team, members, majorById),
          ],
        ],
      ];
    },
  );

  List<Widget> _buildTeamWidgets(
    BuildContext context,
    Json team,
    List<Json> members,
    Map<int, String> majorById,
  ) => [
    Surface(
      child: Row(
        children: [
          InitialsAvatar(name: textOf(team, 'name'), size: 44, isGroup: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  textOf(team, 'name'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      textOf(team, 'code'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: context.pmsTextMuted,
                      ),
                    ),
                    StatusBadge(
                      statusText(team['status']),
                      tone: StatusBadge.toneForStatus(
                        team['status'] as String?,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    const SizedBox(height: 10),
    for (final member in members)
      Builder(
        builder: (context) {
          final fullName = textOf(member, 'fullName');
          final isLeader = member['isLeader'] == true;
          final mId = (member['majorId'] as num?)?.toInt();
          final majorText =
              textOf(
                member,
                'majorCode',
                textOf(member, 'majorName', ''),
              ).isNotEmpty
              ? textOf(member, 'majorCode', textOf(member, 'majorName', ''))
              : (mId != null ? (majorById[mId] ?? '') : '');
          final qual = textOf(member, 'qualificationStatus', '');
          final sub = [
            if (textOf(member, 'studentCode', '').isNotEmpty)
              textOf(member, 'studentCode'),
            if (majorText.isNotEmpty) majorText,
            if (textOf(member, 'email', '').isNotEmpty) textOf(member, 'email'),
          ].join(' · ');
          return RecordTile(
            title: fullName,
            leadingWidget: InitialsAvatar(
              name: fullName,
              size: 40,
              highlighted: isLeader,
            ),
            badge: isLeader ? 'Trưởng nhóm' : context.tr('Thành viên'),
            badgeTone: isLeader ? StatusTone.primary : StatusTone.neutral,
            secondaryBadge: qual.isNotEmpty ? statusText(qual) : null,
            secondaryBadgeTone: StatusBadge.toneForStatus(qual),
            subtitle: sub.isEmpty
                ? (isLeader ? 'Trưởng nhóm đồ án' : 'Thành viên đồ án')
                : sub,
          );
        },
      ),
  ];
}

Json? _milestoneProgressRow(List<Json> progress, int milestoneId) {
  for (final row in progress) {
    if (row['milestoneId'] == milestoneId && row['progressPercentage'] is num) {
      return row;
    }
  }
  return null;
}

class TeamDetailScreen extends StatelessWidget {
  const TeamDetailScreen({super.key, required this.auth, required this.id});
  final AuthController auth;
  final int id;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Chi tiết nhóm')),
    body: RemotePage<Json>(
      title: 'Nhóm thực hiện',
      showHeading: false,
      load: () async {
        final team = await auth.getJson('/api/v1/teams/$id');
        recordsOf(team['members']);
        return team;
      },
      content: (context, team, refresh) {
        final members = recordsOf(team['members']);
        final desc = textOf(team, 'description', '');
        return [
          NavyHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      textOf(team, 'code'),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.amber,
                      ),
                    ),
                    StatusBadge(
                      statusText(team['status']),
                      tone: StatusBadge.toneForStatus(
                        team['status'] as String?,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  textOf(team, 'name'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onNavy,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${members.length} thành viên',
                  style: const TextStyle(color: AppColors.onNavyMuted),
                ),
              ],
            ),
          ),
          if (desc.isNotEmpty) ...[
            const SizedBox(height: 14),
            Surface(child: ContentSection('Giới thiệu', desc)),
          ],
          const SizedBox(height: 20),
          SectionHeader(
            'Thành viên nhóm',
            icon: Icons.groups_outlined,
            trailing: StatusBadge('${members.length} người'),
          ),
          const SizedBox(height: 10),
          for (final member in members)
            Builder(
              builder: (context) {
                final fullName = textOf(member, 'fullName');
                final isLeader = member['isLeader'] == true;
                final memberMeta = [
                  textOf(member, 'studentCode', ''),
                  textOf(member, 'majorCode', textOf(member, 'majorName', '')),
                  textOf(member, 'email', ''),
                ].where((p) => p.isNotEmpty).join(' · ');
                return RecordTile(
                  title: fullName,
                  leadingWidget: InitialsAvatar(
                    name: fullName,
                    size: 40,
                    highlighted: isLeader,
                  ),
                  badge: isLeader ? 'Trưởng nhóm' : context.tr('Thành viên'),
                  badgeTone: isLeader ? StatusTone.primary : StatusTone.neutral,
                  subtitle: memberMeta.isEmpty
                      ? (isLeader ? 'Trưởng nhóm đồ án' : 'Thành viên đồ án')
                      : memberMeta,
                );
              },
            ),
        ];
      },
    ),
  );
}

class MilestoneScreen extends StatefulWidget {
  const MilestoneScreen({
    super.key,
    required this.auth,
    required this.id,
    required this.onChanged,
  });
  final AuthController auth;
  final int id;
  final VoidCallback onChanged;

  @override
  State<MilestoneScreen> createState() => _MilestoneScreenState();
}

class _MilestoneScreenState extends State<MilestoneScreen> {
  int _revision = 0;
  bool _saving = false;
  String? _notice;
  bool _failed = false;

  Future<({Json milestone, Json? progressRow, ProjectRoleContext? roleCtx})>
  _load() async {
    final milestone = await widget.auth.getJson(
      '/api/v1/milestones/${widget.id}',
    );
    final pid = (milestone['projectId'] as num?)?.toInt() ?? 0;
    Json? progressRow;
    ProjectRoleContext? roleCtx;
    if (pid > 0) {
      final extra = await Future.wait<Object?>([
        widget.auth
            .request('/api/v1/milestones/project/$pid/progress')
            .catchError((_) => null),
        ProjectRoleContext.resolve(
          widget.auth,
          pid,
        ).catchError((_) => ProjectRoleContext(projectId: pid)),
      ]);
      if (extra[0] is List) {
        progressRow = _milestoneProgressRow(recordsOf(extra[0]), widget.id);
      }
      if (extra[1] is ProjectRoleContext) {
        roleCtx = extra[1] as ProjectRoleContext;
      }
    }
    return (milestone: milestone, progressRow: progressRow, roleCtx: roleCtx);
  }

  Future<void> _quickComplete(Json milestone) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/milestones/${widget.id}',
        method: 'PUT',
        body: {
          'title': textOf(milestone, 'title'),
          'description': milestone['description'],
          'startDate': milestone['startDate'],
          'dueDate': milestone['dueDate'],
          'sortOrder': (milestone['sortOrder'] as num?)?.toInt() ?? 1,
          'status': 'COMPLETED',
          if (milestone['concurrencyToken'] != null)
            'concurrencyToken': milestone['concurrencyToken'],
        },
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã chốt hoàn thành mốc tiến độ.';
          _revision++;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(e);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mốc tiến độ')),
    body:
        RemotePage<
          ({Json milestone, Json? progressRow, ProjectRoleContext? roleCtx})
        >(
          title: 'Mốc tiến độ',
          showHeading: false,
          revision: _revision,
          load: _load,
          content: (context, data, refresh) {
            final milestone = data.milestone;
            final progressRow = data.progressRow;
            final desc = textOf(milestone, 'description', '');
            final deps = milestone['dependencies'] is List
                ? recordsOf(milestone['dependencies'])
                : const <Json>[];
            final pct = (progressRow?['progressPercentage'] as num?)
                ?.toDouble();
            final doneTasks = (progressRow?['doneTasks'] as num?)?.toInt();
            final totalTasks = (progressRow?['totalTasks'] as num?)?.toInt();
            final status = textOf(milestone, 'status', '').toUpperCase();
            final canManage =
                data.roleCtx?.isPrimarySupervisor == true ||
                data.roleCtx?.isLeadDepartmentStaff == true;
            return [
              if (_notice != null) ...[
                FeedbackBanner(_notice!, failed: _failed),
                const SizedBox(height: 12),
              ],
              NavyHeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusBadge(
                          statusText(milestone['status']),
                          tone: StatusBadge.toneForStatus(
                            milestone['status'] as String?,
                          ),
                        ),
                        if (milestone['sortOrder'] != null)
                          StatusBadge(
                            'Mốc thứ ${milestone['sortOrder']}',
                            tone: StatusTone.neutral,
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      textOf(milestone, 'title'),
                      style: const TextStyle(
                        fontSize: 20,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onNavy,
                      ),
                    ),
                  ],
                ),
              ),
              if (pct != null) ...[
                const SizedBox(height: 14),
                Surface(
                  child: ProgressBarRow(
                    label: doneTasks != null && totalTasks != null
                        ? 'Tiến độ ($doneTasks/$totalTasks việc hoàn tất)'
                        : 'Tiến độ mốc',
                    valueLabel: '${pct.round()}%',
                    progress: (pct / 100).clamp(0.0, 1.0),
                    color: pct >= 100 ? AppColors.confirm : AppColors.primary,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              InfoMetaGrid(
                items: [
                  InfoMetaItem(
                    label: 'Ngày bắt đầu',
                    value: displayDate(milestone['startDate']),
                    icon: Icons.play_circle_outline,
                    tone: StatusTone.info,
                  ),
                  InfoMetaItem(
                    label: context.tr('Hạn hoàn thành'),
                    value: displayDate(milestone['dueDate']),
                    icon: Icons.event_outlined,
                    tone: StatusTone.primary,
                  ),
                  if (textOf(milestone, 'createdByFullName', '').isNotEmpty)
                    InfoMetaItem(
                      label: 'Người tạo',
                      value: textOf(milestone, 'createdByFullName'),
                      icon: Icons.person_outline,
                      tone: StatusTone.neutral,
                    ),
                ],
              ),
              if (desc.isNotEmpty) ...[
                const SizedBox(height: 14),
                Surface(child: ContentSection('Mô tả mốc tiến độ', desc)),
              ],
              if (deps.isNotEmpty) ...[
                const SizedBox(height: 16),
                SectionHeader(
                  'Phụ thuộc mốc trước',
                  icon: Icons.account_tree_outlined,
                  trailing: StatusBadge('${deps.length}'),
                ),
                const SizedBox(height: 8),
                for (final d in deps)
                  RecordTile(
                    title: textOf(d, 'dependsOnTitle', 'Mốc tiến độ liên quan'),
                    icon: Icons.link_outlined,
                    badge: humanizeDependencyType(
                      textOf(d, 'dependencyType', 'FINISH_TO_START'),
                    ),
                    badgeTone: StatusTone.info,
                    subtitle: textOf(d, 'dependsOnStatus', '').isNotEmpty
                        ? 'Trạng thái: ${statusText(d['dependsOnStatus'])}'
                        : '',
                  ),
              ],
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.check_box_outlined),
                    label: const Text('Xem công việc trong mốc'),
                    onPressed: () async {
                      final milestoneProjectId =
                          milestone['projectId'] is int &&
                              (milestone['projectId'] as int) > 0
                          ? milestone['projectId'] as int
                          : null;
                      await Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => Scaffold(
                            appBar: AppBar(
                              title: const Text('Công việc trong mốc'),
                            ),
                            body: TasksScreen(
                              auth: widget.auth,
                              showHeading: false,
                              projectId: milestoneProjectId,
                              milestoneId: widget.id,
                              onChanged: widget.onChanged,
                            ),
                          ),
                        ),
                      );
                      await refresh();
                    },
                  ),
                  if (canManage && status != 'COMPLETED' && status != 'DONE')
                    OutlinedButton.icon(
                      key: const Key('milestone-quick-complete-btn'),
                      onPressed: _saving
                          ? null
                          : () => _quickComplete(milestone),
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: Text(
                        _saving ? 'Đang chốt…' : 'Chốt hoàn thành mốc',
                      ),
                    ),
                ],
              ),
            ];
          },
        ),
  );
}
