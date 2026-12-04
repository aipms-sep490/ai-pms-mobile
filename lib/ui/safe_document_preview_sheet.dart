import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api_client.dart';
import '../features/auth/auth_controller.dart';
import '../features/workspace/workspace_models.dart';
import 'app_theme.dart';
import 'keyboard_safe_sheet.dart';
import 'mobile_components.dart';
import 'remote_page.dart';

/// Displays the backend antivirus / safe-preview scan status (`CL-06`).
class ScanStatusBadge extends StatelessWidget {
  const ScanStatusBadge(this.scanStatus, {super.key});

  final String? scanStatus;

  @override
  Widget build(BuildContext context) {
    final normalized = (scanStatus ?? '').trim().toUpperCase();
    if (normalized.isEmpty) return const SizedBox.shrink();
    return switch (normalized) {
      'READY' || 'CLEAN' => const StatusBadge(
        'Đã quét an toàn',
        tone: StatusTone.success,
        icon: Icons.verified_user_outlined,
      ),
      'SCANNING' || 'PENDING' => const StatusBadge(
        'Đang quét bảo mật',
        tone: StatusTone.warning,
        icon: Icons.hourglass_top_outlined,
      ),
      'QUARANTINED' || 'INFECTED' || 'FAILED' => const StatusBadge(
        'Đang cách ly',
        tone: StatusTone.danger,
        icon: Icons.gpp_bad_outlined,
      ),
      _ => StatusBadge(statusText(normalized), tone: StatusTone.neutral),
    };
  }
}

/// Opens a unified Safe Document Preview bottom sheet (`CL-06`) supporting:
/// - Zoomable image preview (`InteractiveViewer`) for image files
/// - Structured Office/PDF/ZIP preview from BE `OfficePreviewDto` (`safe-preview` endpoints)
/// - `409 FILE_QUARANTINED` & `SCANNING`/`QUARANTINED` safety blocking
/// - Safe binary download fallback via `FilePicker.saveFile`
Future<void> showSafeDocumentPreviewSheet(
  BuildContext context, {
  required AuthController auth,
  required String fileName,
  String? contentType,
  String? scanStatus,
  String? safePreviewPath,
  String? binaryDownloadPath,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => SafeDocumentPreviewSheet(
    auth: auth,
    fileName: fileName,
    contentType: contentType,
    scanStatus: scanStatus,
    safePreviewPath: safePreviewPath,
    binaryDownloadPath: binaryDownloadPath,
  ),
);

class SafeDocumentPreviewSheet extends StatefulWidget {
  const SafeDocumentPreviewSheet({
    super.key,
    required this.auth,
    required this.fileName,
    this.contentType,
    this.scanStatus,
    this.safePreviewPath,
    this.binaryDownloadPath,
  });

  final AuthController auth;
  final String fileName;
  final String? contentType;
  final String? scanStatus;
  final String? safePreviewPath;
  final String? binaryDownloadPath;

  @override
  State<SafeDocumentPreviewSheet> createState() =>
      _SafeDocumentPreviewSheetState();
}

class _SafeDocumentPreviewSheetState extends State<SafeDocumentPreviewSheet> {
  bool _loading = false;
  bool _downloading = false;
  bool _quarantined = false;
  String? _error;
  String? _notice;
  Json? _previewDto;
  Uint8List? _imageBytes;
  int _selectedSheet = 0;

  bool get _isImage {
    final ct = (widget.contentType ?? '').toLowerCase();
    if (ct.startsWith('image/')) return true;
    final lower = widget.fileName.toLowerCase();
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif');
  }

  bool get _initiallyQuarantined {
    final status = (widget.scanStatus ?? '').trim().toUpperCase();
    return status == 'QUARANTINED' ||
        status == 'INFECTED' ||
        status == 'SCANNING';
  }

  @override
  void initState() {
    super.initState();
    if (_initiallyQuarantined) {
      _quarantined = true;
    } else {
      _loadPreview();
    }
  }

  Future<void> _loadPreview() async {
    if (_loading) return;
    if (_isImage && widget.binaryDownloadPath != null) {
      setState(() {
        _loading = true;
        _error = null;
        _quarantined = false;
      });
      try {
        final raw = await widget.auth.request(
          widget.binaryDownloadPath!,
          binary: true,
        );
        if (!mounted) return;
        if (raw is Uint8List && raw.isNotEmpty) {
          setState(() {
            _imageBytes = raw;
            _loading = false;
          });
        } else {
          setState(() {
            _error = 'Không thể hiển thị nội dung ảnh.';
            _loading = false;
          });
        }
      } catch (error) {
        _handlePreviewError(error);
      }
      return;
    }

    if (widget.safePreviewPath == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _quarantined = false;
    });
    try {
      final raw = await widget.auth.getJson(widget.safePreviewPath!);
      if (!mounted) return;
      setState(() {
        _previewDto = raw;
        _selectedSheet = 0;
        _loading = false;
      });
    } catch (error) {
      _handlePreviewError(error);
    }
  }

  void _handlePreviewError(Object error) {
    if (!mounted) return;
    final isQuarantine =
        error is ApiException &&
        (error.errorCode == 'FILE_QUARANTINED' ||
            (error.statusCode == 409 &&
                error.message.toLowerCase().contains('cách ly')));
    setState(() {
      _quarantined = isQuarantine;
      _error = isQuarantine ? null : errorText(error);
      _loading = false;
    });
  }

  Future<void> _download() async {
    final path = widget.binaryDownloadPath;
    if (path == null || _downloading || _quarantined) return;
    setState(() {
      _downloading = true;
      _error = null;
      _notice = null;
    });
    try {
      final bytes =
          _imageBytes ??
          (await widget.auth.request(path, binary: true) as Uint8List);
      if (!mounted) return;
      await FilePicker.saveFile(
        fileName: widget.fileName.trim().isEmpty
            ? 'document'
            : widget.fileName.trim(),
        bytes: bytes,
        mimeType: widget.contentType?.trim().isNotEmpty == true
            ? widget.contentType!
            : 'application/octet-stream',
      );
      if (mounted) {
        setState(() => _notice = 'Đã lưu tệp "${widget.fileName}".');
      }
    } catch (error) {
      if (!mounted) return;
      if (error is ApiException && error.errorCode == 'FILE_QUARANTINED') {
        setState(() {
          _quarantined = true;
          _error = null;
        });
      } else {
        setState(() => _error = errorText(error));
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  String _formatBytes(num? raw) {
    if (raw == null || raw < 0) return '—';
    if (raw < 1024) return '${raw.round()} B';
    if (raw < 1024 * 1024) return '${(raw / 1024).toStringAsFixed(1)} KB';
    return '${(raw / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Widget _buildPreviewBody() {
    if (_quarantined) {
      final isScanning =
          (widget.scanStatus ?? '').trim().toUpperCase() == 'SCANNING';
      return Semantics(
        container: true,
        liveRegion: true,
        child: Surface(
          key: const Key('safe-preview-quarantined'),
          color: isScanning ? AppColors.warningBg : AppColors.dangerSoft,
          borderColor: isScanning
              ? AppColors.warningBorder
              : AppColors.dangerBorder,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isScanning
                        ? Icons.hourglass_top_outlined
                        : Icons.gpp_bad_outlined,
                    color: isScanning ? AppColors.warning : AppColors.danger,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isScanning
                          ? 'Tệp đang được quét bảo mật'
                          : 'Tệp đang bị cách ly bảo mật',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: isScanning
                            ? AppColors.warning
                            : AppColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                isScanning
                    ? 'Hệ thống đang kiểm tra an toàn tệp này. Vui lòng thử lại sau ít phút.'
                    : 'Tệp không đạt kiểm tra bảo mật nên bị chặn xem trước và tải xuống để bảo vệ thiết bị.',
                style: const TextStyle(fontSize: 13.5, height: 1.45),
              ),
            ],
          ),
        ),
      );
    }

    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: AipmsMascotLoader(
            message: 'Đang chuẩn bị bản xem trước an toàn…',
          ),
        ),
      );
    }

    if (_imageBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          color: AppColors.surfaceMuted,
          constraints: const BoxConstraints(maxHeight: 380),
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 4.0,
            child: Center(
              child: Image.memory(
                _imageBytes!,
                semanticLabel: 'Ảnh xem trước: ${widget.fileName}',
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Không thể giải mã tệp hình ảnh này.'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final dto = _previewDto;
    if (dto != null) {
      final paragraphs = (dto['paragraphs'] as List? ?? const [])
          .whereType<String>()
          .where((s) => s.trim().isNotEmpty)
          .toList();
      final sheets = dto['sheets'] is List
          ? recordsOf(dto['sheets'])
          : const <Json>[];
      final zipEntries = dto['zipEntries'] is List
          ? recordsOf(dto['zipEntries'])
          : const <Json>[];
      final truncated = dto['truncated'] == true;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (truncated) ...[
            const FeedbackBanner(
              'Bản xem trước được rút gọn để tải nhanh trên di động. Tải tệp về máy nếu cần xem toàn bộ.',
              tone: StatusTone.info,
            ),
            const SizedBox(height: 12),
          ],
          if (paragraphs.isNotEmpty)
            Surface(
              key: const Key('safe-preview-paragraphs'),
              color: AppColors.surfaceMuted,
              padding: const EdgeInsets.all(14),
              child: SelectableBody(paragraphs.join('\n\n')),
            ),
          if (sheets.isNotEmpty) ...[
            if (sheets.length > 1) ...[
              HorizontalChoices(
                children: [
                  for (var i = 0; i < sheets.length; i++)
                    ChoiceChip(
                      label: Text(textOf(sheets[i], 'name', 'Trang ${i + 1}')),
                      selected: _selectedSheet == i,
                      onSelected: (_) => setState(() => _selectedSheet = i),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            Builder(
              builder: (context) {
                final idx = _selectedSheet.clamp(0, sheets.length - 1);
                final rows = (sheets[idx]['rows'] as List? ?? const [])
                    .whereType<List>()
                    .map((r) => r.map((c) => '${c ?? ''}').toList())
                    .toList();
                if (rows.isEmpty) {
                  return const Surface(
                    child: Text('Trang tính này không có dữ liệu.'),
                  );
                }
                final cellWidth = MediaQuery.textScalerOf(context)
                    .scale(128)
                    .clamp(128.0, 240.0);
                return Surface(
                  key: const Key('safe-preview-sheet'),
                  padding: const EdgeInsets.all(10),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var r = 0; r < rows.length; r++)
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(
                              color: r == 0 ? AppColors.surfaceMuted : null,
                              border: const Border(
                                bottom: BorderSide(color: AppColors.border),
                              ),
                            ),
                            child: Row(
                              children: [
                                for (final cell in rows[r])
                                  SizedBox(
                                    width: cellWidth,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      child: Text(
                                        cell,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: r == 0
                                              ? FontWeight.w700
                                              : FontWeight.w400,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          if (zipEntries.isNotEmpty)
            Surface(
              key: const Key('safe-preview-zip'),
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Nội dung gói nén (${zipEntries.length} mục)',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final entry in zipEntries.take(80))
                    MergeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Icon(
                              entry['isDirectory'] == true
                                  ? Icons.folder_outlined
                                  : Icons.insert_drive_file_outlined,
                              size: 16,
                              color: AppColors.textMuted,
                              semanticLabel: entry['isDirectory'] == true
                                  ? 'Thư mục'
                                  : 'Tệp',
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                textOf(entry, 'path'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            if (entry['isDirectory'] != true) ...[
                              const SizedBox(width: 8),
                              Text(
                                _formatBytes(entry['sizeBytes'] as num?),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (paragraphs.isEmpty && sheets.isEmpty && zipEntries.isEmpty)
            const Surface(
              child: Text(
                'Định dạng tệp này không có bản xem trước dạng văn bản. Hãy tải tệp về máy để mở.',
              ),
            ),
        ],
      );
    }

    if (_error != null) return const SizedBox.shrink();
    return const Surface(
      child: Text('Tệp đính kèm sẵn sàng để tải xuống thiết bị của bạn.'),
    );
  }

  @override
  Widget build(BuildContext context) => KeyboardSafeSheet(
    title: widget.fileName,
    maxHeightFraction: 0.9,
    footer: widget.binaryDownloadPath != null && !_quarantined
        ? FilledButton.icon(
            key: const Key('safe-preview-download-btn'),
            onPressed: _downloading ? null : _download,
            icon: _downloading
                ? const ExcludeSemantics(
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : const Icon(Icons.download_outlined),
            label: Text(_downloading ? 'Đang tải xuống…' : 'Tải tệp về máy'),
          )
        : null,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ScanStatusBadge(widget.scanStatus),
            if (widget.contentType?.trim().isNotEmpty == true)
              StatusBadge(widget.contentType!, tone: StatusTone.neutral),
          ],
        ),
        const SizedBox(height: 12),
        if (_notice != null) ...[
          FeedbackBanner(_notice!),
          const SizedBox(height: 12),
        ],
        if (_error != null) ...[
          Notice(
            _error!,
            retry: _loading || (widget.safePreviewPath == null && !_isImage)
                ? null
                : _loadPreview,
          ),
          const SizedBox(height: 12),
        ],
        _buildPreviewBody(),
      ],
    ),
  );
}
