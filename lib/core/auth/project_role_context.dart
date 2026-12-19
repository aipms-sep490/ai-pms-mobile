import '../../features/auth/auth_controller.dart';
import '../../features/workspace/workspace_models.dart';

int? _asInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw == null) return null;
  return int.tryParse(raw.toString().trim());
}

/// Distinct operational hats a FPTU Lecturer may hold across projects
/// (strictly separated per project by V5.2 COI invariant D17).
enum LecturerHat {
  primary,
  disciplineMentor,
  stageReviewer,
  oversight;

  String get code => switch (this) {
    LecturerHat.primary => 'PRIMARY',
    LecturerHat.disciplineMentor => 'DISCIPLINE_MENTOR',
    LecturerHat.stageReviewer => 'STAGE_REVIEWER',
    LecturerHat.oversight => 'OVERSIGHT',
  };

  String get label => switch (this) {
    LecturerHat.primary => 'GVHD Chính',
    LecturerHat.disciplineMentor => 'Mentor MKT',
    LecturerHat.stageReviewer => 'Phản biện Chặng',
    LecturerHat.oversight => 'Giám sát Bộ môn',
  };

  static LecturerHat? fromRaw(String? raw) {
    final normalized = (raw ?? '').trim().toUpperCase();
    return switch (normalized) {
      'PRIMARY' || 'PRIMARY_SUPERVISOR' || 'SUPERVISOR' => LecturerHat.primary,
      'DISCIPLINE_MENTOR' ||
      'MENTOR' ||
      'MKT_MENTOR' => LecturerHat.disciplineMentor,
      'STAGE_REVIEWER' || 'REVIEWER' => LecturerHat.stageReviewer,
      'OVERSIGHT' ||
      'DEPARTMENT_STAFF' ||
      'HEAD_OF_DEPARTMENT' => LecturerHat.oversight,
      _ => null,
    };
  }
}

/// Authoritative per-project role context resolved lazily from real Backend
/// endpoints so UI gating matches BE permissions and eliminates 403 traps.
class ProjectRoleContext {
  const ProjectRoleContext({
    required this.projectId,
    this.isTeamLeader = false,
    this.isTeamMember = false,
    this.isPrimarySupervisor = false,
    this.isDisciplineMentor = false,
    this.isStageReviewer = false,
    this.isLeadDepartmentStaff = false,
    this.isParticipatingDepartmentStaff = false,
    this.isAdmin = false,
    this.primarySupervisorName,
    this.disciplineMentorName,
    this.teamMembers = const [],
    this.reviewerGateCodes = const [],
    this.resolved = false,
    this.lecturerAuthorityResolved = false,
  });

  final int projectId;
  final bool isTeamLeader;
  final bool isTeamMember;
  final bool isPrimarySupervisor;
  final bool isDisciplineMentor;
  final bool isStageReviewer;
  final bool isLeadDepartmentStaff;
  final bool isParticipatingDepartmentStaff;
  final bool isAdmin;
  final String? primarySupervisorName;
  final String? disciplineMentorName;
  final List<Json> teamMembers;
  final List<String> reviewerGateCodes;
  final bool resolved;
  final bool lecturerAuthorityResolved;

  bool get isAssignedSupervisor => isPrimarySupervisor || isDisciplineMentor;
  bool get isDepartmentStaff =>
      isLeadDepartmentStaff || isParticipatingDepartmentStaff;

  /// V5.2: Who may create/schedule/edit/cancel meetings and mark group attendance.
  bool get canManageMeetings =>
      isTeamLeader || isPrimarySupervisor || isDisciplineMentor;

  /// V5.2: Who may open Milestone 4 Box Voting round (Primary, Leader, Lead Dept Staff).
  bool get canOpenMilestone4Voting =>
      isPrimarySupervisor || isTeamLeader || isLeadDepartmentStaff;

  /// V5.2: Who may submit the Final Handover lock request (Team Leader).
  bool get canRequestFinalLock => isTeamLeader;

  /// V5.2: Who may execute the MKT Mentor check on IT_MKT projects.
  bool get canReviewMentorMkt => isDisciplineMentor;

  /// V5.2: Who may execute Primary Supervisor final confirmation/lock.
  bool get canConfirmFinalLock => isPrimarySupervisor;

  /// V5.2: Who may record/view EduNext handover receipt (Team Member or Primary).
  bool get canManageEdunextReceipt => isTeamMember || isPrimarySupervisor;

  /// V5.2: Who may author/verify anchored PDF document annotations.
  bool get canAuthorAnnotations =>
      isPrimarySupervisor || isDisciplineMentor || isStageReviewer;

  /// Human-readable role badge for the current viewer inside this project.
  String get viewerRoleLabel {
    if (isPrimarySupervisor) return 'GVHD Chính';
    if (isDisciplineMentor) return 'Mentor MKT';
    if (isStageReviewer) return 'Phản biện Chặng';
    if (isTeamLeader) return 'Trưởng nhóm';
    if (isTeamMember) return 'Thành viên';
    if (isLeadDepartmentStaff) return 'Bộ môn chủ trì';
    if (isParticipatingDepartmentStaff) return 'Bộ môn phối hợp';
    if (isAdmin) return 'Quản trị hệ thống';
    return 'Chế độ xem';
  }

  LecturerHat get lecturerHat {
    if (isPrimarySupervisor) return LecturerHat.primary;
    if (isDisciplineMentor) return LecturerHat.disciplineMentor;
    if (isStageReviewer) return LecturerHat.stageReviewer;
    return LecturerHat.oversight;
  }

  /// Resolves authoritative role flags for [projectId] from real BE endpoints
  /// without ever throwing (gracefully falls back when offline or partially denied).
  static Future<ProjectRoleContext> resolve(
    AuthController auth,
    int projectId, {
    Json? project,
    Json? team,
  }) async {
    final user = auth.user;
    if (user == null || projectId <= 0) {
      return ProjectRoleContext(projectId: projectId);
    }
    final uid = user.id;

    // 1. Fetch project metadata if caller did not pass it.
    Json? proj = project;
    if (proj == null) {
      try {
        proj = objectOf(await auth.request('/api/v1/projects/$projectId'));
      } catch (_) {
        proj = null;
      }
    }

    final rawTeamId =
        _asInt(proj?['teamId']) ??
        (proj?['team'] is Json ? _asInt((proj!['team'] as Json)['id']) : null);

    // 2. Fetch team roster, supervisor assignments, and reviewer assignments in parallel.
    final results = await Future.wait<Object?>([
      if (team != null)
        Future<Object?>.value(team)
      else if (rawTeamId != null && rawTeamId > 0)
        auth.request('/api/v1/teams/$rawTeamId').catchError((_) => null)
      else
        Future<Object?>.value(null),
      auth
          .request(
            '/api/v1/projects/$projectId/supervisor-assignments?status=ACTIVE&page=1&pageSize=20',
          )
          .catchError((_) => null),
      if (user.isLecturer)
        auth
            .request('/api/v1/reviewers/me/gate-assignments?page=1&pageSize=50')
            .catchError((_) => null)
      else
        Future<Object?>.value(null),
    ]);

    // Parse team members & leadership.
    var isLeader = false;
    var isMember = false;
    final members = <Json>[];
    final teamObj = results[0] is Map
        ? objectOf(results[0])
        : (proj?['team'] is Map ? objectOf(proj!['team']) : null);
    if (teamObj != null) {
      if (_asInt(teamObj['leaderUserId']) == uid ||
          teamObj['isLeader'] == true) {
        isLeader = true;
        isMember = true;
      }
      if (teamObj['members'] is List) {
        for (final m in recordsOf(teamObj['members'])) {
          final status = textOf(m, 'status', '').toUpperCase();
          if (status == 'REMOVED' || status == 'WITHDRAWN') continue;
          members.add(m);
          final memberUid =
              _asInt(m['userId']) ?? _asInt(m['studentUserId']) ?? 0;
          if (memberUid == uid) {
            isMember = true;
            final role = textOf(m, 'role', '').toUpperCase();
            if (role == 'LEADER' || m['isLeader'] == true) {
              isLeader = true;
            }
          }
        }
      }
    }

    // Parse active supervisor assignments (PRIMARY vs DISCIPLINE_MENTOR).
    var isPrimary = false;
    var isMentor = false;
    String? primaryName;
    String? mentorName;
    final supRaw = results[1];
    final supList = supRaw is Map && supRaw['items'] is List
        ? recordsOf(supRaw['items'])
        : (supRaw is List ? recordsOf(supRaw) : const <Json>[]);
    for (final a in supList) {
      final endedAt = a['endedAt'];
      final st = textOf(a, 'status', '').toUpperCase();
      if (endedAt != null || st == 'ENDED' || st == 'REVOKED') continue;
      final aUid = _asInt(a['supervisorUserId']) ?? 0;
      final aType = textOf(a, 'assignmentType', '').toUpperCase();
      final isPrimRow =
          aType == 'PRIMARY' || (aType.isEmpty && a['isPrimary'] == true);
      final name = textOf(a, 'supervisorName', '');
      if (isPrimRow) {
        if (name.isNotEmpty) primaryName = name;
        if (aUid == uid) isPrimary = true;
      } else {
        if (name.isNotEmpty) mentorName = name;
        if (aUid == uid) isMentor = true;
      }
    }

    // Fallback: if project payload directly carries explicit role fields (e.g. fixtures/tests).
    if (!isPrimary && !isMentor && proj != null) {
      final hint = textOf(
        proj,
        'assignmentType',
        textOf(proj, 'supervisorRole', textOf(proj, 'myRole', '')),
      ).toUpperCase();
      if (hint == 'PRIMARY' || hint == 'PRIMARY_SUPERVISOR') {
        isPrimary = true;
      } else if (hint == 'DISCIPLINE_MENTOR' || hint == 'MENTOR') {
        isMentor = true;
      }
    }

    // Parse active stage reviewer assignments (COI-disjoint by D17).
    final reviewerGates = <String>[];
    final revRaw = results[2];
    final revList = revRaw is Map && revRaw['items'] is List
        ? recordsOf(revRaw['items'])
        : (revRaw is List ? recordsOf(revRaw) : const <Json>[]);
    for (final r in revList) {
      final rawPid = r['projectId'];
      final rProjId = rawPid is num
          ? rawPid.toInt()
          : int.tryParse('${rawPid ?? ''}') ?? 0;
      final st = textOf(r, 'status', '').toUpperCase();
      if (rProjId == projectId &&
          st != 'REVOKED' &&
          st != 'CANCELLED' &&
          st != 'INACTIVE') {
        final code = textOf(r, 'gateCode', textOf(r, 'stageCode', ''));
        if (code.isNotEmpty && !reviewerGates.contains(code)) {
          reviewerGates.add(code);
        }
      }
    }
    final isReviewer = reviewerGates.isNotEmpty && !isPrimary && !isMentor;

    // Parse Lead vs Participating Department Staff scope (V5-POL-03).
    var isLeadStaff = false;
    var isPartStaff = false;
    if (user.isDepartmentStaff) {
      if (user.departmentId == null) {
        await auth.hydrateProfileIfNeeded();
      }
      final scopeObj = proj?['academicScope'] is Map
          ? objectOf(proj!['academicScope'])
          : null;
      final leadDeptId =
          _asInt(scopeObj?['leadDepartmentId']) ??
          _asInt(proj?['leadDepartmentId']);
      final userDeptId = auth.user?.departmentId ?? user.departmentId;
      if (leadDeptId != null && userDeptId != null) {
        if (leadDeptId == userDeptId) {
          isLeadStaff = true;
        } else {
          isPartStaff = true;
        }
      } else if (leadDeptId != null) {
        // Fail closed when the project declares a Lead Department but the JWT/me
        // profile omits departmentId — prevents Participating Staff from seeing
        // Lead-only write buttons that would 403.
        isPartStaff = true;
      } else {
        // Minimal payload with no leadDepartmentId metadata: treat conservatively
        // as Participating oversight rather than blindly granting Lead write rights.
        isPartStaff = true;
      }
    }

    final hasValidSupList =
        supRaw is List || (supRaw is Map && supRaw['items'] is List);
    final hasValidRevList =
        revRaw is List || (revRaw is Map && revRaw['items'] is List);

    return ProjectRoleContext(
      projectId: projectId,
      isTeamLeader: isLeader,
      isTeamMember: isMember,
      isPrimarySupervisor: isPrimary,
      isDisciplineMentor: isMentor,
      isStageReviewer: isReviewer,
      isLeadDepartmentStaff: isLeadStaff,
      isParticipatingDepartmentStaff: isPartStaff,
      isAdmin: user.isAdmin,
      primarySupervisorName: primaryName,
      disciplineMentorName: mentorName,
      teamMembers: List<Json>.unmodifiable(members),
      reviewerGateCodes: List<String>.unmodifiable(reviewerGates),
      resolved: true,
      lecturerAuthorityResolved:
          hasValidSupList || hasValidRevList || isPrimary || isMentor,
    );
  }
}

/// Unified Lecturer project entry combining `PRIMARY` (dashboards/supervisor),
/// `DISCIPLINE_MENTOR` (supervisors/assignments), and `STAGE_REVIEWER`
/// (reviewers/me/gate-assignments) while upholding V5.2 COI invariant D17.
class LecturerProjectRoster {
  const LecturerProjectRoster({
    required this.projects,
    required this.reviewerAssignments,
    required this.dashboard,
    required this.primaryCount,
    required this.mentorCount,
    required this.reviewerCount,
    this.projectStates = const [],
  });

  /// Normalized project maps guaranteed to contain `id`, `code`, `title`,
  /// `status`, and authoritative `myHat` (`PRIMARY` | `DISCIPLINE_MENTOR` | `STAGE_REVIEWER`).
  final List<Json> projects;
  final List<Json> reviewerAssignments;
  final Json dashboard;
  final int primaryCount;
  final int mentorCount;
  final int reviewerCount;
  final List<Json> projectStates;

  List<Json> get supervisionProjects => projects
      .where(
        (p) => p['myHat'] == 'PRIMARY' || p['myHat'] == 'DISCIPLINE_MENTOR',
      )
      .toList();

  /// Loads and merges all 3 lecturer hats cleanly from real BE APIs.
  static Future<LecturerProjectRoster> load(
    AuthController auth, {
    int page = 1,
    int pageSize = 50,
    int? semesterId,
    String? status,
    String? search,
  }) async {
    // BE /api/v1/dashboards/supervisor validates 1 <= pageSize <= 50;
    // clamping prevents HTTP 400 VALIDATION_FAILED from wiping analysis/progress.
    final safeDashPageSize = pageSize.clamp(1, 50);
    final dashQuery = Uri(
      queryParameters: {
        'page': '$page',
        'pageSize': '$safeDashPageSize',
        if (semesterId != null && semesterId > 0) 'semesterId': '$semesterId',
        if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    ).query;
    final results = await Future.wait<Object?>([
      auth
          .request('/api/v1/dashboards/supervisor?$dashQuery')
          .catchError((_) => const <String, dynamic>{}),
      auth
          .request(
            '/api/v1/supervisors/assignments?status=ACTIVE&page=1&pageSize=$pageSize',
          )
          .catchError((_) => null),
      auth
          .request(
            '/api/v1/reviewers/me/gate-assignments?page=1&pageSize=$pageSize',
          )
          .catchError((_) => null),
    ]);

    final dashboard = results[0] is Map
        ? objectOf(results[0])
        : const <String, dynamic>{};
    final dashProjectsRaw = dashboard['projects'];
    final dashProjects =
        dashProjectsRaw is Map && dashProjectsRaw['items'] is List
        ? recordsOf(dashProjectsRaw['items'])
        : (dashProjectsRaw is List
              ? recordsOf(dashProjectsRaw)
              : const <Json>[]);

    final supAssignRaw = results[1];
    final supAssigns = supAssignRaw is Map && supAssignRaw['items'] is List
        ? recordsOf(supAssignRaw['items'])
        : (supAssignRaw is List ? recordsOf(supAssignRaw) : const <Json>[]);

    final revAssignRaw = results[2];
    final revAssigns =
        (revAssignRaw is Map && revAssignRaw['items'] is List
                ? recordsOf(revAssignRaw['items'])
                : (revAssignRaw is List
                      ? recordsOf(revAssignRaw)
                      : const <Json>[]))
            .where((r) {
              final st = textOf(r, 'status', '').toUpperCase();
              return st != 'REVOKED' && st != 'CANCELLED' && st != 'INACTIVE';
            })
            .toList();

    final byProjectId = <int, Json>{};

    // 1. Seed PRIMARY projects with rich dashboard health/progress metrics.
    for (final p in dashProjects) {
      final pid = _asInt(p['id']) ?? _asInt(p['projectId']) ?? 0;
      if (pid <= 0) continue;
      final explicitHat = LecturerHat.fromRaw(
        textOf(
          p,
          'assignmentType',
          textOf(p, 'supervisorRole', textOf(p, 'myRole', '')),
        ),
      );
      byProjectId[pid] = {
        ...p,
        'id': pid,
        'myHat': (explicitHat ?? LecturerHat.primary).code,
      };
    }

    // 2. Overlay authoritative active supervisor assignments (adds DISCIPLINE_MENTOR MKT projects!).
    final missingMentorProjectIds = <int>[];
    for (final a in supAssigns) {
      final endedAt = a['endedAt'];
      final st = textOf(a, 'status', '').toUpperCase();
      if (endedAt != null || st == 'ENDED' || st == 'REVOKED') continue;
      final pid = _asInt(a['projectId']) ?? 0;
      if (pid <= 0) continue;
      final aType = textOf(a, 'assignmentType', '').toUpperCase();
      final hat = (aType == 'DISCIPLINE_MENTOR' || a['isPrimary'] == false)
          ? LecturerHat.disciplineMentor
          : LecturerHat.primary;
      if (byProjectId.containsKey(pid)) {
        byProjectId[pid] = {
          ...byProjectId[pid]!,
          'myHat': hat.code,
          'assignmentType': hat.code,
          if (a['majorId'] != null) 'assignedMajorId': a['majorId'],
        };
      } else {
        missingMentorProjectIds.add(pid);
        byProjectId[pid] = {
          'id': pid,
          'code': textOf(a, 'projectCode', ''),
          'title': textOf(a, 'projectTitle', 'Đồ án tốt nghiệp'),
          'status': 'ACTIVE',
          'myHat': hat.code,
          'assignmentType': hat.code,
          if (a['majorId'] != null) 'assignedMajorId': a['majorId'],
        };
      }
    }

    // Hydrate metadata for ALL Mentor MKT projects not present in `/dashboards/supervisor`
    // in polite parallel batches of 10 (no artificial 12-item truncation).
    if (missingMentorProjectIds.isNotEmpty) {
      const batchSize = 10;
      for (
        var offset = 0;
        offset < missingMentorProjectIds.length;
        offset += batchSize
      ) {
        final batch = missingMentorProjectIds.sublist(
          offset,
          (offset + batchSize).clamp(0, missingMentorProjectIds.length),
        );
        final hydrated = await Future.wait<Object?>(
          batch.map(
            (pid) =>
                auth.request('/api/v1/projects/$pid').catchError((_) => null),
          ),
        );
        for (var i = 0; i < batch.length; i++) {
          final raw = hydrated[i];
          if (raw is Map) {
            final detail = objectOf(raw);
            final pid = batch[i];
            final existing = byProjectId[pid] ?? const <String, dynamic>{};
            byProjectId[pid] = {
              ...detail,
              ...existing,
              'id': pid,
              'code': textOf(detail, 'code', textOf(existing, 'code', '')),
              'title': textOf(
                detail,
                'title',
                textOf(existing, 'title', 'Đồ án tốt nghiệp'),
              ),
              'status': textOf(detail, 'status', 'ACTIVE'),
              if (detail['teamName'] != null) 'teamName': detail['teamName'],
            };
          }
        }
      }
    }

    // 3. Add STAGE_REVIEWER assigned projects ONLY if not already supervised (D17 COI).
    for (final r in revAssigns) {
      final pid = _asInt(r['projectId']) ?? 0;
      if (pid <= 0 || byProjectId.containsKey(pid)) continue;
      final gateCode = textOf(r, 'gateCode', textOf(r, 'stageCode', ''));
      byProjectId[pid] = {
        'id': pid,
        'code': textOf(r, 'projectCode', ''),
        'title': textOf(
          r,
          'projectName',
          textOf(r, 'projectTitle', 'Đồ án phản biện'),
        ),
        'status': textOf(r, 'gateStatus', textOf(r, 'status', 'IN_REVIEW')),
        'myHat': LecturerHat.stageReviewer.code,
        'assignmentType': LecturerHat.stageReviewer.code,
        if (gateCode.isNotEmpty) 'gateCode': gateCode,
        if (r['dueAt'] != null) 'dueAt': r['dueAt'],
      };
    }

    final merged = byProjectId.values.toList();
    final primaryCount = merged.where((p) => p['myHat'] == 'PRIMARY').length;
    final mentorCount = merged
        .where((p) => p['myHat'] == 'DISCIPLINE_MENTOR')
        .length;
    final reviewerCount = revAssigns.isNotEmpty
        ? revAssigns
              .map((r) => _asInt(r['projectId']) ?? 0)
              .where((id) => id > 0)
              .toSet()
              .length
        : merged.where((p) => p['myHat'] == 'STAGE_REVIEWER').length;

    final projectStates = dashboard['projectStates'] is List
        ? recordsOf(dashboard['projectStates'])
        : const <Json>[];

    return LecturerProjectRoster(
      projects: List<Json>.unmodifiable(merged),
      reviewerAssignments: List<Json>.unmodifiable(revAssigns),
      dashboard: dashboard,
      primaryCount: primaryCount,
      mentorCount: mentorCount,
      reviewerCount: reviewerCount,
      projectStates: List<Json>.unmodifiable(projectStates),
    );
  }
}
