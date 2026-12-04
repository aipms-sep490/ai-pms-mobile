import 'package:material_ui/material_ui.dart';

import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../workspace/workspace_models.dart';

String councilRoleLabel(String? role) =>
    switch ((role ?? '').trim().toUpperCase()) {
      'CHAIR' => 'Chủ tọa',
      'CO_CHAIR' => 'Phó chủ tọa',
      'SECRETARY' => 'Thư ký',
      'MEMBER' => 'Ủy viên',
      'REVIEWER' => 'Phản biện',
      'OBSERVER' => 'Dự thính',
      _ => (role ?? '').trim().isNotEmpty ? role!.trim() : 'Thành viên',
    };

String roomTypeLabel(String? roomType) =>
    switch ((roomType ?? '').trim().toLowerCase()) {
      'defense_room' => 'Phòng Bảo vệ ĐATN',
      'classroom' => 'Phòng học',
      'lecture_hall' => 'Giảng đường',
      'computer_lab' => 'Phòng Lab Máy tính',
      'exam_room' => 'Phòng Thi & Thực hành',
      'collaboration' => 'Phòng Thảo luận / Hội thảo',
      'meeting_room' => 'Phòng Họp / Hội đồng',
      'auditorium' => 'Hội trường',
      _ => 'Phòng học thuật',
    };

String attendanceStatusLabel(String? status) =>
    switch ((status ?? '').trim().toUpperCase()) {
      'PRESENT' => 'Có mặt',
      'LATE' => 'Đi muộn',
      'ABSENT' => 'Vắng mặt',
      'EXCUSED' => 'Có phép',
      _ => 'Chưa điểm danh',
    };

StatusTone attendanceStatusTone(String? status) =>
    switch ((status ?? '').trim().toUpperCase()) {
      'PRESENT' => StatusTone.success,
      'LATE' => StatusTone.warning,
      'ABSENT' => StatusTone.danger,
      'EXCUSED' => StatusTone.info,
      _ => StatusTone.neutral,
    };

String equipmentStatusLabel(String? status) =>
    switch ((status ?? '').trim().toUpperCase()) {
      'WORKING' => 'Hoạt động tốt',
      'MAINTENANCE' => 'Đang bảo trì',
      'BROKEN' => 'Hỏng / Cần xử lý',
      _ => status?.trim().isNotEmpty == true ? status!.trim() : 'Không rõ',
    };

StatusTone equipmentStatusTone(String? status) =>
    switch ((status ?? '').trim().toUpperCase()) {
      'WORKING' => StatusTone.success,
      'MAINTENANCE' => StatusTone.warning,
      'BROKEN' => StatusTone.danger,
      _ => StatusTone.neutral,
    };

class CampusRoomImage {
  const CampusRoomImage({
    required this.id,
    required this.url,
    required this.caption,
    required this.cameraAngle,
    required this.verificationStatus,
    required this.is360Equirectangular,
  });

  final int id;
  final String url;
  final String caption;
  final String cameraAngle;
  final String verificationStatus;
  final bool is360Equirectangular;

  factory CampusRoomImage.fromJson(Json json) => CampusRoomImage(
    id: (json['id'] as num?)?.toInt() ?? 0,
    url: textOf(json, 'url', ''),
    caption: textOf(json, 'caption', ''),
    cameraAngle: textOf(json, 'cameraAngle', 'front'),
    verificationStatus: textOf(json, 'verificationStatus', 'demo'),
    is360Equirectangular: json['is360Equirectangular'] == true,
  );
}

String formatCheckInClock(String? raw) {
  if (raw == null || raw.trim().isEmpty) return '';
  final s = raw.trim();
  if (RegExp(r'^\d{2}:\d{2}$').hasMatch(s)) return s;
  if (s.length >= 16 && s.contains('T')) return s.substring(11, 16);
  return s;
}

class CampusRoomStatus {
  const CampusRoomStatus({
    required this.operationalState,
    required this.scheduleState,
    required this.assignmentState,
    required this.hasConflict,
    required this.conflictCount,
    required this.activeScheduleCount,
  });

  final String operationalState;
  final String scheduleState;
  final String assignmentState;
  final bool hasConflict;
  final int conflictCount;
  final int activeScheduleCount;

  String get labelVi {
    if (hasConflict) return 'Xung đột lịch';
    if (operationalState == 'MAINTENANCE' || operationalState == 'INACTIVE') {
      return 'Bảo trì / Ngừng dùng';
    }
    if (assignmentState == 'ASSIGNED_TO_ME') return 'Phòng của tôi';
    if (scheduleState == 'IN_USE_SCHEDULED') return 'Đang diễn ra';
    if (scheduleState == 'UPCOMING') return 'Sắp diễn ra';
    return 'Trống / Khả dụng';
  }

  StatusTone get tone {
    if (hasConflict) return StatusTone.warning;
    if (operationalState == 'MAINTENANCE' || operationalState == 'INACTIVE') {
      return StatusTone.neutral;
    }
    if (assignmentState == 'ASSIGNED_TO_ME') return StatusTone.info;
    if (scheduleState == 'IN_USE_SCHEDULED') return StatusTone.danger;
    if (scheduleState == 'UPCOMING') return StatusTone.primary;
    return StatusTone.success;
  }

  Color get mapFillColor => switch (tone) {
    StatusTone.warning => AppColors.warningBg,
    StatusTone.neutral => AppColors.surfaceMuted,
    StatusTone.info => AppColors.infoBg,
    StatusTone.danger => AppColors.dangerSoft,
    StatusTone.primary => AppColors.primarySoft,
    StatusTone.success => AppColors.successBg,
  };

  Color get mapBorderColor => switch (tone) {
    StatusTone.warning => AppColors.warning,
    StatusTone.neutral => AppColors.borderStrong,
    StatusTone.info => AppColors.info,
    StatusTone.danger => AppColors.danger,
    StatusTone.primary => AppColors.primary,
    StatusTone.success => AppColors.success,
  };

  factory CampusRoomStatus.fromJson(Object? raw) {
    final json = raw is Json ? raw : const <String, dynamic>{};
    return CampusRoomStatus(
      operationalState: textOf(json, 'operationalState', 'ACTIVE'),
      scheduleState: textOf(json, 'scheduleState', 'FREE'),
      assignmentState: textOf(json, 'assignmentState', 'NONE'),
      hasConflict: json['hasConflict'] == true,
      conflictCount: (json['conflictCount'] as num?)?.toInt() ?? 0,
      activeScheduleCount: (json['activeScheduleCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class CampusBuilding {
  const CampusBuilding({
    required this.id,
    required this.code,
    required this.name,
    required this.description,
    required this.designFloorCount,
    required this.totalRooms,
    required this.myAssignedRoomCount,
    required this.conflictRoomCount,
  });

  final String id;
  final String code;
  final String name;
  final String description;
  final int designFloorCount;
  final int totalRooms;
  final int myAssignedRoomCount;
  final int conflictRoomCount;

  factory CampusBuilding.fromJson(Json json) => CampusBuilding(
    id: textOf(json, 'id', ''),
    code: textOf(json, 'code', ''),
    name: textOf(json, 'name', ''),
    description: textOf(json, 'description', ''),
    designFloorCount: (json['designFloorCount'] as num?)?.toInt() ?? 1,
    totalRooms: (json['totalRooms'] as num?)?.toInt() ?? 0,
    myAssignedRoomCount: (json['myAssignedRoomCount'] as num?)?.toInt() ?? 0,
    conflictRoomCount: (json['conflictRoomCount'] as num?)?.toInt() ?? 0,
  );
}

class CampusFloor {
  const CampusFloor({
    required this.id,
    required this.buildingId,
    required this.buildingCode,
    required this.floorNumber,
    required this.name,
    required this.slabW,
    required this.slabD,
    required this.hasAtrium,
    required this.roomCount,
    required this.myAssignedCount,
  });

  final String id;
  final String buildingId;
  final String buildingCode;
  final int floorNumber;
  final String name;
  final double slabW;
  final double slabD;
  final bool hasAtrium;
  final int roomCount;
  final int myAssignedCount;

  factory CampusFloor.fromJson(Json json) => CampusFloor(
    id: textOf(json, 'id', ''),
    buildingId: textOf(json, 'buildingId', ''),
    buildingCode: textOf(json, 'buildingCode', ''),
    floorNumber: (json['floorNumber'] as num?)?.toInt() ?? 1,
    name: textOf(json, 'name', ''),
    slabW: (json['slabW'] as num?)?.toDouble() ?? 30.0,
    slabD: (json['slabD'] as num?)?.toDouble() ?? 28.0,
    hasAtrium: json['hasAtrium'] == true,
    roomCount: (json['roomCount'] as num?)?.toInt() ?? 0,
    myAssignedCount: (json['myAssignedCount'] as num?)?.toInt() ?? 0,
  );
}

class CampusRoomSummary {
  const CampusRoomSummary({
    required this.id,
    required this.code,
    required this.name,
    required this.floorId,
    required this.buildingId,
    required this.buildingCode,
    required this.floorNumber,
    required this.roomType,
    required this.capacity,
    required this.posX,
    required this.posZ,
    required this.width,
    required this.depth,
    required this.status,
  });

  final String id;
  final String code;
  final String name;
  final String floorId;
  final String buildingId;
  final String buildingCode;
  final int floorNumber;
  final String roomType;
  final int capacity;
  final double posX;
  final double posZ;
  final double width;
  final double depth;
  final CampusRoomStatus status;

  factory CampusRoomSummary.fromJson(Json json) {
    final pos = json['position'] is List ? json['position'] as List : const [];
    final dim = json['dimensions'] is List
        ? json['dimensions'] as List
        : const [];
    return CampusRoomSummary(
      id: textOf(json, 'id', ''),
      code: textOf(json, 'code', ''),
      name: textOf(json, 'name', ''),
      floorId: textOf(json, 'floorId', ''),
      buildingId: textOf(json, 'buildingId', ''),
      buildingCode: textOf(json, 'buildingCode', ''),
      floorNumber: (json['floorNumber'] as num?)?.toInt() ?? 1,
      roomType: textOf(json, 'roomType', 'classroom'),
      capacity: (json['capacity'] as num?)?.toInt() ?? 20,
      posX: pos.isNotEmpty ? (pos[0] as num?)?.toDouble() ?? 0 : 0,
      posZ: pos.length > 2 ? (pos[2] as num?)?.toDouble() ?? 0 : 0,
      width: dim.isNotEmpty ? (dim[0] as num?)?.toDouble() ?? 5.4 : 5.4,
      depth: dim.length > 2 ? (dim[2] as num?)?.toDouble() ?? 5.8 : 5.8,
      status: CampusRoomStatus.fromJson(json['status']),
    );
  }
}

class CampusMyAssignmentItem {
  const CampusMyAssignmentItem({
    required this.sessionKey,
    required this.sessionKind,
    required this.sessionId,
    required this.roomId,
    required this.roomCode,
    required this.roomName,
    required this.buildingId,
    required this.buildingCode,
    required this.buildingName,
    required this.floorId,
    required this.floorNumber,
    required this.projectCode,
    required this.projectTitle,
    required this.gateLabel,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.committeeName,
    this.supervisorName,
  });

  final String sessionKey;
  final String sessionKind;
  final int sessionId;
  final String roomId;
  final String roomCode;
  final String roomName;
  final String buildingId;
  final String buildingCode;
  final String buildingName;
  final String floorId;
  final int floorNumber;
  final String projectCode;
  final String projectTitle;
  final String gateLabel;
  final String date;
  final String startTime;
  final String endTime;
  final String? committeeName;
  final String? supervisorName;

  factory CampusMyAssignmentItem.fromJson(Json json) => CampusMyAssignmentItem(
    sessionKey: textOf(json, 'sessionKey', ''),
    sessionKind: textOf(json, 'sessionKind', 'DEFENSE'),
    sessionId: (json['sessionId'] as num?)?.toInt() ?? 0,
    roomId: textOf(json, 'roomId', ''),
    roomCode: textOf(json, 'roomCode', ''),
    roomName: textOf(json, 'roomName', ''),
    buildingId: textOf(json, 'buildingId', ''),
    buildingCode: textOf(json, 'buildingCode', ''),
    buildingName: textOf(json, 'buildingName', ''),
    floorId: textOf(json, 'floorId', ''),
    floorNumber: (json['floorNumber'] as num?)?.toInt() ?? 1,
    projectCode: textOf(json, 'projectCode', ''),
    projectTitle: textOf(json, 'projectTitle', ''),
    gateLabel: textOf(json, 'gateLabel', ''),
    date: textOf(json, 'date', ''),
    startTime: textOf(json, 'startTime', ''),
    endTime: textOf(json, 'endTime', ''),
    committeeName: json['committeeName'] as String?,
    supervisorName: json['supervisorName'] as String?,
  );
}

class CampusMyAssignments {
  const CampusMyAssignments({
    required this.userState,
    required this.roomSchedulingEnabled,
    this.teamCode,
    this.teamName,
    this.projectCode,
    this.projectTitle,
    this.supervisorName,
    required this.assignments,
    this.primaryAssignment,
  });

  final String userState;
  final bool roomSchedulingEnabled;
  final String? teamCode;
  final String? teamName;
  final String? projectCode;
  final String? projectTitle;
  final String? supervisorName;
  final List<CampusMyAssignmentItem> assignments;
  final CampusMyAssignmentItem? primaryAssignment;

  factory CampusMyAssignments.fromJson(Json json) {
    final rawItems = json['assignments'] is List
        ? recordsOf(json['assignments'])
        : const <Json>[];
    final items = rawItems.map(CampusMyAssignmentItem.fromJson).toList();
    final primaryRaw = json['primaryAssignment'];
    return CampusMyAssignments(
      userState: textOf(json, 'userState', 'NO_ASSIGNMENTS'),
      roomSchedulingEnabled: json['roomSchedulingEnabled'] == true,
      teamCode: json['teamCode'] as String?,
      teamName: json['teamName'] as String?,
      projectCode: json['projectCode'] as String?,
      projectTitle: json['projectTitle'] as String?,
      supervisorName: json['supervisorName'] as String?,
      assignments: items,
      primaryAssignment: primaryRaw is Json
          ? CampusMyAssignmentItem.fromJson(primaryRaw)
          : (items.isNotEmpty ? items.first : null),
    );
  }
}

class CampusSessionCard {
  const CampusSessionCard({
    required this.sessionKey,
    required this.sessionKind,
    required this.sessionId,
    required this.projectId,
    required this.projectCode,
    required this.projectTitle,
    required this.gateLabel,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.teamCode,
    this.teamName,
    this.committeeName,
    this.supervisorName,
    required this.groupMembers,
    required this.evaluators,
  });

  final String sessionKey;
  final String sessionKind;
  final int sessionId;
  final int projectId;
  final String projectCode;
  final String projectTitle;
  final String gateLabel;
  final String date;
  final String startTime;
  final String endTime;
  final String? teamCode;
  final String? teamName;
  final String? committeeName;
  final String? supervisorName;
  final List<Json> groupMembers;
  final List<Json> evaluators;

  factory CampusSessionCard.fromJson(Json json) => CampusSessionCard(
    sessionKey: textOf(json, 'sessionKey', ''),
    sessionKind: textOf(json, 'sessionKind', 'DEFENSE'),
    sessionId: (json['sessionId'] as num?)?.toInt() ?? 0,
    projectId: (json['projectId'] as num?)?.toInt() ?? 0,
    projectCode: textOf(json, 'projectCode', ''),
    projectTitle: textOf(json, 'projectTitle', ''),
    gateLabel: textOf(json, 'gateLabel', ''),
    date: textOf(json, 'date', ''),
    startTime: textOf(json, 'startTime', ''),
    endTime: textOf(json, 'endTime', ''),
    teamCode: json['teamCode'] as String?,
    teamName: json['teamName'] as String?,
    committeeName: json['committeeName'] as String?,
    supervisorName: json['supervisorName'] as String?,
    groupMembers: json['groupMembers'] is List
        ? recordsOf(json['groupMembers'])
        : const [],
    evaluators: json['evaluators'] is List
        ? recordsOf(json['evaluators'])
        : const [],
  );
}

class CampusRoomDetail {
  const CampusRoomDetail({
    required this.summary,
    required this.buildingName,
    required this.floorName,
    required this.sessions,
    required this.equipment,
    required this.equipmentReady,
    required this.equipmentIssues,
    required this.images,
    required this.canReportEquipment,
    required this.canManageEquipment,
    required this.canEditSpatial,
  });

  final CampusRoomSummary summary;
  final String buildingName;
  final String floorName;
  final List<CampusSessionCard> sessions;
  final List<Json> equipment;
  final bool equipmentReady;
  final List<String> equipmentIssues;
  final List<CampusRoomImage> images;
  final bool canReportEquipment;
  final bool canManageEquipment;
  final bool canEditSpatial;

  factory CampusRoomDetail.fromJson(Json json) {
    final readiness = json['equipmentReadiness'] is Json
        ? json['equipmentReadiness'] as Json
        : const <String, dynamic>{};
    final issues = readiness['issues'] is List
        ? (readiness['issues'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    return CampusRoomDetail(
      summary: CampusRoomSummary.fromJson(objectOf(json['summary'])),
      buildingName: textOf(json, 'buildingName', ''),
      floorName: textOf(json, 'floorName', ''),
      sessions: json['sessions'] is List
          ? recordsOf(json['sessions']).map(CampusSessionCard.fromJson).toList()
          : const [],
      equipment: json['equipment'] is List
          ? recordsOf(json['equipment'])
          : const [],
      equipmentReady: readiness['ready'] != false,
      equipmentIssues: issues,
      images: json['images'] is List
          ? recordsOf(json['images']).map(CampusRoomImage.fromJson).toList()
          : const [],
      canReportEquipment: json['canReportEquipment'] == true,
      canManageEquipment: json['canManageEquipment'] == true,
      canEditSpatial: json['canEditSpatial'] == true,
    );
  }
}

class CampusNavStep {
  const CampusNavStep({
    required this.stepNumber,
    required this.label,
    required this.maneuver,
    required this.distanceFromPrevM,
    required this.instruction,
  });

  final int stepNumber;
  final String label;
  final String maneuver;
  final double distanceFromPrevM;
  final String instruction;

  factory CampusNavStep.fromJson(Json json) => CampusNavStep(
    stepNumber: (json['stepNumber'] as num?)?.toInt() ?? 0,
    label: textOf(json, 'label', ''),
    maneuver: textOf(json, 'maneuver', 'STRAIGHT'),
    distanceFromPrevM: (json['distanceFromPrevM'] as num?)?.toDouble() ?? 0,
    instruction: textOf(json, 'instruction', ''),
  );
}

class CampusRouteResult {
  const CampusRouteResult({
    required this.found,
    required this.totalDistanceM,
    required this.estimatedMinutes,
    required this.estimatedSeconds,
    required this.usedElevator,
    required this.usedSkybridge,
    this.startNodeLabel,
    this.targetNodeLabel,
    required this.steps,
    this.reason,
  });

  final bool found;
  final double totalDistanceM;
  final int estimatedMinutes;
  final int estimatedSeconds;
  final bool usedElevator;
  final bool usedSkybridge;
  final String? startNodeLabel;
  final String? targetNodeLabel;
  final List<CampusNavStep> steps;
  final String? reason;

  factory CampusRouteResult.fromJson(Json json) => CampusRouteResult(
    found: json['found'] == true,
    totalDistanceM: (json['totalDistanceM'] as num?)?.toDouble() ?? 0,
    estimatedMinutes: (json['estimatedMinutes'] as num?)?.toInt() ?? 0,
    estimatedSeconds: (json['estimatedSeconds'] as num?)?.toInt() ?? 0,
    usedElevator: json['usedElevator'] == true,
    usedSkybridge: json['usedSkybridge'] == true,
    startNodeLabel: json['startNodeLabel'] as String?,
    targetNodeLabel: json['targetNodeLabel'] as String?,
    steps: json['steps'] is List
        ? recordsOf(json['steps']).map(CampusNavStep.fromJson).toList()
        : const [],
    reason: json['reason'] as String?,
  );
}

class CampusAttendanceRoster {
  const CampusAttendanceRoster({
    required this.sessionKind,
    required this.sessionId,
    required this.roomCode,
    required this.canMarkAttendance,
    required this.presentCouncil,
    required this.totalCouncil,
    required this.quorumRequired,
    required this.quorumMet,
    required this.councilAttendees,
    required this.studentAttendees,
  });

  final String sessionKind;
  final int sessionId;
  final String roomCode;
  final bool canMarkAttendance;
  final int presentCouncil;
  final int totalCouncil;
  final int quorumRequired;
  final bool quorumMet;
  final List<Json> councilAttendees;
  final List<Json> studentAttendees;

  factory CampusAttendanceRoster.fromJson(Json json) {
    final sum = json['summary'] is Json
        ? json['summary'] as Json
        : const <String, dynamic>{};
    return CampusAttendanceRoster(
      sessionKind: textOf(json, 'sessionKind', 'DEFENSE'),
      sessionId: (json['sessionId'] as num?)?.toInt() ?? 0,
      roomCode: textOf(json, 'roomCode', ''),
      canMarkAttendance: json['canMarkAttendance'] == true,
      presentCouncil: (sum['presentCouncil'] as num?)?.toInt() ?? 0,
      totalCouncil: (sum['totalCouncil'] as num?)?.toInt() ?? 0,
      quorumRequired: (sum['quorumRequired'] as num?)?.toInt() ?? 1,
      quorumMet: sum['quorumMet'] == true,
      councilAttendees: json['councilAttendees'] is List
          ? recordsOf(json['councilAttendees'])
          : const [],
      studentAttendees: json['studentAttendees'] is List
          ? recordsOf(json['studentAttendees'])
          : const [],
    );
  }
}
