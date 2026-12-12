import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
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
import 'lecturer_availability_sheet.dart';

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
  bool _exportingIcs = false;
  final _items = <Json>[];
  StreamSubscription<SyncEvent>? _syncSub;

  bool get _isLecturer => widget.auth.user?.isLecturer ?? false;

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

  Future<void> _exportIcs() async {
    if (_exportingIcs) return;
    setState(() => _exportingIcs = true);
    try {
      final now = widget.auth.api.serverNowUtc();
      final from =
          _sessionFrom ??
          now.subtract(const Duration(days: 1)).toIso8601String();
      final to =
          _sessionTo ?? now.add(Duration(days: _windowDays)).toIso8601String();
      final query = Uri(
        queryParameters: {
          'from': from,
          'to': to,
          if (_sourceType.isNotEmpty) 'sourceType': _sourceType,
        },
      ).query;
      final raw = await widget.auth.request(
        '/api/v1/calendar/export.ics?$query',
        binary: true,
      );
      final bytes = raw is Uint8List
          ? raw
          : Uint8List.fromList(utf8.encode('${raw ?? ''}'));
      final icsText = utf8.decode(bytes, allowMalformed: true);
      final eventCount = RegExp(
        r'BEGIN:VEVENT',
        caseSensitive: false,
      ).allMatches(icsText).length;

      var savedToFile = false;
      if (WidgetsBinding.instance is WidgetsFlutterBinding) {
        try {
          await FilePicker.saveFile(
            fileName: 'ai-pms-calendar.ics',
            bytes: bytes,
            mimeType: 'text/calendar',
          );
          savedToFile = true;
        } catch (_) {
          unawaited(
            Clipboard.setData(ClipboardData(text: icsText))
                .catchError((Object _) {}),
          );
        }
      } else {
        unawaited(
          Clipboard.setData(ClipboardData(text: icsText))
              .catchError((Object _) {}),
        );
      }

      if (!mounted) return;
      final summary = savedToFile
          ? 'Đã xuất lịch (.ics) gồm $eventCount sự kiện.'
          : 'Đã sao chép nội dung lịch (.ics) gồm $eventCount sự kiện.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(summary)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorText(error))));
    } finally {
      if (mounted) setState(() => _exportingIcs = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Lịch tổng hợp'),
      actions: [
        if (_isLecturer)
          IconButton(
            key: const Key('lecturer-availability-btn'),
            tooltip: 'Lịch bận GV',
            onPressed: () =>
                showLecturerAvailabilitySheet(context, auth: widget.auth),
            icon: const Icon(Icons.event_busy_outlined),
          ),
        IconButton(
          key: const Key('calendar-export-ics-btn'),
          tooltip: 'Xuất lịch (.ics)',
          onPressed: _exportingIcs ? null : _exportIcs,
          icon: _exportingIcs
              ? const ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : const Icon(Icons.file_download_outlined),
        ),
        const SizedBox(width: 4),
      ],
    ),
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
              'REVIEW_GATE': 'Chặng',
              'FINAL_SUBMISSION': 'Nộp cuối kỳ',
              'STAGE_REVIEW_SESSION': 'Review Chặng',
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
              final rawWhen =
                  type == 'MEETING' || type == 'STAGE_REVIEW_SESSION'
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
                  'MEETING' || 'STAGE_REVIEW_SESSION' => StatusTone.info,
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
