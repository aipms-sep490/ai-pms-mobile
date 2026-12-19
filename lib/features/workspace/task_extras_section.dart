import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import 'workspace_models.dart';

/// Displays V4 task extras (criteria checklist, labels/taxonomy, comments) inside TaskDetailScreen.
class TaskExtrasSection extends StatefulWidget {
  const TaskExtrasSection({
    super.key,
    required this.auth,
    required this.task,
    required this.projectId,
    required this.canEdit,
    required this.onChanged,
    this.onTaskMetadataChanged,
    this.showCriteriaAndLabels = true,
    this.showComments = true,
  });

  final AuthController auth;
  final Json task;
  final int projectId;
  final bool canEdit;
  final VoidCallback onChanged;
  final VoidCallback? onTaskMetadataChanged;
  final bool showCriteriaAndLabels;
  final bool showComments;

  @override
  State<TaskExtrasSection> createState() => _TaskExtrasSectionState();
}

class _TaskExtrasSectionState extends State<TaskExtrasSection> {
  final _commentCtrl = TextEditingController();
  final _criterionCtrl = TextEditingController();

  Json? _criteria;
  List<Json> _comments = [];
  int _commentPage = 1;
  int _commentTotalPages = 1;
  bool _loadingMoreComments = false;
  List<Json> _projectLabels = [];
  bool _loading = true;
  bool _postingComment = false;
  bool _togglingCriterion = false;
  bool _savingLabels = false;
  bool _openingLabels = false;
  String? _loadError;
  String? _notice;
  bool _failed = false;

  int get _taskId => idOf(widget.task);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant TaskExtrasSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task['id'] != widget.task['id'] ||
        oldWidget.task['concurrencyToken'] != widget.task['concurrencyToken']) {
      _load();
    }
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    _criterionCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    String? err;
    void recordError(Object e) {
      if (e is ApiException && e.statusCode == 404) return;
      err ??= errorText(e);
    }

    try {
      final results = await Future.wait<Object?>([
        widget.auth.request('/api/v1/tasks/$_taskId/criteria').catchError((
          Object e,
        ) {
          recordError(e);
          return null;
        }),
        widget.auth
            .request('/api/v1/tasks/$_taskId/comments?page=1&pageSize=30')
            .catchError((Object e) {
              recordError(e);
              return null;
            }),
        widget.auth
            .request('/api/v1/projects/${widget.projectId}/labels')
            .catchError((_) => null),
      ]);
      if (!mounted) return;
      setState(() {
        _criteria = results[0] is Json ? results[0] as Json : _criteria;
        if (results[1] is Json && (results[1] as Json)['items'] is List) {
          final cMap = results[1] as Json;
          _comments = recordsOf(cMap['items']);
          _commentPage = 1;
          _commentTotalPages = (cMap['totalPages'] as num?)?.toInt() ?? 1;
        }
        if (results[2] is List) {
          _projectLabels = recordsOf(results[2]);
        }
        _loadError = err;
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

  Future<void> _toggleCriterion(Json item) async {
    if (_togglingCriterion) return;
    final current = item['isCompleted'] == true;
    setState(() {
      _togglingCriterion = true;
      _notice = null;
    });
    try {
      final updated = objectOf(
        await widget.auth.request(
          '/api/v1/tasks/$_taskId/criteria/${idOf(item)}',
          method: 'PATCH',
          body: {'isCompleted': !current},
        ),
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _criteria = updated;
          _failed = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _togglingCriterion = false);
    }
  }

  Future<void> _addCriterion() async {
    final title = _criterionCtrl.text.trim();
    if (_togglingCriterion || title.isEmpty || _criteria == null) return;
    setState(() {
      _togglingCriterion = true;
      _notice = null;
    });
    try {
      // Re-fetch latest criteria before PUT to prevent overwriting teammate edits.
      final latestRaw = await widget.auth
          .request('/api/v1/tasks/$_taskId/criteria')
          .catchError((_) => _criteria);
      final latestCriteria = latestRaw is Json ? latestRaw : _criteria!;
      final items = recordsOf(latestCriteria['items'] ?? const <dynamic>[]);
      final updated = objectOf(
        await widget.auth.request(
          '/api/v1/tasks/$_taskId/criteria',
          method: 'PUT',
          body: {
            'items': [
              for (final row in items)
                {
                  'title': textOf(row, 'title'),
                  'isCompleted': row['isCompleted'] == true,
                },
              {'title': title, 'isCompleted': false},
            ],
          },
        ),
      );
      _criterionCtrl.clear();
      widget.onChanged();
      if (mounted) {
        setState(() {
          _criteria = updated;
          _failed = false;
          _notice = 'Đã thêm tiêu chí hoàn thành.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _togglingCriterion = false);
    }
  }

  Future<void> _loadMoreComments() async {
    if (_loadingMoreComments || _commentPage >= _commentTotalPages) return;
    setState(() => _loadingMoreComments = true);
    try {
      final next = _commentPage + 1;
      final raw = await widget.auth.request(
        '/api/v1/tasks/$_taskId/comments?page=$next&pageSize=30',
      );
      if (!mounted) return;
      if (raw is Json && raw['items'] is List) {
        setState(() {
          _comments = [..._comments, ...recordsOf(raw['items'])];
          _commentPage = next;
          _commentTotalPages =
              (raw['totalPages'] as num?)?.toInt() ?? _commentTotalPages;
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingMoreComments = false);
    }
  }

  Future<void> _replaceCriteriaItems(
    List<Json> nextItems,
    String successNotice,
  ) async {
    if (_togglingCriterion) return;
    setState(() {
      _togglingCriterion = true;
      _notice = null;
    });
    try {
      final updated = objectOf(
        await widget.auth.request(
          '/api/v1/tasks/$_taskId/criteria',
          method: 'PUT',
          body: {'items': nextItems},
        ),
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _criteria = updated;
          _failed = false;
          _notice = successNotice;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _togglingCriterion = false);
    }
  }

  Future<void> _editCriterion(List<Json> allItems, int index) async {
    final ctrl = TextEditingController(
      text: textOf(allItems[index], 'title', ''),
    );
    final updatedTitle = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Sửa tiêu chí hoàn thành'),
        content: TextField(
          controller: ctrl,
          maxLength: 500,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nội dung tiêu chí'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              final text = ctrl.text.trim();
              if (text.isNotEmpty) Navigator.pop(dialog, text);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (!mounted || updatedTitle == null) return;
    final next = <Json>[
      for (var i = 0; i < allItems.length; i++)
        {
          'title': i == index ? updatedTitle : textOf(allItems[i], 'title'),
          'isCompleted': allItems[i]['isCompleted'] == true,
        },
    ];
    await _replaceCriteriaItems(next, 'Đã cập nhật tiêu chí hoàn thành.');
  }

  Future<void> _deleteCriterion(List<Json> allItems, int index) async {
    final next = <Json>[
      for (var i = 0; i < allItems.length; i++)
        if (i != index)
          {
            'title': textOf(allItems[i], 'title'),
            'isCompleted': allItems[i]['isCompleted'] == true,
          },
    ];
    await _replaceCriteriaItems(next, 'Đã xóa tiêu chí hoàn thành.');
  }

  Future<void> _editLabels() async {
    if (_savingLabels || _openingLabels) return;
    _openingLabels = true;
    final currentLabels = ((widget.task['labels'] as List?) ?? const [])
        .map((e) => '$e')
        .toSet();
    final selected = Set<String>.of(currentLabels);
    const maxLabels = 10;
    final newLabelCtrl = TextEditingController();
    bool creatingLabel = false;
    final bool? saved;
    try {
      saved = await showModalBottomSheet<bool>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheet) => StatefulBuilder(
          builder: (context, update) {
            final atLimit = selected.length >= maxLabels;
            return KeyboardSafeSheet(
              title: 'Gắn nhãn công việc (${selected.length}/$maxLabels)',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (atLimit) ...[
                    const FeedbackBanner(
                      'Mỗi công việc gắn tối đa $maxLabels nhãn.',
                      tone: StatusTone.warning,
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (_projectLabels.isEmpty)
                    const Text(
                      'Đồ án chưa có danh mục nhãn. Tạo nhanh nhãn mới bên dưới.',
                      style: TextStyle(color: AppColors.textMuted),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final label in _projectLabels)
                          Builder(
                            builder: (context) {
                              final slug = textOf(label, 'slug');
                              final isSelected = selected.contains(slug);
                              return FilterChip(
                                label: Text(textOf(label, 'name')),
                                selected: isSelected,
                                onSelected: !isSelected && atLimit
                                    ? null
                                    : (checked) => update(() {
                                        if (checked) {
                                          if (selected.length < maxLabels) {
                                            selected.add(slug);
                                          }
                                        } else {
                                          selected.remove(slug);
                                        }
                                      }),
                              );
                            },
                          ),
                      ],
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('project-label-create-input'),
                          controller: newLabelCtrl,
                          enabled: !creatingLabel,
                          maxLength: 32,
                          decoration: const InputDecoration(
                            labelText: 'Tạo nhãn mới cho đồ án',
                            hintText: 'VD: ui-ux, sprint-2',
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        key: const Key('project-label-create-btn'),
                        onPressed: creatingLabel
                            ? null
                            : () async {
                                final name = newLabelCtrl.text.trim();
                                if (name.isEmpty) return;
                                final slug = name
                                    .toLowerCase()
                                    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
                                    .replaceAll(RegExp(r'^-|-$'), '');
                                if (slug.isEmpty) return;
                                update(() => creatingLabel = true);
                                try {
                                  final created = objectOf(
                                    await widget.auth.request(
                                      '/api/v1/projects/${widget.projectId}/labels',
                                      method: 'POST',
                                      body: {'name': name, 'slug': slug},
                                    ),
                                  );
                                  newLabelCtrl.clear();
                                  _projectLabels = [..._projectLabels, created];
                                  if (selected.length < maxLabels) {
                                    selected.add(textOf(created, 'slug', slug));
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(errorText(e))),
                                    );
                                  }
                                } finally {
                                  if (context.mounted) {
                                    update(() => creatingLabel = false);
                                  }
                                }
                              },
                        child: const Text('Thêm'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () => Navigator.pop(sheet, true),
                    child: const Text('Lưu nhãn'),
                  ),
                ],
              ),
            );
          },
        ),
      );
    } finally {
      newLabelCtrl.dispose();
      _openingLabels = false;
    }
    if (!mounted || saved != true) return;
    setState(() {
      _savingLabels = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/tasks/$_taskId/taxonomy',
        method: 'PATCH',
        body: {
          'labels': selected.toList(),
          'concurrencyToken': widget.task['concurrencyToken'],
        },
      );
      (widget.onTaskMetadataChanged ?? widget.onChanged)();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã cập nhật nhãn công việc.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _savingLabels = false);
    }
  }

  Future<void> _sendComment() async {
    final content = _commentCtrl.text.trim();
    if (_postingComment || content.isEmpty) return;
    setState(() {
      _postingComment = true;
      _notice = null;
    });
    try {
      final created = objectOf(
        await widget.auth.request(
          '/api/v1/tasks/$_taskId/comments',
          method: 'POST',
          body: {'content': content},
        ),
      );
      _commentCtrl.clear();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _comments = [..._comments, created];
          _failed = false;
          _notice = 'Đã gửi bình luận.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _postingComment = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final labels = ((widget.task['labels'] as List?) ?? const [])
        .map((e) => '$e')
        .where((e) => e.isNotEmpty)
        .toList();
    final criteriaItems = _criteria != null && _criteria!['items'] is List
        ? recordsOf(_criteria!['items'])
        : const <Json>[];
    final offline = OfflineReadOnlyScope.isOfflineOf(context);
    final canToggle = !offline && _criteria?['canToggle'] == true;
    final canManage =
        !offline && widget.canEdit && _criteria?['canManage'] == true;
    final completedCount = (_criteria?['completedCount'] as num?)?.toInt() ?? 0;
    final totalCount =
        (_criteria?['totalCount'] as num?)?.toInt() ?? criteriaItems.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loadError != null) ...[
          Surface(
            color: AppColors.dangerSoft,
            borderColor: AppColors.dangerBorder,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _loadError!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Tải lại mục bổ sung'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (_notice != null) ...[
          FeedbackBanner(_notice!, failed: _failed),
          const SizedBox(height: 12),
        ],
        if (widget.showCriteriaAndLabels) ...[
          if (labels.isNotEmpty || widget.canEdit) ...[
            SectionHeader(
              'Nhãn & phân loại',
              icon: Icons.label_outline,
              trailing: widget.canEdit
                  ? TextButton.icon(
                      onPressed: _savingLabels ? null : _editLabels,
                      icon: const Icon(Icons.label_outline, size: 18),
                      label: const Text('Gắn nhãn'),
                    )
                  : null,
            ),
            const SizedBox(height: 8),
            if (labels.isEmpty)
              const Text(
                'Chưa gắn nhãn.',
                style: TextStyle(color: AppColors.textMuted),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final slug in labels)
                    MajorTag(
                      _labelName(slug),
                      code: slug,
                      colorHex: _labelHex(slug),
                    ),
                ],
              ),
            const SizedBox(height: 20),
          ],
          SectionHeader(
            'Tiêu chí hoàn thành',
            icon: Icons.checklist_outlined,
            trailing: totalCount > 0
                ? StatusBadge(
                    '$completedCount/$totalCount',
                    tone: completedCount == totalCount
                        ? StatusTone.success
                        : StatusTone.info,
                  )
                : null,
          ),
          const SizedBox(height: 10),
          if (_loading && _criteria == null)
            const Text('Đang tải tiêu chí…')
          else if (criteriaItems.isEmpty)
            const EmptyStateCard(
              icon: Icons.checklist_outlined,
              title: 'Chưa có tiêu chí hoàn thành.',
            )
          else
            Surface(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  if (totalCount > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                      child: ProgressBarRow(
                        label: 'Mức hoàn thành tiêu chí',
                        valueLabel:
                            '${((completedCount / totalCount) * 100).round()}%',
                        progress: completedCount / totalCount,
                        color: completedCount == totalCount
                            ? AppColors.success
                            : AppColors.info,
                      ),
                    ),
                  for (var i = 0; i < criteriaItems.length; i++) ...[
                    if (i > 0 || totalCount > 0) const Divider(),
                    CheckboxListTile(
                      value: criteriaItems[i]['isCompleted'] == true,
                      onChanged: canToggle && !_togglingCriterion
                          ? (_) => _toggleCriterion(criteriaItems[i])
                          : null,
                      title: Text(
                        textOf(criteriaItems[i], 'title'),
                        style: TextStyle(
                          decoration: criteriaItems[i]['isCompleted'] == true
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      subtitle:
                          textOf(
                            criteriaItems[i],
                            'completedByName',
                            '',
                          ).isNotEmpty
                          ? Text(
                              'Hoàn tất bởi ${textOf(criteriaItems[i], 'completedByName')}${criteriaItems[i]['completedAt'] != null ? ' · ${displayDate(criteriaItems[i]['completedAt'])}' : ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            )
                          : null,
                      secondary: canManage
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Sửa tiêu chí',
                                  onPressed: _togglingCriterion
                                      ? null
                                      : () => _editCriterion(criteriaItems, i),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Xóa tiêu chí',
                                  onPressed: _togglingCriterion
                                      ? null
                                      : () =>
                                            _deleteCriterion(criteriaItems, i),
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                    color: AppColors.danger,
                                  ),
                                ),
                              ],
                            )
                          : null,
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  ],
                ],
              ),
            ),
          if (canManage) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('task-criterion-input'),
                    controller: _criterionCtrl,
                    enabled: !_togglingCriterion,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      hintText: 'Thêm tiêu chí hoàn thành…',
                      counterText: '',
                    ),
                    onSubmitted: (_) => _addCriterion(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _togglingCriterion ? null : _addCriterion,
                  child: const Text('Thêm'),
                ),
              ],
            ),
          ],
          if (widget.showComments) const SizedBox(height: 24),
        ],
        if (widget.showComments) ...[
          SectionHeader(
            'Bình luận',
            icon: Icons.chat_bubble_outline,
            trailing: StatusBadge('${_comments.length}'),
          ),
          const SizedBox(height: 10),
          if (_loading && _comments.isEmpty)
            const Text('Đang tải bình luận…')
          else if (_comments.isEmpty)
            const EmptyStateCard(
              icon: Icons.forum_outlined,
              title: 'Chưa có bình luận nào cho công việc này.',
            )
          else
            for (final comment in _comments)
              Builder(
                builder: (context) {
                  final author = textOf(comment, 'authorName', 'Thành viên');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Surface(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    InitialsAvatar(name: author, size: 28),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        author,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.text,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  displayDate(comment['createdAt']),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          SelectableBody(textOf(comment, 'content')),
                        ],
                      ),
                    ),
                  );
                },
              ),
          if (_commentPage < _commentTotalPages) ...[
            const SizedBox(height: 6),
            OutlinedButton(
              onPressed: _loadingMoreComments ? null : _loadMoreComments,
              child: Text(
                _loadingMoreComments
                    ? 'Đang tải thêm bình luận…'
                    : 'Xem thêm bình luận (Trang $_commentPage/$_commentTotalPages)',
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('task-comment-input'),
                  controller: _commentCtrl,
                  enabled: !_postingComment && !offline,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 4000,
                  decoration: InputDecoration(
                    hintText: offline
                        ? 'Đang xem ngoại tuyến — chưa thể bình luận'
                        : 'Viết bình luận trao đổi…',
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('task-comment-send'),
                onPressed: _postingComment || offline ? null : _sendComment,
                child: _postingComment
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.onNavy,
                        ),
                      )
                    : const Icon(Icons.send_outlined, size: 18),
              ),
            ],
          ),
        ],
      ],
    );
  }

  String _labelName(String slug) {
    for (final row in _projectLabels) {
      if (row['slug'] == slug) return textOf(row, 'name', slug);
    }
    return slug;
  }

  String? _labelHex(String slug) {
    for (final row in _projectLabels) {
      if (row['slug'] == slug) return row['colorHex'] as String?;
    }
    return null;
  }
}

/// Soft-deletes a task and displays a 5-second undo SnackBar calling `/tasks/{id}/restore`.
Future<bool> deleteTaskWithUndo(
  BuildContext context, {
  required AuthController auth,
  required int taskId,
  required String? concurrencyToken,
  required VoidCallback onChanged,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Xóa công việc?'),
      content: const Text(
        'Công việc sẽ được chuyển vào trạng thái đã xóa và có thể hoàn tác ngay trong 5 giây.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Hủy'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Xóa'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  final query = concurrencyToken == null || concurrencyToken.isEmpty
      ? ''
      : '?${Uri(queryParameters: {'concurrencyToken': concurrencyToken}).query}';
  await auth.request('/api/v1/tasks/$taskId$query', method: 'DELETE');
  onChanged();
  WorkspaceSyncBus.instance.emit(const {
    SyncTopic.tasks,
    SyncTopic.dashboard,
    SyncTopic.project,
  });
  if (!messenger.mounted) return true;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        content: const Text('Đã xóa công việc.'),
        action: SnackBarAction(
          label: 'Hoàn tác',
          onPressed: () async {
            try {
              await auth.request(
                '/api/v1/tasks/$taskId/restore',
                method: 'POST',
              );
              onChanged();
              WorkspaceSyncBus.instance.emit(const {
                SyncTopic.tasks,
                SyncTopic.dashboard,
                SyncTopic.project,
              });
              if (messenger.mounted) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Đã khôi phục công việc.')),
                );
              }
            } on ApiException catch (error) {
              if (messenger.mounted) {
                messenger.showSnackBar(
                  SnackBar(content: Text(errorText(error))),
                );
              }
            } catch (error) {
              if (messenger.mounted) {
                messenger.showSnackBar(
                  SnackBar(content: Text(errorText(error))),
                );
              }
            }
          },
        ),
      ),
    );
  return true;
}
