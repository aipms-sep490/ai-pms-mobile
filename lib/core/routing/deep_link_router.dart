import 'package:material_ui/material_ui.dart';

import '../../features/ai/ai_screen.dart';
import '../../features/auth/auth_controller.dart';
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

/// Unified, role-aware deep-link router for notifications, supervisor triage,
/// student next-actions, calendar items, and AI evidence references.
class DeepLinkRouter {
  static IconData iconForKind(String rawKind) {
    final kind = rawKind.trim().toUpperCase();
    if (kind.contains('SUPERVISOR_REQUEST')) {
      return Icons.mark_email_unread_outlined;
    }
    if (kind.contains('PROGRESS') || kind.contains('REPORT')) {
      return Icons.fact_check_outlined;
    }
    if (kind.contains('MEETING') || kind.contains('SIGN_OFF')) {
      return Icons.event_outlined;
    }
    if (kind.contains('TASK')) return Icons.assignment_late_outlined;
    if (kind.contains('MILESTONE')) return Icons.flag_outlined;
    if (kind.contains('GATE') || kind.contains('REVIEW')) {
      return Icons.verified_outlined;
    }
    if (kind.contains('EVALUATION') || kind.contains('DEFENSE')) {
      return Icons.gavel_outlined;
    }
    if (kind.contains('LOCK') || kind.contains('DELIVERABLE')) {
      return Icons.lock_clock_outlined;
    }
    if (kind.contains('RESULT') || kind.contains('APPEAL')) {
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
      'MEETING_ACTION_ITEM' => 'Action Item',
      'TASK_BLOCKED_48H' => 'Công việc bị chặn >48h',
      'TASK' => 'Công việc',
      'MILESTONE' => 'Mốc tiến độ',
      'REVIEW_GATE' ||
      'PROJECT_GATE' ||
      'GATE_REVIEW_ASSIGNMENT' => 'Thẩm định mốc Gate',
      'EVALUATION_ASSIGNMENT' => 'Phân công chấm điểm',
      'FINAL_LOCK_APPROVAL' => 'Khóa hồ sơ nộp cuối',
      'DEFENSE_COMMITTEE' || 'DEFENSE_SESSION' => 'Hội đồng bảo vệ',
      'DELIVERABLE_VERSION' => 'Sản phẩm bàn giao',
      'WORKING_AGREEMENT' => 'Quy ước nhóm',
      'PEER_EVALUATION' => 'Đánh giá chéo',
      'PROJECT_RESULT' => 'Kết quả đồ án',
      'RESULT_APPEAL' => 'Phúc khảo kết quả',
      'TEAM_INVITATION' => 'Lời mời nhóm',
      'TEAM' => 'Nhóm thực hiện',
      'PROJECT' => 'Đồ án',
      _ => 'Cần xử lý',
    };
  }

  static Future<void> openTriageItem(
    BuildContext context, {
    required AuthController auth,
    required Json item,
    required VoidCallback onChanged,
    RealtimeHubManager? realtime,
  }) async {
    final kind = textOf(item, 'kind', '').trim().toUpperCase();
    final id = _asPositiveInt(item['id']) ?? _asPositiveInt(item['entityId']);
    final projectId = _asPositiveInt(item['projectId']);
    final target = EntityTarget(
      kind.isEmpty ? 'PROJECT' : kind,
      id ?? projectId ?? 0,
      projectId: projectId,
      label: textOf(item, 'title', ''),
    );
    await openTarget(
      context,
      auth: auth,
      target: target,
      onChanged: onChanged,
      realtime: realtime,
    );
  }

  static Future<void> openNextAction(
    BuildContext context, {
    required AuthController auth,
    required Json item,
    required VoidCallback onChanged,
    VoidCallback? onOpenProject,
    RealtimeHubManager? realtime,
  }) async {
    final kind = textOf(item, 'kind', '').trim().toUpperCase();
    final id = _asPositiveInt(item['id']) ?? _asPositiveInt(item['entityId']);
    final projectId = _asPositiveInt(item['projectId']);
    if (id != null && EntityTarget.supportedTypes.contains(kind)) {
      await openTarget(
        context,
        auth: auth,
        target: EntityTarget(
          kind,
          id,
          projectId: projectId,
          label: textOf(item, 'title', ''),
        ),
        onChanged: onChanged,
        realtime: realtime,
      );
      return;
    }
    if (projectId != null) {
      await openTarget(
        context,
        auth: auth,
        target: EntityTarget('PROJECT', projectId),
        onChanged: onChanged,
        realtime: realtime,
      );
      return;
    }
    onOpenProject?.call();
  }

  static Future<void> openTarget(
    BuildContext context, {
    required AuthController auth,
    required EntityTarget target,
    required VoidCallback onChanged,
    RealtimeHubManager? realtime,
  }) async {
    final type = target.type.trim().toUpperCase();
    final isLecturerOnly =
        (auth.user?.isLecturer ?? false) && !(auth.user?.isStudent ?? false);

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
      case 'MEETING':
      case 'MEETING_SIGN_OFF':
        if (target.id > 0) {
          screen = MeetingDetailScreen(
            auth: auth,
            id: target.id,
            onChanged: onChanged,
          );
        }
      case 'MEETING_ACTION_ITEM':
        final pid = target.projectId;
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
      case 'MILESTONE':
        if (target.id > 0) {
          screen = MilestoneScreen(
            auth: auth,
            id: target.id,
            onChanged: onChanged,
          );
        }
      case 'SUPERVISOR_REQUEST':
        if (auth.user?.isLecturer ?? false) {
          screen = SupervisorRequestsScreen(auth: auth, onChanged: onChanged);
        }
      case 'WORKING_AGREEMENT':
        final pid = target.projectId ?? target.id;
        if (pid > 0) {
          screen = WorkingAgreementScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'PEER_EVALUATION':
        final pid = target.projectId ?? target.id;
        if (pid > 0) {
          screen = PeerEvaluationScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'PROJECT_RESULT':
      case 'RESULT_APPEAL':
        final pid = target.projectId ?? target.id;
        if (pid > 0) {
          screen = PublishedResultScreen(auth: auth, projectId: pid);
        }
      case 'PROJECT':
        if (target.id > 0) {
          screen = _projectScreen(
            auth: auth,
            projectId: target.id,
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
        screen = Scaffold(
          appBar: AppBar(title: const Text('Lời mời nhóm')),
          body: InboxScreen(
            auth: auth,
            initialInvites: true,
            showHeading: false,
            onChanged: onChanged,
          ),
        );
      case 'REVIEW_GATE':
      case 'PROJECT_GATE':
      case 'GATE_REVIEW_ASSIGNMENT':
      case 'EVALUATION_ASSIGNMENT':
      case 'FINAL_LOCK_APPROVAL':
      case 'DEFENSE_COMMITTEE':
      case 'DEFENSE_SESSION':
      case 'DELIVERABLE_VERSION':
        screen = _WebWorkflowGuidanceScreen(
          title: labelForKind(type),
          subtitle: target.label,
          kind: type,
          projectId: target.projectId,
          onOpenProject: target.projectId != null && target.projectId! > 0
              ? () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => isLecturerOnly
                        ? SupervisorProjectDetailScreen(
                            auth: auth,
                            projectId: target.projectId!,
                            onChanged: onChanged,
                            realtime: realtime,
                          )
                        : ProjectTrackingScreen(
                            auth: auth,
                            projectId: target.projectId!,
                          ),
                  ),
                )
              : null,
        );
      default:
        if (target.projectId != null && target.projectId! > 0) {
          screen = _projectScreen(
            auth: auth,
            projectId: target.projectId!,
            isLecturerOnly: isLecturerOnly,
            onChanged: onChanged,
            realtime: realtime,
          );
        }
    }

    if (screen == null && target.projectId != null && target.projectId! > 0) {
      screen = _projectScreen(
        auth: auth,
        projectId: target.projectId!,
        isLecturerOnly: isLecturerOnly,
        onChanged: onChanged,
        realtime: realtime,
      );
    }
    if (screen == null || !context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen!),
    );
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
    this.onOpenProject,
  });

  final String title;
  final String kind;
  final String? subtitle;
  final int? projectId;
  final VoidCallback? onOpenProject;

  @override
  Widget build(BuildContext context) {
    final description = switch (kind) {
      'GATE_REVIEW_ASSIGNMENT' || 'REVIEW_GATE' || 'PROJECT_GATE' => 'Biểu mẫu chấm thẩm định mốc Gate (checklist & quyết định chính thức) được thực hiện đầy đủ trên AI-PMS web.',
      'EVALUATION_ASSIGNMENT' || 'DEFENSE_COMMITTEE' || 'DEFENSE_SESSION' => 'Phiếu chấm rubric và biên bản hội đồng bảo vệ được tối ưu thao tác trên AI-PMS web.',
      'FINAL_LOCK_APPROVAL' => 'Phê duyệt khóa hồ sơ bàn giao cuối (COLD package) yêu cầu xác nhận đầy đủ trên AI-PMS web.',
      'DELIVERABLE_VERSION' => 'Quản lý phiên bản sản phẩm bàn giao và tệp đính kèm lớn được hỗ trợ đầy đủ trên AI-PMS web.',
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
            if (onOpenProject != null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onOpenProject,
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

int? _asPositiveInt(Object? raw) {
  if (raw is int && raw > 0) return raw;
  if (raw is num && raw.toInt() > 0) return raw.toInt();
  if (raw is String) {
    final parsed = int.tryParse(raw.trim());
    if (parsed != null && parsed > 0) return parsed;
  }
  return null;
}
