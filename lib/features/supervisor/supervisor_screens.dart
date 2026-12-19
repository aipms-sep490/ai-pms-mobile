import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/network/offline_cache_store.dart';
import '../../core/realtime_hub_manager.dart';
import '../../core/routing/deep_link_router.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/paged_records.dart';
import '../../ui/remote_page.dart';
import '../ai/ai_screen.dart';
import '../ai/ai_suite_screens.dart';
import '../auth/auth_controller.dart';
import '../broadcasts/supervisor_broadcasts_screen.dart';
import '../calendar/calendar_screen.dart';
import '../chat/chat_controller.dart';
import '../chat/chat_screen.dart';
import '../collaboration/project_channels_screen.dart';
import '../dashboard/dashboard_model.dart';
import '../gates_final/final_lock_screen.dart';
import '../gates_final/gate_detail_screen.dart';
import '../gates_final/gate_timeline_screen.dart';
import '../lecturer/lecturer_assignments_screen.dart';
import '../lecturer/lecturer_health_heatmap_screen.dart';
import '../profile/supervisor_profile_sheet.dart';
import '../workspace/activity_screen.dart';
import '../workspace/inbox_screen.dart';
import '../workspace/pinned_resources_screen.dart';
import '../workspace/project_decisions_screen.dart';
import '../workspace/project_quick_actions_screen.dart';
import '../workspace/tasks_screen.dart';
import '../workspace/weekly_focus_screen.dart';
import '../workspace/workspace_models.dart';

typedef _SupervisorHomeData = ({
  Json dashboard,
  List<Json> allProjects,
  List<Json> reviewerAssignments,
  int primaryCount,
  int mentorCount,
  int reviewerCount,
  List<Json> triageItems,
  int triageTotal,
  String? triageError,
  DateTime? offlineSavedAt,
});

/// Lecturer / Supervisor Multi-Hat companion overview using `/dashboards/supervisor`
/// and `/supervisors/me/triage-queue`. Strictly avoids web-only grading/admin forms.
class SupervisorDashboardScreen extends StatefulWidget {
  const SupervisorDashboardScreen({
    super.key,
    required this.auth,
    required this.onChanged,
    required this.onOpenProjects,
    this.realtime,
    this.revision = 0,
    this.showHeading = false,
  });

  final AuthController auth;
  final VoidCallback onChanged;
  final VoidCallback onOpenProjects;
  final RealtimeHubManager? realtime;
  final int revision;
  final bool showHeading;

  @override
  State<SupervisorDashboardScreen> createState() =>
      _SupervisorDashboardScreenState();
}

class _SupervisorDashboardScreenState extends State<SupervisorDashboardScreen> {
  bool _showAllTriage = false;
  String _roleFilter = 'ALL';

  Future<_SupervisorHomeData> _load() async {
    final userId = widget.auth.user?.id;
    String? triageError;
    try {
      final results = await Future.wait<Object?>([
        LecturerProjectRoster.load(widget.auth, pageSize: 30),
        widget.auth.request('/api/v1/supervisors/me/triage-queue').catchError((
          Object error,
        ) {
          triageError = errorText(error);
          return null;
        }),
      ]);
      final roster = results[0]! as LecturerProjectRoster;
      final dashboard = roster.dashboard;
      final triage = results[1] is Json ? results[1] as Json : null;
      final items = triage != null && triage['items'] is List
          ? recordsOf(triage['items'])
          : <Json>[];
      final total = triage != null && triage['totalCount'] is int
          ? triage['totalCount'] as int
          : items.length;
      OfflineCacheStore.instance.save(userId, 'supervisor_dashboard', 'home', {
        'dashboard': dashboard,
        'allProjects': roster.projects,
        'reviewerAssignments': roster.reviewerAssignments,
        'primaryCount': roster.primaryCount,
        'mentorCount': roster.mentorCount,
        'reviewerCount': roster.reviewerCount,
        'triageItems': items,
        'triageTotal': total,
      });
      return (
        dashboard: dashboard,
        allProjects: roster.projects,
        reviewerAssignments: roster.reviewerAssignments,
        primaryCount: roster.primaryCount,
        mentorCount: roster.mentorCount,
        reviewerCount: roster.reviewerCount,
        triageItems: items,
        triageTotal: total,
        triageError: triageError,
        offlineSavedAt: null,
      );
    } catch (error) {
      if (OfflineCacheStore.isNetworkOfflineError(error)) {
        final cached = OfflineCacheStore.instance.read(
          userId,
          'supervisor_dashboard',
          'home',
        );
        if (cached != null && cached.data is Json) {
          final map = cached.data as Json;
          final dash = objectOf(map['dashboard']);
          final cachedProjects = map['allProjects'] is List
              ? recordsOf(map['allProjects'])
              : (dash['projects'] is Json
                    ? PageData.fromJson(dash['projects']).items
                    : const <Json>[]);
          return (
            dashboard: dash,
            allProjects: cachedProjects,
            reviewerAssignments: map['reviewerAssignments'] is List
                ? recordsOf(map['reviewerAssignments'])
                : const <Json>[],
            primaryCount:
                (map['primaryCount'] as num?)?.toInt() ?? cachedProjects.length,
            mentorCount: (map['mentorCount'] as num?)?.toInt() ?? 0,
            reviewerCount: (map['reviewerCount'] as num?)?.toInt() ?? 0,
            triageItems: map['triageItems'] is List
                ? recordsOf(map['triageItems'])
                : const <Json>[],
            triageTotal: (map['triageTotal'] as num?)?.toInt() ?? 0,
            triageError: null,
            offlineSavedAt: cached.savedAtUtc,
          );
        }
      }
      rethrow;
    }
  }

  bool _matchesTriageForFilter(Json item, String filter, List<Json> projects) {
    if (filter == 'ALL') return true;
    final kind = textOf(item, 'kind', '').toUpperCase();
    final role = textOf(item, 'role', '').toUpperCase();
    final pid = (item['projectId'] as num?)?.toInt() ?? 0;
    final matchedProject = pid > 0
        ? projects.cast<Json?>().firstWhere(
            (p) => p != null && idOf(p) == pid,
            orElse: () => null,
          )
        : null;
    final projectHat = matchedProject == null
        ? ''
        : textOf(matchedProject, 'myHat', '').toUpperCase();

    final assignmentType = textOf(item, 'assignmentType', '').toUpperCase();
    final isMentorRequest =
        kind == 'SUPERVISOR_REQUEST' &&
        (role.contains('MENTOR') || assignmentType.contains('MENTOR'));
    final isPrimaryRequest =
        (kind == 'SUPERVISOR_REQUEST' && !isMentorRequest) ||
        kind == 'TEAM_LEADER_CHANGE_REQUEST';

    return switch (filter) {
      'PRIMARY' =>
        projectHat == 'PRIMARY' ||
            isPrimaryRequest ||
            kind == 'PROGRESS_REVIEW' ||
            kind == 'PROGRESS_REPORT_REVIEW' ||
            kind == 'FINAL_LOCK_APPROVAL' ||
            kind == 'MEETING_SIGN_OFF',
      'MENTOR_MKT' =>
        kind == 'FINAL_MENTOR_CHECK' ||
            isMentorRequest ||
            role.contains('MENTOR'),
      'FINAL_CONFIRM' =>
        kind == 'FINAL_LOCK_APPROVAL' ||
            kind == 'FINAL_SUBMISSION' ||
            kind.contains('FINAL_LOCK'),
      'REPORT' =>
        kind == 'PROGRESS_REVIEW' ||
            kind == 'PROGRESS_REPORT_REVIEW' ||
            kind == 'PROGRESS_REPORT' ||
            kind == 'MEETING_SIGN_OFF' ||
            kind == 'BROADCAST_SUBMISSION_REVIEW',
      'STAGE_REVIEW' =>
        kind == 'GATE_REVIEW_ASSIGNMENT' ||
            kind == 'ANNOTATION_REVISION_READY' ||
            projectHat == 'STAGE_REVIEWER',
      // Only genuine AI/health risk items (never inflate with regular HIGH reports).
      'RISK' =>
        kind == 'PROJECT_RISK_ALERT' ||
            kind == 'RISK_ALERT' ||
            kind == 'TASK_BLOCKED_48H' ||
            kind.contains('RISK'),
      _ => true,
    };
  }

  bool _matchesTriageRole(Json item, List<Json> projects) =>
      _matchesTriageForFilter(item, _roleFilter, projects);

  bool _matchesProjectRole(
    Json project,
    List<Json> triageItems,
    List<Json> allProjects,
  ) {
    final hat = textOf(
      project,
      'myHat',
      textOf(project, 'assignmentType', 'PRIMARY'),
    ).toUpperCase();
    if (_roleFilter == 'ALL') return true;
    // Strict D17 COI visual separation: Stage Review filter NEVER lists PRIMARY supervised groups!
    if (_roleFilter == 'STAGE_REVIEW') {
      return hat == 'STAGE_REVIEWER';
    }
    if (_roleFilter == 'PRIMARY') {
      return hat == 'PRIMARY';
    }
    final projectId = idOf(project);
    if (_roleFilter == 'MENTOR_MKT') {
      return hat == 'DISCIPLINE_MENTOR' ||
          triageItems.any(
            (t) =>
                (t['projectId'] as num?)?.toInt() == projectId &&
                _matchesTriageForFilter(t, 'MENTOR_MKT', allProjects),
          );
    }
    if (_roleFilter == 'FINAL_CONFIRM') {
      final lockState = textOf(
        project,
        'lockWorkflowStatus',
        textOf(project, 'finalLockStatus', ''),
      ).toUpperCase();
      return lockState.contains('PENDING') ||
          triageItems.any(
            (t) =>
                (t['projectId'] as num?)?.toInt() == projectId &&
                _matchesTriageForFilter(t, 'FINAL_CONFIRM', allProjects),
          );
    }
    if (_roleFilter == 'REPORT') {
      final pending = (project['pendingProgressReviews'] as num?)?.toInt() ?? 0;
      return pending > 0 ||
          triageItems.any(
            (t) =>
                (t['projectId'] as num?)?.toInt() == projectId &&
                _matchesTriageForFilter(t, 'REPORT', allProjects),
          );
    }
    if (_roleFilter == 'RISK') {
      final analysis = project['analysis'] is Json
          ? project['analysis'] as Json
          : const <String, dynamic>{};
      final risk = textOf(analysis, 'riskLevel', '').toUpperCase();
      return risk == 'HIGH' || risk == 'CRITICAL';
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => RemotePage<_SupervisorHomeData>(
    title: 'Tổng quan giảng viên',
    showHeading: widget.showHeading,
    revision: widget.revision,
    load: _load,
    content: (context, data, refresh) {
      final dashboard = data.dashboard;
      final workload = dashboard['workload'] is Json
          ? dashboard['workload'] as Json
          : const <String, dynamic>{};
      final assigned =
          (workload['assignedProjects'] as num?)?.toInt() ??
          (data.primaryCount + data.mentorCount);
      final maxProjects = (workload['profileMaxActiveProjects'] as num?)
          ?.toInt();
      final pendingReviews =
          (dashboard['pendingProgressReviews'] as num?)?.toInt() ?? 0;
      final overdueTasks = (dashboard['overdueTasks'] as num?)?.toInt() ?? 0;
      final asOf = parseUtcTimestamp(textOf(dashboard, 'asOfUtc', ''));
      final filteredTriage = data.triageItems
          .where((item) => _matchesTriageRole(item, data.allProjects))
          .toList();
      final visibleTriage = _showAllTriage
          ? filteredTriage
          : filteredTriage.take(8).toList();
      final filteredProjects = data.allProjects
          .where(
            (p) => _matchesProjectRole(p, data.triageItems, data.allProjects),
          )
          .toList();
      final hasMentorMktContext =
          data.mentorCount > 0 ||
          data.triageItems.any(
            (t) => _matchesTriageForFilter(t, 'MENTOR_MKT', data.allProjects),
          );
      final filterEntries = <MapEntry<String, String>>[
        const MapEntry('ALL', 'Tất cả'),
        if (data.primaryCount > 0) const MapEntry('PRIMARY', 'GVHD Chính'),
        if (hasMentorMktContext || _roleFilter == 'MENTOR_MKT')
          const MapEntry('MENTOR_MKT', 'Mentor MKT'),
        const MapEntry('STAGE_REVIEW', 'Phản biện Chặng'),
        const MapEntry('FINAL_CONFIRM', 'Xác nhận cuối'),
        const MapEntry('REPORT', 'Báo cáo tuần'),
        const MapEntry('RISK', 'Rủi ro AI'),
      ];
      final totalHatProjects =
          data.primaryCount + data.mentorCount + data.reviewerCount;
      final activeHatOptions = <(String, String, int)>[
        if (data.primaryCount > 0)
          ('PRIMARY', 'Hướng dẫn chính', data.primaryCount),
        if (hasMentorMktContext)
          ('MENTOR_MKT', 'Mentor Marketing', data.mentorCount),
        if (data.reviewerCount > 0)
          ('STAGE_REVIEW', 'Phản biện Chặng', data.reviewerCount),
      ];
      final activeRoleLabel = switch (_roleFilter) {
        'PRIMARY' => 'Hướng dẫn chính',
        'MENTOR_MKT' => 'Mentor Marketing',
        'STAGE_REVIEW' => 'Phản biện Chặng',
        'FINAL_CONFIRM' => 'Xác nhận bản cuối',
        'REPORT' => 'Duyệt báo cáo tuần',
        'RISK' => 'Theo dõi rủi ro AI',
        _ =>
          activeHatOptions.length == 1
              ? activeHatOptions.first.$2
              : 'Tất cả vai trò học vụ',
      };
      final heroCount = switch (_roleFilter) {
        'PRIMARY' => data.primaryCount,
        'MENTOR_MKT' => data.mentorCount,
        'STAGE_REVIEW' => data.reviewerCount,
        _ => assigned,
      };
      final heroSubtitle = switch (_roleFilter) {
        'PRIMARY' => 'Đang hướng dẫn chính',
        'MENTOR_MKT' => 'Đang cố vấn chuyên ngành Marketing',
        'STAGE_REVIEW' => 'Phiên Phản biện Chặng (độc lập vai trò)',
        _ =>
          maxProjects == null
              ? 'Đang phụ trách hướng dẫn'
              : 'Định mức hiện tại: $assigned/$maxProjects đồ án',
      };
      Future<void> pickRole() async {
        final chosen = await showModalBottomSheet<String>(
          context: context,
          useSafeArea: true,
          builder: (sheetCtx) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Chọn phạm vi vai trò học vụ',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 10),
                  PmsV1HairlineRow(
                    title: 'Tất cả vai trò học vụ',
                    subtitle: 'Tổng hợp $totalHatProjects phân công',
                    trailing: _roleFilter == 'ALL'
                        ? const Icon(
                            Icons.check_rounded,
                            color: AppColors.primary,
                          )
                        : null,
                    onTap: () => Navigator.pop(sheetCtx, 'ALL'),
                  ),
                  for (final opt in activeHatOptions)
                    PmsV1HairlineRow(
                      title: opt.$2,
                      subtitle: '${opt.$3} đồ án được phân công',
                      showDivider: opt != activeHatOptions.last,
                      trailing: _roleFilter == opt.$1
                          ? const Icon(
                              Icons.check_rounded,
                              color: AppColors.primary,
                            )
                          : null,
                      onTap: () => Navigator.pop(sheetCtx, opt.$1),
                    ),
                ],
              ),
            ),
          ),
        );
        if (chosen != null && mounted) {
          setState(() => _roleFilter = chosen);
        }
      }

      return [
        if (data.offlineSavedAt != null) ...[
          OfflineCacheBanner(
            savedAtUtc: data.offlineSavedAt!,
            onRetry: refresh,
          ),
          const SizedBox(height: 14),
        ],
        StaggeredFadeSlide(
          index: 0,
          child: PmsV1RoleHeader(
            avatar: InitialsAvatar(
              name: widget.auth.user?.fullName ?? 'GV',
              size: 46,
            ),
            title: widget.auth.user?.fullName ?? 'Giảng viên',
            roleLabel: activeRoleLabel,
            subtitle: 'KHÔNG GIAN GIẢNG VIÊN',
            onPickRole: activeHatOptions.length > 1 ? pickRole : null,
            trailing: InkWell(
              key: const Key('lecturer-availability-badge-btn'),
              borderRadius: BorderRadius.circular(999),
              onTap: () async {
                final changed = await showSupervisorProfileSheet(
                  context,
                  widget.auth,
                );
                if (changed && mounted) await refresh();
              },
              child: StatusBadge(
                workload['hasProfile'] == false
                    ? 'Chưa cấu hình'
                    : workload['isAvailable'] == true
                    ? 'Đang nhận nhóm'
                    : 'Đã đủ nhóm',
                tone: workload['hasProfile'] == false
                    ? StatusTone.warning
                    : workload['isAvailable'] == true
                    ? StatusTone.success
                    : StatusTone.neutral,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        StaggeredFadeSlide(
          index: 0,
          child: PmsV1CampusHeroCard(
            key: const Key('lecturer-campus-hero-card'),
            title: '$heroCount nhóm',
            subtitle: heroSubtitle,
            ctaLabel: _roleFilter == 'STAGE_REVIEW'
                ? 'Xem lịch phản biện'
                : 'Xem đồ án',
            onCtaPressed: _roleFilter == 'STAGE_REVIEW'
                ? () async {
                    await Navigator.push(
                      context,
                      AppPageRoute<void>(
                        builder: (_) => LecturerAssignmentsScreen(
                          auth: widget.auth,
                          onChanged: widget.onChanged,
                        ),
                      ),
                    );
                    if (mounted) await refresh();
                  }
                : widget.onOpenProjects,
          ),
        ),
        const SizedBox(height: 12),
        StaggeredFadeSlide(
          index: 1,
          child: HorizontalChoices(
            children: [
              for (final entry in filterEntries)
                Builder(
                  builder: (_) {
                    final count = entry.key == 'ALL'
                        ? data.triageItems.length
                        : data.triageItems
                              .where(
                                (item) => _matchesTriageForFilter(
                                  item,
                                  entry.key,
                                  data.allProjects,
                                ),
                              )
                              .length;
                    final label = count > 0
                        ? '${entry.value} ($count)'
                        : entry.value;
                    return ChoiceChip(
                      key: ValueKey('lecturer-role/${entry.key}'),
                      label: Text(label),
                      selected: _roleFilter == entry.key,
                      onSelected: (_) =>
                          setState(() => _roleFilter = entry.key),
                    );
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        StaggeredFadeSlide(
          index: 1,
          child: PmsV1Section(
            title: 'Phân bổ tải & Chờ xử lý',
            padding: const EdgeInsets.all(14),
            action: TextButton(
              onPressed: widget.onOpenProjects,
              style: TextButton.styleFrom(
                minimumSize: const Size(AcademicTokens.minTouch, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Chi tiết'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (totalHatProjects > 0) ...[
                  SegmentedDistributionBar(
                    key: const Key('lecturer-hat-distribution-bar'),
                    title: 'Phân bổ theo vai trò học vụ',
                    segments: [
                      DistributionSegment(
                        label: 'GVHD Chính',
                        count: data.primaryCount,
                        color: AppColors.primary,
                        selected: _roleFilter == 'PRIMARY',
                        onTap: () => setState(
                          () => _roleFilter = _roleFilter == 'PRIMARY'
                              ? 'ALL'
                              : 'PRIMARY',
                        ),
                      ),
                      DistributionSegment(
                        label: 'Mentor MKT',
                        count: data.mentorCount,
                        color: AppColors.tagMkt,
                        selected: _roleFilter == 'MENTOR_MKT',
                        onTap: () => setState(
                          () => _roleFilter = _roleFilter == 'MENTOR_MKT'
                              ? 'ALL'
                              : 'MENTOR_MKT',
                        ),
                      ),
                      DistributionSegment(
                        label: 'Phản biện',
                        count: data.reviewerCount,
                        color: AppColors.warning,
                        selected: _roleFilter == 'STAGE_REVIEW',
                        onTap: () => setState(
                          () => _roleFilter = _roleFilter == 'STAGE_REVIEW'
                              ? 'ALL'
                              : 'STAGE_REVIEW',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Divider(height: 1, color: AppColors.border),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: _LecturerDotStat(
                        color: AppColors.primary,
                        count: '$pendingReviews',
                        label: 'Báo cáo chờ',
                      ),
                    ),
                    Expanded(
                      child: _LecturerDotStat(
                        color: overdueTasks > 0
                            ? AppColors.danger
                            : AppColors.confirm,
                        count: '$overdueTasks',
                        label: 'Việc quá hạn',
                      ),
                    ),
                    Expanded(
                      child: _LecturerDotStat(
                        color: AppColors.warning,
                        count: '${data.reviewerCount}',
                        label: 'Phản biện',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        StaggeredFadeSlide(
          index: 2,
          child: QuickActionGrid(
            items: [
              QuickActionItem(
                label: 'Yêu cầu hướng dẫn',
                subtitle: 'Duyệt nhóm đăng ký',
                icon: Icons.assignment_ind_outlined,
                tone: StatusTone.primary,
                onTap: () async {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => SupervisorRequestsScreen(
                        auth: widget.auth,
                        onChanged: widget.onChanged,
                      ),
                    ),
                  );
                  if (mounted) await refresh();
                },
              ),
              QuickActionItem(
                key: const Key('open-lecturer-assignments-chip'),
                label: 'Phản biện Chặng',
                subtitle: data.reviewerCount > 0
                    ? '${data.reviewerCount} nhóm được phân công'
                    : 'Nhóm được phân công',
                icon: Icons.rate_review_outlined,
                tone: StatusTone.warning,
                onTap: () async {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => LecturerAssignmentsScreen(
                        auth: widget.auth,
                        onChanged: widget.onChanged,
                      ),
                    ),
                  );
                  if (mounted) await refresh();
                },
              ),
              QuickActionItem(
                label: 'Lịch tổng hợp',
                subtitle: 'Họp, phản biện & lịch rảnh',
                icon: Icons.calendar_month_outlined,
                tone: StatusTone.info,
                onTap: () async {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => CalendarScreen(
                        auth: widget.auth,
                        realtime: widget.realtime,
                        onChanged: widget.onChanged,
                      ),
                    ),
                  );
                  if (mounted) await refresh();
                },
              ),
              QuickActionItem(
                key: const Key('open-lecturer-broadcasts-chip'),
                label: 'Mốc kiểm tra chung',
                subtitle: 'Giao & duyệt đa nhóm',
                icon: Icons.campaign_outlined,
                tone: StatusTone.info,
                onTap: () async {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => LecturerBroadcastsScreen(
                        auth: widget.auth,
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
        const SizedBox(height: 22),
        SectionHeader(
          'Hàng đợi cần xử lý',
          icon: Icons.priority_high_outlined,
          trailing: data.triageError == null
              ? StatusBadge(
                  '${_roleFilter == 'ALL' ? data.triageTotal : filteredTriage.length} mục',
                  tone: filteredTriage.isNotEmpty
                      ? StatusTone.warning
                      : StatusTone.neutral,
                )
              : null,
        ),
        const SizedBox(height: 10),
        if (data.triageError != null)
          Notice(data.triageError!, retry: refresh)
        else if (filteredTriage.isEmpty)
          const EmptyStateCard(
            icon: Icons.task_alt,
            tone: StatusTone.success,
            title: 'Hiện chưa có mục khẩn cấp cần giảng viên phản hồi ngay.',
            subtitle: 'Báo cáo mới, lịch họp chờ ký hoặc yêu cầu duyệt sẽ tự động xuất hiện tại đây.',
          )
        else ...[
          for (final item in visibleTriage)
            RecordTile(
              title: humanizeDisplayText(textOf(item, 'title')),
              icon: DeepLinkRouter.iconForKind(textOf(item, 'kind', '')),
              urgent: const {
                'HIGH',
                'CRITICAL',
                'URGENT',
              }.contains(textOf(item, 'severity', '').toUpperCase()),
              badge: statusText(item['status']),
              badgeTone: StatusBadge.toneForStatus(item['status'] as String?),
              subtitle:
                  '${DeepLinkRouter.labelForKind(textOf(item, 'kind', ''))}${item['dueAt'] != null ? ' · Hạn ${displayDate(item['dueAt'])}' : ''}',
              onTap: () async {
                await DeepLinkRouter.openTriageItem(
                  context,
                  widget.auth,
                  item,
                  widget.onChanged,
                  realtime: widget.realtime,
                );
                if (mounted) await refresh();
              },
            ),
          if (filteredTriage.length > 8)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () =>
                    setState(() => _showAllTriage = !_showAllTriage),
                child: Text(
                  _showAllTriage
                      ? 'Thu gọn hàng đợi'
                      : 'Xem tất cả (${filteredTriage.length} mục)',
                ),
              ),
            ),
        ],
        const SizedBox(height: 20),
        SectionHeader(
          switch (_roleFilter) {
            'MENTOR_MKT' => 'Đồ án cố vấn (Mentor MKT)',
            'STAGE_REVIEW' => 'Đồ án Phản biện Chặng',
            'PRIMARY' => 'Đồ án GVHD Chính',
            _ => 'Đồ án phụ trách',
          },
          icon: Icons.folder_outlined,
          trailing: TextButton(
            onPressed: widget.onOpenProjects,
            child: const Text('Xem tất cả'),
          ),
        ),
        const SizedBox(height: 8),
        if (filteredProjects.isEmpty)
          EmptyStateCard(
            icon: Icons.folder_open_outlined,
            title: switch (_roleFilter) {
              'STAGE_REVIEW' => 'Chưa có nhóm Phản biện Chặng được phân công.',
              'MENTOR_MKT' => 'Chưa có đồ án liên ngành ở vai trò Mentor MKT.',
              _ => 'Chưa có đồ án phù hợp bộ lọc hiện tại.',
            },
            subtitle: _roleFilter == 'STAGE_REVIEW'
                ? 'Theo quy chế chống xung đột vai trò, các nhóm bạn đang hướng dẫn không xuất hiện tại mục Phản biện Chặng.'
                : 'Kiểm tra mục Yêu cầu hướng dẫn hoặc chuyển sang bộ lọc Tất cả.',
          )
        else
          for (final project in filteredProjects.take(5))
            _SupervisorProjectCard(
              project: project,
              onTap: () async {
                final hat = textOf(project, 'myHat', '').toUpperCase();
                final gateCode = textOf(project, 'gateCode', '');
                if (hat == 'STAGE_REVIEWER' && gateCode.isNotEmpty) {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => GateDetailScreen(
                        auth: widget.auth,
                        projectId: idOf(project),
                        gateCode: gateCode,
                        onChanged: widget.onChanged,
                      ),
                    ),
                  );
                } else {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => SupervisorProjectDetailScreen(
                        auth: widget.auth,
                        projectId: idOf(project),
                        onChanged: widget.onChanged,
                        realtime: widget.realtime,
                      ),
                    ),
                  );
                }
                if (mounted) await refresh();
              },
            ),
        if (asOf != null) ...[
          const SizedBox(height: 16),
          Text(
            'Cập nhật ${formatVietnamTime(asOf)} · Giờ Việt Nam',
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            textAlign: TextAlign.center,
          ),
        ],
      ];
    },
  );
}

class _SupervisorProjectCard extends StatelessWidget {
  const _SupervisorProjectCard({required this.project, required this.onTap});
  final Json project;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final analysis = project['analysis'] is Json
        ? project['analysis'] as Json
        : const <String, dynamic>{};
    final progressSummary = analysis['progressSummary'] is Json
        ? analysis['progressSummary'] as Json
        : const <String, dynamic>{};
    final progress = progressSummary['progressPercentage'] as num?;
    final risk = (analysis['riskLevel'] as String?)?.trim().toUpperCase();
    final healthPulse = textOf(
      project,
      'healthPulseStatus',
      textOf(analysis, 'healthPulseStatus', ''),
    ).toUpperCase();
    final pendingReviews =
        (project['pendingProgressReviews'] as num?)?.toInt() ?? 0;
    final overdueTasks =
        (progressSummary['overdueTasks'] as num?)?.toInt() ??
        (analysis['overdueTasks'] as num?)?.toInt() ??
        (project['overdueTasks'] as num?)?.toInt() ??
        0;
    final blockedTasks =
        (progressSummary['blockedTasks'] as num?)?.toInt() ??
        (analysis['blockedTasks'] as num?)?.toInt() ??
        (project['blockedTasks'] as num?)?.toInt() ??
        0;
    final teamName = textOf(project, 'teamName', '').trim();
    final majors = project['majors'] is List
        ? recordsOf(project['majors'])
        : const <Json>[];
    final hatCode = textOf(
      project,
      'myHat',
      textOf(project, 'assignmentType', ''),
    ).toUpperCase();
    final hatBadge = switch (hatCode) {
      'DISCIPLINE_MENTOR' => const MajorTag('Mentor MKT', code: 'MKT'),
      'STAGE_REVIEWER' => const StatusBadge(
        'Phản biện',
        tone: StatusTone.warning,
      ),
      'PRIMARY' => const StatusBadge('GVHD Chính', tone: StatusTone.primary),
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        accentColor: risk == 'HIGH' || risk == 'CRITICAL'
            ? AppColors.danger
            : hatCode == 'DISCIPLINE_MENTOR'
            ? AppColors.tagMkt
            : pendingReviews > 0
            ? AppColors.warning
            : AppColors.primary,
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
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
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            textOf(project, 'code'),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMuted,
                            ),
                          ),
                          ?hatBadge,
                        ],
                      ),
                      StatusBadge(
                        statusText(project['status']),
                        tone: StatusBadge.toneForStatus(
                          project['status'] as String?,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  textOf(project, 'title'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (teamName.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Nhóm: $teamName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
                if (majors.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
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
                ],
                const SizedBox(height: 12),
                if (progress != null)
                  ProgressBarRow(
                    label: 'Tiến độ',
                    valueLabel: '${progress.round()}%',
                    progress: progress / 100,
                    color: AppColors.primary,
                  )
                else
                  const Text(
                    'Chưa có số liệu tiến độ',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                if (pendingReviews > 0 ||
                    overdueTasks > 0 ||
                    blockedTasks > 0 ||
                    (risk != null && risk.isNotEmpty && risk != 'LOW') ||
                    healthPulse.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (risk != null && risk.isNotEmpty && risk != 'LOW')
                        StatusBadge(
                          statusText(risk),
                          tone: StatusBadge.toneForStatus(risk),
                        ),
                      if (healthPulse.isNotEmpty)
                        StatusBadge(
                          statusText(healthPulse),
                          tone: StatusBadge.toneForStatus(healthPulse),
                        ),
                      if (pendingReviews > 0)
                        StatusBadge(
                          '$pendingReviews báo cáo chờ nhận xét',
                          tone: StatusTone.warning,
                        ),
                      if (overdueTasks > 0)
                        StatusBadge(
                          '$overdueTasks quá hạn',
                          tone: StatusTone.danger,
                        ),
                      if (blockedTasks > 0)
                        StatusBadge(
                          '$blockedTasks bị chặn',
                          tone: StatusTone.warning,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Paginated list of supervised projects for `LECTURER`.
class SupervisorProjectsScreen extends StatefulWidget {
  const SupervisorProjectsScreen({
    super.key,
    required this.auth,
    required this.onChanged,
    this.realtime,
    this.revision = 0,
    this.showHeading = false,
  });

  final AuthController auth;
  final VoidCallback onChanged;
  final RealtimeHubManager? realtime;
  final int revision;
  final bool showHeading;

  @override
  State<SupervisorProjectsScreen> createState() =>
      _SupervisorProjectsScreenState();
}

class _SupervisorProjectsScreenState extends State<SupervisorProjectsScreen> {
  final _searchCtrl = TextEditingController();
  String _status = '';
  String _hat = '';
  String _riskFilter = '';
  String _sortBy = 'default';
  bool _attentionOnly = false;
  String _search = '';
  int _page = 1;
  int _revision = 0;

  static const _allProjectStatuses = <String, String>{
    '': 'Mọi trạng thái',
    'ACTIVE': 'Đang thực hiện',
    'APPROVED': 'Đã phê duyệt',
    'FINAL_SUBMISSION': 'Đang bàn giao',
    'SUPERVISOR_PENDING': 'Chờ GVHD',
    'UNDER_REVIEW': 'Đang thẩm định',
    'REVISION_REQUIRED': 'Cần chỉnh sửa',
    'SUBMITTED': 'Đã nộp đề cương',
    'DRAFT': 'Bản nháp',
    'COMPLETED': 'Hoàn thành',
    'REJECTED': 'Từ chối',
    'ARCHIVED': 'Đã lưu trữ',
  };

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int get _activeAdvancedFilterCount {
    var count = 0;
    if (_status.isNotEmpty) count++;
    if (_riskFilter.isNotEmpty) count++;
    if (_sortBy != 'default') count++;
    if (_attentionOnly) count++;
    return count;
  }

  Future<
    ({
      PageData page,
      int primaryCount,
      int mentorCount,
      int reviewerCount,
      List<Json> projectStates,
    })
  >
  _load() async {
    final roster = await LecturerProjectRoster.load(
      widget.auth,
      pageSize: 50,
      status: _status.isEmpty ? null : _status,
      search: _search.isEmpty ? null : _search,
    );
    final q = _search.trim().toLowerCase();
    final filtered = roster.projects.where((p) {
      if (_hat.isNotEmpty &&
          textOf(p, 'myHat', 'PRIMARY').toUpperCase() != _hat) {
        return false;
      }
      if (_status.isNotEmpty &&
          textOf(p, 'status', '').toUpperCase() != _status) {
        return false;
      }
      final analysis = p['analysis'] is Json
          ? p['analysis'] as Json
          : const <String, dynamic>{};
      final progressSummary = analysis['progressSummary'] is Json
          ? analysis['progressSummary'] as Json
          : const <String, dynamic>{};
      final risk = textOf(analysis, 'riskLevel', '').toUpperCase();
      if (_riskFilter.isNotEmpty && risk != _riskFilter) {
        return false;
      }
      if (_attentionOnly) {
        final pending = (p['pendingProgressReviews'] as num?)?.toInt() ?? 0;
        final overdue =
            (progressSummary['overdueTasks'] as num?)?.toInt() ??
            (analysis['overdueTasks'] as num?)?.toInt() ??
            0;
        final isRisky = risk == 'HIGH' || risk == 'CRITICAL';
        if (pending == 0 && overdue == 0 && !isRisky) return false;
      }
      if (q.isNotEmpty) {
        final code = textOf(p, 'code', '').toLowerCase();
        final title = textOf(p, 'title', '').toLowerCase();
        final team = textOf(p, 'teamName', '').toLowerCase();
        if (!code.contains(q) && !title.contains(q) && !team.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    if (_sortBy != 'default') {
      double progressOf(Json p) {
        final a = p['analysis'] is Json ? p['analysis'] as Json : const {};
        final ps = a['progressSummary'] is Json
            ? a['progressSummary'] as Json
            : const {};
        return (ps['progressPercentage'] as num?)?.toDouble() ?? 101;
      }

      int overdueOf(Json p) {
        final a = p['analysis'] is Json ? p['analysis'] as Json : const {};
        final ps = a['progressSummary'] is Json
            ? a['progressSummary'] as Json
            : const {};
        return (ps['overdueTasks'] as num?)?.toInt() ??
            (a['overdueTasks'] as num?)?.toInt() ??
            0;
      }

      filtered.sort((a, b) {
        return switch (_sortBy) {
          'progress_asc' => progressOf(a).compareTo(progressOf(b)),
          'overdue_desc' => overdueOf(b).compareTo(overdueOf(a)),
          'pending_desc' =>
            ((b['pendingProgressReviews'] as num?)?.toInt() ?? 0).compareTo(
              (a['pendingProgressReviews'] as num?)?.toInt() ?? 0,
            ),
          _ => 0,
        };
      });
    }

    const pageSize = 15;
    final total = filtered.length;
    final totalPages = total == 0 ? 1 : ((total + pageSize - 1) ~/ pageSize);
    final safePage = _page.clamp(1, totalPages);
    final start = (safePage - 1) * pageSize;
    final slice = start < total
        ? filtered.sublist(start, (start + pageSize).clamp(0, total))
        : const <Json>[];
    return (
      page: PageData(slice, safePage, totalPages, total),
      primaryCount: roster.primaryCount,
      mentorCount: roster.mentorCount,
      reviewerCount: roster.reviewerCount,
      projectStates: roster.projectStates,
    );
  }

  Future<void> _openFilterSheet() async {
    var nextStatus = _status;
    var nextRisk = _riskFilter;
    var nextSort = _sortBy;
    var nextAttention = _attentionOnly;

    final applied = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setSheet) => KeyboardSafeSheet(
          title: 'Lọc & sắp xếp đồ án',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                key: const Key('supervisor-projects-status-dropdown'),
                initialValue: _allProjectStatuses.containsKey(nextStatus)
                    ? nextStatus
                    : '',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Trạng thái đồ án',
                ),
                items: [
                  for (final entry in _allProjectStatuses.entries)
                    DropdownMenuItem<String>(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (v) => setSheet(() => nextStatus = v ?? ''),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('supervisor-projects-risk-dropdown'),
                initialValue: nextRisk,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Mức độ rủi ro AI',
                ),
                items: const [
                  DropdownMenuItem(value: '', child: Text('Tất cả mức rủi ro')),
                  DropdownMenuItem(
                    value: 'CRITICAL',
                    child: Text('Nghiêm trọng'),
                  ),
                  DropdownMenuItem(value: 'HIGH', child: Text('Rủi ro cao')),
                  DropdownMenuItem(value: 'MEDIUM', child: Text('Trung bình')),
                  DropdownMenuItem(value: 'LOW', child: Text('Ổn định')),
                  DropdownMenuItem(
                    value: 'INSUFFICIENT_DATA',
                    child: Text('Chưa đủ dữ liệu'),
                  ),
                ],
                onChanged: (v) => setSheet(() => nextRisk = v ?? ''),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('supervisor-projects-sort-dropdown'),
                initialValue: nextSort,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Sắp xếp theo'),
                items: const [
                  DropdownMenuItem(value: 'default', child: Text('Mặc định')),
                  DropdownMenuItem(
                    value: 'progress_asc',
                    child: Text('Tiến độ thấp nhất trước'),
                  ),
                  DropdownMenuItem(
                    value: 'overdue_desc',
                    child: Text('Nhiều việc quá hạn nhất'),
                  ),
                  DropdownMenuItem(
                    value: 'pending_desc',
                    child: Text('Nhiều báo cáo chờ duyệt nhất'),
                  ),
                ],
                onChanged: (v) => setSheet(() => nextSort = v ?? 'default'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Chỉ hiện đồ án cần chú ý',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Có báo cáo chờ duyệt, việc quá hạn hoặc rủi ro cao.',
                ),
                value: nextAttention,
                onChanged: (v) => setSheet(() => nextAttention = v),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () {
                      setSheet(() {
                        nextStatus = '';
                        nextRisk = '';
                        nextSort = 'default';
                        nextAttention = false;
                      });
                    },
                    child: const Text('Đặt lại'),
                  ),
                  FilledButton(
                    key: const Key('supervisor-projects-filter-apply-btn'),
                    onPressed: () => Navigator.pop(sheetCtx, true),
                    child: const Text('Áp dụng'),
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
        _status = nextStatus;
        _riskFilter = nextRisk;
        _sortBy = nextSort;
        _attentionOnly = nextAttention;
        _page = 1;
        _revision++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final advCount = _activeAdvancedFilterCount;
    return RemotePage<
      ({
        PageData page,
        int primaryCount,
        int mentorCount,
        int reviewerCount,
        List<Json> projectStates,
      })
    >(
      title: 'Đồ án phụ trách',
      showHeading: widget.showHeading,
      scopeKey:
          '$_hat/$_status/$_riskFilter/$_sortBy/$_attentionOnly/$_search/$_page',
      revision: widget.revision + _revision,
      load: _load,
      leading: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Tìm mã, tên đồ án hoặc nhóm',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _search.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Xóa tìm kiếm',
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() {
                            _searchCtrl.clear();
                            _search = '';
                            _page = 1;
                            _revision++;
                          }),
                        ),
                ),
                onSubmitted: (value) => setState(() {
                  _search = value.trim();
                  _page = 1;
                  _revision++;
                }),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: const Key('supervisor-projects-filter-btn'),
              onPressed: _openFilterSheet,
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: Text(advCount > 0 ? 'Lọc ($advCount)' : 'Lọc'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        HorizontalChoices(
          children: [
            for (final entry in const {
              '': 'Tất cả vai trò',
              'PRIMARY': 'GVHD Chính',
              'DISCIPLINE_MENTOR': 'Mentor MKT',
              'STAGE_REVIEWER': 'Phản biện Chặng',
            }.entries)
              ChoiceChip(
                key: ValueKey('supervisor-projects-hat/${entry.key}'),
                label: Text(entry.value),
                selected: _hat == entry.key,
                onSelected: (_) => setState(() {
                  _hat = entry.key;
                  _page = 1;
                  _revision++;
                }),
              ),
          ],
        ),
        const SizedBox(height: 6),
        HorizontalChoices(
          children: [
            for (final entry in const {
              '': 'Mọi trạng thái',
              'ACTIVE': 'Đang thực hiện',
              'FINAL_SUBMISSION': 'Đang bàn giao',
              'APPROVED': 'Đã duyệt',
              'COMPLETED': 'Hoàn thành',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _status == entry.key,
                onSelected: (_) => setState(() {
                  _status = entry.key;
                  _page = 1;
                  _revision++;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      content: (context, data, refresh) {
        final page = data.page;
        return [
          if (data.projectStates.isNotEmpty) ...[
            Surface(
              padding: const EdgeInsets.all(14),
              child: SegmentedDistributionBar(
                key: const Key('supervisor-projects-states-bar'),
                title: 'Trạng thái các nhóm phụ trách (chạm để lọc)',
                segments: [
                  for (final s in data.projectStates)
                    DistributionSegment(
                      label: statusText(s['status']),
                      count: (s['count'] as num?)?.toInt() ?? 0,
                      color: chartColorForTone(
                        StatusBadge.toneForStatus(s['status'] as String?),
                      ),
                      selected:
                          _status == textOf(s, 'status', '').toUpperCase(),
                      onTap: () {
                        final code = textOf(s, 'status', '').toUpperCase();
                        setState(() {
                          _status = _status == code ? '' : code;
                          _page = 1;
                          _revision++;
                        });
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (page.items.isEmpty)
            const EmptyStateCard(
              icon: Icons.folder_off_outlined,
              title: 'Không có đồ án phù hợp bộ lọc.',
              subtitle:
                  'Thử đổi vai trò, từ khóa tìm kiếm hoặc trạng thái khác.',
            ),
          for (final project in page.items)
            _SupervisorProjectCard(
              project: project,
              onTap: () async {
                final hat = textOf(project, 'myHat', '').toUpperCase();
                final gateCode = textOf(project, 'gateCode', '');
                if (hat == 'STAGE_REVIEWER' && gateCode.isNotEmpty) {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => GateDetailScreen(
                        auth: widget.auth,
                        projectId: idOf(project),
                        gateCode: gateCode,
                        onChanged: widget.onChanged,
                      ),
                    ),
                  );
                } else {
                  await Navigator.push(
                    context,
                    AppPageRoute<void>(
                      builder: (_) => SupervisorProjectDetailScreen(
                        auth: widget.auth,
                        projectId: idOf(project),
                        onChanged: widget.onChanged,
                        realtime: widget.realtime,
                      ),
                    ),
                  );
                }
                if (mounted) await refresh();
              },
            ),
          if (page.totalPages > 1)
            Pagination(
              data: page,
              change: (next) => setState(() {
                _page = next;
                _revision++;
              }),
            ),
        ];
      },
    );
  }
}

/// Supervisor view of a single project: overview, milestones, reports/meetings with quick feedback, chat & AI.
class SupervisorProjectDetailScreen extends StatefulWidget {
  const SupervisorProjectDetailScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.onChanged,
    this.realtime,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback onChanged;
  final RealtimeHubManager? realtime;

  @override
  State<SupervisorProjectDetailScreen> createState() =>
      _SupervisorProjectDetailScreenState();
}

class _SupervisorProjectDetailScreenState
    extends State<SupervisorProjectDetailScreen> {
  bool _openingChat = false;

  Future<
    ({
      Json project,
      Json? team,
      List<Json> milestones,
      List<Json> progress,
      ProjectRoleContext roleContext,
      int pendingReports,
    })
  >
  _load() async {
    final results = await Future.wait<Object?>([
      widget.auth.getJson('/api/v1/projects/${widget.projectId}'),
      widget.auth.request('/api/v1/milestones/project/${widget.projectId}'),
      widget.auth
          .request('/api/v1/milestones/project/${widget.projectId}/progress')
          .catchError((_) => <dynamic>[]),
      widget.auth
          .request(
            '/api/v1/projects/${widget.projectId}/progress-reports?status=SUBMITTED&page=1&pageSize=1',
          )
          .catchError((_) => null),
    ]);
    final project = objectOf(results[0]);
    final rawTeamId = project['teamId'];
    final teamId = rawTeamId is int && rawTeamId > 0 ? rawTeamId : null;
    Json? team;
    if (teamId != null) {
      final rawTeam = await widget.auth
          .request('/api/v1/teams/$teamId')
          .catchError((_) => null);
      if (rawTeam is Json) team = rawTeam;
    }
    final roleContext = await ProjectRoleContext.resolve(
      widget.auth,
      widget.projectId,
      project: project,
      team: team,
    );
    final milestones = recordsOf(results[1]);
    milestones.sort(
      (a, b) => ((a['sortOrder'] as num?) ?? 0).compareTo(
        (b['sortOrder'] as num?) ?? 0,
      ),
    );
    final pendingRaw = results[3];
    final pendingReports = pendingRaw is Json
        ? ((pendingRaw['totalCount'] as num?)?.toInt() ??
              (pendingRaw['items'] is List
                  ? (pendingRaw['items'] as List).length
                  : 0))
        : ((project['pendingProgressReviews'] as num?)?.toInt() ?? 0);
    return (
      project: project,
      team: team,
      milestones: milestones,
      progress: results[2] is List ? recordsOf(results[2]) : const <Json>[],
      roleContext: roleContext,
      pendingReports: pendingReports,
    );
  }

  Json? _milestoneProgressRow(List<Json> progress, int milestoneId) {
    for (final row in progress) {
      if (row['milestoneId'] == milestoneId &&
          row['progressPercentage'] is num) {
        return row;
      }
    }
    return null;
  }

  Future<void> _openDefenseEligibilitySheet(
    Json project,
    Future<void> Function() refresh,
  ) async {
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
                key: const Key('supervisor-defense-eligibility-dropdown'),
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
                    child: Text('Bảo vệ lần 2'),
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
                    child: const Text('Hủy'),
                  ),
                  FilledButton(
                    key: const Key('supervisor-defense-eligibility-save-btn'),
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
        '/api/v1/projects/${widget.projectId}/defense-eligibility',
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
      }, projectId: widget.projectId);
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

  Future<void> _openGroupChat(Future<void> Function() refresh) async {
    if (_openingChat) return;
    setState(() => _openingChat = true);
    try {
      final conv = objectOf(
        await widget.auth.request(
          '/api/v1/chat/projects/${widget.projectId}/conversation',
          method: 'POST',
        ),
      );
      final convId = chatId(conv);
      if (!mounted) return;
      await Navigator.push(
        context,
        AppPageRoute<void>(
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Chi tiết đồ án'),
      actions: [
        if (widget.auth.user?.isLecturer ?? false)
          IconButton(
            tooltip: 'Chat nhóm đồ án',
            onPressed: _openingChat ? null : () => _openGroupChat(() async {}),
            icon: const Icon(Icons.chat_bubble_outline),
          ),
      ],
    ),
    body:
        RemotePage<
          ({
            Json project,
            Json? team,
            List<Json> milestones,
            List<Json> progress,
            ProjectRoleContext roleContext,
            int pendingReports,
          })
        >(
          title: 'Chi tiết đồ án',
          showHeading: false,
          load: _load,
          content: (context, data, refresh) {
            final project = data.project;
            final team = data.team;
            final roleCtx = data.roleContext;
            final isOversight =
                roleCtx.isDepartmentStaff && !roleCtx.isAssignedSupervisor;
            final majors = project['majors'] is List
                ? recordsOf(project['majors'])
                : const <Json>[];
            Future<void> openSub(Widget screen, String title) async {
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

            final myRoleLabel = roleCtx.viewerRoleLabel;
            final pendingReports = data.pendingReports;
            var totalTasks = 0;
            var doneTasks = 0;
            for (final row in data.progress) {
              totalTasks += (row['totalTasks'] as num?)?.toInt() ?? 0;
              doneTasks += (row['doneTasks'] as num?)?.toInt() ?? 0;
            }
            final overallPct = totalTasks > 0
                ? (doneTasks / totalTasks).clamp(0.0, 1.0)
                : (data.progress.isNotEmpty
                      ? ((data.progress.fold<double>(
                                      0,
                                      (sum, r) =>
                                          sum +
                                          ((r['progressPercentage'] as num?)
                                                  ?.toDouble() ??
                                              0),
                                    ) /
                                    data.progress.length) /
                                100)
                            .clamp(0.0, 1.0)
                      : null);

            return [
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
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                textOf(project, 'code'),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                  color: AppColors.primary,
                                ),
                              ),
                              if (roleCtx.isDisciplineMentor)
                                const MajorTag('Mentor MKT', code: 'MKT')
                              else
                                StatusBadge(
                                  myRoleLabel,
                                  tone: roleCtx.isStageReviewer
                                      ? StatusTone.warning
                                      : StatusTone.info,
                                ),
                            ],
                          ),
                          StatusBadge(
                            statusText(project['status']),
                            tone: StatusBadge.toneForStatus(
                              project['status'] as String?,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                textOf(project, 'title'),
                                style: const TextStyle(
                                  fontSize: 18.5,
                                  height: 1.35,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.text,
                                ),
                              ),
                              if (roleCtx.primarySupervisorName != null ||
                                  roleCtx.disciplineMentorName != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  [
                                    if (roleCtx.primarySupervisorName != null)
                                      'GVHD Chính: ${roleCtx.primarySupervisorName}',
                                    if (roleCtx.disciplineMentorName != null)
                                      'Mentor MKT: ${roleCtx.disciplineMentorName}',
                                  ].join(' · '),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (overallPct != null) ...[
                          const SizedBox(width: 12),
                          AcademicProgressRing(
                            progress: overallPct,
                            size: 62,
                            caption: totalTasks > 0
                                ? '$doneTasks/$totalTasks'
                                : null,
                          ),
                        ],
                      ],
                    ),
                    if (majors.isNotEmpty ||
                        textOf(
                          project,
                          'defenseEligibilityStatus',
                          textOf(project, 'defenseEligibility', ''),
                        ).isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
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
                                if (mLabel.isEmpty) {
                                  return const SizedBox.shrink();
                                }
                                return MajorTag(mLabel, code: mCode);
                              },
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
                    ],
                  ],
                ),
              ),
              if (pendingReports > 0 && !isOversight) ...[
                const SizedBox(height: 12),
                AcademicNotice(
                  tone: NoticeTone.waiting,
                  title: '$pendingReports báo cáo tiến độ đang chờ nhận xét',
                  message: 'Mở mục Báo cáo & nhận xét để phản hồi kịp thời cho nhóm.',
                  action: OutlinedButton.icon(
                    onPressed: () => openSub(
                      ActivityScreen(
                        auth: widget.auth,
                        projectId: widget.projectId,
                        meetings: false,
                        onChanged: widget.onChanged,
                      ),
                      'Báo cáo & nhận xét',
                    ),
                    icon: const Icon(Icons.fact_check_outlined, size: 17),
                    label: const Text('Mở báo cáo chờ nhận xét'),
                  ),
                ),
              ],
              if (isOversight) ...[
                const SizedBox(height: 12),
                AcademicNotice(
                  tone: NoticeTone.info,
                  title: roleCtx.isLeadDepartmentStaff
                      ? 'Chế độ giám sát — Bộ môn chủ trì'
                      : 'Chế độ theo dõi — Bộ môn phối hợp (chỉ đọc)',
                  message: 'Theo dõi sức khỏe đồ án, tiến độ Mốc 1–4, Đánh giá chéo và Bàn giao cuối kỳ theo phạm vi đơn vị.',
                  action: roleCtx.isLeadDepartmentStaff
                      ? OutlinedButton.icon(
                          key: const Key('supervisor-defense-eligibility-btn'),
                          onPressed: () =>
                              _openDefenseEligibilitySheet(project, refresh),
                          icon: const Icon(
                            Icons.verified_user_outlined,
                            size: 17,
                          ),
                          label: const Text('Cập nhật điều kiện bảo vệ'),
                        )
                      : null,
                ),
              ],
              const SizedBox(height: 16),
              GroupedBentoSection(
                title: roleCtx.isDisciplineMentor
                    ? 'Cố vấn chuyên ngành (MKT)'
                    : isOversight
                    ? 'Giám sát học vụ & Sức khỏe'
                    : 'Hướng dẫn & Điều phối',
                icon: Icons.workspaces_outlined,
                items: [
                  if (!isOversight) ...[
                    QuickActionItem(
                      label: 'Báo cáo & nhận xét',
                      subtitle: pendingReports > 0
                          ? '$pendingReports báo cáo chờ góp ý'
                          : 'Đọc & góp ý tiến độ',
                      icon: Icons.fact_check_outlined,
                      tone: pendingReports > 0
                          ? StatusTone.warning
                          : StatusTone.primary,
                      onTap: () => openSub(
                        ActivityScreen(
                          auth: widget.auth,
                          projectId: widget.projectId,
                          meetings: false,
                          onChanged: widget.onChanged,
                        ),
                        'Báo cáo & nhận xét',
                      ),
                    ),
                    QuickActionItem(
                      label: 'Lịch họp',
                      subtitle: 'Điểm danh, video & biên bản',
                      icon: Icons.event_outlined,
                      tone: StatusTone.info,
                      onTap: () => openSub(
                        ActivityScreen(
                          auth: widget.auth,
                          projectId: widget.projectId,
                          meetings: true,
                          onChanged: widget.onChanged,
                        ),
                        'Lịch họp',
                      ),
                    ),
                  ],
                  QuickActionItem(
                    label: 'Công việc đồ án',
                    subtitle: 'Danh sách & bảng cột',
                    icon: Icons.check_box_outlined,
                    tone: StatusTone.info,
                    onTap: () => openSub(
                      TasksScreen(
                        auth: widget.auth,
                        projectId: widget.projectId,
                        projectTitle: textOf(project, 'title'),
                        showHeading: false,
                        onChanged: widget.onChanged,
                      ),
                      'Công việc đồ án',
                    ),
                  ),
                  QuickActionItem(
                    label: 'Sức khỏe & Đóng góp',
                    subtitle: 'Mức đóng góp & cảnh báo',
                    icon: Icons.monitor_heart_outlined,
                    tone: StatusTone.warning,
                    onTap: () => Navigator.push(
                      context,
                      AppPageRoute<void>(
                        builder: (_) => LecturerHealthHeatmapScreen(
                          auth: widget.auth,
                          projectId: widget.projectId,
                          projectTitle: textOf(project, 'title'),
                          realtime: widget.realtime,
                        ),
                      ),
                    ),
                  ),
                  if (!isOversight) ...[
                    QuickActionItem(
                      label: 'Việc sau họp',
                      subtitle: 'Đầu việc phát sinh sau họp',
                      icon: Icons.checklist_outlined,
                      tone: StatusTone.warning,
                      onTap: () async {
                        await Navigator.push(
                          context,
                          AppPageRoute<void>(
                            builder: (_) => ActionItemsScreen(
                              auth: widget.auth,
                              projectId: widget.projectId,
                              onChanged: widget.onChanged,
                            ),
                          ),
                        );
                        if (mounted) await refresh();
                      },
                    ),
                    QuickActionItem(
                      key: const Key('supervisor-project-decisions-action'),
                      label: 'Quyết định đồ án',
                      subtitle: 'Nhật ký chốt từ họp & chat',
                      icon: Icons.gavel_outlined,
                      tone: StatusTone.primary,
                      onTap: () async {
                        await Navigator.push(
                          context,
                          AppPageRoute<void>(
                            builder: (_) => ProjectDecisionsScreen(
                              auth: widget.auth,
                              projectId: widget.projectId,
                            ),
                          ),
                        );
                        if (mounted) await refresh();
                      },
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 18),
              GroupedBentoSection(
                title: 'Mốc 1–4 & Bàn giao cuối',
                icon: Icons.school_outlined,
                items: [
                  QuickActionItem(
                    label: 'Tiến trình Mốc 1–4',
                    subtitle: 'Minh chứng & nhận xét',
                    icon: Icons.flag_circle_outlined,
                    tone: StatusTone.primary,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => GateTimelineScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  QuickActionItem(
                    label: 'Bàn giao cuối kỳ',
                    subtitle: roleCtx.isDisciplineMentor
                        ? 'Kiểm tra phần MKT'
                        : 'Xác nhận & EduNext',
                    icon: Icons.verified_user_outlined,
                    tone: StatusTone.warning,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => FinalLockScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  QuickActionItem(
                    label: 'Đánh giá chéo',
                    subtitle: 'Đối chiếu Box Voting',
                    icon: Icons.stars_outlined,
                    tone: StatusTone.info,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => PeerEvaluationScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            onChanged: widget.onChanged,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                  QuickActionItem(
                    label: 'Kho sản phẩm & Tài liệu',
                    subtitle: 'Tệp đồ án & tham khảo',
                    icon: Icons.folder_special_outlined,
                    tone: StatusTone.success,
                    onTap: () async {
                      await Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => ProjectTrackingScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                  ),
                ],
              ),
              if (!isOversight) ...[
                const SizedBox(height: 18),
                GroupedBentoSection(
                  title: 'Phối hợp & Trọng tâm',
                  icon: Icons.forum_outlined,
                  items: [
                    QuickActionItem(
                      label: 'Kênh thảo luận',
                      subtitle: 'Kênh chung, IT & MKT',
                      icon: Icons.forum_outlined,
                      tone: StatusTone.info,
                      onTap: () => Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => ProjectChannelsScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            projectTitle: textOf(project, 'title'),
                          ),
                        ),
                      ),
                    ),
                    QuickActionItem(
                      key: const Key('supervisor-weekly-focus-action'),
                      label: 'Trọng tâm tuần',
                      subtitle: 'Ghim việc ưu tiên tuần',
                      icon: Icons.star_outline_rounded,
                      tone: StatusTone.primary,
                      onTap: () => Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => WeeklyFocusScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            onChanged: widget.onChanged,
                          ),
                        ),
                      ),
                    ),
                    QuickActionItem(
                      key: const Key('supervisor-project-broadcasts-action'),
                      label: 'Mốc kiểm tra chung',
                      subtitle: 'Phản hồi & xác nhận',
                      icon: Icons.campaign_outlined,
                      tone: StatusTone.info,
                      onTap: () => Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => ProjectBroadcastsScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            onChanged: widget.onChanged,
                          ),
                        ),
                      ),
                    ),
                    QuickActionItem(
                      label: 'Tài nguyên ghim',
                      subtitle: 'Figma, Drive, Repo',
                      icon: Icons.push_pin_outlined,
                      tone: StatusTone.success,
                      onTap: () => Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => PinnedResourcesScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            readOnly:
                                textOf(project, 'status', '').toUpperCase() !=
                                'ACTIVE',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              Surface(
                accentColor: AppColors.primary,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionHeader(
                      'Trợ lý AI & Rà soát',
                      icon: Icons.auto_awesome_outlined,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => AiHomeScreen(
                                  auth: widget.auth,
                                  projectId: widget.projectId,
                                ),
                              ),
                            );
                            if (mounted) await refresh();
                          },
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 18,
                          ),
                          label: const Text('Trợ lý AI'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => SubmissionPreflightScreen(
                                auth: widget.auth,
                                projectId: widget.projectId,
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.fact_check_outlined, size: 18),
                          label: const Text('Kiểm tra trước nộp'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => ContributionFairnessScreen(
                                auth: widget.auth,
                                projectId: widget.projectId,
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.balance_outlined, size: 18),
                          label: const Text('Công bằng AI'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Surface(
                padding: EdgeInsets.zero,
                child: ExpansionTile(
                  key: const PageStorageKey('supervisor-project-description'),
                  leading: const Icon(
                    Icons.description_outlined,
                    color: AppColors.primary,
                  ),
                  title: const Text(
                    'Nội dung đồ án',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Mô tả, mục tiêu và kết quả dự kiến',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  children: [
                    ContentSection('Tên đồ án', textOf(project, 'title')),
                    for (final entry in const {
                      'description': 'Mô tả',
                      'objectives': 'Mục tiêu',
                      'problemStatement': 'Vấn đề cần giải quyết',
                      'expectedOutput': 'Kết quả dự kiến',
                    }.entries)
                      ContentSection(
                        entry.value,
                        textOf(project, entry.key, ''),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              SectionHeader(
                'Mốc tiến độ',
                icon: Icons.flag_outlined,
                trailing: StatusBadge('${data.milestones.length} mốc'),
              ),
              const SizedBox(height: 10),
              if (data.milestones.isEmpty)
                const EmptyStateCard(
                  icon: Icons.flag_outlined,
                  title: 'Đồ án chưa có mốc tiến độ.',
                )
              else
                for (final milestone in data.milestones)
                  Builder(
                    builder: (context) {
                      final mProgress = _milestoneProgressRow(
                        data.progress,
                        idOf(milestone),
                      );
                      final pct = mProgress?['progressPercentage'] as num?;
                      return RecordTile(
                        title: textOf(milestone, 'title'),
                        icon: Icons.flag_outlined,
                        badge: statusText(milestone['status']),
                        badgeTone: StatusBadge.toneForStatus(
                          milestone['status'] as String?,
                        ),
                        subtitle: 'Hạn: ${displayDate(milestone['dueDate'])}',
                        progress: pct == null
                            ? null
                            : (pct / 100).clamp(0.0, 1.0),
                        progressLabel: mProgress == null
                            ? null
                            : '${mProgress['doneTasks'] ?? 0}/${mProgress['totalTasks'] ?? 0} việc hoàn tất',
                        onTap: () async {
                          await openEntity(
                            context,
                            widget.auth,
                            EntityTarget('MILESTONE', idOf(milestone)),
                            widget.onChanged,
                            realtime: widget.realtime,
                          );
                          if (mounted) await refresh();
                        },
                      );
                    },
                  ),
              if (team != null) ...[
                const SizedBox(height: 22),
                SectionHeader(
                  'Nhóm thực hiện',
                  icon: Icons.groups_outlined,
                  trailing: StatusBadge(textOf(team, 'code')),
                ),
                const SizedBox(height: 10),
                for (final member
                    in team['members'] is List
                        ? recordsOf(team['members'])
                        : const <Json>[])
                  Builder(
                    builder: (context) {
                      final fullName = textOf(member, 'fullName');
                      final isLeader = member['isLeader'] == true;
                      final mId = (member['majorId'] as num?)?.toInt();
                      String majorLabel = textOf(
                        member,
                        'majorCode',
                        textOf(member, 'majorName', ''),
                      );
                      if (majorLabel.isEmpty && mId != null) {
                        for (final mj in majors) {
                          final id =
                              (mj['majorId'] as num?)?.toInt() ?? idOf(mj);
                          if (id == mId) {
                            majorLabel = textOf(
                              mj,
                              'majorCode',
                              textOf(mj, 'majorName', textOf(mj, 'name', '')),
                            );
                            break;
                          }
                        }
                      }
                      final qual = textOf(member, 'qualificationStatus', '');
                      final sub = [
                        if (textOf(member, 'studentCode', '').isNotEmpty)
                          textOf(member, 'studentCode'),
                        if (majorLabel.isNotEmpty) majorLabel,
                        if (textOf(member, 'email', '').isNotEmpty)
                          textOf(member, 'email'),
                      ].join(' · ');
                      return RecordTile(
                        title: fullName,
                        leadingWidget: InitialsAvatar(
                          name: fullName,
                          size: 40,
                          highlighted: isLeader,
                        ),
                        badge: isLeader ? 'Trưởng nhóm' : 'Thành viên',
                        badgeTone: isLeader
                            ? StatusTone.primary
                            : StatusTone.neutral,
                        secondaryBadge: qual.isNotEmpty
                            ? statusText(qual)
                            : null,
                        secondaryBadgeTone: StatusBadge.toneForStatus(qual),
                        subtitle: sub.isEmpty ? 'Thành viên nhóm' : sub,
                      );
                    },
                  ),
              ],
            ];
          },
        ),
  );
}

/// Supervisor requests inbox: accept or reject student supervision requests.
class SupervisorRequestsScreen extends StatefulWidget {
  const SupervisorRequestsScreen({
    super.key,
    required this.auth,
    required this.onChanged,
    this.initialTab = 'SUPERVISION',
  });

  final AuthController auth;
  final VoidCallback onChanged;
  final String initialTab;

  @override
  State<SupervisorRequestsScreen> createState() =>
      _SupervisorRequestsScreenState();
}

class _SupervisorRequestsScreenState extends State<SupervisorRequestsScreen> {
  late String _tab = widget.initialTab == 'LEADER_CHANGE'
      ? 'LEADER_CHANGE'
      : 'SUPERVISION';
  String _status = 'PENDING';
  String _roleFilter = '';
  String _search = '';
  final _searchCtrl = TextEditingController();
  int _revision = 0;
  bool _saving = false;
  bool _openingDialog = false;
  String? _notice;
  bool _failed = false;

  // Capacity summary & hydrated proposal/team cache
  Json? _workload;
  final Map<int, Json> _projectCache = <int, Json>{};
  final Map<int, Json> _teamCache = <int, Json>{};
  final Set<int> _hydratingProjects = <int>{};
  final Set<int> _hydratingTeams = <int>{};

  @override
  void initState() {
    super.initState();
    _loadWorkload();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadWorkload() async {
    try {
      final raw = await widget.auth.request(
        '/api/v1/dashboards/supervisor?page=1&pageSize=1',
      );
      if (!mounted) return;
      if (raw is Map && raw['workload'] is Map) {
        setState(() => _workload = objectOf(raw['workload']));
      }
    } catch (_) {}
  }

  void _ensureHydrated(int projectId, {int? teamId}) {
    if (projectId > 0 &&
        !_projectCache.containsKey(projectId) &&
        !_hydratingProjects.contains(projectId)) {
      _hydratingProjects.add(projectId);
      widget.auth
          .request('/api/v1/projects/$projectId')
          .then((raw) {
            if (!mounted) return;
            if (raw is Map) {
              final proj = objectOf(raw);
              setState(() => _projectCache[projectId] = proj);
              final tid = (proj['teamId'] as num?)?.toInt();
              if (tid != null && tid > 0) _ensureTeamHydrated(tid);
            }
          })
          .catchError((_) {})
          .whenComplete(() => _hydratingProjects.remove(projectId));
    }
    if (teamId != null && teamId > 0) {
      _ensureTeamHydrated(teamId);
    }
  }

  void _ensureTeamHydrated(int teamId) {
    if (teamId <= 0 ||
        _teamCache.containsKey(teamId) ||
        _hydratingTeams.contains(teamId)) {
      return;
    }
    _hydratingTeams.add(teamId);
    widget.auth
        .request('/api/v1/teams/$teamId')
        .then((raw) {
          if (!mounted) return;
          if (raw is Map) {
            setState(() => _teamCache[teamId] = objectOf(raw));
          }
        })
        .catchError((_) {})
        .whenComplete(() => _hydratingTeams.remove(teamId));
  }

  Future<void> _openProposalDetail(int projectId, {int? teamId}) async {
    Json? proj = _projectCache[projectId];
    if (proj == null && projectId > 0) {
      try {
        final raw = await widget.auth.request('/api/v1/projects/$projectId');
        if (raw is Map) {
          proj = objectOf(raw);
          if (mounted) setState(() => _projectCache[projectId] = proj!);
        }
      } catch (_) {}
    }
    final resolvedTeamId = teamId ?? (proj?['teamId'] as num?)?.toInt();
    Json? team = resolvedTeamId != null ? _teamCache[resolvedTeamId] : null;
    if (team == null && resolvedTeamId != null && resolvedTeamId > 0) {
      try {
        final raw = await widget.auth.request('/api/v1/teams/$resolvedTeamId');
        if (raw is Map) {
          team = objectOf(raw);
          if (mounted) setState(() => _teamCache[resolvedTeamId] = team!);
        }
      } catch (_) {}
    }
    if (!mounted) return;
    final tags = proj != null && proj['tags'] is List
        ? (proj['tags'] as List)
              .map((e) => e is Map ? textOf(objectOf(e), 'name', '') : '$e')
              .where((s) => s.trim().isNotEmpty)
              .toList()
        : const <String>[];
    final members = team != null && team['members'] is List
        ? recordsOf(team['members'])
        : const <Json>[];
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => KeyboardSafeSheet(
        title: proj != null
            ? '${textOf(proj, 'code')} · ${textOf(proj, 'title')}'
            : 'Chi tiết đề cương',
        subtitle: team != null
            ? 'Nhóm: ${textOf(team, 'name', textOf(team, 'code'))}'
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (proj == null)
              const Text('Chưa tải được thông tin chi tiết đề cương.')
            else ...[
              if (tags.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tag in tags)
                      StatusBadge(tag, tone: StatusTone.neutral),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              for (final entry in const {
                'description': 'Mô tả đề tài',
                'problemStatement': 'Vấn đề cần giải quyết',
                'objectives': 'Mục tiêu nghiên cứu',
                'expectedOutput': 'Kết quả dự kiến',
              }.entries)
                if (textOf(proj, entry.key, '').trim().isNotEmpty) ...[
                  ContentSection(entry.value, textOf(proj, entry.key)),
                  const SizedBox(height: 10),
                ],
            ],
            if (members.isNotEmpty) ...[
              const Divider(height: 18, color: AppColors.border),
              Text(
                'Đội hình nhóm (${members.length} thành viên)',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 8),
              for (final m in members)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      InitialsAvatar(
                        name: textOf(m, 'fullName', 'SV'),
                        size: 30,
                        highlighted: m['isLeader'] == true,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          textOf(m, 'fullName', 'Thành viên nhóm'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      StatusBadge(
                        m['isLeader'] == true ? 'Trưởng nhóm' : 'Thành viên',
                        tone: m['isLeader'] == true
                            ? StatusTone.primary
                            : StatusTone.neutral,
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () => Navigator.pop(sheetCtx),
                child: const Text('Đóng'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _respond(int requestId, {required bool accept}) async {
    if (_saving || _openingDialog) return;
    _openingDialog = true;
    final String? message;
    try {
      message = await showDialog<String>(
        context: context,
        builder: (_) => _RespondRequestDialog(accept: accept),
      );
    } finally {
      _openingDialog = false;
    }
    if (!mounted || message == null) return;
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/supervisor-requests/$requestId/${accept ? 'accept' : 'reject'}',
        method: 'POST',
        body: {'message': message.isEmpty ? null : message},
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.dashboard,
        SyncTopic.project,
        SyncTopic.inbox,
      });
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = accept
              ? 'Đã chấp nhận yêu cầu hướng dẫn.'
              : 'Đã từ chối yêu cầu hướng dẫn.';
          _revision++;
        });
        _loadWorkload();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          if (error is ApiException && error.requiresReload) {
            _revision++;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _respondLeaderChange(
    int requestId, {
    required bool approve,
  }) async {
    if (_saving || _openingDialog) return;
    _openingDialog = true;
    final String? message;
    try {
      message = await showDialog<String>(
        context: context,
        builder: (_) => _RespondRequestDialog(
          accept: approve,
          customTitle: approve
              ? 'Duyệt đổi Trưởng nhóm?'
              : 'Từ chối yêu cầu đổi Trưởng nhóm?',
          showCoiNote: false,
        ),
      );
    } finally {
      _openingDialog = false;
    }
    if (!mounted || message == null) return;
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/team-leader-change-requests/$requestId/${approve ? 'approve' : 'reject'}',
        method: 'POST',
        body: {'message': message.isEmpty ? null : message},
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.dashboard,
        SyncTopic.project,
        SyncTopic.inbox,
      });
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = approve
              ? 'Đã phê duyệt thay đổi Trưởng nhóm.'
              : 'Đã từ chối yêu cầu đổi Trưởng nhóm.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          if (error is ApiException && error.requiresReload) {
            _revision++;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _resolveMemberName(int teamId, int userId) {
    final team = _teamCache[teamId];
    if (team != null && team['members'] is List) {
      for (final m in recordsOf(team['members'])) {
        final uid =
            (m['userId'] as num?)?.toInt() ??
            (m['studentUserId'] as num?)?.toInt() ??
            0;
        if (uid == userId) {
          final name = textOf(m, 'fullName', '').trim();
          if (name.isNotEmpty) return name;
        }
      }
    }
    return 'Thành viên nhóm';
  }

  Json? _findTeamMember(int teamId, int userId) {
    final team = _teamCache[teamId];
    if (team != null && team['members'] is List) {
      for (final m in recordsOf(team['members'])) {
        final uid =
            (m['userId'] as num?)?.toInt() ??
            (m['studentUserId'] as num?)?.toInt() ??
            0;
        if (uid == userId) return m;
      }
    }
    return null;
  }

  String _resolveMajorLabel(Json? proj, Object? majorIdRaw) {
    final majorId = (majorIdRaw as num?)?.toInt();
    if (proj != null && majorId != null && proj['majors'] is List) {
      for (final m in recordsOf(proj['majors'])) {
        final id =
            (m['id'] as num?)?.toInt() ?? (m['majorId'] as num?)?.toInt();
        if (id == majorId) {
          final code = textOf(m, 'majorCode', textOf(m, 'code', ''));
          final name = textOf(m, 'majorName', textOf(m, 'name', ''));
          if (code.isNotEmpty && name.isNotEmpty) return '$code · $name';
          if (name.isNotEmpty) return name;
          if (code.isNotEmpty) return code;
        }
      }
    }
    return '';
  }

  Future<void> _openFilterModal(bool isLeaderTab) async {
    var nextRole = _roleFilter;
    final ctrl = TextEditingController(text: _search);
    final applied = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setSheet) => KeyboardSafeSheet(
          title: 'Tìm & lọc yêu cầu',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('supervisor-requests-search'),
                controller: ctrl,
                decoration: InputDecoration(
                  labelText: isLeaderTab
                      ? 'Tìm mã/tên đồ án hoặc lời nhắn'
                      : 'Tìm mã, tên đề tài hoặc lời nhắn',
                  prefixIcon: const Icon(Icons.search),
                ),
              ),
              if (!isLeaderTab) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('supervisor-requests-role-dropdown'),
                  initialValue: nextRole,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Vai trò yêu cầu',
                  ),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('Mọi vai trò')),
                    DropdownMenuItem(
                      value: 'PRIMARY',
                      child: Text('GVHD Chính'),
                    ),
                    DropdownMenuItem(
                      value: 'DISCIPLINE_MENTOR',
                      child: Text('Mentor chuyên môn'),
                    ),
                  ],
                  onChanged: (v) => setSheet(() => nextRole = v ?? ''),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () {
                      ctrl.clear();
                      setSheet(() => nextRole = '');
                    },
                    child: const Text('Đặt lại'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(sheetCtx, true),
                    child: const Text('Áp dụng'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    final q = ctrl.text.trim();
    ctrl.dispose();
    if (applied == true && mounted) {
      setState(() {
        _search = q;
        _searchCtrl.text = q;
        _roleFilter = nextRole;
      });
    }
  }

  Widget _buildCapacityBanner() {
    final w = _workload;
    if (w == null) return const SizedBox.shrink();
    final assigned = (w['assignedProjects'] as num?)?.toInt() ?? 0;
    final maxP = (w['profileMaxActiveProjects'] as num?)?.toInt();
    final isFull = maxP != null && assigned >= maxP;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(
            Icons.groups_outlined,
            size: 16,
            color: isFull ? AppColors.warning : AppColors.primary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              maxP == null
                  ? 'Đang hướng dẫn $assigned đồ án'
                  : 'Định mức: $assigned/$maxP đồ án',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textSoft,
              ),
            ),
          ),
          StatusBadge(
            w['isAvailable'] == false
                ? 'Tạm ngưng'
                : isFull
                ? 'Đủ định mức'
                : 'Còn chỉ tiêu',
            tone: w['isAvailable'] == false || isFull
                ? StatusTone.warning
                : StatusTone.success,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLeaderTab = _tab == 'LEADER_CHANGE';
    final path = isLeaderTab
        ? '/api/v1/team-leader-change-requests${_status.isEmpty ? '' : '?status=$_status'}'
        : '/api/v1/supervisors/requests${_status.isEmpty ? '' : '?status=$_status'}';
    final statusOptions = isLeaderTab
        ? const <String, String>{
            'PENDING': 'Đang chờ',
            'APPROVED': 'Đã duyệt',
            'REJECTED': 'Đã từ chối',
            'CANCELLED': 'Đã hủy',
            '': 'Tất cả',
          }
        : const <String, String>{
            'PENDING': 'Đang chờ',
            'ACCEPTED': 'Đã nhận',
            'REJECTED': 'Đã từ chối',
            'CANCELLED': 'Đã hủy',
            'EXPIRED': 'Hết hạn',
            'RELEASED': 'Đã giải phóng',
            '': 'Tất cả',
          };

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Yêu cầu hướng dẫn'),
          automaticallyImplyLeading: !_saving,
          actions: [
            IconButton(
              key: const Key('supervisor-requests-filter-btn'),
              tooltip: 'Tìm kiếm & lọc',
              onPressed: _saving ? null : () => _openFilterModal(isLeaderTab),
              icon: Badge(
                isLabelVisible: _search.isNotEmpty || _roleFilter.isNotEmpty,
                child: const Icon(Icons.tune_rounded),
              ),
            ),
            IconButton(
              key: const Key('requests-toggle-tab-btn'),
              tooltip: isLeaderTab
                  ? 'Xem yêu cầu hướng dẫn nhóm'
                  : 'Xem yêu cầu đổi Trưởng nhóm',
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _tab = isLeaderTab ? 'SUPERVISION' : 'LEADER_CHANGE';
                      _status = 'PENDING';
                      _notice = null;
                    }),
              icon: Icon(
                isLeaderTab
                    ? Icons.assignment_ind_outlined
                    : Icons.swap_horiz_rounded,
              ),
            ),
          ],
        ),
        body: PagedRecords(
          auth: widget.auth,
          title: 'Yêu cầu hướng dẫn',
          showHeading: false,
          revision: _revision,
          path: path,
          emptyText: isLeaderTab
              ? 'Không có yêu cầu đổi Trưởng nhóm nào.'
              : 'Không có yêu cầu hướng dẫn nào.',
          leading: [
            if (!isLeaderTab) _buildCapacityBanner(),
            HorizontalChoices(
              children: [
                for (final entry in statusOptions.entries)
                  ChoiceChip(
                    key: ValueKey('requests-status/${entry.key}'),
                    label: Text(entry.value),
                    selected: _status == entry.key,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() {
                            _status = entry.key;
                            _notice = null;
                          }),
                  ),
                ChoiceChip(
                  key: const Key('requests-tab-leader-change'),
                  label: Text(
                    isLeaderTab ? 'Đổi Trưởng nhóm ✓' : 'Đổi Trưởng nhóm',
                  ),
                  selected: isLeaderTab,
                  onSelected: _saving
                      ? null
                      : (_) => setState(() {
                          _tab = isLeaderTab ? 'SUPERVISION' : 'LEADER_CHANGE';
                          _status = 'PENDING';
                          _notice = null;
                        }),
                ),
              ],
            ),
            if (_search.isNotEmpty || _roleFilter.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (_search.isNotEmpty)
                    InputChip(
                      label: Text('Tìm: $_search'),
                      onDeleted: () => setState(() {
                        _search = '';
                        _searchCtrl.clear();
                      }),
                    ),
                  if (_roleFilter.isNotEmpty)
                    InputChip(
                      label: Text(
                        _roleFilter == 'PRIMARY'
                            ? 'GVHD Chính'
                            : 'Mentor chuyên môn',
                      ),
                      onDeleted: () => setState(() => _roleFilter = ''),
                    ),
                ],
              ),
            ],
            if (_notice != null) ...[
              const SizedBox(height: 10),
              FeedbackBanner(_notice!, failed: _failed),
            ],
            const SizedBox(height: 10),
          ],
          item: (context, row, refresh) {
            final projectId = (row['projectId'] as num?)?.toInt() ?? 0;
            final teamId = (row['teamId'] as num?)?.toInt();
            _ensureHydrated(projectId, teamId: teamId);
            final hydratedProj = _projectCache[projectId];
            final resolvedTeamId =
                teamId ?? (hydratedProj?['teamId'] as num?)?.toInt() ?? 0;
            final hydratedTeam = resolvedTeamId > 0
                ? _teamCache[resolvedTeamId]
                : null;
            final projectCode = textOf(
              row,
              'projectCode',
              hydratedProj != null ? textOf(hydratedProj, 'code', '') : '',
            );
            final projectTitle = textOf(
              row,
              'projectTitle',
              hydratedProj != null
                  ? textOf(hydratedProj, 'title', 'Đồ án tốt nghiệp')
                  : 'Đồ án tốt nghiệp',
            );

            // Client-side search & role filter (preserving server status pagination)
            final q = _search.toLowerCase();
            if (q.isNotEmpty) {
              final haystack =
                  '$projectCode $projectTitle ${textOf(row, 'requestMessage', '')} ${textOf(row, 'responseMessage', '')}'
                      .toLowerCase();
              if (!haystack.contains(q)) return const SizedBox.shrink();
            }

            if (isLeaderTab) {
              final pending =
                  textOf(row, 'status', '').toUpperCase() == 'PENDING';
              final currUid =
                  (row['currentLeaderUserId'] as num?)?.toInt() ?? 0;
              final newUid = (row['newLeaderUserId'] as num?)?.toInt() ?? 0;
              final currName = _resolveMemberName(resolvedTeamId, currUid);
              final newName = _resolveMemberName(resolvedTeamId, newUid);
              final nominee = _findTeamMember(resolvedTeamId, newUid);
              final nomineeQual = textOf(
                nominee ?? const {},
                'qualificationStatus',
                '',
              );
              final nomineeEligible = nominee?['isEligible'];
              final nomineeStatusLine = nomineeQual.isNotEmpty
                  ? '\nĐiều kiện người đề cử: ${statusText(nomineeQual)}'
                  : nomineeEligible is bool
                  ? '\nĐiều kiện người đề cử: ${nomineeEligible ? 'Đủ điều kiện' : 'Chưa đủ điều kiện'}'
                  : '';
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Surface(
                  accentColor: pending ? AppColors.warning : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Text(
                            projectCode.isNotEmpty
                                ? '$projectCode · $projectTitle'
                                : projectTitle,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          StatusBadge(
                            statusText(row['status']),
                            tone: StatusBadge.toneForStatus(
                              row['status'] as String?,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Trưởng nhóm hiện tại: $currName\nĐề cử mới: $newName$nomineeStatusLine${hydratedTeam != null ? '\nNhóm: ${textOf(hydratedTeam, 'name', textOf(hydratedTeam, 'code'))}' : ''}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: AppColors.textSoft,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Gửi lúc: ${displayDate(row['requestedAt'])}${row['respondedAt'] != null ? ' · Phản hồi: ${displayDate(row['respondedAt'])}' : ''}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                      if (textOf(row, 'requestMessage', '').isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceMuted,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: SelectableBody(
                            'Lý do: ${textOf(row, 'requestMessage')}',
                          ),
                        ),
                      ],
                      if (textOf(row, 'responseMessage', '').isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Ghi chú duyệt: ${textOf(row, 'responseMessage')}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSoft,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                      if (pending) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            AcademicAction(
                              key: ValueKey(
                                'approve-leader-change-${idOf(row)}',
                              ),
                              label: 'Duyệt đổi',
                              intent: ActionIntent.confirm,
                              onPressed: _saving
                                  ? null
                                  : () => _respondLeaderChange(
                                      idOf(row),
                                      approve: true,
                                    ),
                            ),
                            OutlinedButton(
                              key: ValueKey(
                                'reject-leader-change-${idOf(row)}',
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.danger,
                                side: const BorderSide(
                                  color: AppColors.dangerBorder,
                                ),
                                minimumSize: const Size(
                                  0,
                                  AcademicTokens.minTouch,
                                ),
                              ),
                              onPressed: _saving
                                  ? null
                                  : () => _respondLeaderChange(
                                      idOf(row),
                                      approve: false,
                                    ),
                              child: const Text('Từ chối'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }

            final assignmentType = textOf(
              row,
              'assignmentType',
              textOf(row, 'role', ''),
            ).toUpperCase();
            final isMentor = assignmentType.contains('MENTOR');
            if (_roleFilter == 'PRIMARY' && isMentor) {
              return const SizedBox.shrink();
            }
            if (_roleFilter == 'DISCIPLINE_MENTOR' && !isMentor) {
              return const SizedBox.shrink();
            }
            final pending = row['status'] == 'PENDING';
            final scopeObj = hydratedProj?['academicScope'] is Map
                ? objectOf(hydratedProj!['academicScope'])
                : null;
            final projectMode = textOf(
              scopeObj ?? const {},
              'projectMode',
              '',
            ).toUpperCase();
            final proposalSource = textOf(
              hydratedProj ?? const {},
              'proposalSource',
              '',
            ).toUpperCase();
            final mentorMajorLabel = isMentor
                ? _resolveMajorLabel(hydratedProj, row['majorId'])
                : '';

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Surface(
                accentColor: pending ? AppColors.warning : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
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
                            projectCode.isNotEmpty
                                ? '$projectCode · $projectTitle'
                                : projectTitle,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (assignmentType.isNotEmpty)
                                StatusBadge(
                                  isMentor
                                      ? (mentorMajorLabel.isNotEmpty
                                            ? 'Mentor · $mentorMajorLabel'
                                            : 'Mentor chuyên môn')
                                      : 'GVHD Chính',
                                  tone: isMentor
                                      ? StatusTone.info
                                      : StatusTone.primary,
                                ),
                              if (projectMode.isNotEmpty)
                                StatusBadge(
                                  projectMode == 'INTERDISCIPLINARY'
                                      ? 'Liên ngành'
                                      : 'Đơn ngành',
                                  tone: StatusTone.neutral,
                                ),
                              StatusBadge(
                                statusText(row['status']),
                                tone: StatusBadge.toneForStatus(
                                  row['status'] as String?,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      [
                        'Gửi lúc: ${displayDate(row['requestedAt'])}',
                        if (row['expiresAt'] != null)
                          'Hết hạn: ${displayDate(row['expiresAt'])}',
                        if (row['respondedAt'] != null)
                          'Phản hồi: ${displayDate(row['respondedAt'])}',
                        if (hydratedTeam != null)
                          'Nhóm: ${textOf(hydratedTeam, 'name', textOf(hydratedTeam, 'code'))}',
                        if (proposalSource.isNotEmpty)
                          'Nguồn: ${statusText(proposalSource)}',
                      ].join('\n'),
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                        height: 1.45,
                      ),
                    ),
                    if (textOf(row, 'requestMessage', '').isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: SelectableBody(textOf(row, 'requestMessage')),
                      ),
                    ],
                    if (textOf(row, 'responseMessage', '').isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Phản hồi của bạn: ${textOf(row, 'responseMessage')}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSoft,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (pending) ...[
                          AcademicAction(
                            label: 'Chấp nhận',
                            intent: ActionIntent.confirm,
                            onPressed: _saving
                                ? null
                                : () => _respond(idOf(row), accept: true),
                          ),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.danger,
                              side: const BorderSide(
                                color: AppColors.dangerBorder,
                              ),
                              minimumSize: const Size(
                                0,
                                AcademicTokens.minTouch,
                              ),
                            ),
                            onPressed: _saving
                                ? null
                                : () => _respond(idOf(row), accept: false),
                            child: const Text('Từ chối'),
                          ),
                        ],
                        if (projectId > 0)
                          OutlinedButton.icon(
                            key: ValueKey('proposal-detail-btn-$projectId'),
                            onPressed: () => _openProposalDetail(
                              projectId,
                              teamId: resolvedTeamId > 0
                                  ? resolvedTeamId
                                  : null,
                            ),
                            icon: const Icon(
                              Icons.description_outlined,
                              size: 17,
                            ),
                            label: const Text('Xem chi tiết đề cương'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RespondRequestDialog extends StatefulWidget {
  const _RespondRequestDialog({
    required this.accept,
    this.customTitle,
    this.showCoiNote = true,
  });
  final bool accept;
  final String? customTitle;
  final bool showCoiNote;

  @override
  State<_RespondRequestDialog> createState() => _RespondRequestDialogState();
}

class _RespondRequestDialogState extends State<_RespondRequestDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(
      widget.customTitle ??
          (widget.accept
              ? 'Chấp nhận hướng dẫn nhóm?'
              : 'Từ chối yêu cầu hướng dẫn?'),
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.accept && widget.showCoiNote) ...[
          const Text(
            'Lưu ý chống xung đột vai trò: Khi nhận hướng dẫn đồ án này, bạn sẽ không thể tham gia vai trò Phản biện Chặng hoặc Đề xuất Hội đồng của cùng đồ án.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _note,
          minLines: 2,
          maxLines: 5,
          maxLength: 2000,
          decoration: InputDecoration(
            labelText: widget.accept
                ? 'Lời nhắn cho nhóm (không bắt buộc)'
                : 'Lý do từ chối (khuyến nghị)',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: widget.accept ? AppColors.confirm : AppColors.danger,
          foregroundColor: AppColors.surface,
        ),
        onPressed: () => Navigator.pop(context, _note.text.trim()),
        child: Text(widget.accept ? 'Chấp nhận' : 'Từ chối'),
      ),
    ],
  );
}

class _LecturerDotStat extends StatelessWidget {
  const _LecturerDotStat({
    required this.color,
    required this.count,
    required this.label,
  });

  final Color color;
  final String count;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            count,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      const SizedBox(height: 2),
      Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
      ),
    ],
  );
}
