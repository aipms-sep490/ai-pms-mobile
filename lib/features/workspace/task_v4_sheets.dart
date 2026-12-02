import 'package:material_ui/material_ui.dart';

import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../auth/auth_controller.dart';
import 'workspace_models.dart';

const List<String> v4TaskCategories = [
  'FEATURE',
  'BUG',
  'TECH_DEBT',
  'RESEARCH',
  'DOCUMENTATION',
  'MARKETING_RESEARCH',
  'MARKETING_CONTENT',
  'MARKETING_CAMPAIGN',
  'DESIGN',
  'TESTING',
];

const List<String> v4HandoffFlags = [
  'NONE',
  'WAITING_FOR_IT',
  'WAITING_FOR_MKT',
];

String taskCategoryLabel(String? raw) => switch (raw?.toUpperCase()) {
  'FEATURE' => 'Tính năng',
  'BUG' => 'Sửa lỗi',
  'TECH_DEBT' => 'Nợ kỹ thuật',
  'RESEARCH' => 'Nghiên cứu',
  'DOCUMENTATION' => 'Tài liệu',
  'MARKETING_RESEARCH' => 'Nghiên cứu thị trường',
  'MARKETING_CONTENT' => 'Nội dung Marketing',
  'MARKETING_CAMPAIGN' => 'Chiến dịch Marketing',
  'DESIGN' => 'Thiết kế UI/UX',
  'TESTING' => 'Kiểm thử QA',
  _ => raw ?? '—',
};

/// Modal sheet for updating V4 5-Axis taxonomy & handoff flag via `PATCH /api/v1/tasks/{id}/taxonomy`.
Future<Json?> showTaskTaxonomySheet(
  BuildContext context, {
  required AuthController auth,
  required Json task,
  required String concurrencyToken,
}) => showModalBottomSheet<Json>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => _TaskTaxonomySheet(
    auth: auth,
    task: task,
    concurrencyToken: concurrencyToken,
  ),
);

class _TaskTaxonomySheet extends StatefulWidget {
  const _TaskTaxonomySheet({
    required this.auth,
    required this.task,
    required this.concurrencyToken,
  });

  final AuthController auth;
  final Json task;
  final String concurrencyToken;

  @override
  State<_TaskTaxonomySheet> createState() => _TaskTaxonomySheetState();
}

class _TaskTaxonomySheetState extends State<_TaskTaxonomySheet> {
  String? _category;
  String _handoffFlag = 'NONE';
  late final TextEditingController _subStatusCtrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final rawCat = widget.task['taskCategory'] as String?;
    _category = v4TaskCategories.contains(rawCat) ? rawCat : null;
    final rawFlag = widget.task['handoffFlag'] as String?;
    _handoffFlag = v4HandoffFlags.contains(rawFlag) ? rawFlag! : 'NONE';
    _subStatusCtrl = TextEditingController(
      text: textOf(widget.task, 'disciplineSubStatus', ''),
    );
  }

  @override
  void dispose() {
    _subStatusCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final subStatus = _subStatusCtrl.text.trim();
      final updated = objectOf(
        await widget.auth.request(
          '/api/v1/tasks/${idOf(widget.task)}/taxonomy',
          method: 'PATCH',
          body: {
            if (_category != null) 'taskCategory': _category,
            if (subStatus.isNotEmpty) 'disciplineSubStatus': subStatus,
            'handoffFlag': _handoffFlag,
            if (widget.concurrencyToken.isNotEmpty)
              'concurrencyToken': widget.concurrencyToken,
          },
        ),
      );
      if (mounted) Navigator.pop(context, updated);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + inset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Phân loại 5 trục & bàn giao',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              key: const Key('task-taxonomy-category'),
              initialValue: _category,
              isExpanded: true,
              itemHeight: null,
              decoration: const InputDecoration(
                labelText: 'Danh mục công việc',
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Chưa phân loại'),
                ),
                for (final cat in v4TaskCategories)
                  DropdownMenuItem<String?>(
                    value: cat,
                    child: Text(taskCategoryLabel(cat)),
                  ),
              ],
              onChanged: _saving ? null : (v) => setState(() => _category = v),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('task-taxonomy-substatus'),
              controller: _subStatusCtrl,
              enabled: !_saving,
              maxLength: 60,
              decoration: const InputDecoration(
                labelText: 'Trạng thái chuyên môn (không bắt buộc)',
                hintText: 'Ví dụ: API_READY, DESIGN_REVIEW',
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Cờ bàn giao liên ngành (Handoff)',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
            const SizedBox(height: 8),
            HorizontalChoices(
              children: [
                for (final flag in v4HandoffFlags)
                  ChoiceChip(
                    key: ValueKey('handoff/$flag'),
                    label: Text(
                      flag == 'NONE' ? 'Không chờ' : statusText(flag),
                    ),
                    selected: _handoffFlag == flag,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _handoffFlag = flag),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  key: const Key('task-taxonomy-save-btn'),
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Đang lưu…' : 'Lưu phân loại'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Modal sheet for updating Sprint & Story Points via `PUT /api/v1/tasks/{id}/board`.
Future<Json?> showTaskBoardSheet(
  BuildContext context, {
  required AuthController auth,
  required int projectId,
  required Json task,
  required String concurrencyToken,
}) => showModalBottomSheet<Json>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => _TaskBoardSheet(
    auth: auth,
    projectId: projectId,
    task: task,
    concurrencyToken: concurrencyToken,
  ),
);

class _TaskBoardSheet extends StatefulWidget {
  const _TaskBoardSheet({
    required this.auth,
    required this.projectId,
    required this.task,
    required this.concurrencyToken,
  });

  final AuthController auth;
  final int projectId;
  final Json task;
  final String concurrencyToken;

  @override
  State<_TaskBoardSheet> createState() => _TaskBoardSheetState();
}

class _TaskBoardSheetState extends State<_TaskBoardSheet> {
  List<Json> _sprints = const [];
  int? _sprintId;
  int? _storyPoints;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _sprintId = widget.task['sprintId'] is int
        ? widget.task['sprintId'] as int
        : null;
    _storyPoints = widget.task['storyPoints'] is int
        ? widget.task['storyPoints'] as int
        : null;
    _loadSprints();
  }

  Future<void> _loadSprints() async {
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/sprints?page=1&pageSize=20',
      );
      final items = raw is Json && raw['items'] is List
          ? recordsOf(raw['items'])
          : raw is List
          ? recordsOf(raw)
          : const <Json>[];
      if (!mounted) return;
      final validIds = items.map((s) => idOf(s)).toSet();
      setState(() {
        _sprints = items;
        if (_sprintId != null && !validIds.contains(_sprintId)) {
          _sprintId = null;
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final labels = (widget.task['labels'] as List? ?? const [])
          .whereType<String>()
          .toList();
      final updated = objectOf(
        await widget.auth.request(
          '/api/v1/tasks/${idOf(widget.task)}/board',
          method: 'PUT',
          body: {
            'sprintId': _sprintId,
            'storyPoints': _storyPoints,
            'labels': labels,
            'concurrencyToken': widget.concurrencyToken,
          },
        ),
      );
      if (mounted) Navigator.pop(context, updated);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + inset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Sprint & Story Points',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: LinearProgressIndicator(),
              )
            else ...[
              DropdownButtonFormField<int?>(
                key: const Key('task-board-sprint'),
                initialValue: _sprintId,
                isExpanded: true,
                itemHeight: null,
                decoration: const InputDecoration(labelText: 'Sprint'),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Backlog (chưa gắn Sprint)'),
                  ),
                  for (final s in _sprints)
                    DropdownMenuItem<int?>(
                      value: idOf(s),
                      child: Text(
                        '${textOf(s, 'name')}${s['status'] == 'ACTIVE' ? ' (Đang chạy)' : ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) => setState(() => _sprintId = v),
              ),
              const SizedBox(height: 14),
              const Text(
                'Story Points',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
              ),
              const SizedBox(height: 8),
              HorizontalChoices(
                children: [
                  ChoiceChip(
                    label: const Text('Chưa đặt'),
                    selected: _storyPoints == null,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _storyPoints = null),
                  ),
                  for (final pts in const [1, 2, 3, 5, 8, 13])
                    ChoiceChip(
                      label: Text('$pts SP'),
                      selected: _storyPoints == pts,
                      onSelected: _saving
                          ? null
                          : (_) => setState(() => _storyPoints = pts),
                    ),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  key: const Key('task-board-save-btn'),
                  onPressed: _saving || _loading ? null : _save,
                  child: Text(_saving ? 'Đang lưu…' : 'Lưu cập nhật'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
