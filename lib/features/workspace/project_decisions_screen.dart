import 'package:material_ui/material_ui.dart';

import '../../core/realtime_hub_manager.dart';
import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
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
  int _revision = 0;
  String _sourceFilter = 'ALL';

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

  Future<List<Json>> _load() async {
    final raw = await widget.auth.request(
      '/api/v1/projects/${widget.projectId}/decisions',
    );
    return recordsOf(raw);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quyết định đồ án')),
      body: RemotePage<List<Json>>(
        key: ValueKey(_revision),
        title: 'Quyết định đồ án',
        showHeading: false,
        load: _load,
        content: (context, items, refresh) {
          final filtered = _sourceFilter == 'ALL'
              ? items
              : items
                    .where(
                      (d) =>
                          textOf(d, 'sourceType', '').toUpperCase() ==
                          _sourceFilter,
                    )
                    .toList();

          return [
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
  });

  final AuthController auth;
  final Json item;
  final VoidCallback onChanged;
  final RealtimeHubManager? realtime;

  @override
  Widget build(BuildContext context) {
    final sourceType = textOf(item, 'sourceType', 'MANUAL').toUpperCase();
    final title = textOf(item, 'title', '');
    final content = textOf(item, 'content', '');
    final decidedByName = textOf(item, 'decidedByName', '');
    final decidedAt = item['decidedAt'];
    final meetingId = (item['meetingId'] as num?)?.toInt();
    final conversationId = item['sourceConversationId']?.toString().trim();

    return Surface(
      accentColor: sourceType == 'MEETING'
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
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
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
                  label: Text('Cuộc họp #$meetingId'),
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
                  label: const Text('Mở hội thoại'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
