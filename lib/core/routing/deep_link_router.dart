import 'package:material_ui/material_ui.dart';

import '../../features/ai/ai_screen.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/broadcasts/supervisor_broadcasts_screen.dart';
import '../../features/chat/chat_screen.dart';
import '../../features/collaboration/project_channels_screen.dart';
import '../../features/gates_final/final_lock_screen.dart';
import '../../features/gates_final/gate_timeline_screen.dart';
import '../../features/lecturer/lecturer_assignments_screen.dart';
import '../../features/meetings/video_meeting_screen.dart';
import '../../features/results/student_result_screen.dart';
import '../../features/supervisor/supervisor_screens.dart';
import '../../features/workspace/activity_screen.dart';
import '../../features/workspace/inbox_screen.dart';
import '../../features/workspace/project_quick_actions_screen.dart';
import '../../features/workspace/project_screen.dart';
import '../../features/workspace/report_editor_screen.dart';
import '../../features/workspace/tasks_screen.dart';
import '../../features/workspace/weekly_focus_screen.dart';
import '../../features/workspace/workspace_models.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../realtime_hub_manager.dart';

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
    int? explicitProjectId, {
    EntityTarget? target,
  }) async {
    if (explicitProjectId != null && explicitProjectId > 0) {
      return explicitProjectId;
    }
    final paramPid = parseEntityId(target?.params?['projectId']);
    if (paramPid != null) return paramPid;
    if (auth.user?.isStudent ?? false) {
      try {
        final dash = await auth.getJson('/api/v1/dashboards/student');
        final project = dash['project'];
        if (project is Map<String, dynamic>) {
          return parseEntityId(project['id']);
        }
      } catch (_) {}
    } else if (auth.user?.isLecturer ?? false) {
      try {
        final dash = await auth.getJson(
          '/api/v1/dashboards/supervisor?page=1&pageSize=2',
        );
        final projects = dash['projects'];
        final items =
            projects is Map<String, dynamic> && projects['items'] is List
            ? projects['items'] as List
            : const [];
        if (items.length == 1 && items.first is Map<String, dynamic>) {
          return parseEntityId((items.first as Map<String, dynamic>)['id']);
        }
      } catch (_) {}
    }
    return null;
  }

  static IconData iconForKind(String rawKind) {
    final kind = rawKind.trim().toUpperCase();
    if (kind.contains('SUPERVISOR_BROADCAST') ||
        kind.contains('BROADCAST_SUBMISSION')) {
      return Icons.campaign_outlined;
    }
    if (kind.contains('DOCUMENT_ANNOTATION') ||
        kind.contains('ANNOTATION_REVISION')) {
      return Icons.rate_review_outlined;
    }
    if (kind.contains('WEEKLY_FOCUS')) {
      return Icons.star_outline_rounded;
    }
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
    if (kind.contains('ACTION_ITEM')) return Icons.checklist_outlined;
    if (kind.contains('TASK')) return Icons.assignment_late_outlined;
    if (kind.contains('MILESTONE')) return Icons.flag_outlined;
    if (kind.contains('STAGE_REVIEW_SESSION')) {
      return Icons.event_available_outlined;
    }
    if (kind.contains('GATE') ||
        kind.contains('REVIEW') ||
        kind.contains('CHECKPOINT')) {
      return Icons.verified_outlined;
    }
    if (kind.contains('EVALUATION') || kind.contains('DEFENSE')) {
      return Icons.gavel_outlined;
    }
    if (kind.contains('RISK')) return Icons.warning_amber_rounded;
    if (kind.contains('EDUNEXT') ||
        kind.contains('MENTOR_CHECK') ||
        kind.contains('LOCK') ||
        kind.contains('FINAL') ||
        kind.contains('DELIVERABLE')) {
      return Icons.verified_user_outlined;
    }
    if (kind.contains('RESULT')) {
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
      'MEETING_ACTION_ITEM' ||
      'ACTION_ITEM' ||
      'ACTION_ITEM_OPEN' => 'Việc cần làm',
      'WEEKLY_FOCUS' || 'WEEKLY_FOCUS_TASK' => 'Trọng tâm tuần',
      'SUPERVISOR_BROADCAST' ||
      'SUPERVISOR_BROADCAST_PENDING' ||
      'BROADCAST_SUBMISSION_REVIEW' => 'Mốc kiểm tra chung',
      'DOCUMENT_ANNOTATION' ||
      'DOCUMENT_ANNOTATION_OPEN' ||
      'DOCUMENT_ANNOTATION_VERIFIED' ||
      'DOCUMENT_ANNOTATION_REOPENED' ||
      'ANNOTATION_REVISION_READY' => 'Nhận xét tài liệu',
      'TASK_BLOCKED_48H' => 'Công việc bị chặn >48h',
      'TASK' => 'Công việc',
      'MILESTONE' => 'Mốc tiến độ',
      'STAGE_REVIEW_SESSION' => 'Phản biện Chặng',
      'REVIEW_GATE' ||
      'PROJECT_GATE' ||
      'GATE_REVIEW_ASSIGNMENT' => 'Phản biện Chặng',
      'CHECKPOINT' => 'Mốc kiểm tra',
      'FINAL_MENTOR_CHECK' => 'Rà soát MKT bản cuối',
      'EDUNEXT_SUBMISSION_REMINDER' => 'Nộp bản cuối lên EduNext',
      'FINAL_LOCK_APPROVAL' ||
      'FINAL_SUBMISSION' ||
      'FINAL_SUBMISSION_CONFIRMED' ||
      'FINAL_LOCK' => 'Bàn giao cuối kỳ',
      'PROJECT_RISK_ALERT' => 'Cảnh báo rủi ro AI',
      'DELIVERABLE' || 'DELIVERABLE_VERSION' => 'Sản phẩm bàn giao',
      'WORKING_AGREEMENT' => 'Quy ước nhóm',
      'PEER_EVALUATION' => 'Đánh giá chéo (Box Voting)',
      'PROJECT_RESULT' || 'RESULT' => 'Kết quả đồ án (FAP)',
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
      case 'ACTION_ITEM_OPEN':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          screen = ActionItemsScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'WEEKLY_FOCUS_TASK':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          screen = WeeklyFocusScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        } else if (target.id > 0) {
          screen = TaskDetailScreen(
            auth: auth,
            id: target.id,
            onChanged: onChanged,
          );
        }
      case 'SUPERVISOR_BROADCAST':
      case 'SUPERVISOR_BROADCAST_PENDING':
      case 'BROADCAST_SUBMISSION_REVIEW':
        if (isLecturerOnly ||
            (type == 'BROADCAST_SUBMISSION_REVIEW' && isLecturer)) {
          screen = LecturerBroadcastsScreen(auth: auth, onChanged: onChanged);
        } else {
          final pid = await _resolveProjectId(auth, explicitProjectId);
          if (pid != null && pid > 0) {
            screen = ProjectBroadcastsScreen(
              auth: auth,
              projectId: pid,
              onChanged: onChanged,
            );
          } else if (isLecturer) {
            screen = LecturerBroadcastsScreen(auth: auth, onChanged: onChanged);
          }
        }
      case 'DOCUMENT_ANNOTATION':
      case 'DOCUMENT_ANNOTATION_OPEN':
      case 'DOCUMENT_ANNOTATION_VERIFIED':
      case 'DOCUMENT_ANNOTATION_REOPENED':
      case 'ANNOTATION_REVISION_READY':
        final pid = await _resolveProjectId(auth, explicitProjectId);
        if (pid != null && pid > 0) {
          final hint = (target.label ?? '').toUpperCase();
          if (hint.contains('PROJECT_FILE') ||
              hint.contains('DELIVERABLE_VERSION')) {
            screen = ProjectTrackingScreen(auth: auth, projectId: pid);
          } else {
            screen = GateTimelineScreen(
              auth: auth,
              projectId: pid,
              onChanged: onChanged,
            );
          }
        }
      case 'PROGRESS_REPORT_PERIOD':
        final pid = await _resolveProjectId(
          auth,
          explicitProjectId,
          target: target,
        );
        if (pid != null && pid > 0) {
          if (isStudent) {
            screen = ReportEditorScreen(
              auth: auth,
              projectId: pid,
              initialPeriodId: target.id > 0 ? target.id : null,
            );
          } else {
            screen = Scaffold(
              appBar: AppBar(title: const Text('Báo cáo tiến độ')),
              body: ActivityScreen(
                auth: auth,
                projectId: pid,
                meetings: false,
                onChanged: onChanged,
              ),
            );
          }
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
          final nType = (target.notificationType ?? '').toUpperCase();
          if (nType.contains('WEEKLY_FOCUS')) {
            screen = WeeklyFocusScreen(
              auth: auth,
              projectId: pid,
              onChanged: onChanged,
            );
          } else if (nType.contains('FINAL_LOCK') ||
              nType.contains('FINAL_SUBMISSION') ||
              nType.contains('MENTOR_CHECK') ||
              nType.contains('EDUNEXT')) {
            screen = FinalLockScreen(
              auth: auth,
              projectId: pid,
              onChanged: onChanged,
            );
          } else if (nType.contains('PROJECT_RESULT') ||
              nType.contains('STUDENT_RESULT')) {
            screen = StudentResultScreen(
              auth: auth,
              projectId: pid,
              onChanged: onChanged,
            );
          } else if (nType.contains('PROJECT_RISK') ||
              nType.contains('RISK_ALERT')) {
            screen = AiHomeScreen(auth: auth, projectId: pid);
          } else if (nType.contains('PEER_EVAL') ||
              nType.contains('BOX_VOTING')) {
            screen = PeerEvaluationScreen(
              auth: auth,
              projectId: pid,
              onChanged: onChanged,
            );
          } else {
            screen = _projectScreen(
              auth: auth,
              projectId: pid,
              isLecturerOnly: isLecturerOnly,
              onChanged: onChanged,
              realtime: realtime,
            );
          }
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
      case 'TEAM_LEADER_CHANGE_REQUEST':
        if (isLecturer) {
          screen = SupervisorRequestsScreen(
            auth: auth,
            onChanged: onChanged,
            initialTab: 'LEADER_CHANGE',
          );
        } else {
          final pid = await _resolveProjectId(
            auth,
            explicitProjectId,
            target: target,
          );
          if (pid != null && pid > 0) {
            screen = _projectScreen(
              auth: auth,
              projectId: pid,
              isLecturerOnly: isLecturerOnly,
              onChanged: onChanged,
              realtime: realtime,
            );
          }
        }
      case 'SUPERVISOR_REQUEST':
      case 'SUPERVISOR_ASSIGNMENT':
        if (isLecturer) {
          screen = SupervisorRequestsScreen(auth: auth, onChanged: onChanged);
        } else {
          final pid = await _resolveProjectId(
            auth,
            explicitProjectId,
            target: target,
          );
          if (pid != null && pid > 0) {
            screen = _projectScreen(
              auth: auth,
              projectId: pid,
              isLecturerOnly: isLecturerOnly,
              onChanged: onChanged,
              realtime: realtime,
            );
          }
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
      case 'GATE_REVIEW':
      case 'GATE_SESSION_SCRIPT':
      case 'STAGE_REVIEW_SESSION':
        final pid = await _resolveProjectId(
          auth,
          explicitProjectId,
          target: target,
        );
        if (pid != null && pid > 0) {
          screen = GateTimelineScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        } else if (isLecturer) {
          screen = LecturerAssignmentsScreen(auth: auth, onChanged: onChanged);
        }
      case 'FINAL_MENTOR_CHECK':
      case 'FINAL_LOCK_APPROVAL':
      case 'FINAL_SUBMISSION':
      case 'FINAL_SUBMISSION_CONFIRMED':
      case 'EDUNEXT_SUBMISSION_REMINDER':
      case 'FINAL_LOCK':
        // Note: For FINAL_LOCK_APPROVAL and FINAL_MENTOR_CHECK, ActionAggregatorService
        // sets `id` to DraftId / ReviewId (NOT projectId). Never confuse target.id
        // with projectId; require explicitProjectId (or resolve active student project).
        final pid = await _resolveProjectId(
          auth,
          explicitProjectId ??
              ((type == 'FINAL_SUBMISSION_CONFIRMED' ||
                          type == 'EDUNEXT_SUBMISSION_REMINDER') &&
                      target.id > 0
                  ? target.id
                  : null),
        );
        if (pid != null && pid > 0) {
          screen = FinalLockScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'PROJECT_RISK_ALERT':
        final pid = await _resolveProjectId(
          auth,
          explicitProjectId ?? (target.id > 0 ? target.id : null),
        );
        if (pid != null && pid > 0) {
          screen = AiHomeScreen(auth: auth, projectId: pid);
        }
      case 'PROJECT_RESULT':
      case 'STUDENT_RESULT':
      case 'RESULT':
        final pid = await _resolveProjectId(
          auth,
          explicitProjectId,
          target: target,
        );
        if (pid != null && pid > 0) {
          screen = StudentResultScreen(
            auth: auth,
            projectId: pid,
            onChanged: onChanged,
          );
        }
      case 'GATE_REVIEW_ASSIGNMENT':
      case 'REVIEW_GATE_ASSIGNMENT':
      case 'EVALUATION_ASSIGNMENT':
        if (isLecturer) {
          screen = LecturerAssignmentsScreen(auth: auth, onChanged: onChanged);
        } else {
          final pid = await _resolveProjectId(
            auth,
            explicitProjectId,
            target: target,
          );
          if (pid != null && pid > 0 && context.mounted) {
            return openEntity(
              context,
              auth,
              EntityTarget('REVIEW_GATE', pid, projectId: pid),
              onChanged,
              realtime: realtime,
            );
          }
        }
      case 'DELIVERABLE':
      case 'DELIVERABLE_VERSION':
      case 'EVIDENCE':
      case 'CHECKPOINT':
        final pid = await _resolveProjectId(
          auth,
          explicitProjectId,
          target: target,
        );
        if (pid != null && pid > 0) {
          screen = ProjectTrackingScreen(auth: auth, projectId: pid);
        } else if (isLecturer) {
          screen = Scaffold(
            appBar: AppBar(title: const Text('Đồ án phụ trách')),
            body: SupervisorProjectsScreen(
              auth: auth,
              onChanged: onChanged,
              realtime: realtime,
            ),
          );
        } else {
          screen = _WebWorkflowGuidanceScreen(
            title: labelForKind(type),
            subtitle: target.label,
            kind: type,
          );
        }
      default:
        screen = null;
    }

    if (screen == null) {
      if (context.mounted) {
        showAppFeedbackSnackBar(
          context,
          'Nội dung này hiện xem đầy đủ trên AI-PMS web.',
          tone: NoticeTone.info,
        );
      }
      return;
    }

    if (!context.mounted) return;
    await Navigator.push(context, AppPageRoute<void>(builder: (_) => screen!));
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
    if (kind == 'FINAL_MENTOR_CHECK' ||
        kind == 'FINAL_LOCK_APPROVAL' ||
        kind.contains('FINAL_LOCK') ||
        kind == 'FINAL_SUBMISSION_CONFIRMED' ||
        kind == 'EDUNEXT_SUBMISSION_REMINDER') {
      // Never treat DraftId / ReviewId (`item['id']`) as a projectId on
      // FINAL_LOCK_APPROVAL or FINAL_MENTOR_CHECK.
      final canFallbackToId =
          kind == 'FINAL_SUBMISSION_CONFIRMED' ||
          kind == 'EDUNEXT_SUBMISSION_REMINDER';
      final pid = projectId ?? (canFallbackToId && id > 0 ? id : null);
      if (pid != null && pid > 0) {
        await openEntity(
          context,
          auth,
          EntityTarget(kind, pid, projectId: pid),
          onChanged,
          realtime: realtime,
          projectId: pid,
        );
        return;
      }
    }
    if (kind == 'PROJECT_RISK_ALERT') {
      final pid = projectId ?? (id > 0 ? id : null);
      if (pid != null && pid > 0) {
        await openEntity(
          context,
          auth,
          EntityTarget('PROJECT_RISK_ALERT', pid, projectId: pid),
          onChanged,
          realtime: realtime,
          projectId: pid,
        );
        return;
      }
    }
    if (kind == 'BROADCAST_SUBMISSION_REVIEW' ||
        kind == 'SUPERVISOR_BROADCAST') {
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
    if (kind == 'ANNOTATION_REVISION_READY' ||
        kind == 'DOCUMENT_ANNOTATION_OPEN' ||
        kind == 'DOCUMENT_ANNOTATION') {
      await openEntity(
        context,
        auth,
        EntityTarget(
          kind,
          id,
          projectId: projectId,
          label: textOf(item, 'targetType', textOf(item, 'title', '')),
        ),
        onChanged,
        realtime: realtime,
        projectId: projectId,
      );
      return;
    }
    if (kind == 'GATE_REVIEW_ASSIGNMENT') {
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
      showAppFeedbackSnackBar(
        context,
        'Mục này hiện xem đầy đủ trên AI-PMS web.',
        tone: NoticeTone.info,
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
    if (kind.contains('WEEKLY_FOCUS')) {
      targetType = 'WEEKLY_FOCUS_TASK';
    } else if (kind.contains('TASK')) {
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
    } else if (kind.contains('EDUNEXT') ||
        kind.contains('FINAL') ||
        kind.contains('LOCK')) {
      targetType = 'FINAL_SUBMISSION';
    } else if (kind.contains('RISK')) {
      targetType = 'PROJECT_RISK_ALERT';
    } else if (kind.contains('RESULT')) {
      targetType = 'PROJECT_RESULT';
    } else if (kind.contains('DELIVERABLE')) {
      targetType = 'DELIVERABLE';
    } else if (kind.contains('BROADCAST')) {
      targetType = 'SUPERVISOR_BROADCAST';
    } else if (kind.contains('ANNOTATION')) {
      targetType = 'DOCUMENT_ANNOTATION';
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
    final isOversight =
        isLecturerOnly ||
        ((auth.user?.isDepartmentStaff ?? false) &&
            !(auth.user?.isStudent ?? false));
    if (isOversight) {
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
  });

  final String title;
  final String kind;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final description = switch (kind) {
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
            const SizedBox(height: 14),
            const InfoMetaGrid(
              items: [
                InfoMetaItem(
                  label: 'Thực hiện trên AI-PMS Web',
                  value: 'Đăng nhập cùng tài khoản trên trình duyệt để hoàn tất biểu mẫu, phản biện Chặng hoặc tải gói hồ sơ lớn.',
                  icon: Icons.laptop_mac_outlined,
                  tone: StatusTone.info,
                ),
                InfoMetaItem(
                  label: 'Phạm vi ứng dụng di động',
                  value: 'Theo dõi tiến độ, nhận xét báo cáo, quản lý công việc, chat nhóm, họp video, Box Voting và hỏi trợ lý AI.',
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
