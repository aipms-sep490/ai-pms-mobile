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
  });

  final String message;
  final String? errorCode;
  final List<ApiProblemBlocker> blockingRequirements;
}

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

ParsedApiError parseV4ApiError(int statusCode, Uint8List bodyBytes) {
  String? code;
  String? safeMessage;
  final blockers = <String>[];

  if (const {400, 403, 404, 409, 413, 422, 429, 503}.contains(statusCode) &&
      bodyBytes.isNotEmpty) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes, allowMalformed: true));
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
  // Task, report & peer-eval workflow codes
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
  'PEER_EVALUATION_LOCKED' ||
  'PEER_ROUND_CLOSED' => 'Đợt đánh giá đồng đẳng đã khóa hoặc đã kết thúc.',
  'RESTORE_WINDOW_EXPIRED' => 'Đã quá thời gian hoàn tác xóa công việc.',

  // V4 Academic Policy, Scope & Concurrency Codes
  'RESULT_NOT_PUBLISHED' => 'Kết quả học phần chưa được công bố chính thức.',
  'ASSIGNMENT_REVOKED' =>
    'Phân công của bạn đối với đồ án hoặc phiên này đã bị thu hồi.',
  'SCOPE_ACCESS_DENIED' || 'PROJECT_ACCESS_DENIED' || 'ACADEMIC_SCOPE_DENIED' =>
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
  'MEETING_CANCELLED' => 'Cuộc họp này đã bị hủy.',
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
  'UPLOAD_TOO_LARGE' || 'FILE_TOO_LARGE' => 'Tệp vượt quá dung lượng cho phép.',
  'UNSUPPORTED_MEDIA_TYPE' ||
  'INVALID_FILE_TYPE' => 'Định dạng tệp không được hỗ trợ.',
  'FILE_QUARANTINED' =>
    'Tệp đang được cách ly kiểm tra bảo mật nên chưa thể tải xuống.',
  'ACTION_ITEM_LOCKED' ||
  'ACTION_ITEM_IMMUTABLE' ||
  'ACTION_ITEM_ALREADY_CLOSED' ||
  'INVALID_ACTION_ITEM_TRANSITION' =>
    'Việc cần làm đã hoàn thành hoặc đã hủy nên không thể đổi trạng thái.',
  'INVALID_SOURCE_TYPE' || 'SOURCE_REQUIRED' =>
    'Mục hành động cần gắn với một cuộc họp hoặc báo cáo tiến độ hợp lệ.',
  'RATE_LIMIT_EXCEEDED' =>
    'Có quá nhiều yêu cầu. Vui lòng thử lại sau ít phút.',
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
  422 => 'Thao tác chưa đáp ứng điều kiện của hệ thống.',
  429 => 'Có quá nhiều yêu cầu. Vui lòng thử lại sau ít phút.',
  503 => 'Dịch vụ tạm thời chưa sẵn sàng. Vui lòng thử lại sau ít phút.',
  _ => 'Hệ thống chưa thể xử lý yêu cầu. Vui lòng thử lại.',
};

class V4ErrorMapper {
  static V4MappedError fromResponse(int statusCode, Uint8List bodyBytes) {
    String? code;
    String? safeMessage;
    var blockers = const <ApiProblemBlocker>[];

    if (const {400, 403, 404, 409, 413, 422, 429, 503}.contains(statusCode) &&
        bodyBytes.isNotEmpty) {
      try {
        final decoded = jsonDecode(
          utf8.decode(bodyBytes, allowMalformed: true),
        );
        if (decoded is Map<String, dynamic>) {
          final rawCode = decoded['code'] ?? decoded['errorCode'];
          if (rawCode is String && rawCode.trim().isNotEmpty) {
            code = rawCode.trim().toUpperCase();
          }
          safeMessage = mapV4ErrorCode(code);
          blockers = _extractStructuredBlockers(
            decoded['blockingRequirements'],
          );
        }
      } on FormatException {
        // Non-JSON responses fall back to safe HTTP status text.
      }
    }

    final baseMessage = safeMessage ?? statusFallbackMessage(statusCode);
    final combined = blockers.isEmpty
        ? baseMessage
        : '$baseMessage (${blockers.map((b) => b.message).join('; ')})';
    return V4MappedError(
      message: combined,
      errorCode: code,
      blockingRequirements: blockers,
    );
  }

  static String? messageForCode(String? code) => mapV4ErrorCode(code);

  static String statusMessage(int status) => statusFallbackMessage(status);

  static List<ApiProblemBlocker> _extractStructuredBlockers(Object? raw) {
    if (raw is! List) return const [];
    final items = <ApiProblemBlocker>[];
    for (final entry in raw) {
      if (items.length >= 5) break;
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
  'password',
  'connection string',
  'system.',
  'microsoft.',
  'npgsql',
  'entityframework',
  'secret_internal',
  'at aipms.',
  'select ',
  'insert ',
  'update ',
  'delete ',
];

String? _sanitizeText(String raw) {
  if (raw.isEmpty || raw.length > 220) return null;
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
    if (lower.contains(token)) return true;
  }
  return false;
}
