import '../network/v4_error_mapper.dart';

/// Centralized Vietnamese display humanizer so raw backend enum codes,
/// workflow blocker identifiers, and LLM technical keys never leak into UI.
final RegExp _rawUpperSnakeRe = RegExp(
  r'^[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+(?::[A-Za-z0-9:_-]+)?$',
);

/// Translates any backend blocker code (including `CODE:suffix` forms) into
/// natural, actionable FPTU V5.2 Vietnamese.
String humanizeBlockerCode(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';

  // Split optional suffix like `REQUIRED_DELIVERABLE_MISSING:42`.
  final colonIdx = trimmed.indexOf(':');
  final baseCode = (colonIdx > 0 ? trimmed.substring(0, colonIdx) : trimmed)
      .trim()
      .toUpperCase();
  final suffix = colonIdx > 0 ? trimmed.substring(colonIdx + 1).trim() : '';

  final mapped = _blockerCodeDictionary[baseCode] ?? mapV4ErrorCode(baseCode);
  if (mapped != null) {
    if (suffix.isNotEmpty && _isHumanReadableSuffix(suffix)) {
      return '$mapped ($suffix)';
    }
    return mapped;
  }

  // Fallback for unknown UPPER_SNAKE_CASE codes so raw tokens never appear.
  if (_rawUpperSnakeRe.hasMatch(trimmed)) {
    return 'Còn điều kiện nghiệp vụ chưa đáp ứng. Vui lòng kiểm tra danh mục hồ sơ và trạng thái các Chặng.';
  }

  // Already a descriptive message — sanitize any embedded raw technical codes.
  return humanizeDisplayText(trimmed);
}

bool _isHumanReadableSuffix(String suffix) {
  // Suppress raw numeric DB IDs like `:42` or `:12:305` from user-facing banners.
  if (RegExp(r'^[\d:_-]+$').hasMatch(suffix)) return false;
  return suffix.length <= 24;
}

const Map<String, String> _blockerCodeDictionary = {
  // V5.2 FPTU Edition blockers
  'FEATURE_DECOMMISSIONED_V5':
      'Tính năng này đã ngừng áp dụng theo quy chế FPTU V5.2.',
  'PEER_VOTING_REQUIRED': 'Cần hoàn tất Đánh giá chéo (Champion Box Voting) sau Mốc 4 trước khi gửi gói cuối kỳ.',
  'MENTOR_MKT_REVIEW_REQUIRED': 'Cần Mentor MKT xác nhận phần MKT đạt trước khi GVHD Chính xác nhận phiên bản cuối.',
  'BOX_VOTING_SUM_INVALID':
      'Tổng phân bổ quỹ phải tròn 100 điểm và bầu đúng 1 thành viên Champion.',
  'MAJOR_QUOTA_FULL': 'Chuyên ngành này đã đủ số lượng thành viên cho phép.',
  'DEFENSE_NOT_ELIGIBLE': 'Đồ án chưa đủ điều kiện bảo vệ sau Chặng 3.',

  // V5.3 Seamless Execution blockers
  'BROADCAST_PROJECT_OUT_OF_SCOPE':
      'Có đồ án nằm ngoài phạm vi hướng dẫn đang hoạt động của giảng viên.',
  'ANNOTATION_ALREADY_PUBLISHED':
      'Điểm nhận xét đã công bố nên không thể sửa nội dung gốc.',
  'CHAT_MESSAGE_NOT_PROMOTABLE': 'Tin nhắn này không đủ điều kiện chuyển thành công việc, quyết định hoặc minh chứng.',
  'WEEKLY_FOCUS_LIMIT_EXCEEDED': 'Đã đạt giới hạn công việc trọng tâm trong tuần (tối đa 5 việc sinh viên / 7 việc tổng cộng).',
  'STREAM_PDF_UNSUPPORTED':
      'Định dạng tệp không hỗ trợ chuyển đổi xem PDF trực tuyến.',
  'OFFICE_PDF_PREVIEW_DISABLED':
      'Dịch vụ xem trước PDF trực tuyến tạm thời chưa khả dụng.',
  'ACADEMIC_PROFILE_NOT_VERIFIED':
      'Hồ sơ học vụ đang chờ Khoa / Bộ môn xác minh.',
  'STUDENT_PROFILE_INELIGIBLE':
      'Hồ sơ sinh viên chưa đầy đủ phạm vi Khoa / Chuyên ngành hợp lệ.',

  // Final submission & confirmation rules
  'GATE_3_NOT_PASSED': 'Đồ án chưa đạt Chặng 3 (cần trạng thái Đạt).',
  'REVIEW_GATE_3_NOT_PASSED': 'Đồ án chưa đạt Chặng 3 (cần trạng thái Đạt).',
  'FINAL_SUBMISSION_PERIOD_REQUIRED': 'Học kỳ hiện chưa mở đợt nộp hồ sơ cuối kỳ. Vui lòng chờ Bộ môn mở cửa sổ nộp.',
  'DRAFT_REQUIRED': 'Nhóm chưa tạo bản nháp gói bàn giao cuối kỳ.',
  'REQUIREMENTS_NOT_CONFIGURED':
      'Đợt đồ án chưa được Bộ môn cấu hình danh mục yêu cầu hồ sơ nộp cuối kỳ.',
  'EMPTY_PACKAGE': 'Gói hồ sơ bàn giao hiện đang trống. Cần đính kèm ít nhất một sản phẩm hợp lệ.',
  'LEADER_REQUIRED':
      'Chỉ Trưởng nhóm mới có quyền gửi duyệt hoặc nộp hồ sơ này.',
  'PROJECT_NOT_ACTIVE': 'Đồ án chưa ở trạng thái Đang thực hiện nên tạm khóa các thao tác nộp bài.',
  'ACADEMIC_SCOPE_INACTIVE':
      'Phạm vi học kỳ hoặc đợt đồ án hiện không còn hoạt động.',
  'SEMESTER_CLOSED': 'Học kỳ hiện tại đã đóng.',
  'PERIOD_INACTIVE': 'Đợt đồ án hiện không ở trạng thái hoạt động.',
  'WINDOW_NOT_STARTED': 'Cửa sổ nộp hồ sơ chưa đến thời điểm mở.',
  'WINDOW_CLOSED': 'Cửa sổ nộp hồ sơ đã đóng.',
  'AMBIGUOUS_FINAL_SUBMISSION_WINDOW': 'Hệ thống ghi nhận nhiều cửa sổ nộp cuối kỳ trùng lặp. Vui lòng liên hệ Bộ môn.',
  'ALREADY_SUBMITTED': 'Gói hồ sơ cuối kỳ đã được nộp trước đó.',
  'VERSION_NOT_IN_PROJECT':
      'Có phiên bản tệp đính kèm không thuộc đồ án hiện tại.',
  'DUPLICATE_DELIVERABLE_VERSION':
      'Gói hồ sơ đang chứa phiên bản sản phẩm bàn giao bị trùng lặp.',
  'VERSION_INELIGIBLE':
      'Có phiên bản sản phẩm chưa đủ điều kiện đưa vào gói bàn giao cuối kỳ.',
  'FILE_CONTENT_INVALID':
      'Có tệp đính kèm không hợp lệ hoặc chưa vượt qua kiểm tra bảo mật.',
  'REQUIRED_DELIVERABLE_MISSING':
      'Còn sản phẩm bàn giao bắt buộc chưa được tải lên hoặc gắn vào gói nộp.',
  'FINAL_LOCK_PENDING':
      'Gói bàn giao cuối kỳ đang chờ Giảng viên hướng dẫn chính xác nhận.',
  'LEGACY_ONE_STEP_FINAL_LOCK_DISABLED': 'Hệ thống áp dụng quy trình xác nhận cuối kỳ theo từng bước (Nhóm gửi → Mentor MKT kiểm tra nếu có → GVHD Chính xác nhận).',
  'FINAL_PACKAGE_REQUIRED':
      'Cần hoàn tất gói hồ sơ bàn giao cuối kỳ trước khi thực hiện bước này.',
  'PROJECT_READ_ONLY':
      'Đồ án đang ở chế độ chỉ đọc nên không thể thay đổi hồ sơ.',

  // Stage & Review blockers
  'UNRESOLVED_CRITICAL_COMMENTS':
      'Vẫn còn nhận xét mức Nghiêm trọng chưa được xử lý dứt điểm.',
  'INTEGRATION_DELIVERABLE_REQUIRED':
      'Đồ án liên ngành cần bổ sung ít nhất 1 sản phẩm tích hợp (IT–MKT).',
  'ATTRIBUTION_LIMITS_REQUIRED':
      'Đồ án Marketing cần khai báo đầy đủ giới hạn quy kết dữ liệu.',
  'DEFENSE_COMMITTEE_REQUIRED':
      'Cần hoàn tất đề xuất Hội đồng bảo vệ trước khi thực hiện bước này.',
  'COUNCIL_QUORUM_UNMET':
      'Chưa đủ số lượng thành viên Hội đồng tối thiểu theo quy chế.',
  'TASK_APPROVAL_MANAGER_REQUIRED': 'Chỉ Trưởng nhóm hoặc GVHD chính mới được chốt Hoàn thành. Vui lòng chuyển sang Chờ nghiệm thu.',
  'TASK_CRITERIA_INCOMPLETE': 'Cần hoàn tất toàn bộ tiêu chí nghiệm thu của công việc trước khi chốt Hoàn thành.',
};

/// Translates task/milestone dependency types (`FINISH_TO_START`, etc.).
String humanizeDependencyType(String raw) => switch (raw.trim().toUpperCase()) {
  'FINISH_TO_START' => 'Hoàn thành trước khi bắt đầu',
  'START_TO_START' => 'Bắt đầu song song cùng nhau',
  'FINISH_TO_FINISH' => 'Hoàn thành cùng nhau',
  'START_TO_FINISH' => 'Bắt đầu trước khi hoàn thành',
  '' => 'Phụ thuộc tiến độ',
  _ => 'Phụ thuộc tiến độ',
};

/// Translates defense mock question categories to natural Vietnamese.
String humanizeDefenseCategory(String raw) {
  final normalized = raw.trim().toUpperCase();
  return switch (normalized) {
    'ARCHITECTURE' || 'SYSTEM_ARCHITECTURE' => 'Kiến trúc hệ thống',
    'TECHNICAL' || 'TECH' => 'Kỹ thuật triển khai',
    'SECURITY' => 'Bảo mật & an toàn',
    'DATA' || 'DATABASE' || 'ANALYTICS' => 'Dữ liệu & đo lường',
    'INTEGRATION' || 'INTERDISCIPLINARY' => 'Tích hợp liên ngành',
    'MARKETING' || 'GROWTH' || 'CAMPAIGN' => 'Chiến lược Marketing',
    'BUSINESS' || 'PRODUCT' || 'VALUE' => 'Sản phẩm & giá trị',
    'TESTING' || 'QA' || 'QUALITY' => 'Kiểm thử & chất lượng',
    'PROCESS' || 'TEAMWORK' || 'MANAGEMENT' => 'Quy trình & phối hợp',
    'EXPERIMENT' || 'AB_TEST' => 'Thử nghiệm & đánh giá',
    'ETHICS' || 'COMPLIANCE' || 'POLICY' => 'Quy chế & tuân thủ',
    'GENERAL' || '' => 'Câu hỏi tổng hợp',
    _ =>
      _rawUpperSnakeRe.hasMatch(normalized)
          ? 'Phản biện chuyên môn'
          : raw.trim(),
  };
}

/// Sanitizes technical enum tokens, backend status tags, and LLM field names
/// inside descriptive Vietnamese strings (Pre-flight, Defense weaknesses,
/// Notifications) while preserving readability and V5.2 terminology.
String humanizeDisplayText(String raw) {
  var text = humanizeStageTitle(raw.trim());
  if (text.isEmpty) return text;

  // 1. Replace parenthetical raw codes cleanly.
  text = text
      .replaceAll(RegExp(r'\s*\(GATE_3_NOT_PASSED\)'), '')
      .replaceAll(RegExp(r'\s*\(POL-05\s*/\s*INTEGRATION\)'), ' (liên ngành)')
      .replaceAll(RegExp(r'\s*\(requiredCount\)'), '')
      .replaceAll(RegExp(r'\s*\(hasDraft\)'), '')
      .replaceAll(RegExp(r'\s*\(hasDraft\s*=\s*false\)'), '')
      .replaceAll(RegExp(r'\s*\(hasDraft\s*=\s*true\)'), '')
      .replaceAll(RegExp(r'\s*\(Pre-Defense Lock\)', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\(IN_REVIEW\)'), '')
      .replaceAll(RegExp(r'\s*\(DONE\)'), '')
      .replaceAll(RegExp(r'\s*\(PASSED\)'), '')
      .replaceAll(RegExp(r'\s*\(CRITICAL\)'), '');

  // 2. Replace raw camelCase / snake_case LLM variable snippets cleanly.
  text = text
      .replaceAllMapped(
        RegExp(r'missingCount\s*=\s*(\d+)'),
        (m) => 'số mục còn thiếu: ${m.group(1)}',
      )
      .replaceAll(RegExp(r'\bmissingCount\b'), 'số mục còn thiếu')
      .replaceAll(RegExp(r'\brequiredCount\b'), 'yêu cầu bắt buộc')
      .replaceAll(RegExp(r'\bhasDraft\s*=\s*false\b'), 'chưa có bản nháp')
      .replaceAll(RegExp(r'\bhasDraft\s*=\s*true\b'), 'đã có bản nháp')
      .replaceAll(RegExp(r'\bFINAL_SUBMISSION\b'), 'bàn giao cuối kỳ')
      .replaceAll(RegExp(r'\bINTEGRATION\b'), 'tích hợp liên ngành')
      .replaceAll(RegExp(r'\bScanStatus\s*=\s*READY\b'), 'hợp lệ')
      .replaceAll(RegExp(r'\bWAIVED_WITHDRAWN\b'), 'được miễn / đã rút')
      .replaceAll(
        RegExp(r'\bUNRESOLVED_CRITICAL_COMMENTS\b'),
        'nhận xét nghiêm trọng chưa xử lý',
      )
      .replaceAll(RegExp(r'\bCOMMON\b'), 'chung')
      .replaceAll(RegExp(r'\bMAJOR_SPECIFIC\b'), 'theo chuyên ngành');

  // 3. Replace standalone uppercase workflow status tokens in prose.
  const statusMap = <String, String>{
    'PLANNED': 'Chưa mở',
    'PASSED': 'Đạt',
    'FAILED': 'Chưa đạt',
    'BLOCKED': 'Đang bị chặn',
    'IN_REVIEW': 'Chờ nghiệm thu',
    'IN_PROGRESS': 'Đang thực hiện',
    'TODO': 'Chưa làm',
    'OPEN': 'Đang mở',
    'LOCKED': 'Đã xác nhận',
    'PENDING_MENTOR_CHECK': 'Chờ Mentor MKT kiểm tra',
    'PENDING_SUPERVISOR_LOCK': 'Chờ GVHD Xác nhận',
    'ELIGIBLE': 'Đủ điều kiện bảo vệ',
    'NOT_ELIGIBLE': 'Chưa đủ điều kiện',
    'SECOND_DEFENSE': 'Bảo vệ lần 2',
    'EXEMPT': 'Miễn đánh giá chéo',
    'COMPLETE_SECTION': 'Đầy đủ mục',
    'NEEDS_REVIEW': 'Cần rà soát thêm',
    'NOT_FOUND': 'Chưa thấy',
    'ACTIVE': 'Đang hoạt động',
    'DONE': 'Hoàn thành',
    'CRITICAL': 'Nghiêm trọng',
    'WEEKLY': 'tuần',
    'BIWEEKLY': '2 tuần',
    'MONTHLY': 'tháng',
    'AD_HOC': 'đột xuất',
    'MILESTONE': 'mốc tiến độ',
    'HIGH_DISCREPANCY': 'Chênh lệch lớn',
    'LOW_PARTICIPATION': 'Ít tham gia',
    'UNANIMOUS_OUTLIER': 'Điểm lệch bất thường',
    'SELF_BIAS': 'Tự đánh giá cao bất thường',
    'FLAT_DISTRIBUTION': 'Chia đều đồng loạt',
    'CONCENTRATED_ALLOCATION': 'Phân bổ dồn điểm',
  };
  for (final entry in statusMap.entries) {
    text = text.replaceAll(RegExp('\\b${entry.key}\\b'), entry.value);
  }
  text = text
      .replaceAll(
        RegExp(r'\bAction\s+Items?\b', caseSensitive: false),
        'Việc cần làm',
      )
      .replaceAll(
        RegExp(r'\bMeeting\s+AI\s+Copilot\b', caseSensitive: false),
        'Trợ lý họp AI',
      );

  // 4. Clean double spaces or empty parentheses left after cleanup.
  text = text
      .replaceAll(RegExp(r'\(\s*\)'), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .replaceAllMapped(RegExp(r'\s+([.,;:])'), (m) => m.group(1)!)
      .trim();
  return text;
}

/// Translates Box Voting anomaly flag codes (e.g. `HIGH_DISCREPANCY`) into
/// clear, natural FPTU Vietnamese for lecturer/department comparison tables.
String humanizeBoxVotingAnomaly(String raw) {
  final code = raw.trim().toUpperCase();
  return switch (code) {
    'HIGH_DISCREPANCY' || 'DISCREPANCY_HIGH' => 'Chênh lệch lớn',
    'HIGH_SYSTEM_LOW_PEER' => 'Tiến độ cao · Đánh giá chéo thấp',
    'LOW_SYSTEM_HIGH_PEER' => 'Tiến độ thấp · Đánh giá chéo cao',
    'MODERATE_DISCREPANCY' => 'Chênh lệch vừa',
    'LOW_PARTICIPATION' => 'Ít tham gia',
    'UNANIMOUS_OUTLIER' || 'OUTLIER' => 'Điểm lệch bất thường',
    'SELF_BIAS' || 'SELF_INFLATION' => 'Tự đánh giá cao bất thường',
    'FLAT_DISTRIBUTION' || 'EQUAL_SPLIT' => 'Chia đều đồng loạt',
    'CONCENTRATED_ALLOCATION' => 'Phân bổ dồn điểm',
    'LOW_SCORE_NO_JUSTIFICATION' => 'Điểm thấp thiếu giải trình',
    'MISSING_PEER_VOTES' => 'Thiếu phiếu đánh giá',
    '' => 'Cần xem thêm',
    _ =>
      _rawUpperSnakeRe.hasMatch(code)
          ? 'Cần đối chiếu thêm'
          : humanizeDisplayText(raw),
  };
}

/// Normalizes legacy stage titles from V4 backends into V5.2 FPTU `Chặng` terminology.
String humanizeStageTitle(String raw) {
  final cleaned = raw
      .replaceAll(
        RegExp(
          'C\u1ed5ng ki\u1ec3m duy\u1ec7t|Review\\s+Gate',
          caseSensitive: false,
        ),
        'Chặng',
      )
      .replaceAllMapped(
        RegExp(r'Chặng\s+G(\d+)', caseSensitive: false),
        (m) => 'Chặng ${m.group(1)}',
      )
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  return cleaned;
}

/// Cleans notification titles and snippets (removing raw status codes and
/// noisy raw project UUID prefixes like `(PRJ-8E5AA4CA)` in headlines).
String humanizeNotificationText(
  String raw, {
  bool stripProjectCodeTag = false,
}) {
  var text = humanizeDisplayText(raw);
  if (stripProjectCodeTag) {
    text = text
        .replaceAll(RegExp(r'\s*\(PRJ-[A-Z0-9]{6,12}\)'), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
  }
  return text;
}
