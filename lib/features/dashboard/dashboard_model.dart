class OwnContributionSummary {
  const OwnContributionSummary({
    required this.assignedTasks,
    required this.completedTasks,
    this.submittedReports = 0,
    this.attendedMeetings = 0,
    this.evidenceCount = 0,
    this.onTimeRate,
    this.reworkRate,
    this.teamSharePercent,
  });

  final int assignedTasks;
  final int completedTasks;
  final int submittedReports;
  final int attendedMeetings;
  final int evidenceCount;
  final double? onTimeRate;
  final double? reworkRate;
  final double? teamSharePercent;

  static OwnContributionSummary? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final assigned = (raw['assignedTasks'] as num?)?.toInt();
    final completed = (raw['completedTasks'] as num?)?.toInt();
    if (assigned == null && completed == null) return null;
    return OwnContributionSummary(
      assignedTasks: assigned ?? 0,
      completedTasks: completed ?? 0,
      submittedReports: (raw['submittedReports'] as num?)?.toInt() ?? 0,
      attendedMeetings: (raw['attendedMeetings'] as num?)?.toInt() ?? 0,
      evidenceCount: (raw['evidenceCount'] as num?)?.toInt() ?? 0,
      onTimeRate: (raw['onTimeRate'] as num?)?.toDouble(),
      reworkRate: (raw['reworkRate'] as num?)?.toDouble(),
      teamSharePercent: (raw['teamSharePercent'] as num?)?.toDouble(),
    );
  }
}

class DashboardSemesterOption {
  const DashboardSemesterOption({
    required this.id,
    required this.name,
    this.code,
    this.isCurrent = false,
  });

  final int id;
  final String name;
  final String? code;
  final bool isCurrent;
}

class DashboardRegistrationWindow {
  const DashboardRegistrationWindow({
    this.status,
    this.startAt,
    this.endAt,
    this.name,
  });

  final String? status;
  final String? startAt;
  final String? endAt;
  final String? name;
}

class StudentDashboard {
  const StudentDashboard({
    required this.asOfUtc,
    required this.semesterName,
    required this.teamName,
    required this.project,
    required this.unreadNotifications,
    required this.assignedOpenTasks,
    required this.assignedOverdueTasks,
    required this.deadlines,
    this.selectedSemesterId,
    this.currentSemesters = const [],
    this.registrationWindow,
    this.workflowActions = const [],
    this.teamId,
    this.teamCode,
    this.isTeamLeader,
    this.assignedDoneTasks,
    this.assignedTotalTasks,
    this.ownContribution,
    this.contributionDataStatus,
    this.academicIssues = const [],
  });

  final DateTime asOfUtc;
  final String? semesterName;
  final int? selectedSemesterId;
  final List<DashboardSemesterOption> currentSemesters;
  final DashboardRegistrationWindow? registrationWindow;
  final List<Map<String, dynamic>> workflowActions;
  final String? teamName;
  final DashboardProject? project;
  final int unreadNotifications;
  final int assignedOpenTasks;
  final int assignedOverdueTasks;
  final List<DashboardDeadline> deadlines;
  final int? teamId;
  final String? teamCode;
  final bool? isTeamLeader;
  final int? assignedDoneTasks;
  final int? assignedTotalTasks;
  final OwnContributionSummary? ownContribution;
  final String? contributionDataStatus;
  final List<String> academicIssues;

  bool get isAcademicProfileUnverified =>
      academicIssues.contains('ACADEMIC_PROFILE_NOT_VERIFIED') ||
      academicIssues.contains('STUDENT_PROFILE_INELIGIBLE');

  factory StudentDashboard.fromJson(Map<String, dynamic> json) {
    final context = _object(json['context']);
    final semester = context['selectedSemester'];
    final team = context['currentTeam'];
    final academic = context['academic'] is Map<String, dynamic>
        ? context['academic'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final academicIssues = academic['issues'] is List
        ? (academic['issues'] as List)
              .whereType<String>()
              .map((e) => e.trim().toUpperCase())
              .where((e) => e.isNotEmpty)
              .toList()
        : const <String>[];
    final timestamp = parseUtcTimestamp(_string(json['asOfUtc']));
    if (timestamp == null) {
      throw const FormatException('Invalid dashboard time.');
    }

    final deadlines = <DashboardDeadline>[
      ..._array(json['taskDeadlines']).map(
        (value) =>
            DashboardDeadline.fromJson(_object(value), isMilestone: false),
      ),
      ..._array(json['milestoneDeadlines']).map(
        (value) =>
            DashboardDeadline.fromJson(_object(value), isMilestone: true),
      ),
    ];
    // The API owns overdue status; the phone's clock must not change it.
    deadlines.sort((left, right) {
      if (left.isOverdue != right.isOverdue) return left.isOverdue ? -1 : 1;
      final order = left.sortTime.compareTo(right.sortTime);
      return order == 0 ? left.key.compareTo(right.key) : order;
    });

    final teamMap = team == null ? const <String, dynamic>{} : _object(team);
    final rawRole =
        teamMap['myRole'] ?? teamMap['memberRole'] ?? teamMap['role'];
    final bool? isTeamLeader = teamMap['isLeader'] is bool
        ? teamMap['isLeader'] as bool
        : rawRole is String && rawRole.trim().isNotEmpty
        ? switch (rawRole.trim().toUpperCase()) {
            'LEADER' || 'TEAM_LEADER' => true,
            'MEMBER' || 'TEAM_MEMBER' => false,
            _ => null,
          }
        : null;
    final ownContribution = OwnContributionSummary.fromJson(
      json['ownContribution'],
    );
    final rawAssignedDone =
        json['assignedDoneTasks'] ??
        json['assignedCompletedTasks'] ??
        ownContribution?.completedTasks;
    final rawAssignedTotal =
        json['assignedTotalTasks'] ?? ownContribution?.assignedTasks;
    final rawContributionStatus = json['contributionDataStatus'];

    final parsedSemesters = <DashboardSemesterOption>[];
    final rawSemesters = context['currentSemesters'];
    if (rawSemesters is List) {
      for (final item in rawSemesters) {
        if (item is Map<String, dynamic>) {
          final id = (item['id'] as num?)?.toInt();
          final name = item['name'] is String
              ? (item['name'] as String).trim()
              : '';
          if (id != null && id > 0 && name.isNotEmpty) {
            parsedSemesters.add(
              DashboardSemesterOption(
                id: id,
                name: name,
                code: item['code'] as String?,
                isCurrent: item['isCurrent'] == true,
              ),
            );
          }
        }
      }
    }
    DashboardRegistrationWindow? regWindow;
    final rawPeriods = context['periods'];
    Map<String, dynamic>? reg;
    if (rawPeriods is List) {
      for (final item in rawPeriods) {
        if (item is Map<String, dynamic>) {
          final pType = (item['periodType'] as String?)?.trim().toUpperCase();
          if (pType == 'REGISTRATION') {
            reg = item;
            break;
          }
        }
      }
    } else if (rawPeriods is Map<String, dynamic>) {
      reg = rawPeriods['registration'] is Map<String, dynamic>
          ? rawPeriods['registration'] as Map<String, dynamic>
          : rawPeriods;
    }
    if (reg != null) {
      final st = reg['status'] as String?;
      final start =
          (reg['startAtUtc'] ?? reg['startAt'] ?? reg['startDate']) as String?;
      final end =
          (reg['endAtUtc'] ?? reg['endAt'] ?? reg['endDate']) as String?;
      final name = reg['name'] as String?;
      if (st != null || start != null || end != null) {
        regWindow = DashboardRegistrationWindow(
          status: st,
          startAt: start,
          endAt: end,
          name: name,
        );
      }
    }
    final workflowActions = json['actions'] is List
        ? (json['actions'] as List).whereType<Map<String, dynamic>>().toList()
        : const <Map<String, dynamic>>[];

    return StudentDashboard(
      asOfUtc: timestamp,
      semesterName: semester == null
          ? null
          : _string(_object(semester)['name']),
      selectedSemesterId: semester == null
          ? null
          : (_object(semester)['id'] as num?)?.toInt(),
      currentSemesters: List.unmodifiable(parsedSemesters),
      registrationWindow: regWindow,
      workflowActions: List.unmodifiable(workflowActions),
      teamName: team == null ? null : _string(teamMap['name']),
      teamId: team == null ? null : teamMap['id'] as int?,
      teamCode: team == null
          ? null
          : (teamMap['code'] is String &&
                    (teamMap['code'] as String).trim().isNotEmpty
                ? (teamMap['code'] as String).trim()
                : null),
      isTeamLeader: isTeamLeader,
      assignedDoneTasks: rawAssignedDone is num
          ? rawAssignedDone.toInt()
          : null,
      assignedTotalTasks: rawAssignedTotal is num
          ? rawAssignedTotal.toInt()
          : null,
      ownContribution: ownContribution,
      contributionDataStatus:
          rawContributionStatus is String &&
              rawContributionStatus.trim().isNotEmpty
          ? rawContributionStatus.trim().toUpperCase()
          : null,
      project: json['project'] == null
          ? null
          : DashboardProject.fromJson(_object(json['project'])),
      unreadNotifications: _count(json['unreadNotifications']),
      assignedOpenTasks: _count(json['assignedOpenTasks']),
      assignedOverdueTasks: _count(json['assignedOverdueTasks']),
      deadlines: List.unmodifiable(deadlines),
      academicIssues: List.unmodifiable(academicIssues),
    );
  }
}

class DashboardProject {
  const DashboardProject({
    required this.id,
    required this.code,
    required this.title,
    required this.status,
    required this.supervisorName,
    required this.progressPercentage,
    this.doneTasks,
    this.totalTasks,
    this.blockedTasks,
    this.overdueTasks,
    this.unassignedTasks,
    this.completedMilestones,
    this.totalMilestones,
    this.riskLevel,
    this.riskSummary,
    this.edunextSubmitted = false,
    this.boxVotingOpen = false,
    this.lockWorkflowStatus,
    this.majors = const [],
  });

  final int id;
  final String code;
  final String title;
  final String status;
  final String? supervisorName;
  final double? progressPercentage;
  final int? doneTasks;
  final int? totalTasks;
  final int? blockedTasks;
  final int? overdueTasks;
  final int? unassignedTasks;
  final int? completedMilestones;
  final int? totalMilestones;
  final String? riskLevel;
  final String? riskSummary;
  final bool edunextSubmitted;
  final bool boxVotingOpen;
  final String? lockWorkflowStatus;
  final List<(String label, String? code, String? hex)> majors;

  bool get isHighRisk {
    final level = riskLevel?.trim().toUpperCase();
    return level == 'HIGH' || level == 'CRITICAL';
  }

  factory DashboardProject.fromJson(Map<String, dynamic> json) {
    final supervisor = json['supervisor'];
    final analysisValue = json['analysis'];
    double? progress;
    int? doneTasks;
    int? totalTasks;
    int? blockedTasks;
    int? overdueTasks;
    int? unassignedTasks;
    int? completedMilestones;
    int? totalMilestones;
    String? riskLevel;
    String? riskSummary;
    if (analysisValue is Map<String, dynamic>) {
      final rawRisk = analysisValue['riskLevel'];
      if (rawRisk is String && rawRisk.trim().isNotEmpty) {
        riskLevel = rawRisk.trim().toUpperCase();
      }
      final rawSummary =
          analysisValue['riskSummary'] ?? analysisValue['summary'];
      if (rawSummary is String && rawSummary.trim().isNotEmpty) {
        riskSummary = rawSummary.trim();
      }
      final dataStatus = (analysisValue['dataStatus'] as String?)
          ?.trim()
          .toUpperCase();
      if (analysisValue['progressSummary'] is Map<String, dynamic>) {
        final summary =
            analysisValue['progressSummary'] as Map<String, dynamic>;
        final rawDone = summary['doneTasks'] ?? summary['completedTasks'];
        final rawTotal = summary['totalTasks'];
        final hasRealTasks = rawTotal is num && rawTotal.toInt() > 0;
        if (dataStatus == 'SUFFICIENT' ||
            dataStatus == 'PARTIAL' ||
            hasRealTasks) {
          final value = summary['progressPercentage'];
          if (value is num && value.isFinite) {
            progress = value.clamp(0, 100).toDouble();
          }
          if (rawDone is num && hasRealTasks) {
            doneTasks = rawDone.toInt();
            totalTasks = rawTotal.toInt();
          }
          blockedTasks = (summary['blockedTasks'] as num?)?.toInt();
          overdueTasks = (summary['overdueTasks'] as num?)?.toInt();
          unassignedTasks = (summary['unassignedTasks'] as num?)?.toInt();
          completedMilestones = (summary['completedMilestones'] as num?)
              ?.toInt();
          totalMilestones = (summary['totalMilestones'] as num?)?.toInt();
        }
      }
      blockedTasks ??= (analysisValue['blockedTasks'] as num?)?.toInt();
      overdueTasks ??= (analysisValue['overdueTasks'] as num?)?.toInt();
      unassignedTasks ??= (analysisValue['unassignedTasks'] as num?)?.toInt();
      completedMilestones ??= (analysisValue['completedMilestones'] as num?)
          ?.toInt();
      totalMilestones ??= (analysisValue['totalMilestones'] as num?)?.toInt();
    }
    final edunextReceipt = json['edunextReceipt'];
    final edunextSubmitted =
        json['edunextSubmittedAt'] != null ||
        (edunextReceipt is Map<String, dynamic> &&
            edunextReceipt['submittedAt'] != null);
    final boxVotingStatus = (json['boxVotingStatus'] as String?)
        ?.trim()
        .toUpperCase();
    final rawLockStatus =
        json['lockWorkflowStatus'] ??
        json['finalLockStatus'] ??
        (json['finalSubmission'] is Map<String, dynamic>
            ? (json['finalSubmission']
                  as Map<String, dynamic>)['lockWorkflowStatus']
            : null);
    final lockWorkflowStatus =
        rawLockStatus is String && rawLockStatus.trim().isNotEmpty
        ? rawLockStatus.trim().toUpperCase()
        : null;
    final parsedMajors = <(String, String?, String?)>[];
    final rawMajors = json['majors'] ?? json['participatingMajors'];
    if (rawMajors is List) {
      for (final item in rawMajors) {
        if (item is String && item.trim().isNotEmpty) {
          parsedMajors.add((item.trim(), item.trim(), null));
        } else if (item is Map<String, dynamic>) {
          final code = (item['code'] ?? item['majorCode'] ?? '')
              .toString()
              .trim();
          final name = (item['name'] ?? item['majorName'] ?? code)
              .toString()
              .trim();
          final hex = item['colorHex'] as String?;
          if (name.isNotEmpty) {
            parsedMajors.add((code.isNotEmpty ? code : name, code, hex));
          }
        }
      }
    }
    return DashboardProject(
      id: _count(json['id']),
      code: _string(json['code']),
      title: _string(json['title']),
      status: _string(json['status']),
      supervisorName: supervisor == null
          ? null
          : _string(_object(supervisor)['name']),
      progressPercentage: progress,
      doneTasks: doneTasks,
      totalTasks: totalTasks,
      blockedTasks: blockedTasks,
      overdueTasks: overdueTasks,
      unassignedTasks: unassignedTasks,
      completedMilestones: completedMilestones,
      totalMilestones: totalMilestones,
      riskLevel: riskLevel,
      riskSummary: riskSummary,
      edunextSubmitted: edunextSubmitted,
      boxVotingOpen: boxVotingStatus == 'OPEN',
      lockWorkflowStatus: lockWorkflowStatus,
      majors: List.unmodifiable(parsedMajors),
    );
  }
}

class DashboardDeadline {
  const DashboardDeadline({
    required this.id,
    required this.isMilestone,
    required this.title,
    required this.status,
    required this.due,
    required this.isOverdue,
  });

  final int id;
  final bool isMilestone;
  final String title;
  final String status;
  final String due;
  final bool isOverdue;

  String get key => '${isMilestone ? 'milestone' : 'task'}-$id';

  factory DashboardDeadline.fromJson(
    Map<String, dynamic> json, {
    required bool isMilestone,
  }) {
    if (json['isOverdue'] is! bool) {
      throw const FormatException('Invalid deadline status.');
    }
    final rawDue = json[isMilestone ? 'dueDate' : 'dueAtUtc'];
    return DashboardDeadline(
      id: _count(json['id']),
      isMilestone: isMilestone,
      title: _string(json['title']),
      status: _string(json['status']),
      due: rawDue is String ? rawDue : '',
      isOverdue: json['isOverdue'] as bool,
    );
  }

  DateTime get sortTime {
    final date = isMilestone
        ? (_isDateOnly(due) ? DateTime.tryParse('${due}T23:59:59+07:00') : null)
        : parseUtcTimestamp(due);
    return date ?? DateTime.utc(9999);
  }

  String get formattedDue {
    if (isMilestone) {
      if (!_isDateOnly(due)) return 'Chưa xác định hạn';
      final parts = due.split('-');
      return '${parts[2]}/${parts[1]}/${parts[0]}';
    }
    final date = parseUtcTimestamp(due);
    return date == null ? 'Chưa xác định hạn' : formatVietnamTime(date);
  }
}

DateTime? parseUtcTimestamp(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(value)) return null;
  // The contract calls these fields *Utc, including legacy timestamps without Z.
  final hasOffset = RegExp(
    r'(Z|[+-]\d{2}:\d{2})$',
    caseSensitive: false,
  ).hasMatch(value);
  return DateTime.tryParse(hasOffset ? value : '${value}Z')?.toUtc();
}

String formatVietnamTime(DateTime timestamp) {
  final date = timestamp.toUtc().add(const Duration(hours: 7));
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)} ${two(date.hour)}:${two(date.minute)}';
}

String dashboardStatusLabel(String status) {
  const labels = <String, String>{
    'DRAFT': 'Bản nháp',
    'SUBMITTED': 'Đã nộp đề cương',
    'UNDERREVIEW': 'Đang thẩm định',
    'REVISIONREQUIRED': 'Cần chỉnh sửa',
    'REJECTED': 'Không được chấp thuận',
    'APPROVED': 'Đã phê duyệt',
    'SUPERVISORPENDING': 'Chờ phân công giảng viên',
    'ACTIVE': 'Đang thực hiện',
    'FINALSUBMISSION': 'Đang bàn giao',
    'COMPLETED': 'Đã hoàn thành',
    'ARCHIVED': 'Đã lưu trữ',
    'TODO': 'Cần thực hiện',
    'INPROGRESS': 'Đang thực hiện',
    'BLOCKED': 'Đang bị chặn',
    'INREVIEW': 'Chờ xem xét',
    'DONE': 'Đã hoàn thành',
    'CANCELLED': 'Đã hủy',
    'OPEN': 'Đang mở',
    'PLANNED': 'Đã lên kế hoạch',
  };
  return labels[status.replaceAll('_', '').toUpperCase()] ?? status;
}

bool _isDateOnly(String value) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (match == null) return false;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final date = DateTime.utc(year, month, day);
  return date.year == year && date.month == month && date.day == day;
}

Map<String, dynamic> _object(Object? value) {
  if (value is Map<String, dynamic>) return value;
  throw const FormatException('Invalid dashboard object.');
}

List<dynamic> _array(Object? value) {
  if (value is List) return value;
  throw const FormatException('Invalid dashboard list.');
}

String _string(Object? value) {
  if (value is String) return value;
  throw const FormatException('Invalid dashboard text.');
}

int _count(Object? value) {
  if (value is int && value >= 0) return value;
  throw const FormatException('Invalid dashboard count.');
}
