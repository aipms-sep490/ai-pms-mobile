import 'package:material_ui/material_ui.dart';

import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import 'workspace_models.dart';

/// Exact categories mirroring backend `TaskTaxonomyCatalog` (`ProjectLabelContracts.cs`).
const List<String> v4ItTaskCategories = [
  'Requirement/SRS',
  'Architecture/DB',
  'UI/UX Design',
  'Frontend',
  'Backend',
  'Integration/External API',
  'Testing/QA',
  'Fix Bug/Refactor',
  'DevOps/Deploy',
];

const List<String> v4MktTaskCategories = [
  'Market Research',
  'Strategy & STP',
  'Content & Copy',
  'Creative/Visual',
  'Campaign/Channel',
  'Budget & Media',
  'Analytics & Report',
  'Revision/Brand Fix',
];

const List<String> v4IntegrationTaskCategories = [
  'Product-Market Align',
  'Landing & Conversion',
  'Event & Tracking Spec',
  'Pilot & A/B Experiment',
  'Joint Demo & Pitch',
];

const List<String> v4TaskCategories = [
  ...v4ItTaskCategories,
  ...v4MktTaskCategories,
  ...v4IntegrationTaskCategories,
];

const List<String> v4ItSubStatuses = [
  'CODING',
  'PR_OPENED',
  'QA_TESTING',
  'BUG_RETURNED',
  'MERGED_DEPLOYED',
];

const List<String> v4MktSubStatuses = [
  'DRAFTING',
  'INTERNAL_REVIEW',
  'MENTOR_BRAND_REVIEW',
  'REVISION_NEEDED',
  'SCHEDULED_LIVE',
  'MEASURED',
];

const List<String> v4AllSubStatuses = [...v4ItSubStatuses, ...v4MktSubStatuses];

const List<String> v4HandoffFlags = [
  'NONE',
  'WAITING_FOR_IT',
  'WAITING_FOR_MKT',
];

String taskCategoryLabel(String? raw) => switch (raw) {
  'Requirement/SRS' => 'Yêu cầu / SRS (IT)',
  'Architecture/DB' => 'Kiến trúc / CSDL (IT)',
  'UI/UX Design' => 'Thiết kế UI/UX (IT)',
  'Frontend' => 'Frontend (IT)',
  'Backend' => 'Backend (IT)',
  'Integration/External API' => 'Tích hợp / API ngoài (IT)',
  'Testing/QA' => 'Kiểm thử / QA (IT)',
  'Fix Bug/Refactor' => 'Sửa lỗi / Refactor (IT)',
  'DevOps/Deploy' => 'DevOps / Triển khai (IT)',
  'Market Research' => 'Nghiên cứu thị trường (MKT)',
  'Strategy & STP' => 'Chiến lược & STP (MKT)',
  'Content & Copy' => 'Nội dung & Copy (MKT)',
  'Creative/Visual' => 'Sáng tạo / Hình ảnh (MKT)',
  'Campaign/Channel' => 'Chiến dịch / Kênh (MKT)',
  'Budget & Media' => 'Ngân sách & Media (MKT)',
  'Analytics & Report' => 'Phân tích & Báo cáo (MKT)',
  'Revision/Brand Fix' => 'Chỉnh sửa thương hiệu (MKT)',
  'Product-Market Align' => 'Đồng bộ Sản phẩm - Thị trường (Liên ngành)',
  'Landing & Conversion' => 'Landing Page & Chuyển đổi (Liên ngành)',
  'Event & Tracking Spec' => 'Đo lường & Tracking (Liên ngành)',
  'Pilot & A/B Experiment' => 'Thử nghiệm Pilot / A/B (Liên ngành)',
  'Joint Demo & Pitch' => 'Demo & Thuyết trình chung (Liên ngành)',
  // Legacy fallback labels for older cached/test fixtures
  'FEATURE' => 'Tính năng',
  'BUG' => 'Sửa lỗi',
  'TECH_DEBT' => 'Nợ kỹ thuật',
  'RESEARCH' => 'Nghiên cứu',
  'DOCUMENTATION' => 'Tài liệu',
  _ => raw ?? '—',
};

String disciplineSubStatusLabel(String? raw) => switch (raw?.toUpperCase()) {
  'CODING' => 'Đang lập trình (IT)',
  'PR_OPENED' => 'Đã mở PR (IT)',
  'QA_TESTING' => 'Đang kiểm thử QA (IT)',
  'BUG_RETURNED' => 'Trả lỗi cần sửa (IT)',
  'MERGED_DEPLOYED' => 'Đã gộp / Triển khai (IT)',
  'DRAFTING' => 'Đang soạn thảo (MKT)',
  'INTERNAL_REVIEW' => 'Duyệt nội bộ (MKT)',
  'MENTOR_BRAND_REVIEW' => 'Mentor duyệt Brand (MKT)',
  'REVISION_NEEDED' => 'Cần chỉnh sửa (MKT)',
  'SCHEDULED_LIVE' => 'Đã lên lịch chạy (MKT)',
  'MEASURED' => 'Đã đo lường (MKT)',
  _ => raw ?? '—',
};

/// Modal sheet for updating V4 5-Axis taxonomy & handoff flag via `PATCH /api/v1/tasks/{id}/taxonomy`.
Future<Json?> showTaskTaxonomySheet(
  BuildContext context, {
  required AuthController auth,
  required Json task,
  required String concurrencyToken,
  String? projectTrack,
}) => showModalBottomSheet<Json>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => _TaskTaxonomySheet(
    auth: auth,
    task: task,
    concurrencyToken: concurrencyToken,
    projectTrack: projectTrack,
  ),
);

class _TaskTaxonomySheet extends StatefulWidget {
  const _TaskTaxonomySheet({
    required this.auth,
    required this.task,
    required this.concurrencyToken,
    this.projectTrack,
  });

  final AuthController auth;
  final Json task;
  final String concurrencyToken;
  final String? projectTrack;

  @override
  State<_TaskTaxonomySheet> createState() => _TaskTaxonomySheetState();
}

class _TaskTaxonomySheetState extends State<_TaskTaxonomySheet> {
  String? _category;
  String? _subStatus;
  String _handoffFlag = 'NONE';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final rawCat = (widget.task['taskCategory'] as String?)?.trim();
    if (rawCat != null && rawCat.isNotEmpty) {
      final matched = v4TaskCategories.where(
        (c) => c.toLowerCase() == rawCat.toLowerCase(),
      );
      _category = matched.isNotEmpty ? matched.first : null;
    }
    final rawSub = (widget.task['disciplineSubStatus'] as String?)
        ?.trim()
        .toUpperCase();
    _subStatus = rawSub != null && v4AllSubStatuses.contains(rawSub)
        ? rawSub
        : null;
    final rawFlag = (widget.task['handoffFlag'] as String?)
        ?.trim()
        .toUpperCase();
    _handoffFlag = rawFlag != null && v4HandoffFlags.contains(rawFlag)
        ? rawFlag
        : 'NONE';
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = objectOf(
        await widget.auth.request(
          '/api/v1/tasks/${idOf(widget.task)}/taxonomy',
          method: 'PATCH',
          body: {
            'taskCategory': _category ?? '',
            'disciplineSubStatus': _subStatus ?? '',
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

  List<String> get _allowedCategories {
    final track = (widget.projectTrack ?? '').trim().toUpperCase();
    final base = switch (track) {
      'IT_ONLY' => v4ItTaskCategories,
      'MKT_ONLY' => v4MktTaskCategories,
      _ => v4TaskCategories,
    };
    if (_category != null && !base.contains(_category)) {
      return [_category!, ...base];
    }
    return base;
  }

  List<String> get _allowedSubStatuses {
    final track = (widget.projectTrack ?? '').trim().toUpperCase();
    final base = switch (track) {
      'IT_ONLY' => v4ItSubStatuses,
      'MKT_ONLY' => v4MktSubStatuses,
      _ => v4AllSubStatuses,
    };
    if (_subStatus != null && !base.contains(_subStatus)) {
      return [_subStatus!, ...base];
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = (MediaQuery.sizeOf(context).height - inset - 48).clamp(
      260.0,
      MediaQuery.sizeOf(context).height * 0.9,
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Phân loại 5 trục & bàn giao',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Đóng',
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  FeedbackBanner(_error!, failed: true),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  key: const Key('task-taxonomy-category'),
                  initialValue: _category,
                  isExpanded: true,
                  itemHeight: null,
                  decoration: const InputDecoration(
                    labelText: 'Danh mục công việc (chuẩn học vụ)',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Chưa phân loại'),
                    ),
                    for (final cat in _allowedCategories)
                      DropdownMenuItem<String?>(
                        value: cat,
                        child: Text(taskCategoryLabel(cat)),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _category = v),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Trạng thái chuyên môn (IT / MKT)',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  key: const Key('task-taxonomy-substatus'),
                  initialValue: _subStatus,
                  isExpanded: true,
                  itemHeight: null,
                  decoration: const InputDecoration(
                    labelText: 'Chọn trạng thái chuyên môn (không bắt buộc)',
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Không đặt'),
                    ),
                    for (final sub in _allowedSubStatuses)
                      DropdownMenuItem<String?>(
                        value: sub,
                        child: Text(disciplineSubStatusLabel(sub)),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _subStatus = v),
                ),
                const SizedBox(height: 14),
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
                const SizedBox(height: 18),
                FilledButton(
                  key: const Key('task-taxonomy-save-btn'),
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Đang lưu…' : 'Lưu phân loại'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Hủy'),
                ),
              ],
            ),
          ),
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
  int? _initialSprintId;
  int? _storyPoints;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _error;

  @override
  void initState() {
    super.initState();
    _sprintId = widget.task['sprintId'] is int
        ? widget.task['sprintId'] as int
        : null;
    _initialSprintId = _sprintId;
    _storyPoints = widget.task['storyPoints'] is int
        ? widget.task['storyPoints'] as int
        : null;
    _loadSprints();
  }

  Future<void> _loadSprints() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final collected = <Json>[];
      var page = 1;
      while (page <= 5) {
        final raw = await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/sprints?page=$page&pageSize=50',
        );
        if (!mounted) return;
        final items = raw is Json && raw['items'] is List
            ? recordsOf(raw['items'])
            : raw is List
            ? recordsOf(raw)
            : const <Json>[];
        collected.addAll(items);
        final totalPages = raw is Json && raw['totalPages'] is int
            ? raw['totalPages'] as int
            : 1;
        if (page >= totalPages || items.isEmpty) break;
        page++;
      }
      if (!mounted) return;
      // Preserve current sprint even if it wasn't returned in fetched pages so saving
      // story points never silently clears sprintId!
      final validIds = collected.map((s) => idOf(s)).toSet();
      if (_sprintId != null && !validIds.contains(_sprintId)) {
        collected.insert(0, {
          'id': _sprintId,
          'name': textOf(widget.task, 'sprintName', 'Đợt #$_sprintId'),
          'status': 'ACTIVE',
        });
      }
      setState(() {
        _sprints = collected;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loadError = errorText(error);
          _loading = false;
        });
      }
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
    final maxH = (MediaQuery.sizeOf(context).height - inset - 48).clamp(
      260.0,
      MediaQuery.sizeOf(context).height * 0.9,
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Đợt làm việc & Điểm độ khó',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Đóng',
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  FeedbackBanner(_error!, failed: true),
                ],
                const SizedBox(height: 12),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: LinearProgressIndicator(),
                  )
                else if (_loadError != null)
                  Notice(_loadError!, retry: _loadSprints)
                else ...[
                  DropdownButtonFormField<int?>(
                    key: const Key('task-board-sprint'),
                    initialValue: _sprintId,
                    isExpanded: true,
                    itemHeight: null,
                    decoration: const InputDecoration(
                      labelText: 'Đợt làm việc',
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Kho chờ (chưa gắn đợt)'),
                      ),
                      for (final s in _sprints)
                        () {
                          final sid = idOf(s);
                          final st = textOf(s, 'status', '').toUpperCase();
                          final isCompleted =
                              st == 'COMPLETED' && sid != _initialSprintId;
                          return DropdownMenuItem<int?>(
                            value: sid,
                            enabled: !isCompleted,
                            child: Text(
                              '${textOf(s, 'name')}${st == 'ACTIVE'
                                  ? ' (Đang chạy)'
                                  : st == 'COMPLETED'
                                  ? ' (Đã kết thúc)'
                                  : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: isCompleted
                                  ? const TextStyle(color: AppColors.textMuted)
                                  : null,
                            ),
                          );
                        }(),
                    ],
                    onChanged: _saving
                        ? null
                        : (v) => setState(() => _sprintId = v),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Điểm độ khó',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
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
                const SizedBox(height: 18),
                FilledButton(
                  key: const Key('task-board-save-btn'),
                  onPressed: _saving || _loading || _loadError != null
                      ? null
                      : _save,
                  child: Text(_saving ? 'Đang lưu…' : 'Lưu cập nhật'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Hủy'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
