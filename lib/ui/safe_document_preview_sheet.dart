import 'preferences.dart';

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api_client.dart';
import '../features/auth/auth_controller.dart';
import '../features/workspace/workspace_models.dart';
import 'app_theme.dart';
import 'pdf_viewer.dart' if (dart.library.js_interop) 'pdf_viewer_web.dart';
import 'keyboard_safe_sheet.dart';
import 'mobile_components.dart';
import 'remote_page.dart';

/// Displays the backend antivirus / safe-preview scan status (`CL-06`).
class ScanStatusBadge extends StatelessWidget {
  const ScanStatusBadge(this.scanStatus, {super.key, this.scanDetails});

  final String? scanStatus;
  final String? scanDetails;

  @override
  Widget build(BuildContext context) {
    final normalized = (scanStatus ?? '').trim().toUpperCase();
    if (normalized.isEmpty) return const SizedBox.shrink();
    final badge = switch (normalized) {
      'READY' || 'CLEAN' => StatusBadge(
        context.tr('Đã quét an toàn'),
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
    final details = scanDetails?.trim() ?? '';
    if (details.isEmpty) return badge;
    return Tooltip(message: details, child: badge);
  }
}

/// Opens a unified Safe Document Preview bottom sheet (`CL-06`) supporting:
/// - Zoomable image preview (`InteractiveViewer`) for image files
/// - Structured Office/PDF/ZIP preview from BE `OfficePreviewDto` (`safe-preview` endpoints)
/// - Text zoom (`A-` / `A+`) and in-document text search for PDF/DOCX previews
/// - Strict pre-fetch blocking for `PENDING`, `SCANNING`, `QUARANTINED`, `INFECTED`, `FAILED`
///   and `409 FILE_QUARANTINED` responses (no download action shown while blocked)
/// - Optional anchored-comment shortcut when opened from Stage Review context
/// - Safe binary download fallback via `FilePicker.saveFile`
Future<void> showSafeDocumentPreviewSheet(
  BuildContext context, {
  required AuthController auth,
  required String fileName,
  String? contentType,
  String? scanStatus,
  String? scanDetails,
  String? safePreviewPath,
  String? binaryDownloadPath,
  int? streamPdfFileId,
  String? streamPdfPath,
  String? streamPdfTokenPath,
  VoidCallback? onOpenAnchoredComments,
  String anchoredCommentsLabel = 'Nhận xét theo mốc',
  void Function(void Function(int, String))? onOpenDocumentAnnotations,
  String documentAnnotationsLabel = 'Nhận xét tài liệu',
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => SafeDocumentPreviewSheet(
    auth: auth,
    fileName: fileName,
    contentType: contentType,
    scanStatus: scanStatus,
    scanDetails: scanDetails,
    safePreviewPath: safePreviewPath,
    binaryDownloadPath: binaryDownloadPath,
    streamPdfFileId: streamPdfFileId,
    streamPdfPath: streamPdfPath,
    streamPdfTokenPath: streamPdfTokenPath,
    onOpenAnchoredComments: onOpenAnchoredComments,
    anchoredCommentsLabel: anchoredCommentsLabel,
    onOpenDocumentAnnotations: onOpenDocumentAnnotations,
    documentAnnotationsLabel: documentAnnotationsLabel,
  ),
);

class SafeDocumentPreviewSheet extends StatefulWidget {
  const SafeDocumentPreviewSheet({
    super.key,
    required this.auth,
    required this.fileName,
    this.contentType,
    this.scanStatus,
    this.scanDetails,
    this.safePreviewPath,
    this.binaryDownloadPath,
    this.streamPdfFileId,
    this.streamPdfPath,
    this.streamPdfTokenPath,
    this.onOpenAnchoredComments,
    this.anchoredCommentsLabel = 'Nhận xét theo mốc',
    this.onOpenDocumentAnnotations,
    this.documentAnnotationsLabel = 'Nhận xét tài liệu',
  });

  final AuthController auth;
  final String fileName;
  final String? contentType;
  final String? scanStatus;
  final String? scanDetails;
  final String? safePreviewPath;
  final String? binaryDownloadPath;
  final int? streamPdfFileId;
  final String? streamPdfPath;
  final String? streamPdfTokenPath;
  final VoidCallback? onOpenAnchoredComments;
  final String anchoredCommentsLabel;
  final void Function(void Function(int, String))? onOpenDocumentAnnotations;
  final String documentAnnotationsLabel;

  @override
  State<SafeDocumentPreviewSheet> createState() =>
      _SafeDocumentPreviewSheetState();
}

class _SafeDocumentPreviewSheetState extends State<SafeDocumentPreviewSheet> {
  final _searchCtrl = TextEditingController();
  bool _loading = false;
  bool _downloading = false;
  bool _exportingPdf = false;
  bool _quarantined = false;
  bool _scanning = false;
  String? _error;
  String? _notice;
  Json? _previewDto;
  Uint8List? _imageBytes;
  int _selectedSheet = 0;
  double _textFontSize = 14.0;
  String _searchQuery = '';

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

  bool get _canStreamPdf {
    final hasPath =
        widget.streamPdfPath != null && widget.streamPdfPath!.trim().isNotEmpty;
    final hasFileId =
        widget.streamPdfFileId != null && widget.streamPdfFileId! > 0;
    if (!hasPath && !hasFileId) {
      return false;
    }
    if (_blocked) return false;
    final lower = widget.fileName.toLowerCase();
    return lower.endsWith('.pdf') ||
        lower.endsWith('.doc') ||
        lower.endsWith('.docx') ||
        lower.endsWith('.xls') ||
        lower.endsWith('.xlsx') ||
        lower.endsWith('.ppt') ||
        lower.endsWith('.pptx');
  }

  String get _normalizedScanStatus =>
      (widget.scanStatus ?? '').trim().toUpperCase();

  bool get _initiallyScanning =>
      _normalizedScanStatus == 'SCANNING' || _normalizedScanStatus == 'PENDING';

  bool get _initiallyQuarantined =>
      _normalizedScanStatus == 'QUARANTINED' ||
      _normalizedScanStatus == 'INFECTED' ||
      _normalizedScanStatus == 'FAILED';

  bool get _blocked => _quarantined || _scanning;

  @override
  void initState() {
    super.initState();
    if (_initiallyQuarantined) {
      _quarantined = true;
    } else if (_initiallyScanning) {
      _scanning = true;
    } else {
      _loadPreview();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPreview() async {
    if (_loading) return;
    if (_isImage && widget.binaryDownloadPath != null) {
      setState(() {
        _loading = true;
        _error = null;
        _quarantined = false;
        _scanning = false;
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
      _scanning = false;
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
      _scanning = false;
      _error = isQuarantine ? null : errorText(error);
      _loading = false;
    });
  }

  Future<void> _download() async {
    final path = widget.binaryDownloadPath;
    if (path == null || _downloading || _blocked) return;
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

  void _jumpToComment(int page, String quote) {
    if (!mounted || _blocked) return;
    final query = quote.trim();
    final paragraphs = (_previewDto?['paragraphs'] as List? ?? [])
        .whereType<String>();
    if (query.isNotEmpty &&
        paragraphs.any((p) => p.toLowerCase().contains(query.toLowerCase()))) {
      _searchCtrl.text = query;
      setState(() => _searchQuery = query);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _matchKey.currentContext;
        if (target != null) Scrollable.ensureVisible(target, alignment: 0.3);
      });
    } else if (_canStreamPdf) {
      _exportStreamPdf(page);
    } else {
      setState(
        () => _notice =
            'Không tìm thấy trích dẫn trong bản xem trước. Trang $page.',
      );
    }
  }

  final _matchKey = GlobalKey();

  Future<void> _exportStreamPdf([int page = 1]) async {
    final customPath = widget.streamPdfPath?.trim();
    final fid = widget.streamPdfFileId;
    final hasCustom = customPath != null && customPath.isNotEmpty;
    if ((!hasCustom && (fid == null || fid <= 0)) ||
        _exportingPdf ||
        _blocked) {
      return;
    }
    setState(() {
      _exportingPdf = true;
      _error = null;
      _notice = null;
    });
    try {
      final Uint8List bytes;
      if (hasCustom) {
        final tokenPath = widget.streamPdfTokenPath?.trim();
        if (tokenPath != null && tokenPath.isNotEmpty) {
          final tokenRes = objectOf(
            await widget.auth.request(tokenPath, method: 'POST'),
          );
          final token = textOf(tokenRes, 'token', '');
          if (token.isEmpty) {
            throw const ApiException(
              'Không lấy được phiên xem PDF an toàn từ máy chủ.',
            );
          }
          final sep = customPath.contains('?') ? '&' : '?';
          bytes = await widget.auth.request(
            '$customPath${sep}token=${Uri.encodeQueryComponent(token)}',
            binary: true,
          ) as Uint8List;
        } else {
          bytes =
              await widget.auth.request(customPath, binary: true) as Uint8List;
        }
      } else {
        final tokenRes = objectOf(
          await widget.auth.request(
            '/api/v1/files/$fid/preview-token',
            method: 'POST',
          ),
        );
        final token = textOf(tokenRes, 'token', '');
        if (token.isEmpty) {
          throw const ApiException(
            'Không lấy được phiên xem PDF an toàn từ máy chủ.',
          );
        }
        bytes = await widget.auth.request(
          '/api/v1/files/$fid/stream-pdf?token=${Uri.encodeQueryComponent(token)}',
          binary: true,
        ) as Uint8List;
      }
      if (!mounted) return;
      if (bytes.length < 5 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
        throw const ApiException('Bản PDF không hợp lệ.');
      }
      await openPdf(bytes, page: page < 1 ? 1 : page);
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
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Widget _buildPreviewBody() {
    if (_blocked) {
      final isScanning = _scanning && !_quarantined;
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
                    color: isScanning ? AppColors.warning : AppColors.dangerInk,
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
                            : AppColors.dangerInk,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                isScanning
                    ? 'Hệ thống đang kiểm tra an toàn tệp này nên chưa thể xem trước hoặc tải xuống. Hãy kiểm tra lại sau ít phút.'
                    : 'Tệp không đạt kiểm tra bảo mật nên bị chặn xem trước và tải xuống để bảo vệ thiết bị.',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: context.pmsText,
                ),
              ),
              if (widget.scanDetails != null &&
                  widget.scanDetails!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Chi tiết quét: ${widget.scanDetails!.trim()}',
                  style: TextStyle(fontSize: 12.5, color: context.pmsTextSoft),
                ),
              ],
              if (isScanning &&
                  (widget.safePreviewPath != null || _isImage)) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const Key('safe-preview-recheck-btn'),
                  onPressed: _loading ? null : _loadPreview,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Kiểm tra lại trạng thái quét'),
                ),
              ],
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
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        child: Container(
          color: AppColors.callSurface,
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
                  child: Text(
                    'Không thể giải mã tệp hình ảnh này.',
                    style: TextStyle(color: AppColors.onNavy),
                  ),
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

      final q = _searchQuery.trim().toLowerCase();
      final filteredParagraphs = q.isEmpty
          ? paragraphs
          : paragraphs.where((p) => p.toLowerCase().contains(q)).toList();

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
          if (paragraphs.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                SizedBox(
                  width: 196,
                  child: TextField(
                    key: const Key('safe-preview-search-field'),
                    controller: _searchCtrl,
                    onChanged: (value) => setState(() => _searchQuery = value),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: context.tr('Tìm trong tài liệu…'),
                      prefixIcon: const Icon(Icons.search, size: 18),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              tooltip: context.tr('Xóa tìm kiếm'),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                              icon: const Icon(Icons.close, size: 16),
                            )
                          : null,
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const Key('safe-preview-zoom-out'),
                      tooltip: 'Thu nhỏ cỡ chữ',
                      onPressed: _textFontSize <= 11
                          ? null
                          : () => setState(() => _textFontSize -= 1.5),
                      icon: const Icon(Icons.text_decrease_outlined, size: 20),
                    ),
                    IconButton(
                      key: const Key('safe-preview-zoom-in'),
                      tooltip: 'Phóng to cỡ chữ',
                      onPressed: _textFontSize >= 22
                          ? null
                          : () => setState(() => _textFontSize += 1.5),
                      icon: const Icon(Icons.text_increase_outlined, size: 20),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (filteredParagraphs.isEmpty)
              Surface(
                child: Text(
                  context.tr('Không tìm thấy đoạn văn bản khớp từ khóa.'),
                ),
              )
            else
              Surface(
                key: const Key('safe-preview-paragraphs'),
                padding: const EdgeInsets.all(18),
                child: SelectionArea(
                  child: Column(
                    key: _matchKey,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final paragraph in filteredParagraphs)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: q.isEmpty
                              ? Text(
                                  paragraph,
                                  style: TextStyle(
                                    fontSize: _textFontSize,
                                    height: 1.65,
                                  ),
                                )
                              : Text.rich(
                                  TextSpan(
                                    children: highlightQuote(paragraph, q),
                                  ),
                                  style: TextStyle(
                                    fontSize: _textFontSize,
                                    height: 1.65,
                                  ),
                                ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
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
                              color: r == 0
                                  ? context.pmsPrimarySoft
                                  : r.isEven
                                  ? context.pmsSurfaceMuted
                                  : null,
                              border: Border(
                                bottom: BorderSide(color: context.pmsBorder),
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
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: context.pmsNavy,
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
                              color: context.pmsTextMuted,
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
                                formatFileSize(entry['sizeBytes'] as num?),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.pmsTextMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  if (zipEntries.length > 80) ...[
                    const SizedBox(height: 8),
                    Text(
                      '+${zipEntries.length - 80} mục khác (tải tệp về máy để xem toàn bộ gói nén).',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontStyle: FontStyle.italic,
                        color: context.pmsTextMuted,
                      ),
                    ),
                  ],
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
  Widget build(BuildContext context) {
    final canDownload = widget.binaryDownloadPath != null && !_blocked;
    final canPdf = _canStreamPdf;
    final hasFooter =
        canDownload ||
        canPdf ||
        widget.onOpenAnchoredComments != null ||
        widget.onOpenDocumentAnnotations != null;

    return KeyboardSafeSheet(
      title: widget.fileName,
      maxHeightFraction: 0.9,
      footer: hasFooter
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.onOpenDocumentAnnotations != null) ...[
                  OutlinedButton.icon(
                    key: const Key('safe-preview-annotations-btn'),
                    onPressed: () {
                      widget.onOpenDocumentAnnotations!(_jumpToComment);
                    },
                    icon: const Icon(Icons.rate_review_outlined, size: 18),
                    label: Text(context.tr(widget.documentAnnotationsLabel)),
                  ),
                  if (widget.onOpenAnchoredComments != null ||
                      canPdf ||
                      canDownload)
                    const SizedBox(height: 8),
                ],
                if (widget.onOpenAnchoredComments != null) ...[
                  OutlinedButton.icon(
                    key: const Key('safe-preview-comments-btn'),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onOpenAnchoredComments!();
                    },
                    icon: const Icon(Icons.comment_outlined, size: 18),
                    label: Text(widget.anchoredCommentsLabel),
                  ),
                  if (canPdf || canDownload) const SizedBox(height: 8),
                ],
                if (canPdf && canDownload)
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const Key('safe-preview-stream-pdf-btn'),
                          onPressed: _exportingPdf ? null : _exportStreamPdf,
                          icon: _exportingPdf
                              ? const ExcludeSemantics(
                                  child: SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : const Icon(
                                  Icons.picture_as_pdf_outlined,
                                  size: 18,
                                ),
                          label: Text(
                            _exportingPdf
                                ? context.tr('Đang chuyển…')
                                : context.tr('Xem PDF'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('safe-preview-download-btn'),
                          onPressed: _downloading ? null : _download,
                          icon: _downloading
                              ? const ExcludeSemantics(
                                  child: SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : const Icon(Icons.download_outlined, size: 18),
                          label: Text(
                            _downloading
                                ? 'Đang tải…'
                                : context.tr('Tải tệp về máy'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  )
                else ...[
                  if (canPdf)
                    OutlinedButton.icon(
                      key: const Key('safe-preview-stream-pdf-btn'),
                      onPressed: _exportingPdf ? null : _exportStreamPdf,
                      icon: _exportingPdf
                          ? const ExcludeSemantics(
                              child: SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: Text(
                        _exportingPdf
                            ? context.tr('Đang chuyển bản PDF…')
                            : context.tr('Xem PDF'),
                      ),
                    ),
                  if (canDownload)
                    FilledButton.icon(
                      key: const Key('safe-preview-download-btn'),
                      onPressed: _downloading ? null : _download,
                      icon: _downloading
                          ? const ExcludeSemantics(
                              child: SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : const Icon(Icons.download_outlined),
                      label: Text(
                        _downloading
                            ? 'Đang tải xuống…'
                            : context.tr('Tải tệp về máy'),
                      ),
                    ),
                ],
              ],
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
              StatusBadge(
                humanizeFileFormat(widget.contentType, widget.fileName),
                tone: StatusTone.info,
              ),
              ScanStatusBadge(
                widget.scanStatus,
                scanDetails: widget.scanDetails,
              ),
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
}

List<TextSpan> highlightQuote(String text, String quote) {
  if (quote.isEmpty) return [TextSpan(text: text)];
  final spans = <TextSpan>[];
  var start = 0;
  for (final match in RegExp(
    RegExp.escape(quote),
    caseSensitive: false,
  ).allMatches(text)) {
    spans.add(TextSpan(text: text.substring(start, match.start)));
    spans.add(
      TextSpan(
        text: match.group(0),
        style: const TextStyle(
          backgroundColor: AppColors.amber,
          color: AppColors.text,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    start = match.end;
  }
  spans.add(TextSpan(text: text.substring(start)));
  return spans;
}
