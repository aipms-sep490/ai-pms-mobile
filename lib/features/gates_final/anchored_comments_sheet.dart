import 'package:material_ui/material_ui.dart';

import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

/// Bottom sheet displaying and managing Gate Anchored Comments (`INFO` / `WARNING` / `CRITICAL`).
Future<bool> showAnchoredCommentsSheet(
  BuildContext context, {
  required AuthController auth,
  required int projectId,
  required String gateCode,
  bool readOnly = false,
}) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _AnchoredCommentsSheet(
      auth: auth,
      projectId: projectId,
      gateCode: gateCode,
      readOnly: readOnly,
    ),
  );
  return changed == true;
}

class _AnchoredCommentsSheet extends StatefulWidget {
  const _AnchoredCommentsSheet({
    required this.auth,
    required this.projectId,
    required this.gateCode,
    this.readOnly = false,
  });

  final AuthController auth;
  final int projectId;
  final String gateCode;
  final bool readOnly;

  @override
  State<_AnchoredCommentsSheet> createState() => _AnchoredCommentsSheetState();
}

class _AnchoredCommentsSheetState extends State<_AnchoredCommentsSheet> {
  final _anchorCtrl = TextEditingController();
  final _contentCtrl = TextEditingController();
  String _severity = 'INFO';
  List<Json> _comments = const [];
  bool _loading = true;
  bool _saving = false;
  bool _mutated = false;
  String? _error;

  bool get _isLecturer => widget.auth.user?.isLecturer ?? false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _anchorCtrl.dispose();
    _contentCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/hub/gates/${widget.gateCode}/anchored-comments',
      );
      final list = raw is List
          ? recordsOf(raw)
          : raw is Json && raw['items'] is List
          ? recordsOf(raw['items'])
          : const <Json>[];
      if (!mounted) return;
      setState(() {
        _comments = list;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = errorText(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _create() async {
    final anchor = _anchorCtrl.text.trim();
    final content = _contentCtrl.text.trim();
    if (_saving || anchor.isEmpty || content.isEmpty) {
      setState(() => _error = 'Nhập vị trí tham chiếu và nội dung nhận xét.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/hub/gates/${widget.gateCode}/anchored-comments',
        method: 'POST',
        body: {'anchorRef': anchor, 'severity': _severity, 'content': content},
      );
      if (!mounted) return;
      _anchorCtrl.clear();
      _contentCtrl.clear();
      _mutated = true;
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
      }, projectId: widget.projectId);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resolve(Object commentId) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/hub/gates/${widget.gateCode}/anchored-comments/$commentId/resolve',
        method: 'POST',
      );
      if (!mounted) return;
      _mutated = true;
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
      }, projectId: widget.projectId);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canMutate =
        !widget.readOnly && !OfflineReadOnlyScope.isOfflineOf(context);
    final isStaff =
        _isLecturer || (widget.auth.user?.isDepartmentStaff ?? false);
    final severities = isStaff
        ? const ['INFO', 'WARNING', 'CRITICAL']
        : const ['INFO', 'WARNING'];
    if (!severities.contains(_severity)) _severity = 'INFO';

    return KeyboardSafeSheet(
      title: 'Nhận xét minh chứng · ${widget.gateCode}',
      onClose: () => Navigator.pop(context, _mutated),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            Notice(_error!, retry: _loading ? null : _load),
            const SizedBox(height: 12),
          ],
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Đang tải nhận xét minh chứng',
                ),
              ),
            )
          else if (_comments.isEmpty)
            const Surface(
              child: Text('Chưa có nhận xét gắn minh chứng cho cổng này.'),
            )
          else
            for (final c in _comments)
              Builder(
                builder: (context) {
                  final sev = textOf(c, 'severity', '').toUpperCase();
                  final isCritical = sev == 'CRITICAL';
                  final canResolveThis =
                      canMutate &&
                      c['resolvedAt'] == null &&
                      (!isCritical || isStaff);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Surface(
                      accentColor: c['resolvedAt'] != null
                          ? AppColors.success
                          : isCritical
                          ? AppColors.danger
                          : AppColors.info,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              StatusBadge(
                                statusText(c['severity']),
                                tone: StatusBadge.toneForStatus(
                                  c['severity'] as String?,
                                ),
                              ),
                              if (c['resolvedAt'] != null)
                                const StatusBadge(
                                  'Đã giải quyết',
                                  tone: StatusTone.success,
                                ),
                              Text(
                                textOf(c, 'anchorRef'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(textOf(c, 'content')),
                          const SizedBox(height: 6),
                          Text(
                            displayDate(c['createdAt']),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                          if (canResolveThis) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: OutlinedButton.icon(
                                onPressed: _saving
                                    ? null
                                    : () => _resolve(c['id']),
                                icon: const Icon(
                                  Icons.check_circle_outline,
                                  size: 18,
                                ),
                                label: const Text('Đánh dấu đã giải quyết'),
                              ),
                            ),
                          ] else if (c['resolvedAt'] == null &&
                              isCritical &&
                              !isStaff) ...[
                            const SizedBox(height: 8),
                            const Text(
                              'Chỉ GVHD / Giảng viên phản biện xác nhận giải quyết mục Nghiêm trọng.',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
          if (canMutate) ...[
            const SizedBox(height: 16),
            Surface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Thêm nhận xét gắn vị trí',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('anchored-comment-anchor'),
                    controller: _anchorCtrl,
                    enabled: !_saving,
                    maxLength: 120,
                    decoration: const InputDecoration(
                      labelText: 'Vị trí tham chiếu',
                      hintText: 'Ví dụ: SRS trang 12 / Slide 5',
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Mức độ nhận xét',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  HorizontalChoices(
                    children: [
                      for (final sev in severities)
                        ChoiceChip(
                          label: Text(statusText(sev)),
                          selected: _severity == sev,
                          onSelected: _saving
                              ? null
                              : (_) => setState(() => _severity = sev),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('anchored-comment-content'),
                    controller: _contentCtrl,
                    enabled: !_saving,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                      labelText: 'Nội dung nhận xét',
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const Key('anchored-comment-submit'),
                    onPressed: _saving ? null : _create,
                    icon: const Icon(Icons.add_comment_outlined, size: 18),
                    label: Text(_saving ? 'Đang gửi…' : 'Gửi nhận xét'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
