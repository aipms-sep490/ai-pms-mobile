import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/network/offline_cache_store.dart';
import '../../core/realtime_hub_manager.dart';
import '../../core/routing/deep_link_router.dart';
import '../../ui/app_theme.dart';
import '../../ui/fptu_portal_sheet.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../ai/ai_screen.dart';
import '../auth/auth_controller.dart';
import '../calendar/calendar_screen.dart';
import '../gates_final/final_lock_screen.dart';
import '../gates_final/gate_timeline_screen.dart';
import '../peer_eval/champion_box_voting_screen.dart';
import '../profile/academic_profile_sheet.dart';
import '../results/student_result_screen.dart';
import '../workspace/inbox_screen.dart';
import '../workspace/project_quick_actions_screen.dart';
import '../workspace/report_editor_screen.dart';
import '../workspace/tasks_screen.dart';
import '../workspace/workspace_models.dart';
import 'dashboard_model.dart';
import 'portfolio_dashboard_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.auth,
    this.realtime,
    this.onOpenProject,
    this.onOpenDeadline,
    this.onChanged,
    this.revision = 0,
    this.showHeading = true,
  });

  final AuthController auth;
  final RealtimeHubManager? realtime;
  final VoidCallback? onOpenProject;
  final ValueChanged<DashboardDeadline>? onOpenDeadline;
  final VoidCallback? onChanged;
  final int revision;
  final bool showHeading;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  StudentDashboard? _data;
  List<Json> _nextActions = const [];
  Json? _gateTimeline;
  int? _selectedSemesterId;
  String _deadlineTab = 'all'; // 'urgent' | 'upcoming' | 'all'
  String? _nextActionsError;
  String? _error;
  DateTime? _offlineSavedAt;
  bool _loading = true;
  bool _showAllActions = false;
  bool _showAllDeadlines = false;
  bool _preferAdminView = false;
  int _loadVersion = 0;

  bool get _isStudent => widget.auth.user?.roles.contains('STUDENT') ?? false;

  @override
  void initState() {
    super.initState();
    if (_isStudent) {
      _load();
    } else {
      _loading = false;
    }
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision && _isStudent) {
      _load(refresh: true);
    }
  }

  @override
  void dispose() {
    _loadVersion++;
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    if (!_isStudent) return;
    final version = ++_loadVersion;
    final accountId = widget.auth.user?.id;
    if (refresh) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    String? nextActionsError;
    try {
      final dashPath = _selectedSemesterId != null
          ? '/api/v1/dashboards/student?semesterId=$_selectedSemesterId'
          : '/api/v1/dashboards/student';
      final results = await Future.wait<Object?>([
        widget.auth.getJson(dashPath),
        widget.auth.request('/api/v1/students/me/next-actions').catchError((
          Object e,
        ) {
          if (e is ApiException && e.statusCode == 404) return null;
          nextActionsError = errorText(e);
          return null;
        }),
      ]);
      final dashboardJson = results[0] as Json;
      final actionsJson = results[1] is Json ? results[1] as Json : null;
      final actions = actionsJson != null && actionsJson['items'] is List
          ? recordsOf(actionsJson['items'])
          : const <Json>[];

      // Enrich dashboard project with live Final Lock, Box Voting & Gate Timeline
      // when ACTIVE/FINAL_SUBMISSION so Journey Strip, KPIs & Priority Cards stay in sync.
      var enrichedDashboardJson = dashboardJson;
      Json? gateTimeline;
      final rawProj = dashboardJson['project'];
      if (rawProj is Json) {
        final pid = idOf(rawProj);
        final pStatus = textOf(rawProj, 'status', '').toUpperCase();
        final needsEnrich =
            pid > 0 &&
            (pStatus == 'ACTIVE' || pStatus == 'FINAL_SUBMISSION') &&
            rawProj['lockWorkflowStatus'] == null &&
            rawProj['boxVotingStatus'] == null;
        final needsTimeline =
            pid > 0 &&
            (pStatus == 'ACTIVE' ||
                pStatus == 'FINAL_SUBMISSION' ||
                pStatus == 'COMPLETED');
        if (needsEnrich || needsTimeline) {
          final live = await Future.wait<Object?>([
            if (needsEnrich)
              widget.auth
                  .request('/api/v1/projects/$pid/final-submission/lock-status')
                  .catchError((_) => null)
            else
              Future<Object?>.value(null),
            if (needsEnrich)
              widget.auth
                  .request(
                    '/api/v1/projects/$pid/peer-evaluations/rounds?page=1&pageSize=1',
                  )
                  .catchError((_) => null)
            else
              Future<Object?>.value(null),
            if (needsTimeline)
              widget.auth
                  .request('/api/v1/projects/$pid/review-gates/timeline')
                  .catchError((_) => null)
            else
              Future<Object?>.value(null),
          ]);
          final lockObj = live[0] is Map ? objectOf(live[0]) : null;
          final roundsObj = live[1] is Map ? objectOf(live[1]) : null;
          gateTimeline = live[2] is Map ? objectOf(live[2]) : null;
          if (needsEnrich) {
            final roundItems = roundsObj != null && roundsObj['items'] is List
                ? recordsOf(roundsObj['items'])
                : const <Json>[];
            final latestRound = roundItems.isNotEmpty ? roundItems.first : null;
            final roundStatus = latestRound == null
                ? ''
                : textOf(latestRound, 'status', '').toUpperCase();
            final lockBoxStatus = lockObj != null
                ? textOf(lockObj, 'boxVotingStatus', '').toUpperCase()
                : '';
            final myBallotDone =
                latestRound != null &&
                (latestRound['hasSubmitted'] == true ||
                    latestRound['hasVoted'] == true ||
                    textOf(latestRound, 'myStatus', '').toUpperCase() ==
                        'SUBMITTED');
            final hasActionVoting = actions.any(
              (a) => textOf(a, 'kind', '').toUpperCase().contains('PEER'),
            );
            final boxVotingNeedsAction =
                !myBallotDone &&
                (roundStatus == 'OPEN' ||
                    lockBoxStatus == 'OPEN' ||
                    hasActionVoting);
            final lockStatus = lockObj != null
                ? textOf(
                    lockObj,
                    'lockWorkflowStatus',
                    textOf(lockObj, 'status', ''),
                  )
                : '';
            final receiptObj = lockObj?['edunextReceipt'] is Map
                ? objectOf(lockObj!['edunextReceipt'])
                : null;
            final hasEdunext =
                lockObj != null &&
                (lockObj['edunextSubmittedAt'] != null ||
                    textOf(lockObj, 'edunextSubmissionUrl', '').isNotEmpty ||
                    (receiptObj != null &&
                        (receiptObj['submittedAt'] != null ||
                            textOf(
                              receiptObj,
                              'submissionUrl',
                              '',
                            ).isNotEmpty ||
                            textOf(receiptObj, 'receiptCode', '').isNotEmpty)));
            enrichedDashboardJson = {
              ...dashboardJson,
              'project': {
                ...rawProj,
                if (boxVotingNeedsAction) 'boxVotingStatus': 'OPEN',
                if (lockStatus.isNotEmpty) 'lockWorkflowStatus': lockStatus,
                if (hasEdunext) 'edunextSubmittedAt': 'SYNCED',
              },
            };
          }
        }
      }
      final dashboard = StudentDashboard.fromJson(enrichedDashboardJson);
      if (!mounted ||
          version != _loadVersion ||
          accountId != widget.auth.user?.id) {
        return;
      }
      OfflineCacheStore.instance.save(accountId, 'student_dashboard', 'home', {
        'dashboard': enrichedDashboardJson,
        'nextActions': actions,
        'gateTimeline': ?gateTimeline,
      });
      setState(() {
        _data = dashboard;
        _nextActions = actions;
        _gateTimeline = gateTimeline;
        _nextActionsError = nextActionsError;
        _error = null;
        _offlineSavedAt = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted ||
          version != _loadVersion ||
          accountId != widget.auth.user?.id) {
        return;
      }
      if (OfflineCacheStore.isNetworkOfflineError(error)) {
        final cached = OfflineCacheStore.instance.read(
          accountId,
          'student_dashboard',
          'home',
        );
        if (cached != null && cached.data is Json) {
          try {
            final map = cached.data as Json;
            final parsedDashboard = StudentDashboard.fromJson(
              objectOf(map['dashboard']),
            );
            setState(() {
              _data = parsedDashboard;
              _nextActions = map['nextActions'] is List
                  ? recordsOf(map['nextActions'])
                  : const <Json>[];
              _offlineSavedAt = cached.savedAtUtc;
              _error = null;
              _loading = false;
            });
            return;
          } catch (_) {
            OfflineCacheStore.instance.wipeUser(accountId);
          }
        }
      }
      setState(() {
        _offlineSavedAt = null;
        _error = error is ApiException
            ? errorText(error)
            : 'Không thể tải tổng quan. Vui lòng thử lại.';
        _loading = false;
        if (error is ApiException &&
            [401, 403, 404].contains(error.statusCode)) {
          OfflineCacheStore.instance.wipeUser(accountId);
          _data = null;
          _nextActions = const [];
          _nextActionsError = null;
        }
      });
    }
  }

  Future<void> _openNextAction(Json item) async {
    await DeepLinkRouter.openNextAction(
      context,
      widget.auth,
      item,
      widget.onChanged ?? () {},
      currentProjectId: _data?.project?.id,
      onOpenProject: widget.onOpenProject,
      realtime: widget.realtime,
    );
    if (mounted) await _load(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: _isStudent ? _overview() : _unsupportedRole(),
      ),
    );
  }

  Future<void> _openCalendar() async {
    await Navigator.push(
      context,
      AppPageRoute<void>(
        builder: (_) => CalendarScreen(
          auth: widget.auth,
          realtime: widget.realtime,
          onChanged: widget.onChanged ?? () {},
        ),
      ),
    );
    if (mounted && _isStudent) await _load(refresh: true);
  }

  Future<void> _openTasks({String initialFilter = 'all'}) async {
    final project = _data?.project;
    await Navigator.push(
      context,
      AppPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Công việc')),
          body: TasksScreen(
            auth: widget.auth,
            projectId: project?.id,
            projectTitle: project?.title,
            initialFilter: initialFilter,
            showHeading: false,
            onChanged: widget.onChanged ?? () {},
          ),
        ),
      ),
    );
    if (mounted && _isStudent) await _load(refresh: true);
  }

  Future<void> _openInbox() async {
    await Navigator.push(
      context,
      AppPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Hộp thư & Thông báo')),
          body: InboxScreen(
            auth: widget.auth,
            realtime: widget.realtime,
            onChanged: widget.onChanged ?? () {},
            showHeading: false,
          ),
        ),
      ),
    );
    if (mounted && _isStudent) await _load(refresh: true);
  }

  Future<void> _handleJourneyStepTap(
    DashboardProject project,
    int stepIndex,
    int activeIdx,
  ) async {
    if (stepIndex > activeIdx) {
      final (title, requirement) = switch (stepIndex) {
        1 => (
          'Mốc 1–4 chưa mở',
          'Đồ án cần được phê duyệt đề cương và chuyển sang trạng thái Đang thực hiện (ACTIVE) để mở Mốc 1–4.',
        ),
        2 => (
          'Voting chưa mở',
          'GVHD Chính sẽ mở đợt Champion Box Voting sau khi hoàn tất Mốc 4.',
        ),
        3 => (
          'Xác nhận chưa mở',
          'Cả nhóm cần hoàn tất Voting rồi Trưởng nhóm gửi gói bàn giao cuối kỳ.',
        ),
        _ => (
          'Nộp bài chưa mở',
          'Bước nộp bài lên cổng EduNext mở ngay sau khi Mentor MKT (nếu liên ngành) và GVHD Chính xác nhận phiên bản cuối.',
        ),
      };
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheet) => KeyboardSafeSheet(
          title: title,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AcademicNotice(tone: NoticeTone.waiting, message: requirement),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => Navigator.pop(sheet),
                child: const Text('Đã hiểu'),
              ),
            ],
          ),
        ),
      );
      return;
    }

    switch (stepIndex) {
      case 0:
        widget.onOpenProject?.call();
      case 1:
        await Navigator.push(
          context,
          AppPageRoute<void>(
            builder: (_) => GateTimelineScreen(
              auth: widget.auth,
              projectId: project.id,
              onChanged: widget.onChanged,
            ),
          ),
        );
        if (mounted) await _load(refresh: true);
      case 2:
        await Navigator.push(
          context,
          AppPageRoute<void>(
            builder: (_) => PeerEvaluationScreen(
              auth: widget.auth,
              projectId: project.id,
              onChanged: widget.onChanged ?? () {},
            ),
          ),
        );
        if (mounted) await _load(refresh: true);
      case 3:
      case 4:
        await Navigator.push(
          context,
          AppPageRoute<void>(
            builder: (_) => FinalLockScreen(
              auth: widget.auth,
              projectId: project.id,
              onChanged: widget.onChanged,
            ),
          ),
        );
        if (mounted) await _load(refresh: true);
    }
  }

  String _studentRoleSubtitle(StudentDashboard? dashboard) {
    final roleTitle = switch (dashboard?.isTeamLeader) {
      true => 'Trưởng nhóm',
      false => 'Thành viên',
      null => 'Sinh viên',
    };
    final scope =
        dashboard?.project?.code ??
        dashboard?.teamCode ??
        dashboard?.teamName ??
        '';
    return scope.trim().isNotEmpty ? '$roleTitle · $scope' : roleTitle;
  }

  Widget _overview() {
    final dashboard = _data;
    final userName = widget.auth.user?.fullName ?? '';
    final isMemberMode = dashboard?.isTeamLeader == false;
    final edgePad = AcademicTokens.edgePadding(context);
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      color: AppColors.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(edgePad, 14, edgePad, 28),
        children: [
          if (widget.showHeading) ...[
            Semantics(
              header: true,
              child: Text(
                'Tổng quan',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: 10),
          ],
          PmsV1RoleHeader(
            avatar: InitialsAvatar(
              name: userName,
              size: 44,
              highlighted: dashboard?.isTeamLeader == true,
            ),
            title: 'Xin chào, $userName',
            roleLabel: _studentRoleSubtitle(dashboard),
            subtitle: dashboard?.semesterName != null
                ? 'Học kỳ · ${dashboard!.semesterName!}'
                : null,
            onPickRole: (dashboard?.currentSemesters.length ?? 0) > 1
                ? () => _pickSemester(dashboard!)
                : null,
            trailing: IconButton(
              key: const Key('refresh-dashboard-button'),
              tooltip: 'Làm mới tổng quan',
              onPressed: _loading ? null : () => _load(refresh: true),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: _loading
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: 'Đang cập nhật tổng quan',
                      ),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ),
          const SizedBox(height: 16),
          if (_loading && dashboard == null)
            const ShimmerSkeleton(itemCount: 3, includeHero: true),
          if (_offlineSavedAt != null) ...[
            OfflineCacheBanner(
              savedAtUtc: _offlineSavedAt!,
              retrying: _loading,
              onRetry: () => _load(refresh: true),
            ),
            const SizedBox(height: 16),
          ],
          if (_error != null) ...[_errorNotice(), const SizedBox(height: 18)],
          if (dashboard != null) ...[
            if (dashboard.project != null) ...[
              StaggeredFadeSlide(
                index: 0,
                child: _StudentJourneyStrip(
                  project: dashboard.project!,
                  onStepTap: (stepIdx, activeIdx) => _handleJourneyStepTap(
                    dashboard.project!,
                    stepIdx,
                    activeIdx,
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            ..._priorityNextActionWidgets(dashboard),
            if (isMemberMode && dashboard.project != null) ...[
              StaggeredFadeSlide(index: 1, child: _memberFocusCard(dashboard)),
              const SizedBox(height: 14),
            ] else ...[
              StaggeredFadeSlide(index: 1, child: _project(dashboard)),
              const SizedBox(height: 14),
            ],
            StaggeredFadeSlide(
              index: 2,
              child: _WeeklyRhythmStrip(
                asOfUtc: dashboard.asOfUtc,
                deadlines: dashboard.deadlines,
                onTap: _openCalendar,
              ),
            ),
            const SizedBox(height: 12),
            StaggeredFadeSlide(index: 3, child: _metrics(dashboard)),
            const SizedBox(height: 14),
            StaggeredFadeSlide(
              index: 4,
              child: QuickActionGrid(
                items: [
                  QuickActionItem(
                    label: 'Lịch tổng hợp',
                    subtitle: 'Họp & hạn sắp tới',
                    icon: Icons.calendar_month_outlined,
                    tone: StatusTone.info,
                    onTap: _openCalendar,
                  ),
                  if (dashboard.project != null) ...[
                    QuickActionItem(
                      label: 'Soạn báo cáo tuần',
                      subtitle: 'Gom minh chứng gửi GVHD',
                      icon: Icons.edit_note_outlined,
                      tone: StatusTone.primary,
                      onTap: () async {
                        await Navigator.push(
                          context,
                          AppPageRoute<void>(
                            builder: (_) => ReportEditorScreen(
                              auth: widget.auth,
                              projectId: dashboard.project!.id,
                            ),
                          ),
                        );
                        if (mounted) await _load(refresh: true);
                      },
                    ),
                    QuickActionItem(
                      label: 'Mốc 1–4',
                      subtitle: 'Tiến độ & nhận xét các mốc',
                      icon: Icons.flag_outlined,
                      tone: StatusTone.success,
                      onTap: () async {
                        await Navigator.push(
                          context,
                          AppPageRoute<void>(
                            builder: (_) => GateTimelineScreen(
                              auth: widget.auth,
                              projectId: dashboard.project!.id,
                              onChanged: widget.onChanged,
                            ),
                          ),
                        );
                        if (mounted) await _load(refresh: true);
                      },
                    ),
                  ],
                  QuickActionItem(
                    key: const Key('dashboard-fptu-portal-btn'),
                    label: 'Cổng FPTU',
                    subtitle: 'FLM · EduNext · FAP',
                    icon: Icons.school_outlined,
                    tone: StatusTone.info,
                    onTap: () => showFptuPortalSheet(
                      context,
                      onOpenFap: dashboard.project != null
                          ? () {
                              Navigator.push(
                                context,
                                AppPageRoute<void>(
                                  builder: (_) => StudentResultScreen(
                                    auth: widget.auth,
                                    projectId: dashboard.project!.id,
                                    onChanged: widget.onChanged ?? () {},
                                  ),
                                ),
                              );
                            }
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            if (_nextActions.isNotEmpty || _nextActionsError != null) ...[
              const SizedBox(height: 22),
              SectionHeader(
                'Việc cần xử lý ngay',
                icon: Icons.bolt_outlined,
                trailing: _nextActionsError == null
                    ? StatusBadge(
                        '${_nextActions.length} mục',
                        tone: StatusTone.primary,
                      )
                    : null,
              ),
              const SizedBox(height: 10),
              if (_nextActionsError != null)
                Notice(
                  _nextActionsError!,
                  retry: _loading ? null : () => _load(refresh: true),
                )
              else ...[
                for (final item
                    in (_showAllActions ? _nextActions : _nextActions.take(4)))
                  RecordTile(
                    title: humanizeDisplayText(textOf(item, 'title')),
                    icon: DeepLinkRouter.iconForKind(textOf(item, 'kind', '')),
                    urgent: const {
                      'HIGH',
                      'CRITICAL',
                      'URGENT',
                    }.contains(textOf(item, 'severity', '').toUpperCase()),
                    badge: statusText(item['status']),
                    badgeTone: StatusBadge.toneForStatus(
                      item['status'] as String?,
                    ),
                    secondaryBadge: item['isWeeklyFocus'] == true
                        ? 'Trọng tâm tuần'
                        : _countdownBadge(item['dueAt'], dashboard.asOfUtc)?.$1,
                    secondaryBadgeTone: item['isWeeklyFocus'] == true
                        ? StatusTone.warning
                        : _countdownBadge(
                                item['dueAt'],
                                dashboard.asOfUtc,
                              )?.$2 ??
                              StatusTone.neutral,
                    subtitle: item['dueAt'] != null
                        ? '${DeepLinkRouter.labelForKind(textOf(item, 'kind', ''))} · Hạn ${displayDate(item['dueAt'])}'
                        : DeepLinkRouter.labelForKind(textOf(item, 'kind', '')),
                    onTap: () => _openNextAction(item),
                  ),
                if (_nextActions.length > 4)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('toggle-next-actions-btn'),
                      onPressed: () =>
                          setState(() => _showAllActions = !_showAllActions),
                      icon: Icon(
                        _showAllActions ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                      ),
                      label: Text(
                        _showAllActions
                            ? 'Thu gọn'
                            : 'Xem tất cả (${_nextActions.length})',
                      ),
                    ),
                  ),
              ],
            ],
            ...() {
              final uniqueDeadlines = _deduplicatedDeadlines(dashboard);
              if (uniqueDeadlines.isEmpty && _nextActions.isNotEmpty) {
                return const <Widget>[];
              }
              return [
                const SizedBox(height: 22),
                SectionHeader(
                  'Hạn cần theo dõi',
                  icon: Icons.event_note_outlined,
                  trailing: StatusBadge('${uniqueDeadlines.length} mục'),
                ),
                const SizedBox(height: 10),
                _deadlines(uniqueDeadlines, dashboard.asOfUtc),
              ];
            }(),
            const SizedBox(height: 24),
            Text(
              'Cập nhật ${formatVietnamTime(dashboard.asOfUtc)} · Giờ Việt Nam',
              style: _caption,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  Widget _unsupportedRole() {
    final user = widget.auth.user;
    final roles = user?.roles ?? const <String>[];
    final isDeptStaff = user?.isDepartmentStaff ?? false;
    final isAdmin = user?.isAdmin ?? false;
    final isDualAdminDept = user?.isDualAdminDepartment ?? false;
    final showAdminConsole =
        (isAdmin && !isDeptStaff) || (isDualAdminDept && _preferAdminView);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        PmsV1Section(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PmsV1RoleHeader(
                avatar: InitialsAvatar(
                  name: user?.fullName ?? 'AI-PMS',
                  size: 46,
                ),
                title: 'Xin chào, ${user?.fullName ?? ''}',
                roleLabel: showAdminConsole
                    ? 'Quản trị hệ thống'
                    : isDeptStaff
                    ? 'Cán bộ bộ môn'
                    : 'AI-PMS Mobile',
                subtitle: showAdminConsole
                    ? 'KHÔNG GIAN QUẢN TRỊ'
                    : isDeptStaff
                    ? 'KHÔNG GIAN BỘ MÔN'
                    : null,
              ),
              if (roles.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final role in roles)
                      StatusBadge(
                        roleDisplayName(role),
                        tone: roleStatusTone(role),
                      ),
                  ],
                ),
              ],
              if (isDualAdminDept) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      key: const Key('companion-view-dept-chip'),
                      label: const Text('Góc nhìn Bộ môn'),
                      selected: !_preferAdminView,
                      onSelected: (_) =>
                          setState(() => _preferAdminView = false),
                    ),
                    ChoiceChip(
                      key: const Key('companion-view-admin-chip'),
                      label: const Text('Quản trị nền tảng'),
                      selected: _preferAdminView,
                      onSelected: (_) =>
                          setState(() => _preferAdminView = true),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        QuickActionGrid(
          items: [
            if (isDeptStaff && !showAdminConsole)
              QuickActionItem(
                label: 'Bản tin AI Bộ môn',
                subtitle: 'Rủi ro & ưu tiên tuần',
                icon: Icons.summarize_outlined,
                tone: StatusTone.primary,
                onTap: () => Navigator.push(
                  context,
                  AppPageRoute<void>(
                    builder: (_) =>
                        DepartmentExecutiveBriefScreen(auth: widget.auth),
                  ),
                ),
              ),
            if (!showAdminConsole)
              QuickActionItem(
                label: 'Lịch tổng hợp',
                subtitle: 'Họp & mốc liên quan',
                icon: Icons.calendar_month_outlined,
                tone: StatusTone.info,
                onTap: _openCalendar,
              ),
            if (showAdminConsole)
              QuickActionItem(
                label: 'Trợ lý Octo-AI',
                subtitle: 'Tra cứu quy chế & hệ thống',
                icon: Icons.auto_awesome_outlined,
                tone: StatusTone.primary,
                onTap: () => Navigator.push(
                  context,
                  AppPageRoute<void>(
                    builder: (_) => AiHomeScreen(auth: widget.auth),
                  ),
                ),
              ),
          ],
        ),
        if (showAdminConsole)
          AdminPlatformOverviewSection(
            auth: widget.auth,
            revision: widget.revision,
          )
        else if (isDeptStaff)
          PortfolioOverviewSection(
            auth: widget.auth,
            isAdmin: false,
            revision: widget.revision,
            realtime: widget.realtime,
            onChanged: widget.onChanged,
          ),
        const SizedBox(height: 16),
        AttentionBanner(
          title: 'Nghiệp vụ chuyên sâu trên AI-PMS Web',
          message: showAdminConsole
              ? 'Cấu hình học kỳ, phân quyền RBAC và quản trị tài khoản hàng loạt được tối ưu đầy đủ trên AI-PMS Web.'
              : 'Quản lý danh sách sinh viên, phân công phản biện và xuất Excel đề xuất hội đồng được tối ưu đầy đủ trên AI-PMS Web.',
          icon: Icons.laptop_mac_outlined,
          tone: NoticeTone.info,
        ),
      ],
    );
  }

  List<Widget> _priorityNextActionWidgets(StudentDashboard dashboard) {
    final project = dashboard.project;
    if (project == null) return const [];
    final status = project.status.trim().toUpperCase();
    final widgets = <Widget>[];

    // 1. Actionable Risk Banner for Students when AI detects HIGH / CRITICAL risk.
    if (project.isHighRisk) {
      final isCritical = project.riskLevel == 'CRITICAL';
      widgets.add(
        Surface(
          key: const Key('student-risk-banner'),
          color: AppColors.dangerSoft,
          borderColor: AppColors.dangerBorder,
          accentColor: AppColors.danger,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusBadge(
                    isCritical ? 'Rủi ro nghiêm trọng' : 'Cảnh báo rủi ro cao',
                    tone: StatusTone.danger,
                    icon: Icons.warning_amber_rounded,
                  ),
                  if (dashboard.assignedOverdueTasks > 0)
                    StatusBadge(
                      '${dashboard.assignedOverdueTasks} việc quá hạn',
                      tone: StatusTone.warning,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                project.riskSummary ?? 'Tiến độ nhóm đang có dấu hiệu chậm. Rà soát ngay các việc quá hạn hoặc đang bị chặn cùng Octo-AI.',
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const Key('student-risk-action-btn'),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => AiHomeScreen(
                        auth: widget.auth,
                        projectId: project.id,
                      ),
                    ),
                  );
                  if (mounted) await _load(refresh: true);
                },
                icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: const Text('Xem gợi ý gỡ nghẽn ngay'),
              ),
            ],
          ),
        ),
      );
      widgets.add(const SizedBox(height: 12));
    }

    // 2. Pinned EduNext submission reminder when FINAL_SUBMISSION has no receipt yet.
    if (status == 'FINAL_SUBMISSION' && !project.edunextSubmitted) {
      widgets.add(
        Surface(
          key: const Key('student-edunext-reminder-card'),
          color: AppColors.successBg,
          borderColor: AppColors.successBorder,
          accentColor: AppColors.success,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusBadge(
                    'GVHD đã Xác nhận',
                    tone: StatusTone.success,
                    icon: Icons.verified_outlined,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Nộp bản cuối lên EduNext ngay',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Tải gói đã xác nhận lên EduNext rồi dán mã biên nhận để hoàn tất.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: AppColors.textSoft,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const Key('student-edunext-reminder-btn'),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => FinalLockScreen(
                        auth: widget.auth,
                        projectId: project.id,
                        onChanged: widget.onChanged,
                      ),
                    ),
                  );
                  if (mounted) await _load(refresh: true);
                },
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Mở Bàn giao & EduNext'),
              ),
            ],
          ),
        ),
      );
      widgets.add(const SizedBox(height: 12));
    } else if (project.boxVotingOpen) {
      // 3. Priority Box Voting cue after Milestone 4.
      widgets.add(
        Surface(
          key: const Key('student-box-voting-priority-card'),
          color: AppColors.warningBg,
          borderColor: AppColors.warningBorder,
          accentColor: AppColors.warning,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Wrap(
                spacing: 8,
                children: [
                  StatusBadge(
                    'Mốc 4 · Champion Box Voting',
                    tone: StatusTone.primary,
                    icon: Icons.star_outline,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Hoàn tất phiếu kín đánh giá chéo',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Chia 100 điểm và bầu 1 Champion để mở bước gửi gói cuối kỳ.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: AppColors.textSoft,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const Key('student-box-voting-priority-btn'),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => PeerEvaluationScreen(
                        auth: widget.auth,
                        projectId: project.id,
                        onChanged: widget.onChanged ?? () {},
                      ),
                    ),
                  );
                  if (mounted) await _load(refresh: true);
                },
                icon: const Icon(Icons.how_to_vote_outlined, size: 18),
                label: const Text('Bỏ phiếu Box Voting ngay'),
              ),
            ],
          ),
        ),
      );
      widgets.add(const SizedBox(height: 12));
    }

    return widgets;
  }

  Widget _errorNotice() => Semantics(
    liveRegion: true,
    child: Surface(
      borderColor: AppColors.dangerBorder,
      color: AppColors.dangerSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _data == null
                ? 'Chưa tải được tổng quan'
                : 'Chưa cập nhật được dữ liệu',
            style: const TextStyle(
              fontSize: 16,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: AppColors.danger,
            ),
          ),
          const SizedBox(height: 8),
          Text(_error!, style: _body),
          if (_data != null) ...[
            const SizedBox(height: 8),
            const Text(
              'Bạn đang xem dữ liệu từ lần tải thành công gần nhất.',
              style: _caption,
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _loading ? null : () => _load(refresh: true),
            icon: const Icon(Icons.refresh),
            label: const Text('Thử lại'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          ),
        ],
      ),
    ),
  );

  Widget _metrics(StudentDashboard dashboard) => LayoutBuilder(
    builder: (context, constraints) {
      final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
      final stacked = largeText || constraints.maxWidth < 300;
      final metrics = [
        _Metric(
          key: const Key('dashboard-kpi-open-tasks'),
          value: dashboard.assignedOpenTasks,
          label: 'Việc đang mở',
          icon: Icons.check_box_outlined,
          accent: AppColors.info,
          horizontal: stacked,
          onTap: () => _openTasks(initialFilter: 'progress'),
        ),
        _Metric(
          key: const Key('dashboard-kpi-overdue-tasks'),
          value: dashboard.assignedOverdueTasks,
          label: 'Việc quá hạn',
          icon: Icons.schedule_outlined,
          accent: dashboard.assignedOverdueTasks > 0
              ? AppColors.danger
              : AppColors.success,
          danger: dashboard.assignedOverdueTasks > 0,
          horizontal: stacked,
          onTap: () => _openTasks(initialFilter: 'overdue'),
        ),
        _Metric(
          key: const Key('dashboard-kpi-unread-inbox'),
          value: dashboard.unreadNotifications,
          label: 'Thông báo chưa đọc',
          icon: Icons.notifications_outlined,
          accent: AppColors.primary,
          horizontal: stacked,
          onTap: _openInbox,
        ),
      ];
      return Surface(
        padding: EdgeInsets.zero,
        child: stacked
            ? Column(
                children: [
                  for (var i = 0; i < metrics.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, color: AppColors.border),
                    metrics[i],
                  ],
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < metrics.length; i++) ...[
                    if (i > 0)
                      Container(
                        width: 1,
                        height: 64,
                        margin: const EdgeInsets.symmetric(vertical: 10),
                        color: AppColors.border,
                      ),
                    Expanded(child: metrics[i]),
                  ],
                ],
              ),
      );
    },
  );

  /// V1 Member Dashboard Focus Card (`38_member`): personal task arc gauge +
  /// real open/overdue sub-KPIs + project summary link. Never fabricates counts.
  Widget _memberFocusCard(StudentDashboard dashboard) {
    final project = dashboard.project!;
    final hasPersonalCounts =
        dashboard.assignedDoneTasks != null &&
        dashboard.assignedTotalTasks != null &&
        dashboard.assignedTotalTasks! > 0;
    final hasProjectPct = project.progressPercentage != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PmsV1Section(
          key: const Key('member-focus-arc-card'),
          title: 'Việc của tôi',
          action: widget.onOpenProject == null
              ? null
              : TextButton(
                  onPressed: widget.onOpenProject,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(AcademicTokens.minTouch, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    project.code,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PmsV1ArcGauge(
                done: hasPersonalCounts ? dashboard.assignedDoneTasks : null,
                total: hasPersonalCounts ? dashboard.assignedTotalTasks : null,
                explicitRatio: !hasPersonalCounts && hasProjectPct
                    ? (project.progressPercentage! / 100).clamp(0.0, 1.0)
                    : null,
                centerCaption: hasPersonalCounts
                    ? 'việc cá nhân xong'
                    : 'tiến độ nhóm',
                unavailableText: 'Chưa đủ dữ liệu tiến độ công việc.',
                leftValue: '${dashboard.assignedOpenTasks}',
                leftLabel: 'Đang làm',
                leftColor: AppColors.primary,
                rightValue: '${dashboard.assignedOverdueTasks}',
                rightLabel: 'Quá hạn',
                rightColor: dashboard.assignedOverdueTasks > 0
                    ? AppColors.danger
                    : AppColors.confirm,
              ),
              if (dashboard.ownContribution != null) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (dashboard.ownContribution!.onTimeRate != null)
                      StatusBadge(
                        'Đúng hạn ${dashboard.ownContribution!.onTimeRate!.round()}%',
                        tone: dashboard.ownContribution!.onTimeRate! >= 80
                            ? StatusTone.success
                            : StatusTone.warning,
                      ),
                    StatusBadge(
                      '${dashboard.ownContribution!.submittedReports} báo cáo',
                      tone: StatusTone.info,
                    ),
                    StatusBadge(
                      '${dashboard.ownContribution!.attendedMeetings} buổi họp',
                      tone: StatusTone.neutral,
                    ),
                    StatusBadge(
                      '${dashboard.ownContribution!.evidenceCount} minh chứng',
                      tone: StatusTone.neutral,
                    ),
                  ],
                ),
              ],
              if (_gateTimeline != null) ...[
                const SizedBox(height: 10),
                _buildGateAcademicKpis(_gateTimeline!),
              ],
              const SizedBox(height: 12),
              const Divider(height: 1, color: AppColors.border),
              const SizedBox(height: 10),
              Text(
                project.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              if (project.supervisorName != null &&
                  project.supervisorName!.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'GVHD: ${project.supervisorName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
              if (widget.onOpenProject != null) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: widget.onOpenProject,
                    icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                    label: const Text('Xem chi tiết đồ án'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _project(StudentDashboard dashboard) {
    final project = dashboard.project;
    if (project == null) {
      final hasTeam = dashboard.teamName != null;
      return Surface(
        accentColor: AppColors.primary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.folder_open_outlined,
              size: 30,
              color: AppColors.primary,
            ),
            const SizedBox(height: 12),
            Text(
              hasTeam ? 'Nhóm chưa có đồ án' : 'Chưa có đồ án để theo dõi',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              hasTeam
                  ? 'Bạn đang tham gia ${dashboard.teamName}. Hoàn tất các bước khởi động sau trên web AI-PMS để kích hoạt không gian đồ án:'
                  : 'Hoàn tất 3 bước khởi động học kỳ để mở khóa không gian đồ án:',
              style: _body,
            ),
            const SizedBox(height: 12),
            if (!hasTeam && dashboard.isAcademicProfileUnverified) ...[
              const AcademicNotice(
                key: Key('student-unverified-academic-banner'),
                tone: NoticeTone.waiting,
                message: 'Hồ sơ học vụ của bạn đang chờ Khoa / Bộ môn xác minh trước khi tạo hoặc tham gia nhóm đồ án. Bạn vẫn có thể kiểm tra và cập nhật thông tin hồ sơ ngay bên dưới.',
              ),
              const SizedBox(height: 12),
            ],
            if (dashboard.registrationWindow != null) ...[
              AcademicNotice(
                key: const Key('student-registration-window-banner'),
                tone:
                    dashboard.registrationWindow!.status?.toUpperCase() ==
                        'CLOSED'
                    ? NoticeTone.waiting
                    : NoticeTone.info,
                title:
                    dashboard.registrationWindow!.name ??
                    'Cửa sổ đăng ký đồ án',
                message: [
                  if (dashboard.registrationWindow!.status != null)
                    'Trạng thái: ${statusText(dashboard.registrationWindow!.status)}',
                  if (dashboard.registrationWindow!.startAt != null)
                    'Mở: ${displayDate(dashboard.registrationWindow!.startAt)}',
                  if (dashboard.registrationWindow!.endAt != null)
                    'Đóng: ${displayDate(dashboard.registrationWindow!.endAt)}',
                ].join(' · '),
              ),
              const SizedBox(height: 12),
            ],
            _OnboardingStepRow(
              step: '1',
              title: 'Xác minh hồ sơ học vụ',
              subtitle: dashboard.isAcademicProfileUnverified
                  ? 'Đang chờ Khoa / Bộ môn xác minh. Chạm để xem hoặc bổ sung MSSV, chuyên ngành.'
                  : 'Kiểm tra MSSV và chuyên ngành trong hồ sơ của bạn.',
              done: hasTeam && !dashboard.isAcademicProfileUnverified,
              onTap: () => showModalBottomSheet<void>(
                context: context,
                useSafeArea: true,
                isScrollControlled: true,
                builder: (_) => KeyboardSafeSheet(
                  title: 'Hồ sơ học vụ',
                  child: AcademicProfileCard(auth: widget.auth),
                ),
              ),
            ),
            const SizedBox(height: 8),
            _OnboardingStepRow(
              step: '2',
              title: 'Tham gia & chốt nhóm thực hiện',
              subtitle: hasTeam ? 'Đã tham gia nhóm ${dashboard.teamName}.' : 'Chạm để mở Hộp thư kiểm tra lời mời nhóm hoặc lập nhóm trên Web.',
              done: hasTeam,
              onTap: _openInbox,
            ),
            const SizedBox(height: 8),
            _OnboardingStepRow(
              step: '3',
              title: 'Đăng ký đề tài & ký Quy ước nhóm',
              subtitle: 'Sau khi GVHD xác nhận và cả nhóm đồng thuận, đồ án sẽ tự kích hoạt.',
              done: false,
              onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Đăng ký đề tài trên AI-PMS Web; sau khi GVHD xác nhận, nhóm ký Quy ước nhóm ngay trên ứng dụng.',
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PmsV1CampusHeroCard(
          key: const Key('student-campus-hero-card'),
          title: project.title,
          subtitle:
              project.supervisorName != null &&
                  project.supervisorName!.trim().isNotEmpty
              ? 'GVHD: ${project.supervisorName}'
              : dashboard.teamName,
          badges: [
            StatusBadge(project.code, tone: StatusTone.primary),
            StatusBadge(
              dashboardStatusLabel(project.status),
              tone: StatusBadge.toneForStatus(project.status),
            ),
            for (final major in project.majors)
              MajorTag(major.$1, code: major.$2, colorHex: major.$3),
          ],
          ctaLabel: widget.onOpenProject != null ? 'Xem chi tiết đồ án' : null,
          onCtaPressed: widget.onOpenProject,
        ),
        const SizedBox(height: 14),
        PmsV1Section(
          title: 'Tiến độ nhóm',
          action: project.progressPercentage != null
              ? AcademicProgressRing(
                  key: const Key('student-project-progress-ring'),
                  progress: (project.progressPercentage! / 100).clamp(0.0, 1.0),
                  size: 52,
                  strokeWidth: 5.5,
                  color: project.progressPercentage! >= 100
                      ? AppColors.confirm
                      : AppColors.primary,
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (project.doneTasks != null && project.totalTasks != null)
                PmsV1CountProgress(
                  done: project.doneTasks,
                  total: project.totalTasks,
                  caption: 'việc đã xong',
                  unavailable: 'Chưa đủ dữ liệu để hiển thị tiến độ.',
                )
              else if (project.progressPercentage == null)
                const Text(
                  'Chưa đủ dữ liệu để hiển thị tiến độ.',
                  style: TextStyle(fontSize: 14, color: AppColors.textMuted),
                )
              else ...[
                const Text(
                  'Tiến độ hoàn thành công việc',
                  style: TextStyle(fontSize: 13.5, color: AppColors.textMuted),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: (project.progressPercentage! / 100).clamp(0.0, 1.0),
                    minHeight: 8,
                    color: project.progressPercentage! >= 100
                        ? AppColors.confirm
                        : AppColors.primary,
                    backgroundColor: AppColors.surfaceMuted,
                    semanticsLabel: 'Tiến độ công việc của đồ án',
                    semanticsValue: '${project.progressPercentage!.round()}%',
                  ),
                ),
              ],
              if ((project.blockedTasks ?? 0) > 0 ||
                  (project.overdueTasks ?? 0) > 0 ||
                  (project.unassignedTasks ?? 0) > 0 ||
                  (project.totalMilestones ?? 0) > 0) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if ((project.totalMilestones ?? 0) > 0)
                      StatusBadge(
                        'Mốc ${project.completedMilestones ?? 0}/${project.totalMilestones}',
                        tone: StatusTone.info,
                      ),
                    if ((project.overdueTasks ?? 0) > 0)
                      StatusBadge(
                        '${project.overdueTasks} quá hạn',
                        tone: StatusTone.danger,
                      ),
                    if ((project.blockedTasks ?? 0) > 0)
                      StatusBadge(
                        '${project.blockedTasks} bị chặn',
                        tone: StatusTone.warning,
                      ),
                    if ((project.unassignedTasks ?? 0) > 0)
                      StatusBadge(
                        '${project.unassignedTasks} chưa giao',
                        tone: StatusTone.neutral,
                      ),
                  ],
                ),
              ],
              if (_gateTimeline != null) ...[
                const SizedBox(height: 10),
                _buildGateAcademicKpis(_gateTimeline!),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _pickSemester(StudentDashboard dashboard) async {
    final chosen = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (sheetCtx) => KeyboardSafeSheet(
        title: 'Chọn học kỳ',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final sem in dashboard.currentSemesters)
              PmsV1HairlineRow(
                title: sem.name,
                subtitle: sem.isCurrent ? 'Học kỳ hiện tại' : sem.code,
                trailing:
                    (_selectedSemesterId ?? dashboard.selectedSemesterId) ==
                        sem.id
                    ? const Icon(Icons.check_rounded, color: AppColors.primary)
                    : null,
                onTap: () => Navigator.pop(sheetCtx, sem.id),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && chosen != _selectedSemesterId && mounted) {
      setState(() => _selectedSemesterId = chosen);
      await _load(refresh: true);
    }
  }

  Widget _buildGateAcademicKpis(Json timeline) {
    final academic = timeline['academicProgress'] is Map
        ? objectOf(timeline['academicProgress'])
        : null;
    final pct =
        (academic?['overallProgressPercent'] as num?) ??
        (timeline['overallProgressPercent'] as num?);
    final passedReq =
        (academic?['verifiedMandatoryRequirements'] as num?)?.toInt() ??
        (academic?['passedMandatoryRequirements'] as num?)?.toInt();
    final totalReq = (academic?['totalMandatoryRequirements'] as num?)?.toInt();
    final defenseReady =
        timeline['isDefenseReady'] == true ||
        academic?['isDefenseReady'] == true;
    if (pct == null && totalReq == null && timeline['isDefenseReady'] == null) {
      return const SizedBox.shrink();
    }
    return Wrap(
      key: const Key('student-gate-academic-kpis'),
      spacing: 6,
      runSpacing: 6,
      children: [
        if (pct != null)
          StatusBadge(
            'Chặng ${pct.round()}%',
            tone: pct >= 80 ? StatusTone.success : StatusTone.primary,
          ),
        if (totalReq != null && totalReq > 0)
          StatusBadge(
            'Minh chứng ${passedReq ?? 0}/$totalReq',
            tone: (passedReq ?? 0) >= totalReq
                ? StatusTone.success
                : StatusTone.info,
          ),
        if (timeline['isDefenseReady'] != null ||
            academic?['isDefenseReady'] != null)
          StatusBadge(
            defenseReady ? 'Đủ ĐK bảo vệ' : 'Chưa đủ ĐK bảo vệ',
            tone: defenseReady ? StatusTone.success : StatusTone.neutral,
          ),
      ],
    );
  }

  List<DashboardDeadline> _deduplicatedDeadlines(StudentDashboard dashboard) {
    if (_nextActions.isEmpty) return dashboard.deadlines;
    final seenEntityKeys = <String>{};
    final seenTitles = <String>{};
    for (final action in _nextActions) {
      final kind = textOf(action, 'kind', '').toUpperCase();
      final entityId =
          action['entityId'] ?? action['relatedEntityId'] ?? action['id'];
      if (kind.isNotEmpty && entityId != null) {
        seenEntityKeys.add('$kind:$entityId');
      }
      final title = textOf(action, 'title', '').trim().toLowerCase();
      if (title.isNotEmpty) seenTitles.add(title);
    }
    return dashboard.deadlines.where((d) {
      final kind = d.isMilestone ? 'MILESTONE' : 'TASK';
      final key = '$kind:${d.id}';
      if (seenEntityKeys.contains(key)) return false;
      if (seenTitles.contains(d.title.trim().toLowerCase())) return false;
      return true;
    }).toList();
  }

  (String, StatusTone)? _countdownBadge(Object? rawDue, DateTime asOfUtc) {
    final due = parseUtcTimestamp(rawDue is String ? rawDue : '');
    if (due == null) return null;
    if (due.isBefore(asOfUtc)) return ('Quá hạn', StatusTone.danger);
    final diffHours = due.difference(asOfUtc).inHours;
    if (diffHours <= 24) return ('Hôm nay', StatusTone.warning);
    final days = (diffHours / 24).ceil();
    if (days <= 3) return ('Còn $days ngày', StatusTone.warning);
    return null;
  }

  Widget _deadlines(List<DashboardDeadline> deadlines, DateTime asOfUtc) {
    if (deadlines.isEmpty) {
      return const EmptyStateCard(
        icon: Icons.event_available_outlined,
        tone: StatusTone.success,
        title: 'Chưa có hạn công việc hoặc mốc tiến độ cần theo dõi.',
        subtitle:
            'Mọi hạn mới của đồ án và công việc sẽ tự động hiển thị tại đây.',
      );
    }
    final urgentList = deadlines
        .where((d) => d.isOverdue || d.status.toUpperCase() == 'BLOCKED')
        .toList();
    final upcomingList = deadlines
        .where((d) => !d.isOverdue && d.status.toUpperCase() != 'BLOCKED')
        .toList();
    final filtered = switch (_deadlineTab) {
      'urgent' => urgentList,
      'upcoming' => upcomingList,
      _ => deadlines,
    };
    final visible = _showAllDeadlines ? filtered : filtered.take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HorizontalChoices(
          children: [
            ChoiceChip(
              key: const Key('deadline-tab-urgent'),
              label: Text('Quá hạn / Bị chặn (${urgentList.length})'),
              selected: _deadlineTab == 'urgent',
              onSelected: (_) => setState(() => _deadlineTab = 'urgent'),
            ),
            ChoiceChip(
              key: const Key('deadline-tab-upcoming'),
              label: Text('Sắp tới (${upcomingList.length})'),
              selected: _deadlineTab == 'upcoming',
              onSelected: (_) => setState(() => _deadlineTab = 'upcoming'),
            ),
            ChoiceChip(
              key: const Key('deadline-tab-all'),
              label: Text('Tất cả (${deadlines.length})'),
              selected: _deadlineTab == 'all',
              onSelected: (_) => setState(() => _deadlineTab = 'all'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          const Surface(
            child: Text(
              'Không có mục nào trong nhóm này.',
              style: TextStyle(fontSize: 13.5, color: AppColors.textMuted),
            ),
          )
        else ...[
          Surface(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var index = 0; index < visible.length; index++) ...[
                  if (index > 0)
                    const Divider(height: 1, color: AppColors.border),
                  InkWell(
                    onTap: widget.onOpenDeadline == null
                        ? null
                        : () => widget.onOpenDeadline!(visible[index]),
                    child: _DeadlineRow(deadline: visible[index]),
                  ),
                ],
              ],
            ),
          ),
          if (filtered.length > 4)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _showAllDeadlines = !_showAllDeadlines),
                icon: Icon(
                  _showAllDeadlines ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                ),
                label: Text(
                  _showAllDeadlines
                      ? 'Thu gọn'
                      : 'Xem tất cả (${filtered.length})',
                ),
              ),
            ),
        ],
      ],
    );
  }
}

const _body = TextStyle(fontSize: 15, height: 1.5, color: AppColors.textMuted);
const _caption = TextStyle(
  fontSize: 13,
  height: 1.45,
  color: AppColors.textMuted,
);

class _Metric extends StatelessWidget {
  const _Metric({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
    required this.accent,
    this.danger = false,
    this.horizontal = false,
    this.onTap,
  });
  final int value;
  final String label;
  final IconData icon;
  final Color accent;
  final bool danger;
  final bool horizontal;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = danger ? AppColors.danger : AppColors.navy;
    final valueText = Text(
      '$value',
      style: TextStyle(
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    );
    final iconBox = Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: accent.withAlpha(24),
        borderRadius: BorderRadius.circular(9),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 17, color: accent),
    );
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AcademicTokens.minTouch),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: horizontal
            ? Row(
                children: [
                  iconBox,
                  const SizedBox(width: 12),
                  Expanded(child: Text(label, style: _caption)),
                  const SizedBox(width: 12),
                  valueText,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: valueText),
                      const SizedBox(width: 4),
                      iconBox,
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(label, style: _caption),
                ],
              ),
      ),
    );
    return onTap == null ? body : InkWell(onTap: onTap, child: body);
  }
}

class _DeadlineRow extends StatelessWidget {
  const _DeadlineRow({required this.deadline});
  final DashboardDeadline deadline;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(15),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: deadline.isOverdue
                  ? AppColors.dangerSoft
                  : AppColors.primarySoft,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              deadline.isMilestone
                  ? Icons.flag_outlined
                  : Icons.check_box_outlined,
              size: 20,
              color: deadline.isOverdue ? AppColors.danger : AppColors.primary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    deadline.isMilestone ? 'Mốc tiến độ' : 'Công việc',
                    style: _caption,
                  ),
                  StatusBadge(
                    dashboardStatusLabel(deadline.status),
                    tone: StatusBadge.toneForStatus(deadline.status),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                humanizeDisplayText(deadline.title),
                style: const TextStyle(
                  fontSize: 15.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${deadline.isOverdue ? 'Quá hạn' : 'Hạn'} · ${deadline.formattedDue}',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: deadline.isOverdue
                      ? AppColors.danger
                      : AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _OnboardingStepRow extends StatelessWidget {
  const _OnboardingStepRow({
    required this.step,
    required this.title,
    required this.subtitle,
    required this.done,
    this.onTap,
  });

  final String step;
  final String title;
  final String subtitle;
  final bool done;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: done ? AppColors.successBg : AppColors.primarySoft,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: done ? AppColors.successBorder : AppColors.infoBorder,
              ),
            ),
            alignment: Alignment.center,
            child: done
                ? const Icon(Icons.check, size: 15, color: AppColors.successInk)
                : Text(
                    step,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Icon(
                Icons.chevron_right,
                size: 18,
                color: AppColors.textMuted,
              ),
            ),
        ],
      ),
    ),
  );
}

/// Compact 7-day weekly rhythm strip (FPT Academic 02 Frame 01: T2..CN).
class _WeeklyRhythmStrip extends StatelessWidget {
  const _WeeklyRhythmStrip({
    required this.asOfUtc,
    required this.deadlines,
    required this.onTap,
  });

  final DateTime asOfUtc;
  final List<DashboardDeadline> deadlines;
  final VoidCallback onTap;

  static const _labels = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

  @override
  Widget build(BuildContext context) {
    final vnNow = asOfUtc.toUtc().add(const Duration(hours: 7));
    final monday = DateTime.utc(
      vnNow.year,
      vnNow.month,
      vnNow.day,
    ).subtract(Duration(days: vnNow.weekday - 1));
    final deadlineDays = <String>{};
    for (final d in deadlines) {
      final dt = d.sortTime;
      if (dt.year < 9000) {
        final vn = dt.toUtc().add(const Duration(hours: 7));
        deadlineDays.add('${vn.year}-${vn.month}-${vn.day}');
      }
    }
    return Material(
      key: const Key('student-weekly-rhythm-strip'),
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Builder(
                    builder: (_) {
                      final day = monday.add(Duration(days: i));
                      final isToday =
                          day.year == vnNow.year &&
                          day.month == vnNow.month &&
                          day.day == vnNow.day;
                      final hasEvent = deadlineDays.contains(
                        '${day.year}-${day.month}-${day.day}',
                      );
                      return Container(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        decoration: BoxDecoration(
                          color: isToday
                              ? AppColors.primary
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _labels[i],
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: isToday
                                      ? AppColors.surface
                                      : AppColors.textMuted,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${day.day}',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: isToday
                                      ? AppColors.surface
                                      : AppColors.text,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: hasEvent
                                    ? (isToday
                                          ? AppColors.surface
                                          : AppColors.primary)
                                    : Colors.transparent,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal 15-week FPTU graduation project journey strip (P0-4: all 5 steps active & tappable).
class _StudentJourneyStrip extends StatelessWidget {
  const _StudentJourneyStrip({required this.project, this.onStepTap});

  final DashboardProject project;
  final void Function(int stepIndex, int activeIndex)? onStepTap;

  static const _steps = <String>[
    'Đề cương',
    'Mốc 1–4',
    'Voting',
    'Xác nhận',
    'Nộp bài',
  ];

  int _activeIndex() {
    final st = project.status.trim().toUpperCase();
    final lock = (project.lockWorkflowStatus ?? '').trim().toUpperCase();
    if (st == 'COMPLETED' || st == 'ARCHIVED' || project.edunextSubmitted) {
      return 5;
    }
    if (lock == 'LOCKED') return 4;
    if (lock == 'PENDING_MENTOR_CHECK' ||
        lock == 'PENDING_SUPERVISOR_LOCK' ||
        lock == 'PENDING_SUPERVISOR_CONFIRM') {
      return 3;
    }
    if (st == 'FINAL_SUBMISSION') {
      return lock == 'OPEN' ? 3 : 4;
    }
    if (st == 'ACTIVE') {
      if (project.boxVotingOpen) return 2;
      return 1;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final activeIdx = _activeIndex();
    return Semantics(
      container: true,
      label: 'Lộ trình đồ án 15 tuần',
      child: SingleChildScrollView(
        key: const Key('student-journey-strip'),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: [
            for (var i = 0; i < _steps.length; i++) ...[
              if (i > 0)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: AppColors.textMuted,
                  ),
                ),
              _JourneyPill(
                key: ValueKey('journey-step-$i'),
                label: _steps[i],
                done: i < activeIdx,
                active: i == activeIdx,
                onTap: onStepTap == null
                    ? null
                    : () => onStepTap!(i, activeIdx),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _JourneyPill extends StatelessWidget {
  const _JourneyPill({
    super.key,
    required this.label,
    required this.done,
    required this.active,
    this.onTap,
  });

  final String label;
  final bool done;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? AppColors.primary
        : done
        ? AppColors.successBg
        : AppColors.surface;
    final fg = active
        ? AppColors.surface
        : done
        ? AppColors.successInk
        : AppColors.textMuted;
    final border = active
        ? AppColors.primary
        : done
        ? AppColors.successBorder
        : AppColors.border;
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (done) ...[
                  Icon(Icons.check, size: 14, color: fg),
                  const SizedBox(width: 4),
                ] else if (!active) ...[
                  Icon(Icons.lock_outline, size: 13, color: fg),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: active || done
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
