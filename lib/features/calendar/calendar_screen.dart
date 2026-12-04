import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/network/offline_cache_store.dart';
import '../../core/realtime_hub_manager.dart';
import '../../core/routing/deep_link_router.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    super.key,
    required this.auth,
    required this.onChanged,
    this.realtime,
    this.showHeading = false,
  });

  final AuthController auth;
  final VoidCallback onChanged;
  final RealtimeHubManager? realtime;
  final bool showHeading;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  String _sourceType = '';
  int _windowDays = 14;
  int _revision = 0;
  int _loadVersion = 0;
  String? _cursor;
  String? _nextCursor;
  String? _sessionFrom;
  String? _sessionTo;
  DateTime? _offlineSavedAt;
  final _items = <Json>[];
  StreamSubscription<SyncEvent>? _syncSub;

  @override
  void initState() {
    super.initState();
    _syncSub = WorkspaceSyncBus.instance
        .onTopics(const {
          SyncTopic.tasks,
          SyncTopic.milestones,
          SyncTopic.meetings,
          SyncTopic.reports,
          SyncTopic.gates,
          SyncTopic.calendar,
        })
        .listen((_) {
          if (mounted) _reload();
        });
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    super.dispose();
  }

  Future<List<Json>> _load() async {
    final version = ++_loadVersion;
    final userId = widget.auth.user?.id;
    final cursor = _cursor;
    _cursor = null;
    final windowDays = _windowDays;
    final sourceType = _sourceType;
    final cacheKey = '$windowDays/$sourceType';
    // Freeze (from, to) per paging session so BE SHA-256 cursor validation matches.
    if (cursor == null || _sessionFrom == null || _sessionTo == null) {
      final now = widget.auth.api.serverNowUtc();
      _sessionFrom = now.subtract(const Duration(days: 1)).toIso8601String();
      _sessionTo = now.add(Duration(days: windowDays)).toIso8601String();
    }
    final from = _sessionFrom!;
    final to = _sessionTo!;
    final query = Uri(
      queryParameters: {
        'from': from,
        'to': to,
        'pageSize': '50',
        if (sourceType.isNotEmpty) 'sourceType': sourceType,
        'cursor': ?cursor,
      },
    ).query;
    try {
      final data = await widget.auth.getJson('/api/v1/calendar?$query');
      final incoming = recordsOf(data['items']);
      if (!mounted || version != _loadVersion) {
        return List<Json>.of(_items);
      }
      if (cursor == null) _items.clear();
      _items.addAll(incoming);
      _nextCursor = data['hasMore'] == true
          ? data['nextCursor'] as String?
          : null;
      _offlineSavedAt = null;
      final snapshot = List<Json>.of(_items);
      OfflineCacheStore.instance.save(userId, 'calendar', cacheKey, snapshot);
      return snapshot;
    } catch (error) {
      if (OfflineCacheStore.isNetworkOfflineError(error)) {
        final cached = OfflineCacheStore.instance.read(
          userId,
          'calendar',
          cacheKey,
        );
        if (cached != null && cached.data is List) {
          if (!mounted || version != _loadVersion) {
            return List<Json>.of(_items);
          }
          _offlineSavedAt = cached.savedAtUtc;
          _nextCursor = null;
          return recordsOf(cached.data);
        }
      }
      rethrow;
    }
  }

  void _reload() => setState(() {
    _cursor = null;
    _nextCursor = null;
    _sessionFrom = null;
    _sessionTo = null;
    _revision++;
  });

  EntityTarget? _targetFor(Json item) {
    final type = textOf(item, 'sourceType', '').trim().toUpperCase();
    final id = item['sourceId'];
    final projectId = item['projectId'] is int && (item['projectId'] as int) > 0
        ? item['projectId'] as int
        : null;
    if (id is int && id > 0 && EntityTarget.supportedTypes.contains(type)) {
      return EntityTarget(
        type,
        id,
        projectId: projectId,
        label: textOf(item, 'title', ''),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Lịch tổng hợp')),
    body: RemotePage<List<Json>>(
      title: 'Lịch tổng hợp',
      showHeading: widget.showHeading,
      scopeKey: '$_windowDays/$_sourceType',
      revision: _revision,
      load: _load,
      leading: [
        HorizontalChoices(
          children: [
            for (final entry in const {
              7: '7 ngày tới',
              14: '14 ngày tới',
              30: '30 ngày tới',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _windowDays == entry.key,
                onSelected: (_) {
                  _windowDays = entry.key;
                  _reload();
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        HorizontalChoices(
          children: [
            for (final entry in const {
              '': 'Tất cả',
              'MEETING': 'Cuộc họp',
              'TASK': 'Công việc',
              'MILESTONE': 'Mốc tiến độ',
              'PROGRESS_REPORT': 'Báo cáo',
              'REVIEW_GATE': 'Cổng đánh giá',
              'FINAL_SUBMISSION': 'Nộp cuối kỳ',
              'DEFENSE_SESSION': 'Lịch bảo vệ',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _sourceType == entry.key,
                onSelected: (_) {
                  _sourceType = entry.key;
                  _reload();
                },
              ),
          ],
        ),
        const SizedBox(height: 16),
      ],
      content: (context, items, refresh) => [
        if (_offlineSavedAt != null) ...[
          OfflineCacheBanner(savedAtUtc: _offlineSavedAt!, onRetry: refresh),
          const SizedBox(height: 12),
        ],
        if (items.isEmpty)
          const EmptyStateCard(
            icon: Icons.calendar_today_outlined,
            tone: StatusTone.info,
            title: 'Không có lịch họp hoặc hạn công việc trong khoảng thời gian đã chọn.',
            subtitle: 'Thử mở rộng khoảng ngày hoặc đổi bộ lọc loại sự kiện.',
          ),
        for (final item in items)
          Builder(
            builder: (context) {
              final type = textOf(item, 'sourceType', '').toUpperCase();
              final target = _targetFor(item);
              final rawWhen = type == 'MEETING' || type == 'DEFENSE_SESSION'
                  ? (item['startAt'] ?? item['dueAt'])
                  : (item['dueAt'] ?? item['startAt']);
              final parsedWhen = rawWhen is String
                  ? parseApiUtcTimestamp(rawWhen)?.toLocal()
                  : null;
              final status = textOf(item, 'status', '');
              final urgent = const {
                'OVERDUE',
                'BLOCKED',
              }.contains(status.toUpperCase());
              return RecordTile(
                title: textOf(item, 'title'),
                leadingWidget: parsedWhen == null
                    ? null
                    : DateBadge(
                        day: parsedWhen.day.toString().padLeft(2, '0'),
                        month: 'Th${parsedWhen.month}',
                        urgent: urgent,
                      ),
                icon: DeepLinkRouter.iconForKind(type),
                urgent: urgent,
                badge: DeepLinkRouter.labelForKind(type),
                badgeTone: switch (type) {
                  'MEETING' || 'DEFENSE_SESSION' => StatusTone.info,
                  'MILESTONE' || 'REVIEW_GATE' => StatusTone.primary,
                  'FINAL_SUBMISSION' => StatusTone.warning,
                  _ => StatusTone.neutral,
                },
                secondaryBadge: statusText(item['status']),
                secondaryBadgeTone: StatusBadge.toneForStatus(
                  item['status'] as String?,
                ),
                subtitle:
                    '${textOf(item, 'projectCode')} · ${displayDate(rawWhen)}',
                onTap: target == null
                    ? null
                    : () async {
                        await DeepLinkRouter.openTarget(
                          context,
                          auth: widget.auth,
                          target: target,
                          onChanged: widget.onChanged,
                          realtime: widget.realtime,
                        );
                        if (mounted) await refresh();
                      },
              );
            },
          ),
        if (_nextCursor != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton(
              onPressed: () => setState(() {
                _cursor = _nextCursor;
                _revision++;
              }),
              child: const Text('Tải thêm lịch'),
            ),
          ),
      ],
    ),
  );
}
