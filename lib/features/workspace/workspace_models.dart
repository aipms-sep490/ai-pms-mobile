import '../../core/api_client.dart';
import '../dashboard/dashboard_model.dart';

typedef Json = Map<String, dynamic>;

Json objectOf(Object? value) {
  if (value is! Json) throw const FormatException('Invalid object');
  return value;
}

List<Json> recordsOf(Object? value) {
  if (value is! List) throw const FormatException('Invalid list');
  return value.map(objectOf).toList();
}

int idOf(Json value, [String key = 'id']) {
  final id = value[key];
  if (id is! int || id <= 0) throw const FormatException('Invalid id');
  return id;
}

String textOf(Json value, String key, [String fallback = '—']) =>
    value[key] is String && (value[key] as String).trim().isNotEmpty
    ? value[key] as String
    : fallback;

String displayDate(Object? value) {
  if (value is! String || value.isEmpty) return 'Chưa có thời gian';
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    final parts = value.split('-');
    return '${parts[2]}/${parts[1]}/${parts[0]}';
  }
  final date = parseUtcTimestamp(value)?.toLocal();
  if (date == null) return 'Chưa có thời gian';
  String two(int number) => number.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year} · ${two(date.hour)}:${two(date.minute)}';
}

String statusText(Object? value) {
  final key = value is String ? value.trim().toUpperCase() : '';
  return switch (key) {
    'SUBMITTED' => 'Đã nộp',
    'WEEKLY' => 'Báo cáo tuần',
    'BIWEEKLY' => 'Báo cáo 2 tuần',
    'MONTHLY' => 'Báo cáo tháng',
    'AD_HOC' => 'Đột xuất',
    'ATTENDED' => 'Có mặt',
    'ABSENT' => 'Vắng mặt',
    'PENDING' || 'INVITED' => 'Đang chờ',
    'PENDING_MENTOR_CHECK' => 'Chờ Mentor MKT kiểm tra',
    'APPROVE_MENTOR_CHECK' => 'Mentor MKT đã đạt',
    'PENDING_SUPERVISOR_LOCK' => 'Chờ GVHD Xác nhận',
    'LOCKED' => 'Đã xác nhận',
    'EDUNEXT_SUBMITTED' => 'Đã nộp EduNext',
    'ELIGIBLE' => 'Đủ điều kiện bảo vệ',
    'NOT_ELIGIBLE' => 'Chưa đủ điều kiện',
    'SECOND_DEFENSE' => 'Bảo vệ lần 2',
    'EXEMPT' => 'Miễn đánh giá chéo',
    'CLOSED_BY_OVERRIDE' => 'Đã đóng (Ngoại lệ)',
    'COMPLETE_SECTION' => 'Đầy đủ mục',
    'NEEDS_REVIEW' => 'Cần rà soát thêm',
    'NOT_FOUND' => 'Chưa thấy',
    'ACCEPTED' => 'Đã chấp nhận',
    'VERIFIED' => 'Đã xác minh',
    'UNREAD' => 'Chưa đọc',
    'ACKNOWLEDGED' => 'Đã tiếp nhận',
    'NEEDS_REVISION' => 'Cần bổ sung',
    'RESOLVED_BY_STUDENT' => 'SV báo đã sửa',
    'REOPENED' => 'Mở lại',
    'MUST_FIX' => 'Bắt buộc sửa',
    'CLARIFY' => 'Cần làm rõ',
    'SUGGESTION' => 'Gợi ý',
    'PASS' || 'PASSED' => 'Đạt',
    'DECIDED' => 'Đã kết luận',
    'FAIL' || 'FAILED' => 'Không đạt',
    'REVISE_REQUIRED' => 'Cần chỉnh sửa',
    'UNDER_REVIEW' => 'Đang thẩm định',
    'NOT_STARTED' => 'Chưa mở',
    'REJECTED' || 'DECLINED' => 'Đã từ chối',
    'ASSIGNED' => 'Đã phân công',
    'REVOKED' => 'Đã thu hồi',
    'WITHDRAWN' => 'Đã rút',
    'RESOLVED' => 'Đã giải quyết',
    'SUPERSEDED' => 'Đã thay thế',
    'EXPIRED' => 'Đã hết hạn',
    'TENTATIVE' => 'Chưa chắc chắn',
    'SCHEDULED' => 'Đã lên lịch',
    'REVIEWED' => 'Đã phản hồi',
    'PUBLISHED' => 'Đã ban hành',
    'OPEN' => 'Đang mở',
    'CLOSED' => 'Đã đóng',
    'DRAFT' => 'Bản nháp',
    'READY' => 'Hợp lệ',
    'SCANNING' => 'Đang quét bảo mật',
    'QUARANTINED' || 'INFECTED' => 'Đang cách ly',
    'OVERDUE' => 'Quá hạn',
    'HEALTHY' || 'GREEN' => 'Ổn định',
    'WATCH' || 'YELLOW' => 'Cần theo dõi',
    'AT_RISK' || 'RED' => 'Có rủi ro',
    'INSUFFICIENT_DATA' => 'Chưa đủ dữ liệu',
    'WAITING_FOR_IT' => 'Chờ IT bàn giao',
    'WAITING_FOR_MKT' => 'Chờ MKT bàn giao',
    'HIGH_SYSTEM_LOW_PEER' => 'Tiến độ cao · Đánh giá chéo thấp',
    'LOW_SYSTEM_HIGH_PEER' => 'Tiến độ thấp · Đánh giá chéo cao',
    'LOW' => 'Thấp',
    'MEDIUM' => 'Trung bình',
    'HIGH' => 'Cao',
    'URGENT' => 'Khẩn cấp',
    'CRITICAL' => 'Nghiêm trọng',
    'WARNING' => 'Cảnh báo',
    'AMBER' => 'Cần chú ý',
    'INFO' => 'Thông tin',
    // Deliverable types & scopes
    'PLAN' => 'Kế hoạch',
    'FILE' => 'Tệp đính kèm',
    'LINK' => 'Liên kết',
    'DOCUMENT' => 'Tài liệu',
    'SOURCE_CODE' => 'Mã nguồn',
    'REPORT' => 'Báo cáo',
    'PRESENTATION' => 'Bài trình chiếu',
    'DEMO' => 'Sản phẩm mẫu',
    'VIDEO' => 'Video',
    'DELIVERABLE' => 'Sản phẩm bàn giao',
    'TEXT' => 'Văn bản',
    'COMMON' => 'Dùng chung',
    'MAJOR_SPECIFIC' => 'Theo chuyên ngành',
    'INDIVIDUAL' => 'Cá nhân',
    'INTEGRATION' => 'Tích hợp liên ngành',
    // Milestone / Task dependencies
    'FINISH_TO_START' => 'Hoàn thành trước khi bắt đầu',
    'START_TO_START' => 'Bắt đầu song song',
    'FINISH_TO_FINISH' => 'Hoàn thành cùng nhau',
    'START_TO_FINISH' => 'Bắt đầu trước khi hoàn thành',
    // Final submission / topic / review statuses
    'RETURN_TO_OPEN' => 'Trả lại chỉnh sửa',
    'RELEASED' => 'Đã trả lại',
    'NOT_SUBMITTED' => 'Chưa nộp',
    'MISSING' => 'Còn thiếu',
    'CHANGES_REQUESTED' => 'Yêu cầu chỉnh sửa',
    'REVISION_REQUIRED' => 'Cần chỉnh sửa',
    'NEEDS_WORK' => 'Cần bổ sung',
    'NOT_APPLICABLE' => 'Không áp dụng',
    // Action item / decision sources
    'MEETING' => 'Cuộc họp',
    'PROGRESS_REPORT' => 'Báo cáo tiến độ',
    'DOCUMENT_ANNOTATION' => 'Nhận xét tài liệu',
    'SUPERVISOR_BROADCAST' => 'Thông báo GVHD',
    'CHAT' => 'Trò chuyện',
    // AI runs & trends
    'IMPROVING' => 'Đang cải thiện',
    'STABLE' => 'Ổn định',
    'WORSENING' || 'DETERIORATING' => 'Đang xấu đi',
    'SUCCEEDED' || 'SUCCESS' => 'Thành công',
    'FALLBACK' => 'Dự phòng',
    'RUNNING' => 'Đang xử lý',
    'QUEUED' => 'Đang chờ xử lý',
    // Email / attendance / qualification / proposal source
    'MEETING_INVITE' => 'Mời họp',
    'MEETING_REMINDER' => 'Nhắc lịch họp',
    'SENT' => 'Đã gửi',
    'DELIVERED' => 'Đã nhận',
    'BOUNCED' => 'Gửi thất bại',
    'PRESENT' || 'JOINED' => 'Có mặt',
    'NO_RESPONSE' => 'Chưa phản hồi',
    'QUALIFIED' => 'Đủ điều kiện',
    'NOT_QUALIFIED' || 'INELIGIBLE' || 'DISQUALIFIED' => 'Chưa đủ điều kiện',
    'UNVERIFIED' => 'Chưa xác minh',
    'PENDING_VERIFICATION' => 'Chờ xác minh',
    'SELF_PROPOSED' => 'Nhóm tự đề xuất',
    'DEPARTMENT' => 'Khoa / Bộ môn',
    'ENTERPRISE' => 'Doanh nghiệp',
    // Track codes
    'IT_ONLY' => 'Đơn ngành CNTT',
    'MKT_ONLY' => 'Đơn ngành Marketing',
    'IT_MKT' => 'Liên ngành CNTT – MKT',
    // Role codes (defensive mapping if routed through statusText)
    'STUDENT' => 'Sinh viên',
    'LECTURER' => 'Giảng viên',
    'LEADER' || 'TEAM_LEADER' => 'Trưởng nhóm',
    'MEMBER' => 'Thành viên',
    'SUPERVISOR' || 'PRIMARY' || 'PRIMARY_SUPERVISOR' => 'GVHD chính',
    'DISCIPLINE_MENTOR' => 'Mentor chuyên ngành',
    'STAGE_REVIEWER' => 'Phản biện chặng',
    'DEPARTMENT_STAFF' => 'Cán bộ bộ môn',
    'ADMIN' => 'Quản trị viên',
    '' => '—',
    _ => dashboardStatusLabel(key),
  };
}

// Mirrors the backend TaskStateMachine; the capability gate and mutation API
// remain authoritative. Unknown states expose no mutation.
// Core gate tasks cannot transition to CANCELLED (BE RESTRICTED_DELETE).
List<String> taskTransitions(String status, {bool isCoreGateTask = false}) {
  final list =
      const {
        'TODO': ['IN_PROGRESS', 'BLOCKED', 'CANCELLED'],
        'IN_PROGRESS': ['TODO', 'BLOCKED', 'IN_REVIEW', 'DONE', 'CANCELLED'],
        'BLOCKED': ['TODO', 'IN_PROGRESS', 'CANCELLED'],
        'IN_REVIEW': ['IN_PROGRESS', 'DONE', 'CANCELLED'],
        'DONE': ['IN_PROGRESS', 'CANCELLED'],
        'CANCELLED': ['TODO'],
      }[status] ??
      const <String>[];
  if (!isCoreGateTask) return list;
  return list.where((s) => s != 'CANCELLED').toList();
}

class PageData {
  const PageData(this.items, this.page, this.totalPages, this.totalCount);
  final List<Json> items;
  final int page;
  final int totalPages;
  final int totalCount;

  factory PageData.fromJson(Object? value) {
    final json = objectOf(value);
    final items = recordsOf(json['items']);
    for (final item in items) {
      idOf(item);
    }
    final page = json['page'];
    final totalPages = json['totalPages'];
    final totalCount = json['totalCount'];
    if (page is! int ||
        page < 1 ||
        totalPages is! int ||
        totalPages < 0 ||
        totalCount is! int ||
        totalCount < 0) {
      throw const FormatException('Invalid pagination');
    }
    return PageData(items, page, totalPages, totalCount);
  }
}

class TaskAccess {
  TaskAccess(this.task, this.capability) {
    if (task['assignees'] != null) recordsOf(task['assignees']);
    if (task['dependencies'] != null) recordsOf(task['dependencies']);
    recordsOf(capability['actions']);
    if (capability['resourceType'] != 'TASK' ||
        idOf(capability, 'resourceId') != idOf(task)) {
      throw const FormatException('Invalid task capability');
    }
  }
  final Json task;
  final Json capability;

  String get token => textOf(capability, 'concurrencyToken', '');
  bool get canChange => allows('change_task_status');
  bool allows(String code) =>
      token.isNotEmpty &&
      textOf(task, 'concurrencyToken', '').replaceAll('-', '') ==
          token.replaceAll('-', '') &&
      task['status'] == capability['resourceStatus'] &&
      recordsOf(capability['actions'])
          .any((action) => action['code'] == code && action['allowed'] == true);
}

bool executionAllowed(
  Json capability, {
  required String type,
  required int id,
  required int projectId,
  required String action,
}) =>
    capability['resourceType'] == type &&
    capability['resourceId'] == id &&
    capability['projectId'] == projectId &&
    capability['projectStatus'] == 'ACTIVE' &&
    recordsOf(capability['actions'])
        .any((row) => row['code'] == action && row['allowed'] == true);

Uri? externalUri(Object? value) {
  if (value is! String) return null;
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
          ['http', 'https'].contains(uri.scheme) &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri
      : null;
}

String errorText(Object error) => error is ApiException
    ? error.detailedMessage
    : 'Không thể đọc dữ liệu. Vui lòng thử lại.';

class EntityTarget {
  const EntityTarget(
    this.type,
    this.id, {
    this.projectId,
    this.label,
    this.notificationType,
    this.params,
  });
  final String type;
  final int id;
  final int? projectId;
  final String? label;
  final String? notificationType;
  final Json? params;

  static const supportedTypes = <String>{
    'TASK',
    'TASK_BLOCKED_48H',
    'PROJECT',
    'MILESTONE',
    'MEETING',
    'MEETING_SIGN_OFF',
    'MEETING_ACTION_ITEM',
    'ACTION_ITEM',
    'ACTION_ITEM_OPEN',
    'WEEKLY_FOCUS_TASK',
    'SUPERVISOR_BROADCAST',
    'SUPERVISOR_BROADCAST_PENDING',
    'BROADCAST_SUBMISSION_REVIEW',
    'DOCUMENT_ANNOTATION',
    'DOCUMENT_ANNOTATION_OPEN',
    'DOCUMENT_ANNOTATION_VERIFIED',
    'DOCUMENT_ANNOTATION_REOPENED',
    'ANNOTATION_REVISION_READY',
    'PROGRESS_REPORT',
    'PROGRESS_REPORT_PERIOD',
    'PROGRESS_REVIEW',
    'PROGRESS_REPORT_REVIEW',
    'TEAM_INVITATION',
    'TEAM',
    'TEAM_LEADER_CHANGE_REQUEST',
    'SUPERVISOR_REQUEST',
    'SUPERVISOR_ASSIGNMENT',
    'WORKING_AGREEMENT',
    'PEER_EVALUATION',
    'PROJECT_RESULT',
    'STUDENT_RESULT',
    'RESULT',
    'REVIEW_GATE',
    'PROJECT_GATE',
    'GATE_REVIEW',
    'GATE_SESSION_SCRIPT',
    'STAGE_REVIEW_SESSION',
    'GATE_REVIEW_ASSIGNMENT',
    'REVIEW_GATE_ASSIGNMENT',
    'EVALUATION_ASSIGNMENT',
    'FINAL_SUBMISSION',
    'FINAL_SUBMISSION_CONFIRMED',
    'FINAL_MENTOR_CHECK',
    'EDUNEXT_SUBMISSION_REMINDER',
    'PROJECT_RISK_ALERT',
    'FINAL_LOCK',
    'FINAL_LOCK_APPROVAL',
    'DELIVERABLE',
    'DELIVERABLE_VERSION',
    'EVIDENCE',
    'CHECKPOINT',
    'CHAT',
    'CONVERSATION',
    'CHANNEL',
    'VIDEO',
  };

  static EntityTarget? fromNotification(Json json) {
    final id = json['relatedEntityId'];
    final type = json['relatedEntityType'];
    if (id is! int || id <= 0 || type is! String) return null;
    final normalized = type.trim().toUpperCase();
    if (!supportedTypes.contains(normalized)) return null;
    final params = json['params'] is Map
        ? Map<String, dynamic>.from(json['params'] as Map)
        : null;
    final rawProjectId = json['projectId'] ?? params?['projectId'];
    final projectId = rawProjectId is int && rawProjectId > 0
        ? rawProjectId
        : rawProjectId is num && rawProjectId.toInt() > 0
        ? rawProjectId.toInt()
        : rawProjectId is String
        ? int.tryParse(rawProjectId.trim())
        : null;
    final rawNotifType = json['notificationType'];
    final notifType = rawNotifType is String && rawNotifType.trim().isNotEmpty
        ? rawNotifType.trim().toUpperCase()
        : null;
    return EntityTarget(
      normalized,
      id,
      projectId: (projectId != null && projectId > 0) ? projectId : null,
      label: json['title'] is String ? (json['title'] as String) : null,
      notificationType: notifType,
      params: params,
    );
  }
}
