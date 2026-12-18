import 'package:material_ui/material_ui.dart';

import '../../core/realtime_hub_manager.dart';
import '../../ui/app_theme.dart';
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
    final fileAnnotationSummaries = projectId != null && recentFiles.isNotEmpty
        ? await fetchDocumentAnnotationSummary(
            widget.auth,
            projectId,
            targetType: 'PROJECT_FILE',
            targetIds: recentFiles.map(idOf).where((id) => id > 0).toList(),
          )
        : const <int, Json>{};
    return (
      overview: overview,
      project: project,
      team: team,
      milestones: milestones,
      progress: progress,
      recentFiles: recentFiles,
      fileAnnotationSummaries: fileAnnotationSummaries,
    );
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
    title: 'Đồ án',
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
      final resolvedSupervisor =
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
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(title)),
              body: screen,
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
        ] else ...[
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
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              height: 1.35,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text,
                            ),
                          ),
                          if (resolvedSupervisor.trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Icon(
                                  Icons.school_outlined,
                                  size: 16,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'GVHD: $resolvedSupervisor',
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSoft,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (resolvedProgress != null) ...[
                      const SizedBox(width: 12),
                      AcademicProgressRing(
                        key: const Key('project-hero-progress-ring'),
                        progress: resolvedProgress / 100,
                        size: 64,
                        strokeWidth: 6.5,
                        color: resolvedProgress >= 100
                            ? AppColors.confirm
                            : AppColors.primary,
                        caption: 'Tiến độ',
                      ),
                    ],
                  ],
                ),
                if (majors.isNotEmpty) ...[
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
                            if (mLabel.isEmpty) return const SizedBox.shrink();
                            return MajorTag(mLabel, code: mCode);
                          },
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (resolvedProgress == null)
                      const Expanded(
                        child: Text(
                          'Chưa đủ dữ liệu tiến độ.',
                          style: TextStyle(color: AppColors.textMuted),
                        ),
                      )
                    else
                      Expanded(
                        child: ProgressBarRow(
                          label: 'Hoàn thành công việc',
                          valueLabel: '${resolvedProgress.round()}%',
                          progress: resolvedProgress / 100,
                          color: resolvedProgress >= 100
                              ? AppColors.confirm
                              : AppColors.primary,
                        ),
                      ),
                    const SizedBox(width: 10),
                    IconButton.filledTonal(
                      key: const Key('project-hero-chat-btn'),
                      tooltip: 'Mở chat nhóm đồ án',
                      onPressed: _openingChat
                          ? null
                          : () => _openGroupChat(idOf(project), refresh),
                      icon: _openingChat
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.chat_bubble_outline, size: 19),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (isPreActive) ...[
            const SizedBox(height: 12),
            const AcademicNotice(
              tone: NoticeTone.waiting,
              title: 'Đồ án chưa kích hoạt thực thi (Quy chế D18)',
              message: 'Các thao tác Đợt làm việc, Công việc, Cuộc họp và Báo cáo sẽ tự động mở khóa ngay khi đồ án chuyển sang trạng thái Đang thực hiện.',
            ),
          ],
          if (data.recentFiles.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionHeader(
              'Tài liệu gần đây',
              icon: Icons.folder_open_outlined,
              trailing: TextButton(
                onPressed: () async {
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
                child: const Text('Xem tất cả'),
              ),
            ),
            const SizedBox(height: 8),
            for (final file in data.recentFiles)
              Builder(
                builder: (context) {
                  final fid = idOf(file);
                  final fname = textOf(file, 'fileName', 'Tài liệu #$fid');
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
                            safePreviewPath: '/api/v1/files/$fid/safe-preview',
                            binaryDownloadPath: '/api/v1/files/$fid/download',
                            streamPdfFileId: fid,
                            onOpenDocumentAnnotations: () async {
                              final changed =
                                  await showDocumentAnnotationsSheet(
                                    context,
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
          ],
          const SizedBox(height: 16),
          GroupedBentoSection(
            title: 'Thực thi & Phối hợp',
            icon: Icons.workspaces_outlined,
            items: [
              QuickActionItem(
                label: 'Lịch họp',
                subtitle: 'Điểm danh & phòng video',
                icon: Icons.event_outlined,
                tone: StatusTone.info,
                onTap: () => open(
                  ActivityScreen(
                    auth: widget.auth,
                    projectId: idOf(project),
                    meetings: true,
                    onChanged: widget.onChanged,
                  ),
                  'Lịch họp',
                ),
              ),
              QuickActionItem(
                label: 'Báo cáo & phản hồi',
                subtitle: 'Nộp gọn & xem nhận xét',
                icon: Icons.fact_check_outlined,
                tone: StatusTone.primary,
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
              QuickActionItem(
                key: const Key('project-weekly-focus-action'),
                label: 'Trọng tâm tuần',
                subtitle: 'Ghim đầu việc ưu tiên',
                icon: Icons.star_outline_rounded,
                tone: StatusTone.primary,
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
              QuickActionItem(
                key: const Key('project-broadcasts-action'),
                label: 'Mốc kiểm tra chung',
                subtitle: 'Yêu cầu từ GVHD & cố vấn',
                icon: Icons.campaign_outlined,
                tone: StatusTone.info,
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
              QuickActionItem(
                label: 'Hành động sau họp',
                subtitle: 'Việc cần chốt sau cuộc họp',
                icon: Icons.checklist_outlined,
                tone: StatusTone.warning,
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
              QuickActionItem(
                key: const Key('project-decisions-action'),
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
                        projectId: idOf(project),
                        realtime: widget.realtime,
                        onChanged: widget.onChanged,
                      ),
                    ),
                  );
                  if (mounted) await refresh();
                },
              ),
            ],
          ),
          const SizedBox(height: 18),
          GroupedBentoSection(
            title: 'Chặng & Bàn giao cuối',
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
                        projectId: idOf(project),
                        onChanged: widget.onChanged,
                      ),
                    ),
                  );
                  if (mounted) await refresh();
                },
              ),
              QuickActionItem(
                label: 'Bàn giao cuối kỳ',
                subtitle: 'Xác nhận & nộp EduNext',
                icon: Icons.verified_user_outlined,
                tone: StatusTone.warning,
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
              QuickActionItem(
                label: 'Kết quả đồ án (FAP)',
                subtitle: 'Tra cứu trên cổng FAP',
                icon: Icons.school_outlined,
                tone: StatusTone.success,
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
              QuickActionItem(
                label: 'Kho sản phẩm & Tài liệu',
                subtitle: 'Tệp đồ án & tham khảo',
                icon: Icons.folder_special_outlined,
                tone: StatusTone.info,
                onTap: () async {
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
            ],
          ),
          const SizedBox(height: 18),
          GroupedBentoSection(
            title: 'Kênh, Nhóm & Tài nguyên',
            icon: Icons.groups_outlined,
            items: [
              QuickActionItem(
                label: 'Kênh thảo luận',
                subtitle: 'Kênh dự án & phản hồi',
                icon: Icons.forum_outlined,
                tone: StatusTone.info,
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
              QuickActionItem(
                label: 'Quy ước nhóm',
                subtitle: 'Đồng thuận thành viên',
                icon: Icons.handshake_outlined,
                tone: StatusTone.success,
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
              QuickActionItem(
                label: 'Đánh giá chéo',
                subtitle: 'Champion Box Voting 100đ',
                icon: Icons.star_half_outlined,
                tone: StatusTone.warning,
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
              QuickActionItem(
                label: 'Tài nguyên ghim',
                subtitle: 'Figma, Drive, Repo',
                icon: Icons.push_pin_outlined,
                tone: StatusTone.primary,
                onTap: () => Navigator.push(
                  context,
                  AppPageRoute<void>(
                    builder: (_) => PinnedResourcesScreen(
                      auth: widget.auth,
                      projectId: idOf(project),
                      readOnly:
                          textOf(project, 'status', '').toUpperCase() !=
                          'ACTIVE',
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Surface(
            color: AppColors.assistantSubtle.withAlpha(140),
            borderColor: AppColors.assistantBorder,
            accentColor: AppColors.assistantPrimary,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const OctoAiMascot(variant: OctoMascotVariant.header),
                    const SizedBox(width: 12),
                    const Expanded(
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
                              color: AppColors.textSoft,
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
                        icon: const Icon(Icons.auto_awesome_outlined, size: 17),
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
          const SizedBox(height: 16),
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
              subtitle: const Text(
                'Mô tả, mục tiêu và kết quả dự kiến',
                style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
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
                  ContentSection(entry.value, textOf(project, entry.key, '')),
              ],
            ),
          ),
          const SizedBox(height: 24),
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
              subtitle: 'Các mốc kiểm tra sẽ hiển thị sau khi được khởi tạo.',
            ),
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
                  progress: pct == null ? null : (pct / 100).clamp(0.0, 1.0),
                  progressLabel: mProgress == null
                      ? null
                      : '${mProgress['doneTasks'] ?? 0}/${mProgress['totalTasks'] ?? 0} việc hoàn tất',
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
        ],
        const SizedBox(height: 24),
        const SectionHeader('Nhóm thực hiện', icon: Icons.groups_outlined),
        const SizedBox(height: 10),
        if (team == null)
          const EmptyStateCard(
            icon: Icons.group_add_outlined,
            tone: StatusTone.info,
            title: 'Bạn chưa có nhóm trong học kỳ hiện tại. Xem lời mời trong Hộp thư.',
          )
        else ...[
          Surface(
            child: Row(
              children: [
                InitialsAvatar(
                  name: textOf(team, 'name'),
                  size: 44,
                  isGroup: true,
                ),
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
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMuted,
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
          for (final member
              in team['members'] is List
                  ? recordsOf(team['members'])
                  : const <Json>[])
            Builder(
              builder: (context) {
                final fullName = textOf(member, 'fullName');
                final isLeader = member['isLeader'] == true;
                final email = textOf(member, 'email', '');
                return RecordTile(
                  title: fullName,
                  leadingWidget: InitialsAvatar(
                    name: fullName,
                    size: 40,
                    highlighted: isLeader,
                  ),
                  badge: isLeader ? 'Trưởng nhóm' : 'Thành viên',
                  badgeTone: isLeader ? StatusTone.primary : StatusTone.neutral,
                  subtitle: email,
                );
              },
            ),
        ],
      ];
    },
  );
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
                  badge: isLeader ? 'Trưởng nhóm' : 'Thành viên',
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

class MilestoneScreen extends StatelessWidget {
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mốc tiến độ')),
    body: RemotePage<Json>(
      title: 'Mốc tiến độ',
      showHeading: false,
      load: () => auth.getJson('/api/v1/milestones/$id'),
      content: (context, milestone, refresh) {
        final desc = textOf(milestone, 'description', '');
        return [
          NavyHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatusBadge(
                  statusText(milestone['status']),
                  tone: StatusBadge.toneForStatus(
                    milestone['status'] as String?,
                  ),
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
                label: 'Hạn hoàn thành',
                value: displayDate(milestone['dueDate']),
                icon: Icons.event_outlined,
                tone: StatusTone.primary,
              ),
            ],
          ),
          if (desc.isNotEmpty) ...[
            const SizedBox(height: 14),
            Surface(child: ContentSection('Mô tả mốc tiến độ', desc)),
          ],
          const SizedBox(height: 18),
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
                    appBar: AppBar(title: const Text('Công việc trong mốc')),
                    body: TasksScreen(
                      auth: auth,
                      showHeading: false,
                      projectId: milestoneProjectId,
                      milestoneId: id,
                      onChanged: onChanged,
                    ),
                  ),
                ),
              );
              await refresh();
            },
          ),
        ];
      },
    ),
  );
}
