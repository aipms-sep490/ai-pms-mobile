import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final preferences = DisplayPreferences();

class DisplayPreferences extends ChangeNotifier {
  static const _key = 'aipms.display.v1';
  static const _storage = FlutterSecureStorage();
  bool dark = false;
  String language = 'vi';
  Future<void> _pending = Future.value();
  Future<void> restore() async {
    try {
      final stored = await _storage.read(key: _key);
      if (stored == null) return;
      dark = stored.startsWith('dark/');
      language = stored.endsWith('/en') ? 'en' : 'vi';
      notifyListeners();
    } on Exception {
      /* Use defaults when platform storage is unavailable. */
    }
  }

  void update({bool? dark, String? language}) {
    this.dark = dark ?? this.dark;
    if (language == 'en' || language == 'vi') this.language = language!;
    notifyListeners();
    final value = '${this.dark ? 'dark' : 'light'}/${this.language}';
    _pending = _pending.then((_) async {
      try {
        await _storage.write(key: _key, value: value);
      } on Exception {
        /* Session preference remains active. */
      }
    });
  }
}

extension DisplayContext on BuildContext {
  String tr(String vi) =>
      Localizations.localeOf(this).languageCode == 'en' &&
          preferences.language == 'en'
      ? _english[vi] ?? vi
      : vi;
}

const _english = <String, String>{
  'Tổng quan': 'Overview',
  'Đồ án': 'Project',
  'Công việc': 'Tasks',
  'Hộp thư': 'Inbox',
  'Tài khoản': 'Account',
  'Cài đặt': 'Settings',
  'Giao diện, ngôn ngữ và thông báo': 'Appearance, language and notifications',
  'Chế độ tối': 'Dark mode',
  'Ngôn ngữ': 'Language',
  'Chỉnh sửa hồ sơ': 'Edit profile',
  'Bảo mật & Đăng nhập': 'Security and sign-in',
  'Đổi mật khẩu': 'Change password',
  'Liên kết Google': 'Link Google',
  'Phiên đăng nhập & ứng dụng': 'Session and app',
  'Đăng xuất': 'Sign out',
  'Kiểm tra cập nhật APK': 'Check for updates',
  'Xóa bộ nhớ đệm cục bộ': 'Clear local cache',
  'Thông báo di động & Bong bóng chat': 'Notifications and chat bubbles',
  'Thông báo ra màn hình thiết bị': 'Device notifications',
  'Nhắc lịch họp trước 30 phút': '30-minute reminder',
  'Nhắc khẩn trước 2 phút nếu chưa tham dự': '2-minute reminder if absent',
  'Chuông reo nhắc lịch họp (30p & 2p)': 'Meeting alarm',
  'Bong bóng chat nổi': 'Floating chat bubbles',
  'Nhận thông báo khi chạy nền': 'Background notifications',
  'Mở bong bóng chat': 'Open chat bubble',
  'Kiểm tra thông báo': 'Test notifications',
  'Thông báo: Đã cấp quyền': 'Notifications enabled',
  'Thông báo: Chưa cấp quyền': 'Notifications permission needed',
  'Bong bóng ngoài máy: Sẵn sàng': 'Bubbles ready',
  'Bong bóng ngoài máy: Cần cấp quyền': 'Bubble permission needed',
  'Cấp quyền thông báo': 'Allow notifications',
  'Cấp quyền bong bóng ngoài máy': 'Allow floating bubbles',
  'Tắt chuông đang reo': 'Silence alarm',
  'Nhận thông báo trên thiết bị, nhắc lịch họp trước 30 phút & 2 phút (nếu chưa tham dự) và bong bóng tin nhắn nổi.':
      'Manage device alerts, meeting reminders and floating chats.',
  'Hiển thị thanh thông báo, rung và âm báo ngay cả khi đóng ứng dụng.':
      'Show alerts, vibration and sounds even when the app is closed.',
  'Tự động báo trước 30 phút cho mọi lịch họp & phản biện Chặng.':
      'Remind me 30 minutes before meetings and stage reviews.',
  'Báo & reo chuông trước 1–2 phút khi cuộc họp sắp bắt đầu mà bạn chưa vào phòng hoặc chưa điểm danh.':
      'Ring shortly before the meeting if I have not joined or checked in.',
  'Phát chuông & rung khi sắp đến giờ họp (trước 30p và trước 2p nếu chưa tham dự); chạm để dừng.':
      'Ring and vibrate for reminders. Tap to stop.',
  'Bật bong bóng chat AI-PMS nổi trên màn hình để nhắn cho từng người và nhóm mọi lúc.':
      'Keep individual and group chats on screen.',
  'Giữ đồng bộ nhẹ để bật thông báo & bong bóng chat ngoài máy.':
      'Sync alerts and bubbles in the background.',
  'Tạo công việc': 'Create task',
  'Tạo công việc mới': 'New task',
  'Chỉnh sửa công việc': 'Edit task',
  'Tên công việc': 'Task name',
  'Mốc đồ án': 'Milestone',
  'Nội dung': 'Details',
  'Phạm vi ngành': 'Disciplines',
  'Chọn ngành trong phạm vi đăng ký của đồ án.':
      'Choose from the project disciplines.',
  'Ngành chính (bắt buộc)': 'Primary discipline (required)',
  'Ngành chính': 'Primary discipline',
  'Ngành hỗ trợ': 'Supporting disciplines',
  'Người phụ trách': 'Assignees',
  'Có thể chọn nhiều người hoặc để trống.':
      'Select one or more people or leave unassigned.',
  'Thời gian': 'Schedule',
  'Giờ Việt Nam (UTC+7)': 'Vietnam time (UTC+7)',
  'Bắt đầu dự kiến': 'Start date',
  'Hạn hoàn thành': 'Due date',
  'Hôm nay': 'Today',
  '+3 ngày': '+3 days',
  '+7 ngày': '+7 days',
  'Chi tiết': 'Details',
  'Ưu tiên': 'Priority',
  'Mô tả (không bắt buộc)': 'Description (optional)',
  'Tùy chọn nâng cao': 'Advanced options',
  'Điểm khối lượng, phân loại, nhãn, bàn giao và tiêu chí':
      'Story points, type, labels, handoff and criteria',
  'Trạng thái khởi tạo': 'Initial status',
  'Đợt làm việc (không bắt buộc)': 'Sprint (optional)',
  'Nhóm hạng mục': 'Category',
  'Trạng thái chuyên môn': 'Discipline status',
  'Cờ bàn giao liên ngành': 'Cross-discipline handoff',
  'Công việc cha (tùy chọn)': 'Parent task (optional)',
  'Tiêu chí hoàn thành ban đầu (mỗi dòng 1 mục)':
      'Acceptance criteria (one per line)',
  'Nhãn / Tags (tùy chọn, phân cách dấu phẩy)': 'Labels (comma separated)',
  'Ghim ngay vào Trọng tâm tuần': 'Pin to weekly focus',
  'Chưa phân loại': 'Uncategorized',
  'Chưa chọn': 'None selected',
  'Chưa đặt': 'Unset',
  'AI chia nhỏ tiêu chí': 'Suggest criteria with AI',
  'Tất cả': 'All',
  'Đặt lại': 'Reset',
  'Áp dụng': 'Apply',
  'Lọc & sắp xếp công việc': 'Filter and sort tasks',
  'Tất cả mốc': 'All milestones',
  'Tất cả ngành': 'All disciplines',
  'Mọi thành viên': 'All members',
  'Cao': 'High',
  'Trung bình': 'Medium',
  'Thấp': 'Low',
  'Khẩn cấp': 'Critical',
  'Mặc định': 'Default',
  'Xóa bộ lọc': 'Clear filters',
  'Đóng': 'Close',
  'Hủy': 'Cancel',
  'Lưu': 'Save',
  'Lưu thay đổi': 'Save changes',
  'Đăng nhập': 'Sign in',
  'Mật khẩu': 'Password',
  'Quên mật khẩu?': 'Forgot password?',
  'Phòng họp': 'Meeting room',
  'Mọi người': 'People',
  'Trò chuyện': 'Chat',
  'Công cụ': 'Tools',
  'Tìm người tham gia': 'Find participants',
  'Tin nhắn chỉ lưu trong cuộc gọi.': 'Messages disappear when you leave.',
  'Gửi tin nhắn': 'Send a message',
  'Gửi': 'Send',
  'Giơ tay': 'Raise hand',
  'Hiện toàn bộ khung hình': 'Fit video to frame',
  'Đổi camera': 'Switch camera',
  'Bật loa ngoài': 'Speaker on',
  'Chuyển sang tai nghe': 'Switch to earpiece',
  'Rời phòng họp': 'Leave meeting',
  'Tham gia phòng': 'Join meeting',
  'Mở phòng họp': 'Start meeting',
  'Bạn': 'You',
  'Người tham gia': 'Participant',
  'Tắt mic': 'Mute',
  'Bật mic': 'Unmute',
  'Bật camera': 'Camera on',
  'Tắt camera': 'Camera off',
  'Cảm xúc': 'Reactions',
  'Mọi người và trò chuyện': 'People and chat',
  'Xem PDF': 'View PDF',
  'Tải tệp về máy': 'Download file',
  'Nhận xét tài liệu': 'Document comments',
  'Đã quét an toàn': 'Scan complete',
  'Bắt buộc sửa': 'Required',
  'Chưa xong': 'Pending',
  'Trả lời': 'Reply',
  'Báo đã khắc phục': 'Mark as fixed',
  'Mở công việc liên kết': 'Open linked task',
  'Lịch tổng hợp': 'Calendar',
  'Họp & hạn sắp tới': 'Meetings and deadlines',
  'Soạn báo cáo tuần': 'Weekly report',
  'Gom minh chứng gửi GVHD': 'Collect evidence for your supervisor',
  'Mốc 1–4': 'Stages 1–4',
  'Tiến độ & nhận xét các mốc': 'Progress and feedback',
  'Cổng FPTU': 'FPTU portals',
  'Tiến độ nhóm': 'Team progress',
  'Xem chi tiết đồ án': 'View project',
  'Đề cương': 'Proposal',
  'Xác nhận': 'Confirmation',
  'Thông báo': 'Notifications',
  'Lịch họp': 'Meetings',
  'Hộp thư & Thông báo': 'Inbox and notifications',
  'Tải lại': 'Reload',
  'Thử lại': 'Try again',
  'Xem tất cả': 'View all',
  'Tìm kiếm': 'Search',
  'Thành viên': 'Members',
  'Tài liệu': 'Documents',
  'Báo cáo': 'Reports',
  'Xin chào': 'Hello',
  'Trưởng nhóm': 'Team leader',
  'Sinh viên': 'Student',
  'Học kỳ': 'Semester',
  'việc đã xong': 'tasks completed',
  'Đang thực hiện': 'In progress',
  'Mốc': 'Stage',
  'Đủ ĐK bảo vệ': 'Eligible for defense',
  'Chưa đủ ĐK bảo vệ': 'Not yet eligible for defense',
  'Việc của tôi': 'My tasks',
  'Việc của đồ án': 'Project tasks',
  'Hoàn tất': 'Completed',
  'Đang duyệt': 'In review',
  'Đang làm': 'In progress',
  'Bị chặn': 'Blocked',
  'Cần làm': 'To do',
  'Đã hủy': 'Cancelled',
  'Chờ duyệt': 'Pending review',
  'Quá hạn': 'Overdue',
  'Chờ IT': 'Waiting for IT',
  'Chờ MKT': 'Waiting for marketing',
  'Hạn': 'Due',
  'Chọn ngày & giờ': 'Select date and time',
  'Đang làm ngay': 'Start now',
  'Đổi mật khẩu định kỳ và quản lý liên kết Google FPTU.':
      'Manage your password and FPTU Google account.',
  'Đã liên kết': 'Linked',
  'Chưa liên kết': 'Not linked',
  'Liên kết Google để đăng nhập nhanh hơn trên web và di động.':
      'Link Google to sign in faster on web and mobile.',
  'Hủy liên kết Google': 'Unlink Google',
  'Phiên bản': 'Version',
  'Sửa công việc': 'Edit task',
  'Lưu phân công': 'Save assignments',
  'Phân công': 'Assign',
  'Lưu nội dung': 'Save changes',
  'Đang lưu…': 'Saving…',
  'Xem vị trí': 'Locate',
  'Trang': 'Page',
  'Nhập tên công việc.': 'Enter a task name.',
  'Chọn mốc đồ án.': 'Select a project milestone.',
  'Chọn một ngành chính.': 'Select a primary discipline.',
  'Nghiêm trọng': 'Critical',
  'Tìm trong tài liệu…': 'Search document…',
  'Xóa tìm kiếm': 'Clear search',
  'Đang chuyển…': 'Converting…',
  'Đang chuyển bản PDF…': 'Opening PDF…',
  'Không tìm thấy đoạn văn bản khớp từ khóa.': 'No matching paragraphs.',
  'Điểm độ khó (không bắt buộc)': 'Story points (optional)',
  'Tối đa 30 mục · mỗi mục tối đa 500 ký tự.':
      'Up to 30 items, 500 characters each.',
  'Không chờ bàn giao': 'No pending handoff',
  'Tự động đưa vào danh sách ưu tiên tuần hiện tại sau khi tạo.':
      'Add to this week’s priorities when created.',
  'Tối đa 10 nhãn cho mỗi công việc.': 'Select up to 10 labels.',
  'Bỏ thời gian bắt đầu': 'Remove start time',
  'Bỏ hạn hoàn thành': 'Remove deadline',
  'Hạn hoàn thành phải từ thời gian bắt đầu trở đi.':
      'The deadline cannot be before the start date.',
  'Chưa gắn đợt làm việc': 'No sprint',
  'Tối đa 30 tiêu chí hoàn thành ban đầu.': 'Use up to 30 acceptance criteria.',
};
