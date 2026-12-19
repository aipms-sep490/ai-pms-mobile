import 'package:material_ui/material_ui.dart';

import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

String _stageLabel(String gateCode) => switch (gateCode.trim().toUpperCase()) {
  'G1' || 'GATE_1' || 'STAGE_1' => 'Chặng 1',
  'G2' || 'GATE_2' || 'STAGE_2' => 'Chặng 2',
  'G3' || 'GATE_3' || 'STAGE_3' => 'Chặng 3',
  'M4' || 'MILESTONE_4' => 'Mốc 4',
  _ => gateCode,
};

/// Bottom sheet displaying and managing Stage Anchored Comments (`INFO` / `WARNING` / `CRITICAL`).
Future<bool> showAnchoredCommentsSheet(
  BuildContext context, {
  required AuthController auth,
  required int projectId,
  required String gateCode,
  int? evidenceId,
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
      evidenceId: evidenceId,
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
    this.evidenceId,
    this.readOnly = false,
  });

  final AuthController auth;
  final int projectId;
  final String gateCode;
  final int? evidenceId;
  final bool readOnly;

  @override
  State<_AnchoredCommentsSheet> createState() => _AnchoredCommentsSheetState();
}

class _AnchoredCommentsSheetState extends State<_AnchoredCommentsSheet> {
  final _anchorCtrl = TextEditingController();
  final _contentCtrl = TextEditingController();
  String _severity = 'INFO';
  String _filter = 'ALL'; // ALL | CRITICAL | UNRESOLVED
  bool _showComposer = false;
  List<Json> _comments = const [];
  bool _loading = true;
  bool _saving = false;
  bool _mutated = false;
  String? _error;

  bool get _isLecturer => widget.auth.user?.isLecturer ?? false;

  @override
  void initState() {
    super.initState();
    _showComposer =
        _isLecturer || (widget.auth.user?.isDepartmentStaff ?? false);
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
        body: {
          'anchorRef': anchor,
          'severity': _severity,
          'content': content,
          if (widget.evidenceId != null && widget.evidenceId! > 0)
            'evidenceId': widget.evidenceId,
        },
      );
      if (!mounted) return;
      _anchorCtrl.clear();
      _contentCtrl.clear();
      _mutated = true;
      _showComposer = false;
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

  List<Json> get _filteredComments {
    return switch (_filter) {
      'CRITICAL' =>
        _comments
            .where((c) => textOf(c, 'severity', '').toUpperCase() == 'CRITICAL')
            .toList(),
      'UNRESOLVED' => _comments.where((c) => c['resolvedAt'] == null).toList(),
      _ => _comments,
    };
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

    final stageName = _stageLabel(widget.gateCode);
    final criticalCount = _comments
        .where((c) => textOf(c, 'severity', '').toUpperCase() == 'CRITICAL')
        .length;
    final unresolvedCount = _comments
        .where((c) => c['resolvedAt'] == null)
        .length;
    final visible = _filteredComments;

    return KeyboardSafeSheet(
      title: 'Nhận xét minh chứng · $stageName',
      onClose: () => Navigator.pop(context, _mutated),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            Notice(_error!, retry: _loading ? null : _load),
            const SizedBox(height: 12),
          ],
          if (!_loading && _comments.isNotEmpty) ...[
            HorizontalChoices(
              children: [
                ChoiceChip(
                  label: Text('Tất cả (${_comments.length})'),
                  selected: _filter == 'ALL',
                  onSelected: (_) => setState(() => _filter = 'ALL'),
                ),
                ChoiceChip(
                  label: Text('Nghiêm trọng ($criticalCount)'),
                  selected: _filter == 'CRITICAL',
                  onSelected: (_) => setState(() => _filter = 'CRITICAL'),
                ),
                ChoiceChip(
                  label: Text('Chưa giải quyết ($unresolvedCount)'),
                  selected: _filter == 'UNRESOLVED',
                  onSelected: (_) => setState(() => _filter = 'UNRESOLVED'),
                ),
              ],
            ),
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
              child: Text('Chưa có nhận xét gắn minh chứng cho Chặng này.'),
            )
          else if (visible.isEmpty)
            const Surface(
              child: Text('Không có nhận xét nào khớp bộ lọc đã chọn.'),
            )
          else
            for (final c in visible)
              Builder(
                builder: (context) {
                  final sev = textOf(c, 'severity', '').toUpperCase();
                  final isCritical = sev == 'CRITICAL';
                  final canResolveThis =
                      canMutate &&
                      c['resolvedAt'] == null &&
                      (!isCritical || isStaff);
                  final authorName = textOf(
                    c,
                    'authorName',
                    textOf(c, 'createdByName', textOf(c, 'authorFullName', '')),
                  );
                  final authorRole = textOf(c, 'authorRole', '');
                  final authorMeta = [
                    if (authorName.isNotEmpty) authorName,
                    if (authorRole.isNotEmpty) roleDisplayName(authorRole),
                    displayDate(c['createdAt']),
                  ].join(' · ');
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
                            authorMeta,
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
            const SizedBox(height: 12),
            if (!_showComposer && _comments.isNotEmpty)
              OutlinedButton.icon(
                key: const Key('anchored-comment-toggle-composer'),
                onPressed: _saving
                    ? null
                    : () => setState(() => _showComposer = true),
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                label: const Text('+ Thêm nhận xét mới'),
              )
            else
              Surface(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Thêm nhận xét gắn vị trí',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (_comments.isNotEmpty)
                          IconButton(
                            key: const Key('anchored-comment-toggle-composer'),
                            tooltip: 'Thu gọn biểu mẫu',
                            onPressed: _saving
                                ? null
                                : () => setState(() => _showComposer = false),
                            icon: const Icon(Icons.expand_less),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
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
                    AcademicAction(
                      buttonKey: const Key('anchored-comment-submit'),
                      label: _saving ? 'Đang gửi…' : 'Gửi nhận xét',
                      intent: ActionIntent.primary,
                      glyph: const Icon(Icons.send_outlined, size: 18),
                      loading: _saving,
                      onPressed: _create,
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
