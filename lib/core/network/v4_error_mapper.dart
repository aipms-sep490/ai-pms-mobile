import 'dart:convert';
import 'dart:typed_data';

class ApiProblemBlocker {
  const ApiProblemBlocker({required this.code, required this.message});

  final String code;
  final String message;
}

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

class V4ErrorMapper {
  static const _sensitivePatterns = <String>[
    'sql',
    'exception',
    'stacktrace',
    'stack trace',
    'password',
    'connection string',
    'system.',
    'microsoft.',
    'npgsql',
    'entityframework',
    'secret_internal',
    'select ',
    'insert ',
    'update ',
    'delete ',
  ];

  static V4MappedError fromResponse(int statusCode, Uint8List bodyBytes) {
    String? code;
    String? safeMessage;
    var blockers = const <ApiProblemBlocker>[];

    if (const {400, 403, 409, 422, 429, 503}.contains(statusCode) &&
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
          safeMessage = messageForCode(code);
          blockers = _extractBlockers(decoded['blockingRequirements']);
        }
      } on FormatException {
        // Non-JSON responses fall back to safe HTTP status text.
      }
    }

    final baseMessage = safeMessage ?? statusMessage(statusCode);
    final combined = blockers.isEmpty
        ? baseMessage
        : '$baseMessage (${blockers.map((b) => b.message).join('; ')})';
    return V4MappedError(
      message: combined,
      errorCode: code,
      blockingRequirements: blockers,
    );
  }

  static String? messageForCode(String? code) => switch (code) {
    'TASK_DEPENDENCY_BLOCKED' => 'Công việc còn phụ thuộc chưa hoàn tất. Kiểm tra các việc phụ thuộc trước khi tiếp tục.',
    'TASK_DEPENDENCY_IMPACT_PENDING' => 'Cần rà soát ảnh hưởng phụ thuộc của công việc trước khi chuyển trạng thái.',
    'TASK_REOPEN_REASON_REQUIRED' =>
      'Cần nhập lý do rõ ràng khi mở lại công việc đã hoàn thành.',
    'PROJECT_NOT_ACTIVE' => 'Đồ án hiện không cho phép thực hiện thao tác này.',
    'PROJECT_ARCHIVED' => 'Đồ án đã lưu trữ và chỉ ở chế độ xem.',
    'BLOCKER_REASON_TOO_SHORT' => 'Lý do bị chặn cần tối thiểu 15 ký tự để nhóm và giảng viên nắm rõ vướng mắc.',
    'EVIDENCE_REQUIRED' => 'Công việc gắn mốc kiểm tra cần có ít nhất một minh chứng hợp lệ (READY) trước khi chuyển sang Hoàn thành.',
    'INVALID_INITIAL_STATUS' =>
      'Trạng thái khởi tạo chỉ cho phép Cần làm hoặc Đang làm.',
    'REPORT_LOCKED' => 'Báo cáo tiến độ đã bị khóa và không thể chỉnh sửa.',
    'PEER_EVAL_REASON_TOO_SHORT' || 'PEER_EVALUATION_COMMENT_REQUIRED' =>
      'Mức đánh giá dưới 50% cần ghi lý do rõ ràng (tối thiểu 30 ký tự).',
    'PEER_EVALUATION_LOCKED' ||
    'PEER_ROUND_CLOSED' => 'Đợt đánh giá đồng đẳng đã khóa hoặc đã kết thúc.',
    'RESTORE_WINDOW_EXPIRED' => 'Đã quá thời gian hoàn tác xóa công việc.',
    'RESULT_NOT_PUBLISHED' => 'Kết quả đồ án chưa được công bố chính thức.',
    'ASSIGNMENT_REVOKED' =>
      'Phân công hoặc quyền truy cập mục này đã bị thu hồi.',
    'SCOPE_ACCESS_DENIED' ||
    'PROJECT_ACCESS_DENIED' ||
    'ACADEMIC_SCOPE_DENIED' =>
      'Tài khoản không có quyền truy cập trong phạm vi đồ án hoặc học kỳ này.',
    'STALE_CONCURRENCY_TOKEN' || 'CONCURRENCY_CONFLICT' =>
      'Dữ liệu đã thay đổi. Vui lòng tải lại trước khi tiếp tục.',
    'GATE_3_NOT_PASSED' =>
      'Chưa thể tiếp tục vì đồ án chưa vượt qua mốc kiểm tra Gate 3.',
    'UNRESOLVED_CRITICAL_COMMENTS' =>
      'Còn nhận xét mức nghiêm trọng chưa được xử lý.',
    'ACADEMIC_PROFILE_LOCKED' =>
      'Hồ sơ học vụ đã bị khóa và không thể chỉnh sửa.',
    'RESTRICTED_DELETE' =>
      'Không thể xóa mục này vì đang được liên kết bởi dữ liệu khác.',
    'INVALID_CATEGORY_FOR_MAJOR' =>
      'Danh mục đề tài không phù hợp với chuyên ngành của đồ án.',
    'INVALID_SPECIALIZATION_FOR_SCOPE' =>
      'Chuyên ngành hẹp không thuộc phạm vi ngành hiện tại.',
    'ACTION_ITEM_IMMUTABLE' || 'ACTION_ITEM_ALREADY_CLOSED' =>
      'Mục hành động đã kết thúc và không thể thay đổi trạng thái.',
    'INVALID_SOURCE_TYPE' || 'SOURCE_REQUIRED' =>
      'Mục hành động cần gắn với một cuộc họp hoặc báo cáo tiến độ hợp lệ.',
    'MEETING_CANCELLED' => 'Cuộc họp này đã bị hủy.',
    'FILE_TOO_LARGE' => 'Tệp vượt quá dung lượng cho phép.',
    'UNSUPPORTED_MEDIA_TYPE' ||
    'INVALID_FILE_TYPE' => 'Định dạng tệp không được hỗ trợ.',
    'RATE_LIMIT_EXCEEDED' =>
      'Có quá nhiều yêu cầu. Vui lòng thử lại sau ít phút.',
    'SERVICE_UNAVAILABLE' =>
      'Dịch vụ tạm thời chưa sẵn sàng. Vui lòng thử lại sau ít phút.',
    _ => null,
  };

  static String statusMessage(int status) => switch (status) {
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

  static List<ApiProblemBlocker> _extractBlockers(Object? raw) {
    if (raw is! List) return const [];
    final items = <ApiProblemBlocker>[];
    for (final entry in raw) {
      if (items.length >= 5) break;
      if (entry is Map) {
        final rawCode = '${entry['code'] ?? ''}'.trim().toUpperCase();
        final mapped = messageForCode(rawCode.isEmpty ? null : rawCode);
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
        final upper = trimmed.toUpperCase();
        final safe = messageForCode(upper) ?? _sanitizeText(trimmed);
        if (safe != null) {
          items.add(ApiProblemBlocker(code: 'REQUIREMENT', message: safe));
        }
      }
    }
    return List<ApiProblemBlocker>.unmodifiable(items);
  }

  static String? _sanitizeText(String raw) {
    if (raw.isEmpty || raw.length > 220) return null;
    final lower = raw.toLowerCase();
    for (final token in _sensitivePatterns) {
      if (lower.contains(token)) return null;
    }
    return raw.replaceAll(RegExp(r'\s+'), ' ');
  }
}
