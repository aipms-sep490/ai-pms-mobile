import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/realtime_hub_manager.dart';
import '../../core/routing/deep_link_router.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/paged_records.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../dashboard/dashboard_model.dart';
import 'workspace_models.dart';

class InboxScreen extends StatefulWidget {
  const InboxScreen({
    super.key,
    required this.auth,
    required this.onChanged,
    this.realtime,
    this.revision = 0,
    this.initialInvites = false,
    this.showHeading = true,
    this.isActiveTab = true,
  });
  final AuthController auth;
  final VoidCallback onChanged;
  final RealtimeHubManager? realtime;
  final int revision;
  final bool initialInvites;
  final bool showHeading;
  final bool isActiveTab;
  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  late bool _invites =
      widget.initialInvites && (widget.auth.user?.isStudent ?? false);
  bool _unread = false;
  bool _actionableOnly = false;
  String _search = '';
  String _category = '';
  bool _saving = false;
  bool _offline = false;
  int _revision = 0;
  String? _message;
  bool _failed = false;
  StreamSubscription<LiveNotificationEvent>? _notifSub;

  int get _extraFilterCount =>
      (_search.isNotEmpty ? 1 : 0) + (_actionableOnly ? 1 : 0);

  Future<void> _openInboxFilterSheet() async {
    var draftSearch = _search;
    var draftActionable = _actionableOnly;
    final ctrl = TextEditingController(text: _search);
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
          title: 'Tìm kiếm & lọc thông báo',
          footer: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    setState(() {
                      _search = '';
                      _actionableOnly = false;
                    });
                    Navigator.pop(sheetCtx);
                  },
                  child: const Text('Đặt lại'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    setState(() {
                      _search = draftSearch.trim();
                      _actionableOnly = draftActionable;
                    });
                    Navigator.pop(sheetCtx);
                  },
                  child: const Text('Áp dụng'),
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('inbox-search-input'),
                controller: ctrl,
                decoration: const InputDecoration(
                  labelText: 'Tìm tiêu đề hoặc nội dung thông báo',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) => draftSearch = v,
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Chỉ hiện mục cần xử lý'),
                subtitle: const Text(
                  'Thông báo có liên kết trực tiếp hoặc chưa đọc cần hành động.',
                ),
                value: draftActionable,
                onChanged: (v) => setSheet(() => draftActionable = v),
              ),
            ],
          ),
        ),
      ),
    );
    ctrl.dispose();
  }

  Future<void> _markSingleRead(Json item) async {
    if (_saving || _offline || item['isRead'] == true) return;
    final id = idOf(item);
    if (id <= 0) return;
    setState(() => _saving = true);
    try {
      await widget.auth.request(
        '/api/v1/notifications/$id/read',
        method: 'PATCH',
      );
      widget.onChanged();
      unawaited(widget.realtime?.syncUnreadCounts());
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.inbox,
        SyncTopic.dashboard,
      });
      if (mounted) setState(() => _revision++);
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool get _canViewInvites => widget.auth.user?.isStudent ?? false;

  @override
  void initState() {
    super.initState();
    if (widget.isActiveTab) {
      widget.realtime?.clearUnreadBump();
    }
    _notifSub = widget.realtime?.notificationEvents.listen((_) {
      if (!mounted) return;
      if (widget.isActiveTab) {
        widget.realtime?.clearUnreadBump();
      }
      setState(() => _revision++);
    });
  }

  @override
  void didUpdateWidget(covariant InboxScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActiveTab && widget.isActiveTab) {
      widget.realtime?.clearUnreadBump();
      setState(() => _revision++);
    }
    if (!_canViewInvites && _invites) {
      _invites = false;
    }
  }

  @override
  void dispose() {
    _notifSub?.cancel();
    super.dispose();
  }

  bool _matchesCategory(Json item) {
    if (_search.isNotEmpty) {
      final q = _search.toLowerCase();
      final hay = '${textOf(item, 'title', '')} ${textOf(item, 'content', '')}'
          .toLowerCase();
      if (!hay.contains(q)) return false;
    }
    if (_actionableOnly) {
      final hasTarget = EntityTarget.fromNotification(item) != null;
      if (!hasTarget && item['isRead'] == true) return false;
    }
    if (_category.isEmpty) return true;
    final combined =
        '${textOf(item, 'notificationType', '')} ${textOf(item, 'relatedEntityType', '')} ${textOf(item, 'type', '')} ${textOf(item, 'entityType', '')} ${textOf(item, 'title', '')}'
            .toUpperCase();
    return switch (_category) {
      'TASK' =>
        combined.contains('TASK') ||
            combined.contains('CÔNG VIỆC') ||
            combined.contains('WEEKLY_FOCUS') ||
            combined.contains('TRỌNG TÂM') ||
            combined.contains('BROADCAST') ||
            combined.contains('MỐC KIỂM TRA'),
      'STAGE' =>
        combined.contains('GATE') ||
            combined.contains('CHẶNG') ||
            combined.contains('FINAL') ||
            combined.contains('BÀN GIAO') ||
            combined.contains('PEER') ||
            combined.contains('VOTING') ||
            combined.contains('ANNOTATION') ||
            combined.contains('NHẬN XÉT') ||
            combined.contains('TÀI LIỆU'),
      'MEETING' =>
        combined.contains('MEETING') ||
            combined.contains('HỌP') ||
            combined.contains('REPORT') ||
            combined.contains('BÁO CÁO'),
      'ALERT' =>
        combined.contains('RISK') ||
            combined.contains('RỦI RO') ||
            combined.contains('OVERDUE') ||
            combined.contains('QUÁ HẠN') ||
            combined.contains('DEADLINE'),
      _ => true,
    };
  }

  Future<void> _mutate(String path, {String? confirm}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    var sent = false;
    try {
      if (confirm != null) {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: Text(confirm),
            content: const Text(
              'Hệ thống sẽ kiểm tra lại điều kiện và trạng thái lời mời.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Xác nhận'),
              ),
            ],
          ),
        );
        if (!mounted || accepted != true) return;
      }
      sent = true;
      await widget.auth.request(path, method: 'POST');
      widget.onChanged();
      unawaited(widget.realtime?.syncUnreadCounts());
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.inbox,
        SyncTopic.dashboard,
        SyncTopic.project,
      });
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã cập nhật hộp thư.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          if (sent) _revision++;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final showInvites = _invites && _canViewInvites;
    return Column(
      children: [
        if (_message != null)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: FeedbackBanner(_message!, failed: _failed),
              ),
            ),
          ),
        Expanded(
          child: ExcludeFocus(
            excluding: _saving,
            child: PagedRecords(
              auth: widget.auth,
              title: 'Hộp thư',
              showHeading: widget.showHeading,
              revision: widget.revision + _revision,
              cacheScope: 'inbox',
              onOfflineChanged: (offline) {
                if (mounted && _offline != offline) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => _offline = offline);
                  });
                }
              },
              path: showInvites
                  ? '/api/v1/teams/invitations'
                  : '/api/v1/notifications${_unread ? '?isRead=false' : ''}',
              emptyText: showInvites
                  ? 'Chưa có lời mời nhóm.'
                  : _unread
                  ? 'Bạn đã đọc hết thông báo.'
                  : 'Chưa có thông báo.',
              leading: [
                HorizontalChoices(
                  children: [
                    ChoiceChip(
                      label: const Text('Thông báo'),
                      selected: !showInvites,
                      onSelected: _saving
                          ? null
                          : (_) => setState(() {
                              _invites = false;
                              _message = null;
                            }),
                    ),
                    if (_canViewInvites)
                      ChoiceChip(
                        label: const Text('Lời mời nhóm'),
                        selected: showInvites,
                        onSelected: _saving
                            ? null
                            : (_) => setState(() {
                                _invites = true;
                                _message = null;
                              }),
                      ),
                  ],
                ),
                if (!showInvites) ...[
                  const SizedBox(height: 8),
                  HorizontalChoices(
                    children: [
                      for (final entry in const {
                        '': 'Tất cả',
                        'TASK': 'Công việc',
                        'STAGE': 'Chặng & Bàn giao',
                        'MEETING': 'Họp & Báo cáo',
                        'ALERT': 'Cảnh báo',
                      }.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: _category == entry.key,
                          onSelected: _saving
                              ? null
                              : (_) => setState(() => _category = entry.key),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilterChip(
                        label: const Text('Chưa đọc'),
                        selected: _unread,
                        onSelected: _saving
                            ? null
                            : (value) => setState(() => _unread = value),
                      ),
                      ActionChip(
                        key: const Key('inbox-filter-btn'),
                        avatar: const Icon(Icons.search, size: 16),
                        label: Text(
                          _extraFilterCount > 0
                              ? 'Lọc ($_extraFilterCount)'
                              : 'Tìm / Lọc',
                        ),
                        onPressed: _saving ? null : _openInboxFilterSheet,
                      ),
                      TextButton(
                        onPressed: _saving || _offline
                            ? null
                            : () => _mutate('/api/v1/notifications/read-all'),
                        child: const Text('Đọc tất cả'),
                      ),
                    ],
                  ),
                ],
                if (_saving)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'Đang cập nhật hộp thư…',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                const SizedBox(height: 16),
              ],
              filter: showInvites ? null : _matchesCategory,
              item: (context, item, refresh) {
                if (!showInvites) {
                  final isRead = item['isRead'] == true;
                  final createdUtc = parseUtcTimestamp(
                    textOf(item, 'createdAt', ''),
                  );
                  final groupLabel = _notificationTimeGroup(createdUtc);
                  final cleanTitle = humanizeNotificationText(
                    textOf(item, 'title'),
                    stripProjectCodeTag: true,
                  );
                  final snippet = humanizeNotificationText(
                    textOf(item, 'content', ''),
                  );
                  final timeLine = groupLabel == null
                      ? displayDate(item['createdAt'])
                      : '$groupLabel · ${displayDate(item['createdAt'])}';
                  final directTarget = EntityTarget.fromNotification(item);
                  return RecordTile(
                    title: cleanTitle,
                    subtitle: snippet.isNotEmpty ? snippet : timeLine,
                    footer: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (snippet.isNotEmpty)
                          Text(
                            timeLine,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        if (!isRead && !_offline)
                          TextButton(
                            key: ValueKey('inbox-quick-read-${idOf(item)}'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _saving
                                ? null
                                : () => _markSingleRead(item),
                            child: const Text(
                              'Đã đọc',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        if (directTarget != null)
                          TextButton(
                            key: ValueKey('inbox-quick-open-${idOf(item)}'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _saving
                                ? null
                                : () {
                                    if (!isRead && !_offline) {
                                      unawaited(_markSingleRead(item));
                                    }
                                    openEntity(
                                      context,
                                      widget.auth,
                                      directTarget,
                                      widget.onChanged,
                                      realtime: widget.realtime,
                                      projectId: DeepLinkRouter.parseEntityId(
                                        item['projectId'],
                                      ),
                                    );
                                  },
                            child: const Text(
                              'Mở ngay ›',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                    highlighted: !isRead,
                    badge: isRead ? null : 'Mới',
                    badgeTone: StatusTone.primary,
                    icon: isRead
                        ? Icons.drafts_outlined
                        : Icons.mark_email_unread_outlined,
                    onTap: _saving
                        ? null
                        : () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => NotificationScreen(
                                  auth: widget.auth,
                                  notification: item,
                                  realtime: widget.realtime,
                                  onChanged: widget.onChanged,
                                ),
                              ),
                            );
                            if (mounted) await refresh();
                          },
                  );
                }
                final canRespond =
                    item['status'] == 'PENDING' &&
                    item['invitedUserId'] == widget.auth.user?.id;
                final teamName = textOf(
                  item,
                  'teamName',
                  'Nhóm #${item['teamId']}',
                );
                final status = item['status'] as String?;
                final expiresUtc = parseUtcTimestamp(
                  textOf(item, 'expiresAt', ''),
                );
                final isExpired =
                    expiresUtc != null &&
                    expiresUtc.isBefore(widget.auth.api.serverNowUtc());
                final effectiveCanRespond = canRespond && !isExpired;
                final inviteMsg = textOf(item, 'message', '');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Surface(
                    accentColor: effectiveCanRespond
                        ? AppColors.primary
                        : isExpired
                        ? AppColors.warning
                        : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            InitialsAvatar(
                              name: teamName,
                              size: 42,
                              isGroup: true,
                              highlighted: canRespond,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    teamName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Người mời: ${textOf(item, 'invitedByName')}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      StatusBadge(
                                        statusText(status),
                                        tone: StatusBadge.toneForStatus(status),
                                      ),
                                      if (isExpired && status == 'PENDING')
                                        const StatusBadge(
                                          'Hết hạn phản hồi (N1)',
                                          tone: StatusTone.danger,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (inviteMsg.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceMuted,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: SelectableBody(inviteMsg),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            const Icon(
                              Icons.schedule_outlined,
                              size: 15,
                              color: AppColors.textMuted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Hạn phản hồi: ${displayDate(item['expiresAt'])}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (effectiveCanRespond) ...[
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              AcademicAction(
                                label: 'Chấp nhận',
                                intent: ActionIntent.confirm,
                                onPressed: _saving || _offline
                                    ? null
                                    : () => _mutate(
                                        '/api/v1/teams/invitations/${idOf(item)}/accept',
                                        confirm: 'Tham gia $teamName?',
                                      ),
                              ),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.danger,
                                  side: const BorderSide(
                                    color: AppColors.dangerBorder,
                                  ),
                                  minimumSize: const Size(
                                    0,
                                    AcademicTokens.minTouch,
                                  ),
                                ),
                                onPressed: _saving || _offline
                                    ? null
                                    : () => _mutate(
                                        '/api/v1/teams/invitations/${idOf(item)}/reject',
                                        confirm: 'Từ chối lời mời nhóm?',
                                      ),
                                child: const Text('Từ chối'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class NotificationScreen extends StatefulWidget {
  const NotificationScreen({
    super.key,
    required this.auth,
    required this.notification,
    required this.onChanged,
    this.realtime,
  });
  final AuthController auth;
  final Json notification;
  final VoidCallback onChanged;
  final RealtimeHubManager? realtime;

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  bool _marking = false;
  bool _marked = false;
  String? _markError;

  @override
  void initState() {
    super.initState();
    _marked = widget.notification['isRead'] == true;
    if (!_marked) {
      _markRead();
    }
  }

  Future<void> _markRead() async {
    if (_marking || _marked) return;
    setState(() {
      _marking = true;
      _markError = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/notifications/${idOf(widget.notification)}/read',
        method: 'PATCH',
      );
      if (!mounted) return;
      _marked = true;
      widget.onChanged();
      unawaited(widget.realtime?.syncUnreadCounts());
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.inbox,
        SyncTopic.dashboard,
      });
      setState(() => _marking = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _marking = false;
          _markError = errorText(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.notification;
    final target = EntityTarget.fromNotification(item);
    return Scaffold(
      appBar: AppBar(title: const Text('Thông báo')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              children: [
                if (_markError != null) ...[
                  Notice(_markError!, retry: _marking ? null : _markRead),
                  const SizedBox(height: 16),
                ],
                Surface(
                  accentColor: AppColors.primary,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.notifications_active_outlined,
                              size: 20,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  humanizeNotificationText(
                                    textOf(item, 'title'),
                                    stripProjectCodeTag: true,
                                  ),
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  displayDate(item['createdAt']),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 14),
                        child: Divider(),
                      ),
                      SelectableBody(
                        humanizeNotificationText(textOf(item, 'content')),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                if (target != null)
                  FilledButton.icon(
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Xem nội dung liên quan'),
                    onPressed: () => openEntity(
                      context,
                      widget.auth,
                      target,
                      widget.onChanged,
                      realtime: widget.realtime,
                      projectId: DeepLinkRouter.parseEntityId(
                        item['projectId'],
                      ),
                    ),
                  )
                else
                  const AttentionBanner(
                    title: 'Chi tiết trên web',
                    message: 'Bạn có thể xem thêm nội dung liên quan trên AI-PMS web.',
                    icon: Icons.open_in_browser_outlined,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> openEntity(
  BuildContext context,
  AuthController auth,
  EntityTarget target,
  VoidCallback onChanged, {
  RealtimeHubManager? realtime,
  int? projectId,
}) => DeepLinkRouter.openEntity(
  context,
  auth,
  target,
  onChanged,
  realtime: realtime,
  projectId: projectId ?? target.projectId,
);

String? _notificationTimeGroup(DateTime? createdUtc) {
  if (createdUtc == null) return null;
  final now = DateTime.now();
  final local = createdUtc.toLocal();
  final todayStart = DateTime(now.year, now.month, now.day);
  if (!local.isBefore(todayStart)) return 'Hôm nay';
  final weekStart = todayStart.subtract(const Duration(days: 6));
  if (!local.isBefore(weekStart)) return 'Tuần này';
  return 'Trước đó';
}
