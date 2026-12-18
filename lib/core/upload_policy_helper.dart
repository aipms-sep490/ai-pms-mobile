/// Canonical upload MIME types and byte limits aligned 1:1 with backend
/// `AIPMS.Application.Features.Deliverables.Services.UploadValidator` and
/// `AIPMS.Application.Features.Files.UploadPolicies`.
abstract final class UploadPolicyHelper {
  /// Backend `UploadPolicies.ProjectFileLimit` / `UploadValidator.MaxBytes`.
  static const int maxProjectFileBytes = 20 * 1024 * 1024;

  /// Backend `UploadPolicies.AvatarLimit`.
  static const int maxAvatarBytes = 2 * 1024 * 1024;

  /// Backend `ChatService.Collaboration.cs:24` effective per-file hard limit.
  static const int maxChatAttachmentBytes = 10 * 1024 * 1024;

  /// Backend `ChatService` maximum attachments per message.
  static const int maxChatAttachmentsPerMessage = 10;

  /// Backend `MeetingVideoAiController` / `UploadPolicies.MeetingAudioClipLimit`.
  static const int maxMeetingAudioBytes = 15 * 1024 * 1024;

  static const Map<String, String> projectFileMimeTypes = <String, String>{
    '.pdf': 'application/pdf',
    '.txt': 'text/plain',
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.zip': 'application/zip',
    '.mp4': 'video/mp4',
    '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    '.xlsx':
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    '.pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  };

  static const List<String> projectFileExtensions = <String>[
    'pdf',
    'txt',
    'png',
    'jpg',
    'jpeg',
    'zip',
    'mp4',
    'docx',
    'xlsx',
    'pptx',
  ];

  static const Map<String, String> avatarMimeTypes = <String, String>{
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
  };

  static String extensionOf(String fileName) {
    final trimmed = fileName.trim().toLowerCase();
    final dot = trimmed.lastIndexOf('.');
    if (dot < 0 || dot == trimmed.length - 1) return '';
    return trimmed.substring(dot);
  }

  /// Returns canonical MIME type matching BE `UploadValidator.Types`, or `null`
  /// if the extension is not supported for `/api/v1/files`.
  static String? projectFileMimeFor(String fileName) =>
      projectFileMimeTypes[extensionOf(fileName)];

  /// Validates filename, extension, and size before sending to `POST /api/v1/files`.
  /// Returns `(mimeType, errorMessage)` — exactly one is non-null.
  static ({String? mimeType, String? error}) validateProjectFile(
    String fileName,
    int byteLength, {
    int maxBytes = maxProjectFileBytes,
  }) {
    final name = fileName.trim();
    if (name.isEmpty || name.length > 255) {
      return (
        mimeType: null,
        error: 'Tên tệp không hợp lệ (tối đa 255 ký tự).',
      );
    }
    if (byteLength <= 0) {
      return (mimeType: null, error: 'Tệp rỗng, không thể tải lên.');
    }
    final maxMb = maxBytes ~/ (1024 * 1024);
    if (byteLength > maxBytes) {
      return (
        mimeType: null,
        error: 'Tệp vượt quá giới hạn $maxMb MB của hệ thống.',
      );
    }
    final mime = projectFileMimeFor(name);
    if (mime == null) {
      return (
        mimeType: null,
        error: 'Định dạng tệp chưa được hỗ trợ. Hỗ trợ: PDF, PNG, JPG, TXT, DOCX, XLSX, PPTX, ZIP, MP4.',
      );
    }
    return (mimeType: mime, error: null);
  }
}
