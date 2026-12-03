import 'dart:convert';
import 'dart:typed_data';

/// Structured result of parsing an HTTP error response from the AI-PMS V4 backend.
/// Never leaks raw stack traces, SQL errors, or untrusted provider internals.
class ParsedApiError {
  const ParsedApiError({
    required this.message,
    this.errorCode,
    this.blockingRequirements = const [],
  });

  final String message;
  final String? errorCode;
  final List<String> blockingRequirements;
}

ParsedApiError parseV4ApiError(int statusCode, Uint8List bodyBytes) {
  String? code;
  String? safeMessage;
  final blockers = <String>[];

  if (const {400, 403, 404, 409, 413, 422}.contains(statusCode) &&
      bodyBytes.isNotEmpty) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is Map<String, dynamic>) {
        final rawCode = decoded['code'] ?? decoded['errorCode'];
        if (rawCode is String && rawCode.trim().isNotEmpty) {
          code = rawCode.trim().toUpperCase();
        }
        safeMessage = mapV4ErrorCode(code);
        final rawBlockers = decoded['blockingRequirements'];
        if (rawBlockers is List) {
          for (final entry in rawBlockers) {
            final parsed = _parseBlockingRequirement(entry);
            if (parsed != null && !blockers.contains(parsed)) {
              blockers.add(parsed);
            }
          }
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
  );
}

String? mapV4ErrorCode(String? code) => switch (code) {
  // Existing tested task/report/peer-eval workflow codes
  'TASK_DEPENDENCY_BLOCKED' => 'Công việc còn phụ thuộc chưa hoàn tất. Kiểm tra các việc phụ thuộc trước khi tiếp tục.',
  'TASK_DEPENDENCY_IMPACT_PENDING' => 'Cần rà soát ảnh hưởng phụ thuộc của công việc trước khi chuyển trạng thái.',
  'PROJECT_NOT_ACTIVE' => 'Đồ án hiện không cho phép thực hiện thao tác này.',
  'BLOCKER_REASON_TOO_SHORT' => 'Lý do bị chặn cần tối thiểu 15 ký tự để nhóm và giảng viên nắm rõ vướng mắc.',
  'EVIDENCE_REQUIRED' => 'Công việc gắn mốc kiểm tra cần có ít nhất một minh chứng hợp lệ (READY) trước khi chuyển sang Hoàn thành.',
  'INVALID_INITIAL_STATUS' =>
    'Trạng thái khởi tạo chỉ cho phép Cần làm hoặc Đang làm.',
  'REPORT_LOCKED' => 'Báo cáo tiến độ đã bị khóa và không thể chỉnh sửa.',
  'PEER_EVAL_REASON_TOO_SHORT' ||
  'PEER_EVALUATION_COMMENT_REQUIRED' ||
  'LOW_RATING_COMMENT_REQUIRED' =>
    'Mức đánh giá dưới 50% cần ghi lý do rõ ràng (tối thiểu 30 ký tự).',
  'RESTORE_WINDOW_EXPIRED' => 'Đã quá thời gian hoàn tác xóa công việc.',

  // V4 Academic Policy, Scope & Concurrency Codes
  'RESULT_NOT_PUBLISHED' => 'Kết quả học phần chưa được công bố chính thức.',
  'ASSIGNMENT_REVOKED' =>
    'Phân công của bạn đối với đồ án hoặc phiên này đã bị thu hồi.',
  'SCOPE_ACCESS_DENIED' =>
    'Bạn không thuộc phạm vi chuyên ngành hoặc quyền truy cập nội dung này.',
  'EVALUATOR_ROLE_CONFLICT' => 'Xung đột vai trò học vụ (GVHD không thể chấm phản biện hoặc hội đồng cho cùng đồ án).',
  'REGISTRATION_WINDOW_CLOSED' => 'Cổng đăng ký của học kỳ hiện đã đóng.',
  'STALE_CONCURRENCY_TOKEN' || 'CONCURRENCY_CONFLICT' =>
    'Dữ liệu đã thay đổi. Vui lòng tải lại trước khi tiếp tục.',
  'GATE_3_NOT_PASSED' =>
    'Đồ án cần đạt cổng kiểm duyệt Gate 3 trước khi khóa hồ sơ bàn giao Final.',
  'GATE_NOT_PASSED' => 'Cổng kiểm duyệt trước đó chưa đạt yêu cầu.',
  'GATE_IMMUTABLE_LOCKED' =>
    'Cổng kiểm duyệt này đã được khóa cố định và không thể chỉnh sửa.',
  'GATE_WINDOW_CLOSED' =>
    'Cửa sổ nộp minh chứng cho cổng kiểm duyệt này hiện đã đóng.',
  'UNRESOLVED_CRITICAL_COMMENTS' =>
    'Còn nhận xét mức Nghiêm trọng (CRITICAL) chưa được giải quyết.',
  'ACADEMIC_PROFILE_LOCKED' => 'Hồ sơ học vụ đã được xác minh và khóa cố định.',
  'INVALID_SPECIALIZATION_FOR_SCOPE' =>
    'Chuyên ngành hẹp không thuộc phạm vi ngành hoặc bộ môn của bạn.',
  'TASK_REOPEN_REASON_REQUIRED' =>
    'Cần nhập lý do khi mở lại hoặc hủy công việc đã hoàn thành.',
  'TASK_ASSIGNEES_LOCKED' => 'Không thể thay đổi người phụ trách khi công việc đang Đang duyệt, Hoàn thành hoặc Đã hủy.',
  'PROJECT_ARCHIVED' => 'Đồ án thuộc học kỳ đã lưu trữ (chỉ đọc).',
  'RESTRICTED_DELETE' =>
    'Dữ liệu đang được liên kết trong tiến trình học vụ nên không thể xóa.',
  'INVALID_CATEGORY_FOR_MAJOR' =>
    'Danh mục công việc không khớp chuyên ngành được chọn.',
  'INCOMPLETE_SCORES' =>
    'Chưa hoàn tất đủ điểm quá trình 20% bắt buộc cho các thành viên.',
  'FINAL_LOCK_PENDING' =>
    'Hồ sơ bàn giao Final đang chờ Giảng viên hướng dẫn chính ký khóa.',
  'COLD_PACKAGE_INCOMPLETE' =>
    'Gói hồ sơ kiểm tra (Cold) chưa đủ các minh chứng bắt buộc.',
  'FINAL_PACKAGE_REQUIRED' =>
    'Cần hoàn tất gói hồ sơ bàn giao Final trước khi thực hiện bước này.',
  'MEETING_NOTES_LOCKED' => 'Biên bản cuộc họp đã được khóa cố định.',
  'PRIMARY_SUPERVISOR_REQUIRED' =>
    'Thao tác này chỉ dành cho Giảng viên hướng dẫn chính.',
  'REASON_REQUIRED' => 'Vui lòng nhập lý do trước khi xác nhận thao tác.',
  'APPEAL_WINDOW_CLOSED' =>
    'Cửa sổ gửi hoặc rút yêu cầu phúc khảo hiện đã đóng.',
  'APPEAL_NOT_PENDING' => 'Yêu cầu phúc khảo không còn ở trạng thái chờ xử lý.',
  'APPEAL_DUPLICATE' => 'Đã tồn tại yêu cầu phúc khảo cho nội dung này.',
  'APPEAL_STALE' => 'Yêu cầu phúc khảo đã thay đổi. Vui lòng tải lại.',
  'APPEAL_POLICY_REQUIRED' => 'Học kỳ này chưa cấu hình chính sách phúc khảo.',
  'DEFENSE_ABSENCE_NOT_FOUND' => 'Không tìm thấy bản ghi vắng mặt bảo vệ.',
  'ADMIN_NOT_ACADEMIC_AUTHORITY' =>
    'Quản trị viên hệ thống không thực hiện nghiệp vụ học vụ.',
  'EVALUATION_ALREADY_STARTED' =>
    'Phiên chấm đánh giá đã bắt đầu nên không thể thay đổi.',
  'UPLOAD_TOO_LARGE' => 'Tệp vượt quá dung lượng cho phép.',
  'FILE_QUARANTINED' =>
    'Tệp đang được cách ly kiểm tra bảo mật nên chưa thể tải xuống.',
  'ACTION_ITEM_LOCKED' || 'INVALID_ACTION_ITEM_TRANSITION' =>
    'Việc cần làm đã hoàn thành hoặc đã hủy nên không thể đổi trạng thái.',
  _ => null,
};

String statusFallbackMessage(int status) => switch (status) {
  400 => 'Thông tin chưa hợp lệ. Vui lòng kiểm tra và thử lại.',
  401 => 'Thông tin đăng nhập không hợp lệ hoặc phiên đăng nhập đã hết hạn.',
  403 => 'Tài khoản không được phép thực hiện thao tác này.',
  404 => 'Không tìm thấy dữ liệu được yêu cầu.',
  409 => 'Dữ liệu đã thay đổi. Vui lòng tải lại trước khi tiếp tục.',
  413 => 'Tệp vượt quá dung lượng cho phép.',
  422 => 'Thao tác chưa đáp ứng điều kiện của hệ thống.',
  429 => 'Có quá nhiều yêu cầu. Vui lòng thử lại sau ít phút.',
  _ => 'Hệ thống chưa thể xử lý yêu cầu. Vui lòng thử lại.',
};

String? _parseBlockingRequirement(Object? entry) {
  if (entry is String) {
    final trimmed = entry.trim();
    if (trimmed.isEmpty || _looksLikeInternalLeak(trimmed)) return null;
    return mapV4ErrorCode(trimmed.toUpperCase()) ?? trimmed;
  }
  if (entry is! Map<String, dynamic>) return null;
  final rawCode = entry['code'];
  final code = rawCode is String ? rawCode.trim().toUpperCase() : null;
  final mapped = mapV4ErrorCode(code);
  if (mapped != null) return mapped;
  final rawMessage = entry['message'];
  if (rawMessage is String) {
    final trimmed = rawMessage.trim();
    if (trimmed.isNotEmpty && !_looksLikeInternalLeak(trimmed)) {
      return trimmed;
    }
  }
  return null;
}

bool _looksLikeInternalLeak(String text) {
  final lower = text.toLowerCase();
  return lower.contains('exception') ||
      lower.contains('stacktrace') ||
      lower.contains('stack_trace') ||
      lower.contains('sql') ||
      lower.contains('npgsql') ||
      lower.contains('system.') ||
      lower.contains('secret_internal') ||
      lower.contains('at aipms.') ||
      lower.contains('select ') ||
      lower.contains('insert into ');
}
