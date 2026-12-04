import 'package:material_ui/material_ui.dart';

import '../../features/auth/auth_controller.dart';
import '../../features/campus_map/campus_map_screen.dart';
import '../../features/chat/chat_screen.dart';
import '../../features/collaboration/project_channels_screen.dart';
import '../../features/gates_final/final_lock_screen.dart';
import '../../features/gates_final/gate_timeline_screen.dart';
import '../../features/lecturer/lecturer_assignments_screen.dart';
import '../../features/meetings/video_meeting_screen.dart';
import '../../features/results/appeals_tracking_screen.dart';
import '../../features/results/student_result_screen.dart';
import '../../features/supervisor/supervisor_screens.dart';
import '../../features/workspace/activity_screen.dart';
import '../../features/workspace/inbox_screen.dart';
import '../../features/workspace/project_quick_actions_screen.dart';
import '../../features/workspace/project_screen.dart';
import '../../features/workspace/tasks_screen.dart';
import '../../features/workspace/workspace_models.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../realtime_hub_manager.dart';
import '../web_app_config.dart';

/// Unified, role-aware V4 navigation router for Inbox notifications, Supervisor
/// Triage Queue, Student Next Actions, Calendar items, AI evidence, and Push taps.
abstract final class DeepLinkRouter {
  static int? parseEntityId(Object? raw) {
    if (raw is int && raw > 0) return raw;
    if (raw is num && raw.toInt() > 0) return raw.toInt();
    if (raw is String) {
      final parsed = int.tryParse(raw.trim());
      if (parsed != null && parsed > 0) return parsed;
    }
    return null;
  }

  /// Resolves a valid `projectId` for project-scoped child entities (action items,
  /// gates, appeals, peer evals, working agreements, results) without blindly
  /// treating the child entity ID as a project ID.
  static Future<int?> _resolveProjectId(
    AuthController auth,
    int? explicitProjectId,
  ) async {
    if (explicitProjectId != null && explicitProjectId > 0) {
      return explicitProjectId;
    }
    if (auth.user?.isStudent ?? false) {
      try {
        final dash = await auth.getJson('/api/v1/dashboards/student');
        final project = dash['project'];
        if (project is Map<String, dynamic>) {
          return parseEntityId(project['id']);
        }
      } catch (_) {}
    }
    return null;
  }

  static IconData iconForKind(String rawKind) {
    final kind = rawKind.trim().toUpperCase();
    if (kind.contains('SUPERVISOR_REQUEST')) {
      return Icons.mark_email_unread_outlined;
    }
    if (kind.contains('PROGRESS') || kind.contains('REPORT')) {
      return Icons.fact_check_outlined;
    }
    if (kind.contains('VIDEO')) return Icons.videocam_outlined;
    if (kind.contains('CHAT') ||
        kind.contains('CONVERSATION') ||
        kind.contains('CHANNEL')) {
      return Icons.chat_bubble_outline;
    }
    if (kind.contains('MEETING') || kind.contains('SIGN_OFF')) {
      return Icons.event_outlined;
    }
    if (kind.contains('TASK')) return Icons.assignment_late_outlined;
    if (kind.contains('MILESTONE')) return Icons.flag_outlined;
    if (kind.contains('GATE') ||
        kind.contains('REVIEW') ||
        kind.contains('CHECKPOINT')) {
      return Icons.verified_outlined;
    }
    if (kind.contains('EVALUATION') || kind.contains('DEFENSE')) {
      return Icons.gavel_outlined;
    }
    if (kind.contains('LOCK') ||
        kind.contains('FINAL') ||
        kind.contains('DELIVERABLE')) {
      return Icons.lock_clock_outlined;
    }
    if (kind.contains('RESULT') ||
        kind.contains('APPEAL') ||
        kind.contains('CORRECTION')) {
      return Icons.workspace_premium_outlined;
    }
    if (kind.contains('AGREEMENT')) return Icons.handshake_outlined;
    if (kind.contains('PEER')) return Icons.groups_outlined;
    return Icons.priority_high_outlined;
  }

  static String labelForKind(String rawKind) {
    final kind = rawKind.trim().toUpperCase();
    return switch (kind) {
      'PROGRESS_REVIEW' ||
      'PROGRESS_REPORT_REVIEW' ||
      'PROGRESS_REPORT' => 'Báo cáo tiến độ',
      'SUPERVISOR_REQUEST' => 'Yêu cầu hướng dẫn',
      'MEETING_SIGN_OFF' || 'MEETING' => 'Cuộc họp',
      'VIDEO' => 'Phòng họp Video',
      'MEETING_ACTION_ITEM' || 'ACTION_ITEM' => 'Action Item',
      'TASK_BLOCKED_48H' => 'Công việc bị chặn >48h',
      'TASK' => 'Công việc',
      'MILESTONE' => 'Mốc tiến độ',
      'REVIEW_GATE' ||
      'PROJECT_GATE' ||
      'GATE_REVIEW_ASSIGNMENT' => 'Thẩm định mốc Gate',
      'CHECKPOINT' => 'Mốc kiểm tra',
      'EVALUATION_ASSIGNMENT' => 'Phân công chấm điểm',
      'FINAL_LOCK_APPROVAL' ||
      'FINAL_SUBMISSION' ||
      'FINAL_LOCK' => 'Khóa hồ sơ nộp cuối',
      'DEFENSE_COMMITTEE' || 'DEFENSE_SESSION' => 'Hội đồng bảo vệ',
      'DELIVERABLE' || 'DELIVERABLE_VERSION' => 'Sản phẩm bàn giao',
      'WORKING_AGREEMENT' => 'Quy ước nhóm',
      'PEER_EVALUATION' => 'Đánh giá chéo',
      'PROJECT_RESULT' || 'RESULT' => 'Kết quả đồ án',
      'RESULT_APPEAL' || 'CORRECTION_REQUEST' => 'Phúc khảo kết quả',
      'TEAM_INVITATION' => 'Lời mời nhóm',
      'TEAM' => 'Nhóm thực hiện',
      'CHAT' || 'CONVERSATION' => 'Trò chuyện',
      'CHANNEL' => 'Kênh thảo luận đồ án',
      'PROJECT' => 'Đồ án',
      _ => 'Cần xử lý',
    };
  }

  static Future<void> openTarget(
    BuildContext context, {
    required AuthController auth,
    required EntityTarget target,
    required VoidCallback onChanged,
    RealtimeHubManager? realtime,
  }) => openEntity(
    context,
    auth,
    target,
    onChanged,
    realtime: realtime,
    projectId: target.projectId,
  );

  static Future<void> openEntity(
    BuildContext context,
    AuthController auth,
    EntityTarget target,
    VoidCallback onChanged, {
    RealtimeHubManager? realtime,
    int? projectId,
  }) async {
    final type = target.type.trim().toUpperCase();
    final isLecturer = auth.user?.isLecturer ?? false;
    final isStudent = auth.user?.isStudent ?? false;
    final isLecturerOnly = isLecturer && !isStudent;
    final explicitProjectId = projectId ?? target.projectId;

    Widget? screen;
    switch (type) {
      case 'TASK':
      case 'TASK_BLOCKED_48H':
        if (target.id > 0) {
          screen = TaskDetailScreen(
            auth: auth,
            id: target.id,
            onChanged: onChanged,
          );
        }
      case 'MILESTONE':
        if (target.id > 0) {
          screen = MilestoneScreen(
            auth: auth,
            id: target.id,
            onChanged: onChanged,
          );
        }
      case 'MEETING':
      case 'MEETING_SIGN_OFF':
        if (target.id > 0) {
          screen = MeetingDetailScreen(
            auth: auth,
            id: target.id,
            onChanged: onChanged,
          );
        }
      case 'VIDEO':
        if (target.id > 0) {
          screen = VideoMeetingScreen(auth: auth, meetingId: target.id);
        }
      case 'CHAT':
      case 'CONVERSATION':
        if (target.id > 0) {
          screen = ChatThreadScreen(
            auth: auth,
            id: '${target.id}',
            realtime: realtime,
          );
        }
      case 'CHANNEL':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          screen = ProjectChannelsScreen(auth: auth, projectId: pid);
        }
      case 'MEETING_ACTION_ITEM':
      case 'ACTION_ITEM':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          screen = ActionItemsScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'PROGRESS_REPORT':
      case 'PROGRESS_REVIEW':
      case 'PROGRESS_REPORT_REVIEW':
        if (target.id > 0) {
          screen = ReportDetailScreen(
            auth: auth,
            id: target.id,
            onChanged: onChanged,
          );
        }
      case 'PROJECT':
        final pid = target.id > 0 ? target.id : (explicitProjectId ?? 0);
        if (pid > 0) {
          screen = _projectScreen(
            auth: auth,
            projectId: pid,
            isLecturerOnly: isLecturerOnly,
            onChanged: onChanged,
            realtime: realtime,
          );
        }
      case 'TEAM':
        if (target.id > 0) {
          screen = TeamDetailScreen(auth: auth, id: target.id);
        }
      case 'TEAM_INVITATION':
        if (isStudent) {
          screen = Scaffold(
            appBar: AppBar(title: const Text('Lời mời nhóm')),
            body: InboxScreen(
              auth: auth,
              realtime: realtime,
              initialInvites: true,
              showHeading: false,
              onChanged: onChanged,
            ),
          );
        }
      case 'SUPERVISOR_REQUEST':
        if (isLecturer) {
          screen = SupervisorRequestsScreen(auth: auth, onChanged: onChanged);
        }
      case 'WORKING_AGREEMENT':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          screen = WorkingAgreementScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'PEER_EVALUATION':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          screen = PeerEvaluationScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'REVIEW_GATE':
      case 'PROJECT_GATE':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          screen = GateTimelineScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'FINAL_LOCK_APPROVAL':
      case 'FINAL_SUBMISSION':
      case 'FINAL_LOCK':
        final pid = await _resolveProjectId(
          auth,
          explicitProjectId ??
              (type == 'FINAL_LOCK_APPROVAL' ? target.id : null),
        );
        if (pid != null && pid > 0) {
          screen = FinalLockScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'PROJECT_RESULT':
      case 'RESULT':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          screen = StudentResultScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'RESULT_APPEAL':
      case 'CORRECTION_REQUEST':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          screen = AppealsTrackingScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'GATE_REVIEW_ASSIGNMENT':
      case 'EVALUATION_ASSIGNMENT':
      case 'DEFENSE_COMMITTEE':
        if (isLecturer) {
          screen = LecturerAssignmentsScreen(
            auth: auth,
            onChanged: onChanged,
            initialTab: type == 'GATE_REVIEW_ASSIGNMENT' ? 'gate' : 'eval',
          );
        } else {
          final pid = await _resolveProjectId(auth, explicitProjectId);
          if (pid != null && pid > 0 && context.mounted) {
            return openEntity(
              context,
              auth,
              EntityTarget('PROJECT', pid),
              onChanged,
              realtime: realtime,
            );
          }
        }
      case 'DELIVERABLE':
      case 'DELIVERABLE_VERSION':
      case 'CHECKPOINT':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          screen = ProjectTrackingScreen(auth: auth, projectId: pid);
        } else {
          screen = _WebWorkflowGuidanceScreen(
            title: labelForKind(type),
            subtitle: target.label,
            kind: type,
          );
        }
      case 'CAMPUS_MAP':
        screen = enableCampusMap
            ? CampusMapScreen(auth: auth)
            : _WebWorkflowGuidanceScreen(
                title: 'Bản đồ Campus',
                subtitle: target.label,
                kind: type,
              );
      case 'DEFENSE_SESSION':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        screen = _WebWorkflowGuidanceScreen(
          title: labelForKind(type),
          subtitle: target.label,
          kind: type,
          projectId: pid,
          openCampusMapBuilder: enableCampusMap
              ? () => CampusMapScreen(auth: auth)
              : null,
          openProjectBuilder: pid != null && pid > 0
              ? () => _projectScreen(
                  auth: auth,
                  projectId: pid,
                  isLecturerOnly: isLecturerOnly,
                  onChanged: onChanged,
                  realtime: realtime,
                )
              : null,
        );
      default:
        screen = null;
    }

    if (screen == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nội dung này hiện xem đầy đủ trên AI-PMS web.'),
          ),
        );
      }
      return;
    }

    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen!),
    );
  }

  /// Routes any of the 8 backend `/supervisors/me/triage-queue` kinds safely.
  static Future<void> openTriageItem(
    BuildContext context,
    AuthController auth,
    Json item,
    VoidCallback onChanged, {
    RealtimeHubManager? realtime,
  }) async {
    final kind = textOf(item, 'kind', '').toUpperCase();
    final id =
        parseEntityId(item['id']) ?? parseEntityId(item['entityId']) ?? 0;
    final projectId = parseEntityId(item['projectId']);

    if (kind == 'PROGRESS_REVIEW' ||
        kind == 'PROGRESS_REPORT_REVIEW' ||
        kind == 'PROGRESS_REPORT') {
      if (id > 0) {
        await openEntity(
          context,
          auth,
          EntityTarget('PROGRESS_REVIEW', id, projectId: projectId),
          onChanged,
          realtime: realtime,
          projectId: projectId,
        );
        return;
      }
    }
    if (kind == 'SUPERVISOR_REQUEST') {
      await openEntity(
        context,
        auth,
        EntityTarget('SUPERVISOR_REQUEST', id, projectId: projectId),
        onChanged,
        realtime: realtime,
        projectId: projectId,
      );
      return;
    }
    if (kind == 'MEETING_SIGN_OFF' || kind == 'MEETING') {
      if (id > 0) {
        await openEntity(
          context,
          auth,
          EntityTarget('MEETING_SIGN_OFF', id, projectId: projectId),
          onChanged,
          realtime: realtime,
          projectId: projectId,
        );
        return;
      }
    }
    if (kind == 'TASK_BLOCKED_48H' || kind == 'TASK') {
      if (id > 0) {
        await openEntity(
          context,
          auth,
          EntityTarget('TASK_BLOCKED_48H', id, projectId: projectId),
          onChanged,
          realtime: realtime,
          projectId: projectId,
        );
        return;
      }
    }
    if (kind == 'FINAL_LOCK_APPROVAL' || kind.contains('FINAL_LOCK')) {
      final pid = projectId ?? (id > 0 ? id : null);
      if (pid != null && pid > 0) {
        await openEntity(
          context,
          auth,
          EntityTarget('FINAL_LOCK_APPROVAL', pid, projectId: pid),
          onChanged,
          realtime: realtime,
          projectId: pid,
        );
        return;
      }
    }
    if (kind == 'GATE_REVIEW_ASSIGNMENT' ||
        kind == 'EVALUATION_ASSIGNMENT' ||
        kind == 'DEFENSE_COMMITTEE') {
      await openEntity(
        context,
        auth,
        EntityTarget(kind, id, projectId: projectId),
        onChanged,
        realtime: realtime,
        projectId: projectId,
      );
      return;
    }
    if (projectId != null && projectId > 0) {
      await openEntity(
        context,
        auth,
        EntityTarget('PROJECT', projectId),
        onChanged,
        realtime: realtime,
      );
      return;
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mục này hiện xem đầy đủ trên AI-PMS web.'),
        ),
      );
    }
  }

  /// Routes student `/students/me/next-actions` items cleanly across V4 flows.
  static Future<void> openNextAction(
    BuildContext context,
    AuthController auth,
    Json item,
    VoidCallback onChanged, {
    int? currentProjectId,
    VoidCallback? onOpenProject,
    RealtimeHubManager? realtime,
  }) async {
    final kind = textOf(item, 'kind', '').toUpperCase();
    final id =
        parseEntityId(item['id']) ?? parseEntityId(item['entityId']) ?? 0;
    final projectId = parseEntityId(item['projectId']) ?? currentProjectId;

    String? targetType;
    if (kind.contains('TASK')) {
      targetType = 'TASK';
    } else if (kind.contains('ACTION_ITEM')) {
      targetType = 'MEETING_ACTION_ITEM';
    } else if (kind.contains('MEETING')) {
      targetType = 'MEETING';
    } else if (kind.contains('REPORT')) {
      targetType = 'PROGRESS_REPORT';
    } else if (kind.contains('MILESTONE')) {
      targetType = 'MILESTONE';
    } else if (kind.contains('INVIT')) {
      targetType = 'TEAM_INVITATION';
    } else if (kind.contains('AGREEMENT')) {
      targetType = 'WORKING_AGREEMENT';
    } else if (kind.contains('PEER')) {
      targetType = 'PEER_EVALUATION';
    } else if (kind.contains('GATE')) {
      targetType = 'REVIEW_GATE';
    } else if (kind.contains('FINAL') || kind.contains('LOCK')) {
      targetType = 'FINAL_SUBMISSION';
    } else if (kind.contains('APPEAL') || kind.contains('CORRECTION')) {
      targetType = 'RESULT_APPEAL';
    } else if (kind.contains('RESULT')) {
      targetType = 'PROJECT_RESULT';
    } else if (kind.contains('DELIVERABLE')) {
      targetType = 'DELIVERABLE';
    } else if (kind.contains('CHECKPOINT')) {
      targetType = 'CHECKPOINT';
    }

    if (targetType != null && (id > 0 || (projectId ?? 0) > 0)) {
      await openEntity(
        context,
        auth,
        EntityTarget(
          targetType,
          id > 0 ? id : (projectId ?? 0),
          projectId: projectId,
          label: textOf(item, 'title', ''),
        ),
        onChanged,
        realtime: realtime,
        projectId: projectId,
      );
    } else if (projectId != null && projectId > 0) {
      await openEntity(
        context,
        auth,
        EntityTarget('PROJECT', projectId),
        onChanged,
        realtime: realtime,
      );
    } else if (onOpenProject != null) {
      onOpenProject();
    }
  }

  static Widget _projectScreen({
    required AuthController auth,
    required int projectId,
    required bool isLecturerOnly,
    required VoidCallback onChanged,
    RealtimeHubManager? realtime,
  }) {
    if (isLecturerOnly) {
      return SupervisorProjectDetailScreen(
        auth: auth,
        projectId: projectId,
        onChanged: onChanged,
        realtime: realtime,
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Đồ án')),
      body: ProjectScreen(
        auth: auth,
        id: projectId,
        realtime: realtime,
        onChanged: onChanged,
        showHeading: false,
      ),
    );
  }
}

class _WebWorkflowGuidanceScreen extends StatelessWidget {
  const _WebWorkflowGuidanceScreen({
    required this.title,
    required this.kind,
    this.subtitle,
    this.projectId,
    this.openProjectBuilder,
    this.openCampusMapBuilder,
  });

  final String title;
  final String kind;
  final String? subtitle;
  final int? projectId;
  final Widget Function()? openProjectBuilder;
  final Widget Function()? openCampusMapBuilder;

  @override
  Widget build(BuildContext context) {
    final description = switch (kind) {
      'DEFENSE_SESSION' => 'Phiếu chấm rubric và biên bản hội đồng bảo vệ được tối ưu thao tác trên AI-PMS web.',
      'DELIVERABLE_VERSION' || 'DELIVERABLE' => 'Quản lý phiên bản sản phẩm bàn giao và tệp đính kèm lớn được hỗ trợ đầy đủ trên AI-PMS web.',
      _ => 'Thao tác nghiệp vụ này được hỗ trợ đầy đủ trên AI-PMS web.',
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            NavyHeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StatusBadge(title, tone: StatusTone.primary),
                  if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onNavy,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    description,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: AppColors.onNavyMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (openCampusMapBuilder != null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => openCampusMapBuilder!(),
                  ),
                ),
                icon: const Icon(Icons.map_outlined),
                label: const Text('Xem phòng & Chỉ đường FPT'),
              ),
            ],
            if (openProjectBuilder != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => openProjectBuilder!(),
                  ),
                ),
                icon: const Icon(Icons.folder_outlined),
                label: const Text('Mở đồ án liên quan'),
              ),
            ],
            const SizedBox(height: 14),
            const InfoMetaGrid(
              items: [
                InfoMetaItem(
                  label: 'Thực hiện trên AI-PMS Web',
                  value: 'Đăng nhập cùng tài khoản trên trình duyệt để hoàn tất biểu mẫu, ký duyệt hoặc chấm rubric.',
                  icon: Icons.laptop_mac_outlined,
                  tone: StatusTone.info,
                ),
                InfoMetaItem(
                  label: 'Phạm vi ứng dụng di động',
                  value: 'Theo dõi tiến độ, nhận xét báo cáo, quản lý công việc, chat nhóm, họp video và hỏi trợ lý AI.',
                  icon: Icons.smartphone_outlined,
                  tone: StatusTone.primary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
