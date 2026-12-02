import 'package:material_ui/material_ui.dart';

import '../../features/auth/auth_controller.dart';
import '../../features/gates_final/final_lock_screen.dart';
import '../../features/gates_final/gate_timeline_screen.dart';
import '../../features/lecturer/lecturer_assignments_screen.dart';
import '../../features/results/appeals_tracking_screen.dart';
import '../../features/results/student_result_screen.dart';
import '../../features/supervisor/supervisor_screens.dart';
import '../../features/workspace/activity_screen.dart';
import '../../features/workspace/inbox_screen.dart';
import '../../features/workspace/project_screen.dart';
import '../../features/workspace/tasks_screen.dart';
import '../../features/workspace/workspace_models.dart';
import '../realtime_hub_manager.dart';

/// Unified V4 navigation router for Inbox notifications, Supervisor Triage Queue,
/// Student Next Actions, and Push notification taps.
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
      case 'PROGRESS_REPORT':
      case 'PROGRESS_REVIEW':
        if (target.id > 0) {
          screen = ReportDetailScreen(
            auth: auth,
            id: target.id,
            onChanged: onChanged,
          );
        }
      case 'PROJECT':
        final pid = target.id > 0 ? target.id : (projectId ?? 0);
        if (pid > 0) {
          screen = isLecturer
              ? SupervisorProjectDetailScreen(
                  auth: auth,
                  projectId: pid,
                  onChanged: onChanged,
                  realtime: realtime,
                )
              : Scaffold(
                  appBar: AppBar(title: const Text('Đồ án')),
                  body: ProjectScreen(
                    auth: auth,
                    id: pid,
                    onChanged: onChanged,
                    showHeading: false,
                  ),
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
      case 'REVIEW_GATE':
      case 'PROJECT_GATE':
        final pid = projectId ?? (target.id > 0 ? target.id : 0);
        if (pid > 0) {
          screen = GateTimelineScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'FINAL_LOCK_APPROVAL':
      case 'FINAL_SUBMISSION':
      case 'FINAL_LOCK':
        final pid = projectId ?? (target.id > 0 ? target.id : 0);
        if (pid > 0) {
          screen = FinalLockScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'PROJECT_RESULT':
        final pid = projectId ?? (target.id > 0 ? target.id : 0);
        if (pid > 0) {
          screen = StudentResultScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'RESULT_APPEAL':
      case 'CORRECTION_REQUEST':
        final pid = projectId ?? (target.id > 0 ? target.id : 0);
        if (pid > 0) {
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
        } else if (projectId != null && projectId > 0) {
          return openEntity(
            context,
            auth,
            EntityTarget('PROJECT', projectId),
            onChanged,
            realtime: realtime,
          );
        }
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
    final id = parseEntityId(item['id']) ?? 0;
    final projectId = parseEntityId(item['projectId']);

    if (kind == 'PROGRESS_REVIEW' || kind.contains('REPORT')) {
      if (id > 0) {
        await openEntity(
          context,
          auth,
          EntityTarget('PROGRESS_REVIEW', id),
          onChanged,
          realtime: realtime,
          projectId: projectId,
        );
        return;
      }
    }
    if (kind == 'SUPERVISOR_REQUEST' || kind.contains('REQUEST')) {
      await openEntity(
        context,
        auth,
        EntityTarget('SUPERVISOR_REQUEST', id),
        onChanged,
        realtime: realtime,
        projectId: projectId,
      );
      return;
    }
    if (kind == 'MEETING_SIGN_OFF' || kind.contains('MEETING')) {
      if (id > 0) {
        await openEntity(
          context,
          auth,
          EntityTarget('MEETING_SIGN_OFF', id),
          onChanged,
          realtime: realtime,
          projectId: projectId,
        );
        return;
      }
    }
    if (kind == 'TASK_BLOCKED_48H' || kind.contains('TASK')) {
      if (id > 0) {
        await openEntity(
          context,
          auth,
          EntityTarget('TASK_BLOCKED_48H', id),
          onChanged,
          realtime: realtime,
          projectId: projectId,
        );
        return;
      }
    }
    if (kind == 'FINAL_LOCK_APPROVAL' || kind.contains('FINAL_LOCK')) {
      await openEntity(
        context,
        auth,
        EntityTarget('FINAL_LOCK_APPROVAL', projectId ?? id),
        onChanged,
        realtime: realtime,
        projectId: projectId ?? id,
      );
      return;
    }
    if (kind == 'GATE_REVIEW_ASSIGNMENT' ||
        kind == 'EVALUATION_ASSIGNMENT' ||
        kind == 'DEFENSE_COMMITTEE') {
      await openEntity(
        context,
        auth,
        EntityTarget(kind, id),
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
    final id = parseEntityId(item['id']) ?? 0;
    final projectId = parseEntityId(item['projectId']) ?? currentProjectId;

    String? targetType;
    if (kind.contains('TASK')) {
      targetType = 'TASK';
    } else if (kind.contains('MEETING')) {
      targetType = 'MEETING';
    } else if (kind.contains('REPORT')) {
      targetType = 'PROGRESS_REPORT';
    } else if (kind.contains('MILESTONE')) {
      targetType = 'MILESTONE';
    } else if (kind.contains('INVIT')) {
      targetType = 'TEAM_INVITATION';
    } else if (kind.contains('GATE')) {
      targetType = 'REVIEW_GATE';
    } else if (kind.contains('FINAL') || kind.contains('LOCK')) {
      targetType = 'FINAL_SUBMISSION';
    } else if (kind.contains('APPEAL') || kind.contains('CORRECTION')) {
      targetType = 'RESULT_APPEAL';
    } else if (kind.contains('RESULT')) {
      targetType = 'PROJECT_RESULT';
    }

    if (targetType != null && (id > 0 || (projectId ?? 0) > 0)) {
      await openEntity(
        context,
        auth,
        EntityTarget(targetType, id > 0 ? id : (projectId ?? 0)),
        onChanged,
        realtime: realtime,
        projectId: projectId,
      );
    } else if (onOpenProject != null) {
      onOpenProject();
    }
  }
}
