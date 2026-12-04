import 'dart:convert';
import 'dart:typed_data';

/// Structured blocker entry from backend ProblemDetails `blockingRequirements`.
class ApiProblemBlocker {
  const ApiProblemBlocker({required this.code, required this.message});

  final String code;
  final String message;
}

/// Structured result used by [V4ErrorMapper.fromResponse].
class V4MappedError {
  const V4MappedError({
    required this.message,
    this.errorCode,
    this.blockingRequirements = const [],
    this.fieldErrors = const {},
  });

  final String message;
  final String? errorCode;
  final List<ApiProblemBlocker> blockingRequirements;
  final Map<String, List<String>> fieldErrors;
}

/// Structured result of parsing an HTTP error response from the AI-PMS V4 backend.
/// Never leaks raw stack traces, SQL errors, or untrusted provider internals.
class ParsedApiError {
  const ParsedApiError({
    required this.message,
    this.errorCode,
    this.blockingRequirements = const [],
    this.fieldErrors = const {},
  });

  final String message;
  final String? errorCode;
  final List<String> blockingRequirements;
  final Map<String, List<String>> fieldErrors;
}

/// Parses an ISO-8601 timestamp string into UTC.
///
/// If a date-time string omits `Z` or a timezone offset (e.g. `2026-06-01T10:00:00`),
/// it is treated as UTC to match ASP.NET Core UTC serialization.
DateTime? parseApiUtcTimestamp(String? raw) {
  final text = raw?.trim();
  if (text == null || text.isEmpty) return null;
  final hasTime = text.contains('T') || text.contains(':');
  if (!hasTime) {
    return DateTime.tryParse(text)?.toUtc();
  }
  final hasZone = RegExp(r'(?:[zZ]|[+-]\d{2}:?\d{2})$').hasMatch(text);
  final normalized = hasZone ? text : '${text}Z';
  return DateTime.tryParse(normalized)?.toUtc();
}

/// Parses an RFC 1123 HTTP `Date` header (pure Dart, Web-safe) into UTC.
DateTime? parseHttpDateUtc(String? raw) {
  final text = raw?.trim();
  if (text == null || text.isEmpty) return null;
  final match = RegExp(
    r'^[A-Za-z]{3},\s+(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$',
  ).firstMatch(text);
  if (match == null) return null;
  const months = <String, int>{
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  final day = int.tryParse(match.group(1)!);
  final month = months[match.group(2)!.toLowerCase()];
  final year = int.tryParse(match.group(3)!);
  final hour = int.tryParse(match.group(4)!);
  final minute = int.tryParse(match.group(5)!);
  final second = int.tryParse(match.group(6)!);
  if (day == null ||
      month == null ||
      year == null ||
      hour == null ||
      minute == null ||
      second == null) {
    return null;
  }
  return DateTime.utc(year, month, day, hour, minute, second);
}

const _parsedErrorStatuses = <int>{
  400,
  401,
  403,
  404,
  409,
  413,
  415,
  422,
  429,
  503,
};

ParsedApiError parseV4ApiError(int statusCode, Uint8List bodyBytes) {
  String? code;
  String? safeMessage;
  final blockers = <String>[];
  final fieldErrors = <String, List<String>>{};

  if (_parsedErrorStatuses.contains(statusCode) && bodyBytes.isNotEmpty) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes, allowMalformed: true));
      if (decoded is Map<String, dynamic>) {
        final rawCode = decoded['code'] ?? decoded['errorCode'];
        if (rawCode is String && rawCode.trim().isNotEmpty) {
          code = rawCode.trim().toUpperCase();
        }
        safeMessage = mapV4ErrorCode(code);

        final rawBlockers =
            decoded['blockingRequirements'] ?? decoded['blockers'];
        if (rawBlockers is List) {
          for (final entry in rawBlockers) {
            final parsed = _parseBlockingRequirement(entry);
            if (parsed != null && !blockers.contains(parsed)) {
              blockers.add(parsed);
            }
          }
        }

        final rawErrors = decoded['errors'] ?? decoded['fieldErrors'];
        if (rawErrors is Map) {
          for (final entry in rawErrors.entries) {
            final key = '${entry.key}'.trim();
            if (key.isEmpty) continue;
            final messages = <String>[];
            final value = entry.value;
            if (value is List) {
              for (final item in value) {
                final clean = _sanitizeText('$item'.trim());
                if (clean != null && !messages.contains(clean)) {
                  messages.add(clean);
                }
              }
            } else if (value is String) {
              final clean = _sanitizeText(value.trim());
              if (clean != null) messages.add(clean);
            }
            if (messages.isNotEmpty) {
              fieldErrors[key] = List<String>.unmodifiable(messages);
            }
          }
        }

        // For 400 validation errors without a specific errorCode, surface first safe field message.
        if (safeMessage == null &&
            statusCode == 400 &&
            fieldErrors.isNotEmpty) {
          final firstFieldMsg = fieldErrors.values.first.first;
          safeMessage = firstFieldMsg;
        }
      }
    } on FormatException {
      // Fall back to safe status message for non-JSON error payloads.
    }
  }

  return ParsedApiError(
    message: safeMessage ?? statusFallbackMessage(statusCode),
    errorCode: code,
    blockingRequirements: List<String>.unmodifiable(blockers),
    fieldErrors: Map<String, List<String>>.unmodifiable(fieldErrors),
  );
}

String? mapV4ErrorCode(String? code) => switch (code) {
  // Auth & Security
  'INVALID_CURRENT_PASSWORD' => 'Mật khẩu hiện tại không đúng.',
  'UNAUTHORIZED' =>
    'Thông tin đăng nhập không hợp lệ hoặc phiên đăng nhập đã hết hạn.',
  'FORBIDDEN' => 'Tài khoản không được phép thực hiện thao tác này.',
  'NOT_FOUND' => 'Không tìm thấy dữ liệu được yêu cầu.',
  'VALIDATION_FAILED' => 'Thông tin chưa hợp lệ. Vui lòng kiểm tra và thử lại.',
  'ADMIN_NOT_ACADEMIC_AUTHORITY' =>
    'Quản trị viên hệ thống không thực hiện nghiệp vụ học vụ.',
  'RBAC_PERMISSION_MATRIX_READ_ONLY' =>
    'Ma trận phân quyền hệ thống ở chế độ chỉ đọc.',
  'ROLE_COMBINATION_CONFLICT' =>
    'Xung đột tổ hợp vai trò tài khoản không hợp lệ.',
  'ACTIVE_OBLIGATIONS_ACKNOWLEDGEMENT_REQUIRED' =>
    'Cần xác nhận các nghĩa vụ học vụ đang hoạt động trước khi tiếp tục.',

  // Task, Sprint, Label & Milestone workflow codes
  'TASK_DEPENDENCY_BLOCKED' => 'Công việc còn phụ thuộc chưa hoàn tất. Kiểm tra các việc phụ thuộc trước khi tiếp tục.',
  'TASK_DEPENDENCY_IMPACT_PENDING' => 'Cần rà soát ảnh hưởng phụ thuộc của công việc trước khi chuyển trạng thái.',
  'CIRCULAR_DEPENDENCY' ||
  'MILESTONE_DEPENDENCY_CYCLE' => 'Không thể tạo liên kết phụ thuộc vòng tròn.',
  'MILESTONE_DEPENDENCY_ORDER_VIOLATION' =>
    'Thứ tự mốc phụ thuộc không hợp lệ.',
  'MILESTONE_MANAGEMENT_RESTRICTED' => 'Chỉ Giảng viên hướng dẫn chính hoặc Cán bộ bộ môn chủ trì được chỉnh sửa mốc tiến độ.',
  'MILESTONE_NOT_IN_PROJECT' => 'Mốc tiến độ không thuộc đồ án hiện tại.',
  'TASK_OUTSIDE_MILESTONE' =>
    'Thời hạn công việc nằm ngoài khung thời gian của mốc tiến độ.',
  'TASK_OUTSIDE_EXECUTION_WINDOW' =>
    'Thời hạn công việc nằm ngoài cửa sổ thực hiện đồ án.',
  'MILESTONE_OUTSIDE_EXECUTION_WINDOW' =>
    'Thời hạn mốc tiến độ nằm ngoài cửa sổ thực hiện đồ án.',
  'EXECUTION_WINDOW_REQUIRED' =>
    'Học kỳ chưa cấu hình cửa sổ thời gian thực hiện đồ án.',
  'PARENT_DATE_CONFLICT' =>
    'Thời hạn công việc con xung đột với công việc cha.',
  'PROJECT_NOT_ACTIVE' =>
    'Đồ án hiện không ở trạng thái hoạt động để thực hiện thao tác này.',
  'BLOCKER_REASON_TOO_SHORT' => 'Lý do bị chặn cần tối thiểu 15 ký tự để nhóm và giảng viên nắm rõ vướng mắc.',
  'EVIDENCE_REQUIRED' => 'Công việc gắn mốc kiểm tra cần có ít nhất một minh chứng hợp lệ (READY) trước khi chuyển sang Hoàn thành.',
  'INVALID_INITIAL_STATUS' =>
    'Trạng thái khởi tạo chỉ cho phép Cần làm hoặc Đang làm.',
  'TASK_REOPEN_REASON_REQUIRED' =>
    'Cần nhập lý do khi mở lại hoặc hủy công việc đã hoàn thành.',
  'TASK_ASSIGNEES_LOCKED' => 'Không thể thay đổi người phụ trách khi công việc đang Đang duyệt, Hoàn thành hoặc Đã hủy.',
  'INVALID_CATEGORY_FOR_MAJOR' =>
    'Danh mục công việc không khớp chuyên ngành được chọn.',
  'INVALID_SUB_STATUS' =>
    'Trạng thái chuyên môn không hợp lệ với chuyên ngành công việc.',
  'INVALID_HANDOFF_FLAG' => 'Cờ bàn giao liên ngành không hợp lệ.',
  'MAX_TASK_LABELS_EXCEEDED' =>
    'Mỗi công việc chỉ được gắn tối đa 10 nhãn phân loại.',
  'MAX_PROJECT_LABELS_EXCEEDED' =>
    'Đồ án đã đạt giới hạn số lượng nhãn phân loại.',
  'INVALID_LABEL_SLUG' => 'Mã nhãn chứa ký tự không hợp lệ.',
  'UNDO_WINDOW_EXPIRED' ||
  'RESTORE_WINDOW_EXPIRED' => 'Đã quá thời gian hoàn tác xóa công việc.',

  // Reports
  'REPORT_LOCKED' => 'Báo cáo tiến độ đã bị khóa và không thể chỉnh sửa.',
  'REPORT_NOT_EDITABLE' => 'Báo cáo đã nộp hoặc không còn ở trạng thái nháp.',
  'REPORT_ALREADY_SUBMITTED' => 'Báo cáo tiến độ này đã được nộp trước đó.',
  'REPORT_ALREADY_EXISTS_FOR_CYCLE' || 'REPORT_ALREADY_EXISTS_FOR_PERIOD' =>
    'Đã tồn tại báo cáo tiến độ cho chu kỳ/tuần này.',
  'REPORT_CYCLE_REQUIRED' => 'Vui lòng chọn chu kỳ báo cáo hợp lệ.',
  'REPORT_DEADLINE_PASSED' ||
  'REPORT_DEADLINE_INVALID' => 'Đã quá hạn nộp báo cáo cho chu kỳ này.',
  'REPORT_FEEDBACK_ON_DRAFT_NOT_ALLOWED' =>
    'Chỉ có thể gửi nhận xét cho báo cáo đã nộp.',

  // Peer Evaluation & Working Agreement
  'PEER_EVAL_REASON_TOO_SHORT' ||
  'PEER_EVALUATION_COMMENT_REQUIRED' ||
  'LOW_RATING_COMMENT_REQUIRED' => 'Mức đánh giá thấp (≤ 2 sao) cần ghi giải trình rõ ràng tối thiểu 30 ký tự.',
  'SELF_EVALUATION_FORBIDDEN' => 'Bạn không thể tự đánh giá chính mình.',
  'PEER_EVALUATION_LOCKED' ||
  'PEER_ROUND_CLOSED' ||
  'PEER_ROUND_NOT_OPEN' ||
  'PEER_PROJECT_READ_ONLY' =>
    'Đợt đánh giá đồng đẳng đã khóa hoặc đã kết thúc.',
  'PEER_SUBMITTED' => 'Bạn đã nộp chính thức đợt đánh giá đồng đẳng này.',
  'PEER_INCOMPLETE' =>
    'Cần đánh giá đầy đủ tất cả thành viên còn lại trong nhóm trước khi nộp.',
  'PEER_STALE' => 'Dữ liệu đánh giá đồng đẳng đã thay đổi. Vui lòng tải lại.',
  'PEER_ROSTER_CHANGED' =>
    'Danh sách thành viên nhóm đã thay đổi. Vui lòng tải lại đợt đánh giá.',
  'PEER_ROUND_EXISTS' => 'Đã tồn tại đợt đánh giá đồng đẳng đang mở.',
  'WORKING_AGREEMENT_READ_ONLY' => 'Quy ước làm việc hiện ở chế độ chỉ đọc.',
  'WORKING_AGREEMENT_STALE' =>
    'Quy ước làm việc đã được cập nhật mới. Vui lòng tải lại.',
  'WORKING_AGREEMENT_ROSTER_CHANGED' => 'Đội hình nhóm đã thay đổi nên cần Trưởng nhóm xuất bản lại quy ước làm việc.',

  // V4 Academic Policy, Teams, Supervision, Scope & Concurrency Codes
  'RESULT_NOT_PUBLISHED' || 'STUDENT_RESULT_NOT_PUBLISHED' =>
    'Kết quả học phần chưa được công bố chính thức.',
  'RESULT_REVISION_STALE' => 'Phiên bản kết quả đã thay đổi. Vui lòng tải lại.',
  'INTERDISCIPLINARY_DEFENSE_COMMON_BELOW_FLOOR' =>
    'Lưu ý: Điểm Bảo vệ phần Chung dưới 4.00 (cảnh báo mềm theo QD-05).',
  'ASSIGNMENT_REVOKED' =>
    'Phân công của bạn đối với đồ án hoặc phiên này đã bị thu hồi.',
  'SCOPE_ACCESS_DENIED' || 'PROJECT_ACCESS_DENIED' || 'ACADEMIC_SCOPE_DENIED' =>
    'Bạn không thuộc phạm vi chuyên ngành hoặc quyền truy cập nội dung này.',
  'EVALUATOR_ROLE_CONFLICT' => 'Xung đột vai trò học vụ (GVHD không thể chấm phản biện hoặc hội đồng cho cùng đồ án).',
  'SUPERVISOR_ROLE_CONFLICT' =>
    'Giảng viên đã có vai trò học vụ xung đột với đồ án này (quy tắc COI D17).',
  'SUPERVISOR_CAPACITY_FULL' =>
    'Giảng viên hướng dẫn đã đạt định mức số nhóm tối đa trong học kỳ.',
  'MAX_PENDING_SUPERVISOR_REQUESTS_REACHED' =>
    'Nhóm đã đạt số lượng yêu cầu mời hướng dẫn chờ duyệt tối đa.',
  'SUPERVISOR_REQUIRED' || 'PRIMARY_SUPERVISOR_REQUIRED' =>
    'Thao tác này yêu cầu Giảng viên hướng dẫn chính.',
  'INDIVIDUAL_PROCESS_MANAGED_BY_SUPERVISOR' =>
    'Điểm quá trình 20% do Giảng viên hướng dẫn chính trực tiếp quản lý.',
  'REGISTRATION_WINDOW_CLOSED' => 'Cổng đăng ký của học kỳ hiện đã đóng.',
  'STUDENT_ALREADY_IN_TEAM' =>
    'Sinh viên đã tham gia một nhóm khác trong đợt này.',
  'MEMBER_MAJOR_NOT_ALLOWED' => 'Chuyên ngành của thành viên không nằm trong phạm vi cho phép của đợt đồ án.',
  'INVALID_ACADEMIC_SCOPE' => 'Phạm vi học vụ hoặc chuyên ngành không hợp lệ.',
  'STALE_CONCURRENCY_TOKEN' || 'CONCURRENCY_CONFLICT' =>
    'Dữ liệu đã thay đổi. Vui lòng tải lại trước khi tiếp tục.',
  'IMMUTABLE_VERSION' =>
    'Phiên bản đã xuất bản là bất biến, không thể sửa đổi.',
  'IDEMPOTENCY_CONFLICT' => 'Yêu cầu trùng lặp đã được xử lý trước đó.',

  // Gates, Blueprint, Checklists, Cold & Final Lock
  'GATE_3_NOT_PASSED' || 'REVIEW_GATE_3_NOT_PASSED' =>
    'Đồ án cần đạt cổng kiểm duyệt Gate 3 trước khi khóa hồ sơ bàn giao Final.',
  'FINAL_SUBMISSION_PERIOD_REQUIRED' => 'Học kỳ hiện chưa mở đợt nộp hồ sơ cuối kỳ. Vui lòng chờ Bộ môn mở cửa sổ nộp.',
  'DRAFT_REQUIRED' => 'Nhóm chưa tạo bản nháp gói hồ sơ nộp cuối kỳ (Final).',
  'REQUIREMENTS_NOT_CONFIGURED' =>
    'Đợt đồ án chưa cấu hình danh mục yêu cầu hồ sơ nộp cuối kỳ.',
  'EMPTY_PACKAGE' => 'Gói hồ sơ bàn giao hiện đang trống. Cần đính kèm ít nhất một sản phẩm hợp lệ.',
  'WINDOW_NOT_STARTED' => 'Cửa sổ nộp hồ sơ chưa đến thời điểm mở.',
  'WINDOW_CLOSED' => 'Cửa sổ nộp hồ sơ đã đóng.',
  'AMBIGUOUS_FINAL_SUBMISSION_WINDOW' => 'Hệ thống ghi nhận nhiều cửa sổ nộp cuối kỳ trùng lặp. Vui lòng liên hệ Bộ môn.',
  'ALREADY_SUBMITTED' => 'Gói hồ sơ cuối kỳ đã được nộp trước đó.',
  'SEMESTER_CLOSED' => 'Học kỳ hiện tại đã đóng.',
  'PERIOD_INACTIVE' => 'Đợt đồ án hiện không ở trạng thái hoạt động.',
  'ACADEMIC_SCOPE_INACTIVE' =>
    'Phạm vi học kỳ hoặc đợt đồ án hiện không còn hoạt động.',
  'REQUIRED_DELIVERABLE_MISSING' =>
    'Còn sản phẩm bàn giao bắt buộc chưa được tải lên hoặc gắn vào gói nộp.',
  'VERSION_INELIGIBLE' =>
    'Có phiên bản sản phẩm chưa đủ điều kiện đưa vào gói bàn giao cuối kỳ.',
  'FILE_CONTENT_INVALID' =>
    'Có tệp đính kèm không hợp lệ hoặc chưa vượt qua kiểm tra bảo mật.',
  'VERSION_NOT_IN_PROJECT' =>
    'Có phiên bản tệp đính kèm không thuộc đồ án hiện tại.',
  'DUPLICATE_DELIVERABLE_VERSION' =>
    'Gói hồ sơ đang chứa phiên bản sản phẩm bàn giao bị trùng lặp.',
  'COLD_REPORT_REQUIRED' =>
    'Thiếu báo cáo bắt buộc trong danh mục hồ sơ chấm độc lập.',
  'COLD_REPORT_NOT_SUBMITTED' =>
    'Còn báo cáo trong danh mục hồ sơ chấm độc lập chưa được nộp.',
  'COLD_PACKAGE_LOCKED' =>
    'Gói hồ sơ chấm độc lập đã được niêm phong và không thể chỉnh sửa.',
  'TASK_APPROVAL_MANAGER_REQUIRED' => 'Chỉ Trưởng nhóm hoặc Giảng viên hướng dẫn chính mới có quyền xác nhận hoàn thành công việc. Vui lòng chuyển sang Chờ nghiệm thu.',
  'TASK_CRITERIA_INCOMPLETE' => 'Công việc vẫn còn tiêu chí nghiệm thu chưa hoàn tất. Cần đánh dấu đủ trước khi chốt Hoàn thành.',
  'LEADER_REPLACEMENT_REQUIRED' => 'Thành viên rút học đang là Trưởng nhóm. Vui lòng chỉ định Trưởng nhóm kế nhiệm trước khi xác nhận.',
  'RESULT_ALREADY_EXISTS' => 'Không thể mở khóa điểm quá trình 20% vì đồ án đã có kết quả tổng hợp hoặc đã công bố điểm.',
  'GATE_NOT_PASSED' => 'Cổng kiểm duyệt trước đó chưa đạt yêu cầu.',
  'GATE_IMMUTABLE_LOCKED' =>
    'Cổng kiểm duyệt này đã được khóa cố định và không thể chỉnh sửa.',
  'GATE_WINDOW_CLOSED' =>
    'Cửa sổ nộp minh chứng cho cổng kiểm duyệt này hiện đã đóng.',
  'GATE_ALREADY_SUBMITTED' => 'Cổng kiểm duyệt này đã được nộp thẩm định.',
  'GATE_NOT_IN_REVIEW' => 'Cổng kiểm duyệt không ở trạng thái đang thẩm định.',
  'GATE_DEADLINE_CHANGE_CLOSED' =>
    'Đã hết hạn gửi yêu cầu điều chỉnh hạn nộp cổng kiểm duyệt.',
  'DUPLICATE_PENDING_DEADLINE_REQUEST' =>
    'Đã có yêu cầu điều chỉnh hạn nộp đang chờ duyệt cho cổng này.',
  'STALE_REVIEW_ROUND' => 'Vòng thẩm định đã thay đổi. Vui lòng tải lại.',
  'STALE_EVIDENCE_VERSION' => 'Phiên bản minh chứng đã cũ. Vui lòng tải lại.',
  'UNRESOLVED_CRITICAL_COMMENTS' =>
    'Còn nhận xét mức Nghiêm trọng (CRITICAL) chưa được giải quyết.',
  'BLUEPRINT_NOT_PUBLISHED' =>
    'Học kỳ chưa có bản kế hoạch học vụ (Blueprint) đã công bố cho track này.',
  'PERIOD_CALENDAR_NOT_CONFIGURED' =>
    'Đợt đồ án chưa cấu hình lịch ngày làm việc & ngày lễ (Period Calendar).',
  'TEMPLATE_IN_USE' =>
    'Biểu mẫu đang được sử dụng trong đồ án nên không thể xóa.',
  'INVALID_RUBRIC_CRITERION' =>
    'Tiêu chí rubric không hợp lệ hoặc không thuộc bảng rubric đã công bố.',
  'INVALID_TEMPLATE_DOCUMENT' =>
    'Tài liệu biểu mẫu chưa được công bố hoặc không thuộc đơn vị.',
  'INTEGRATION_DELIVERABLE_REQUIRED' => 'Đồ án liên ngành IT_MKT bắt buộc khai báo tối thiểu 1 đầu ra tích hợp (INT-*).',
  'ATTRIBUTION_LIMITS_REQUIRED' =>
    'Đồ án Marketing cần khai báo rõ Giới hạn quy kết (POL-04).',
  'ACADEMIC_PROFILE_LOCKED' => 'Hồ sơ học vụ đã được xác minh và khóa cố định.',
  'INVALID_SPECIALIZATION_FOR_SCOPE' =>
    'Chuyên ngành hẹp không thuộc phạm vi ngành hoặc bộ môn của bạn.',
  'PROJECT_ARCHIVED' => 'Đồ án thuộc học kỳ đã lưu trữ (chỉ đọc).',
  'RESTRICTED_DELETE' => 'Dữ liệu đang được liên kết trong tiến trình học vụ nên không thể xóa hoặc hủy.',
  'INCOMPLETE_SCORES' =>
    'Chưa hoàn tất đủ điểm quá trình 20% bắt buộc cho các thành viên.',
  'FINAL_LOCK_PENDING' =>
    'Hồ sơ bàn giao Final đang chờ Giảng viên hướng dẫn chính ký khóa.',
  'LEGACY_ONE_STEP_FINAL_LOCK_DISABLED' => 'Hệ thống áp dụng quy trình khóa Final 2 bước (Nhóm yêu cầu → GVHD ký khóa).',
  'INVALID_LOCK_DECISION' => 'Quyết định khóa hồ sơ không hợp lệ.',
  'COLD_PACKAGE_REQUIRED' =>
    'Cần khóa gói hồ sơ kiểm tra (Cold Package) trước khi phân công chấm.',
  'COLD_PACKAGE_INCOMPLETE' =>
    'Gói hồ sơ kiểm tra (Cold) chưa đủ các minh chứng bắt buộc.',
  'FINAL_PACKAGE_REQUIRED' =>
    'Cần hoàn tất gói hồ sơ bàn giao Final trước khi thực hiện bước này.',
  'DEFENSE_COMMITTEE_REQUIRED' =>
    'Cần xác nhận Hội đồng bảo vệ trước khi phân công chấm.',
  'DEFENSE_ROOM_SCHEDULING_DISABLED' =>
    'Chức năng chia phòng bảo vệ không được bật cho học kỳ này (POL-06).',
  'CHANGE_REQUEST_WINDOW_EXPIRED' =>
    'Đã hết thời hạn gửi yêu cầu thay đổi lịch bảo vệ.',
  'COLD_WINDOW_NOT_COMPLETED' => 'Cửa sổ chấm Cold chưa kết thúc.',
  'COUNCIL_QUORUM_UNMET' => 'Chưa đủ số lượng thành viên Hội đồng tối thiểu.',
  'SCHEDULE_CONFLICT' => 'Xung đột lịch trình. Vui lòng chọn khung giờ khác.',

  // Meetings & Action Items
  'MEETING_NOTES_LOCKED' => 'Biên bản cuộc họp đã được khóa cố định.',
  'MEETING_UNLOCK_REASON_REQUIRED' =>
    'Cần nhập lý do khi mở khóa biên bản cuộc họp.',
  'MEETING_CANCELLED' => 'Cuộc họp này đã bị hủy.',
  'REASON_REQUIRED' => 'Vui lòng nhập lý do trước khi xác nhận thao tác.',
  'ACTION_ITEM_TERMINAL_LOCKED' ||
  'ACTION_ITEM_LOCKED' ||
  'ACTION_ITEM_IMMUTABLE' ||
  'ACTION_ITEM_ALREADY_CLOSED' ||
  'INVALID_ACTION_ITEM_TRANSITION' => 'Không thể chuyển trực tiếp sang trạng thái này hoặc mục đã ở trạng thái kết thúc.',
  'INVALID_SOURCE_TYPE' || 'SOURCE_REQUIRED' =>
    'Mục hành động cần gắn với một cuộc họp hoặc báo cáo tiến độ hợp lệ.',

  // Appeals & Evaluations
  'APPEAL_WINDOW_CLOSED' ||
  'APPEAL_CLOSED' => 'Cửa sổ gửi hoặc rút yêu cầu phúc khảo hiện đã đóng.',
  'APPEAL_NOT_PENDING' => 'Yêu cầu phúc khảo không còn ở trạng thái chờ xử lý.',
  'APPEAL_DUPLICATE' => 'Đã tồn tại yêu cầu phúc khảo cho nội dung này.',
  'APPEAL_STALE' => 'Yêu cầu phúc khảo đã thay đổi. Vui lòng tải lại.',
  'APPEAL_POLICY_REQUIRED' => 'Học kỳ này chưa cấu hình chính sách phúc khảo.',
  'APPEAL_PROCESS_20_NO_EXTERNAL_REVIEWER' => 'Phúc khảo điểm quá trình 20% do GVHD chính rà soát, không phân phản biện ngoài.',
  'DEFENSE_ABSENCE_NOT_FOUND' => 'Không tìm thấy bản ghi vắng mặt bảo vệ.',
  'DEFENSE_ABSENCE_ALREADY_RECORDED' =>
    'Sinh viên đã được ghi nhận vắng bảo vệ trước đó.',
  'EVALUATION_ALREADY_STARTED' =>
    'Phiên chấm đánh giá đã bắt đầu nên không thể thay đổi.',
  'EVALUATION_WINDOW_CLOSED' => 'Cửa sổ chấm điểm hiện đã đóng.',
  'PUBLISHED_RUBRIC_REQUIRED' =>
    'Chưa có bảng rubric đã công bố cho phiên chấm.',
  'EVALUATOR_INELIGIBLE' => 'Giảng viên không đủ điều kiện chấm đồ án này.',
  'FINALIZED_ASSIGNMENT' => 'Phân công chấm điểm này đã được chốt cuối.',

  // Files, Upload & Preview
  'UPLOAD_TOO_LARGE' || 'FILE_TOO_LARGE' => 'Tệp vượt quá dung lượng cho phép.',
  'UNSUPPORTED_MEDIA_TYPE' ||
  'INVALID_FILE_TYPE' => 'Định dạng tệp không được hỗ trợ.',
  'FILE_QUARANTINED' =>
    'Tệp đang được cách ly kiểm tra bảo mật nên chưa thể xem hoặc tải xuống.',
  'PREVIEW_FAILED' =>
    'Không thể tạo bản xem trước an toàn cho tệp này. Hãy thử tải xuống.',

  // Chat, Video & AI
  'CHAT_ACCESS_REQUIRED' => 'Bạn không có quyền truy cập cuộc trò chuyện này.',
  'CHAT_READ_ONLY' ||
  'CHAT_CONVERSATION_READ_ONLY' => 'Cuộc trò chuyện này đang ở chế độ chỉ đọc.',
  'CHAT_STALE' || 'CHAT_CONCURRENT_WRITE' =>
    'Tin nhắn đã thay đổi. Vui lòng tải lại cuộc trò chuyện.',
  'CHAT_CHANGE_WINDOW_CLOSED' =>
    'Đã quá thời gian cho phép chỉnh sửa hoặc thu hồi tin nhắn.',
  'CHAT_DISABLED' => 'Tính năng trò chuyện hiện tạm tắt.',
  'CHAT_UPLOAD_LIMIT' => 'Đã vượt quá giới hạn tệp đính kèm cho tin nhắn.',
  'CHAT_IDEMPOTENCY_CONFLICT' => 'Tin nhắn này đã được gửi trước đó.',
  'VIDEO_NOT_ENABLED' =>
    'Phòng họp video tích hợp chưa được bật cho cuộc họp này.',
  'VIDEO_PROVIDER_TIMEOUT' || 'VIDEO_PROVIDER_UNAVAILABLE' =>
    'Dịch vụ phòng họp video đang tạm gián đoạn. Vui lòng thử lại sau ít phút.',
  'VIDEO_SESSION_ALREADY_ACTIVE' => 'Phòng họp video đã được mở trước đó.',
  'AI_UNAVAILABLE' =>
    'Trợ lý AI tạm thời không sẵn sàng. Vui lòng thử lại sau.',
  'AI_FEATURE_DISABLED' ||
  'FEATURE_DISABLED' => 'Tính năng này hiện chưa được kích hoạt trên hệ thống.',
  'AI_DAILY_QUOTA_EXCEEDED' =>
    'Bạn đã sử dụng hết hạn mức lượt gọi AI trong ngày hôm nay.',
  'AI_CONVERSATION_STALE' =>
    'Cuộc hội thoại AI đã cập nhật từ thiết bị khác. Vui lòng tải lại.',
  'AI_ATTACHMENTS_UNAVAILABLE' || 'AI_VISION_UNAVAILABLE' =>
    'Tính năng đọc tệp/ảnh đính kèm của AI đang tạm tắt.',
  'AI_REVIEW_DISABLED' ||
  'AI_REVIEW_UNAVAILABLE' => 'Chức năng rà soát AI hiện không khả dụng.',

  // Rate limit & service
  'RATE_LIMITED' ||
  'RATE_LIMIT_EXCEEDED' ||
  'CHAT_RATE_LIMITED' => 'Có quá nhiều yêu cầu. Vui lòng thử lại sau ít phút.',
  'SERVICE_UNAVAILABLE' =>
    'Dịch vụ tạm thời chưa sẵn sàng. Vui lòng thử lại sau ít phút.',
  _ => null,
};

String statusFallbackMessage(int status) => switch (status) {
  400 => 'Thông tin chưa hợp lệ. Vui lòng kiểm tra và thử lại.',
  401 => 'Thông tin đăng nhập không hợp lệ hoặc phiên đăng nhập đã hết hạn.',
  403 => 'Tài khoản không được phép thực hiện thao tác này.',
  404 => 'Không tìm thấy dữ liệu được yêu cầu.',
  409 => 'Dữ liệu đã thay đổi. Vui lòng tải lại trước khi tiếp tục.',
  413 => 'Tệp vượt quá dung lượng cho phép.',
  415 => 'Định dạng tệp không được hỗ trợ.',
  422 => 'Thao tác chưa đáp ứng điều kiện của hệ thống.',
  429 => 'Có quá nhiều yêu cầu. Vui lòng thử lại sau ít phút.',
  503 => 'Dịch vụ tạm thời chưa sẵn sàng. Vui lòng thử lại sau ít phút.',
  _ => 'Hệ thống chưa thể xử lý yêu cầu. Vui lòng thử lại.',
};

class V4ErrorMapper {
  static V4MappedError fromResponse(int statusCode, Uint8List bodyBytes) {
    final parsed = parseV4ApiError(statusCode, bodyBytes);
    var structured = const <ApiProblemBlocker>[];

    if (_parsedErrorStatuses.contains(statusCode) && bodyBytes.isNotEmpty) {
      try {
        final decoded = jsonDecode(
          utf8.decode(bodyBytes, allowMalformed: true),
        );
        if (decoded is Map<String, dynamic>) {
          structured = _extractStructuredBlockers(
            decoded['blockingRequirements'] ?? decoded['blockers'],
          );
        }
      } on FormatException {
        // Non-JSON responses fall back to safe HTTP status text.
      }
    }

    final combined = structured.isEmpty
        ? parsed.message
        : '${parsed.message} (${structured.map((b) => b.message).join('; ')})';
    return V4MappedError(
      message: combined,
      errorCode: parsed.errorCode,
      blockingRequirements: structured,
      fieldErrors: parsed.fieldErrors,
    );
  }

  static String? messageForCode(String? code) => mapV4ErrorCode(code);

  static String statusMessage(int status) => statusFallbackMessage(status);

  static List<ApiProblemBlocker> _extractStructuredBlockers(Object? raw) {
    if (raw is! List) return const [];
    final items = <ApiProblemBlocker>[];
    for (final entry in raw) {
      if (items.length >= 8) break;
      if (entry is Map) {
        final rawCode = '${entry['code'] ?? ''}'.trim().toUpperCase();
        final mapped = mapV4ErrorCode(rawCode.isEmpty ? null : rawCode);
        final rawText =
            '${entry['message'] ?? entry['reason'] ?? entry['label'] ?? ''}'
                .trim();
        final safe = mapped ?? _sanitizeText(rawText);
        if (safe != null) {
          items.add(
            ApiProblemBlocker(
              code: rawCode.isEmpty ? 'REQUIREMENT' : rawCode,
              message: safe,
            ),
          );
        }
      } else if (entry is String) {
        final trimmed = entry.trim();
        final safe =
            mapV4ErrorCode(trimmed.toUpperCase()) ?? _sanitizeText(trimmed);
        if (safe != null) {
          items.add(ApiProblemBlocker(code: 'REQUIREMENT', message: safe));
        }
      }
    }
    return List<ApiProblemBlocker>.unmodifiable(items);
  }
}

const _sensitivePatterns = <String>[
  'sql',
  'exception',
  'stacktrace',
  'stack_trace',
  'stack trace',
  'password=',
  'connection string',
  'system.',
  'microsoft.',
  'npgsql',
  'entityframework',
  'secret_internal',
  'at aipms.',
  'select *',
  'select ',
  'insert into ',
  'delete from ',
  'drop table ',
  'alter table ',
];

String? _sanitizeText(String raw) {
  if (raw.isEmpty || raw.length > 260) return null;
  if (_looksLikeInternalLeak(raw)) return null;
  return raw.replaceAll(RegExp(r'\s+'), ' ');
}

String? _parseBlockingRequirement(Object? entry) {
  if (entry is String) {
    final trimmed = entry.trim();
    if (trimmed.isEmpty || _looksLikeInternalLeak(trimmed)) return null;
    return mapV4ErrorCode(trimmed.toUpperCase()) ?? _sanitizeText(trimmed);
  }
  if (entry is! Map) return null;
  final rawCode = entry['code'];
  final code = rawCode is String ? rawCode.trim().toUpperCase() : null;
  final mapped = mapV4ErrorCode(code);
  if (mapped != null) return mapped;
  final rawMessage = entry['message'] ?? entry['reason'] ?? entry['label'];
  if (rawMessage is String) {
    return _sanitizeText(rawMessage.trim());
  }
  return null;
}

bool _looksLikeInternalLeak(String text) {
  final lower = text.toLowerCase();
  for (final token in _sensitivePatterns) {
    if (token == 'select ') {
      // Only treat as SQL leak when paired with FROM clause.
      if (lower.contains('select ') && lower.contains(' from ')) return true;
      continue;
    }
    if (lower.contains(token)) return true;
  }
  return false;
}
