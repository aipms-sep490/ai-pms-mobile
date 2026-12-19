import 'package:material_ui/material_ui.dart';

import '../../core/auth/project_role_context.dart';
import '../../core/realtime_hub_manager.dart';
import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../chat/chat_screen.dart';
import 'activity_screen.dart';
import 'workspace_models.dart';

String _decisionSourceLabel(String? raw) {
  return switch ((raw ?? '').trim().toUpperCase()) {
    'CHAT' => 'Từ Chat nhóm',
    'MEETING' => 'Từ Cuộc họp',
    'MANUAL' => 'Ghi nhận thủ công',
    final other => other.isEmpty ? 'Quyết định' : statusText(other),
  };
}

StatusTone _decisionSourceTone(String? raw) {
  return switch ((raw ?? '').trim().toUpperCase()) {
    'CHAT' => StatusTone.primary,
    'MEETING' => StatusTone.success,
    _ => StatusTone.info,
  };
}

/// Consolidated Project Decisions screen backed by
/// `GET /api/v1/projects/{projectId}/decisions` (`ProjectDecisionSummaryDto[]`).
class ProjectDecisionsScreen extends StatefulWidget {
  const ProjectDecisionsScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.realtime,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final RealtimeHubManager? realtime;
  final VoidCallback? onChanged;

  @override
  State<ProjectDecisionsScreen> createState() => _ProjectDecisionsScreenState();
}

class _ProjectDecisionsScreenState extends State<ProjectDecisionsScreen>
    with SyncBusMixin<ProjectDecisionsScreen> {
  final _searchCtrl = TextEditingController();
  int _revision = 0;
  String _sourceFilter = 'ALL';
  String _search = '';
  bool _saving = false;
  String? _notice;
  bool _failed = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Set<SyncTopic> get syncTopics => const {
    SyncTopic.meetings,
    SyncTopic.project,
  };

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted) setState(() => _revision++);
  }

  Future<({List<Json> items, bool canSupersede})> _load() async {
    final results = await Future.wait<Object?>([
      widget.auth.request('/api/v1/projects/${widget.projectId}/decisions'),
      widget.auth
          .request('/api/v1/projects/${widget.projectId}')
          .catchError((_) => null),
      ProjectRoleContext.resolve(widget.auth, widget.projectId),
    ]);
    final items = recordsOf(results[0]);
    final proj = results[1] is Map ? objectOf(results[1]) : null;
    final roleCtx = results[2] as ProjectRoleContext;
    final projStatus = textOf(
      proj ?? const {},
      'status',
      'ACTIVE',
    ).toUpperCase();
    final isActive = proj == null || projStatus == 'ACTIVE';
    final hasResolved =
        roleCtx.isTeamLeader ||
        roleCtx.isTeamMember ||
        roleCtx.isAssignedSupervisor ||
        roleCtx.isStageReviewer ||
        roleCtx.isDepartmentStaff ||
        roleCtx.isAdmin;
    final canSupersede =
        isActive &&
        (!hasResolved ||
            roleCtx.isTeamLeader ||
            roleCtx.isAssignedSupervisor ||
            roleCtx.isAdmin);
    return (items: items, canSupersede: canSupersede);
  }

  Future<void> _supersedeDecision(Json decision) async {
    final meetingId = (decision['meetingId'] as num?)?.toInt();
    final decisionId = idOf(decision);
    if (_saving || meetingId == null || meetingId <= 0 || decisionId <= 0) {
      return;
    }
    final titleCtrl = TextEditingController(
      text: textOf(decision, 'title', ''),
    );
    final contentCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final payload = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => KeyboardSafeSheet(
        title: 'Thay thế quyết định',
        subtitle: 'Quyết định cũ vẫn được lưu bất biến trong chuỗi lịch sử quyết định.',
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('supersede-decision-title'),
                controller: titleCtrl,
                maxLength: 255,
                decoration: const InputDecoration(
                  labelText: 'Tiêu đề quyết định mới *',
                ),
                validator: (v) => (v?.trim().isEmpty ?? true)
                    ? 'Nhập tiêu đề quyết định mới.'
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('supersede-decision-content'),
                controller: contentCtrl,
                minLines: 3,
                maxLines: 6,
                maxLength: 4000,
                decoration: const InputDecoration(
                  labelText: 'Nội dung & lý do thay thế *',
                  alignLabelWithHint: true,
                ),
                validator: (v) => (v?.trim().isEmpty ?? true)
                    ? 'Nhập nội dung quyết định thay thế.'
                    : null,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(sheetCtx),
                    child: const Text('Hủy'),
                  ),
                  FilledButton(
                    key: const Key('supersede-decision-submit'),
                    onPressed: () {
                      if (formKey.currentState!.validate()) {
                        Navigator.pop<Json>(sheetCtx, {
                          'title': titleCtrl.text.trim(),
                          'content': contentCtrl.text.trim(),
                        });
                      }
                    },
                    child: const Text('Xác nhận thay thế'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    titleCtrl.dispose();
    contentCtrl.dispose();
    if (!mounted || payload == null) return;
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      var token = textOf(decision, 'concurrencyToken', '');
      if (token.isEmpty) {
        try {
          final mtgRaw = await widget.auth.request(
            '/api/v1/meetings/$meetingId',
          );
          if (mtgRaw is Map) {
            token = textOf(objectOf(mtgRaw), 'concurrencyToken', '');
          }
        } catch (_) {}
      }
      final titleText = textOf(payload, 'title', '');
      final contentText = textOf(payload, 'content', '');
      final mergedContent =
          titleText.isNotEmpty &&
              !contentText.toLowerCase().startsWith(titleText.toLowerCase())
          ? '$titleText — $contentText'
          : contentText;
      await widget.auth.request(
        '/api/v1/meetings/$meetingId/decisions/$decisionId/supersede',
        method: 'POST',
        body: {
          'content': mergedContent,
          if (token.isNotEmpty) 'concurrencyToken': token,
        },
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.project,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã ban hành quyết định thay thế mới.';
          _revision++;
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
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quyết định đồ án')),
      body: RemotePage<({List<Json> items, bool canSupersede})>(
        key: ValueKey(_revision),
        title: 'Quyết định đồ án',
        showHeading: false,
        load: _load,
        content: (context, data, refresh) {
          final items = data.items;
          final q = _search.trim().toLowerCase();
          final filtered = items.where((d) {
            if (_sourceFilter != 'ALL' &&
                textOf(d, 'sourceType', '').toUpperCase() != _sourceFilter) {
              return false;
            }
            if (q.isNotEmpty) {
              final hay =
                  '${textOf(d, 'title', '')} ${textOf(d, 'content', '')} ${textOf(d, 'decidedByName', '')}'
                      .toLowerCase();
              if (!hay.contains(q)) return false;
            }
            return true;
          }).toList();

          return [
            TextField(
              key: const Key('decisions-search-input'),
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Tìm theo tiêu đề, nội dung hoặc người chốt',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Xóa tìm kiếm',
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(() {
                          _searchCtrl.clear();
                          _search = '';
                        }),
                      ),
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            const SizedBox(height: 10),
            HorizontalChoices(
              children: [
                for (final entry in const [
                  MapEntry('ALL', 'Tất cả'),
                  MapEntry('CHAT', 'Từ Chat'),
                  MapEntry('MEETING', 'Từ Cuộc họp'),
                  MapEntry('MANUAL', 'Thủ công'),
                ])
                  ChoiceChip(
                    key: ValueKey('decision-filter-${entry.key}'),
                    label: Text(entry.value),
                    selected: _sourceFilter == entry.key,
                    onSelected: (_) =>
                        setState(() => _sourceFilter = entry.key),
                  ),
              ],
            ),
            if (_notice != null) ...[
              const SizedBox(height: 10),
              FeedbackBanner(_notice!, failed: _failed),
            ],
            const SizedBox(height: 14),
            if (filtered.isEmpty)
              const EmptyStateCard(
                icon: Icons.gavel_outlined,
                title: 'Chưa có quyết định đồ án nào',
                subtitle: 'Các quyết định được chốt từ Cuộc họp hoặc chuyển đổi từ Chat nhóm sẽ hiển thị tập trung tại đây.',
              )
            else
              for (final d in filtered) ...[
                _DecisionCard(
                  auth: widget.auth,
                  item: d,
                  realtime: widget.realtime,
                  onChanged: widget.onChanged ?? () {},
                  onSupersede:
                      data.canSupersede &&
                          (d['meetingId'] as num?) != null &&
                          (d['meetingId'] as num).toInt() > 0 &&
                          d['supersededByDecisionId'] == null &&
                          textOf(d, 'status', '').toUpperCase() != 'SUPERSEDED'
                      ? () => _supersedeDecision(d)
                      : null,
                ),
                const SizedBox(height: 10),
              ],
          ];
        },
      ),
    );
  }
}

class _DecisionCard extends StatelessWidget {
  const _DecisionCard({
    required this.auth,
    required this.item,
    required this.onChanged,
    this.realtime,
    this.onSupersede,
  });

  final AuthController auth;
  final Json item;
  final VoidCallback onChanged;
  final RealtimeHubManager? realtime;
  final VoidCallback? onSupersede;

  @override
  Widget build(BuildContext context) {
    final sourceType = textOf(item, 'sourceType', 'MANUAL').toUpperCase();
    final title = textOf(item, 'title', '');
    final content = textOf(item, 'content', '');
    final decidedByName = textOf(item, 'decidedByName', '');
    final decidedAt = item['decidedAt'];
    final meetingId = (item['meetingId'] as num?)?.toInt();
    final conversationId = item['sourceConversationId']?.toString().trim();
    final sourceMessageId = item['sourceMessageId']?.toString().trim();
    final supersedesId = (item['supersedesDecisionId'] as num?)?.toInt();
    final supersededById = (item['supersededByDecisionId'] as num?)?.toInt();
    final isSuperseded =
        supersededById != null ||
        textOf(item, 'status', '').toUpperCase() == 'SUPERSEDED';

    return Surface(
      accentColor: isSuperseded
          ? AppColors.borderStrong
          : sourceType == 'MEETING'
          ? AppColors.confirm
          : AppColors.primary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusBadge(
                _decisionSourceLabel(sourceType),
                tone: _decisionSourceTone(sourceType),
                icon: sourceType == 'CHAT'
                    ? Icons.chat_bubble_outline
                    : Icons.gavel_outlined,
              ),
              if (isSuperseded)
                const StatusBadge('Đã được thay thế', tone: StatusTone.neutral)
              else if (supersedesId != null && supersedesId > 0)
                const StatusBadge(
                  'Quyết định thay thế',
                  tone: StatusTone.warning,
                ),
              if (decidedAt != null)
                Text(
                  displayDate(decidedAt),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
          if (title.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: isSuperseded ? AppColors.textMuted : AppColors.text,
                decoration: isSuperseded ? TextDecoration.lineThrough : null,
              ),
            ),
          ],
          if (content.isNotEmpty && content != title) ...[
            const SizedBox(height: 6),
            Text(
              content,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: AppColors.textSoft,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (decidedByName.isNotEmpty)
                Text(
                  'Chốt bởi $decidedByName',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
              if (meetingId != null && meetingId > 0)
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => MeetingDetailScreen(
                        auth: auth,
                        id: meetingId,
                        onChanged: onChanged,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.event_outlined, size: 16),
                  label: const Text('Xem cuộc họp'),
                ),
              if (conversationId != null &&
                  conversationId.isNotEmpty &&
                  conversationId != '0')
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ChatThreadScreen(
                        auth: auth,
                        id: conversationId,
                        realtime: realtime,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.chat_bubble_outline, size: 16),
                  label: Text(
                    sourceMessageId != null && sourceMessageId.isNotEmpty
                        ? 'Nhảy tới tin gốc'
                        : 'Mở hội thoại',
                  ),
                ),
              if (onSupersede != null)
                TextButton.icon(
                  key: ValueKey('supersede-decision-btn-${idOf(item)}'),
                  onPressed: onSupersede,
                  icon: const Icon(Icons.swap_calls_outlined, size: 16),
                  label: const Text('Thay thế quyết định'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
