import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/realtime_hub_manager.dart';
import '../../core/routing/deep_link_router.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/paged_records.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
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
  bool _saving = false;
  int _revision = 0;
  String? _message;
  bool _failed = false;
  StreamSubscription<LiveNotificationEvent>? _notifSub;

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
    return PagedRecords(
      auth: widget.auth,
      title: 'Hộp thư',
      showHeading: widget.showHeading,
      revision: widget.revision + _revision,
      path: showInvites
          ? '/api/v1/teams/invitations'
          : '/api/v1/notifications${_unread ? '?isRead=false' : ''}',
      emptyText: showInvites
          ? 'Chưa có lời mời nhóm.'
          : _unread
          ? 'Bạn đã đọc hết thông báo.'
          : 'Chưa có thông báo.',
      leading: [
        if (_canViewInvites)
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
        if (!showInvites)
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
              TextButton(
                onPressed: _saving
                    ? null
                    : () => _mutate('/api/v1/notifications/read-all'),
                child: const Text('Đọc tất cả'),
              ),
            ],
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _message!,
                style: TextStyle(
                  color: _failed ? AppColors.danger : AppColors.success,
                  height: 1.5,
                ),
              ),
            ),
          ),
        if (_saving)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Đang cập nhật hộp thư…'),
          ),
        const SizedBox(height: 16),
      ],
      item: (context, item, refresh) {
        if (!showInvites) {
          return RecordTile(
            title: textOf(item, 'title'),
            subtitle:
                '${item['isRead'] == true ? 'Đã đọc' : 'Chưa đọc'} · ${displayDate(item['createdAt'])}',
            icon: item['isRead'] == true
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
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  textOf(item, 'teamName', 'Nhóm #${item['teamId']}'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  '${statusText(item['status'])} · Người mời: ${textOf(item, 'invitedByName')}',
                ),
                if (textOf(item, 'message', '').isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SelectableBody(item['message'] as String),
                ],
                const SizedBox(height: 8),
                Text('Hạn phản hồi: ${displayDate(item['expiresAt'])}'),
                if (canRespond) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        onPressed: _saving
                            ? null
                            : () => _mutate(
                                '/api/v1/teams/invitations/${idOf(item)}/accept',
                                confirm:
                                    'Tham gia ${textOf(item, 'teamName', 'nhóm này')}?',
                              ),
                        child: const Text('Chấp nhận'),
                      ),
                      TextButton(
                        onPressed: _saving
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
                ContentSection(
                  textOf(item, 'title'),
                  displayDate(item['createdAt']),
                ),
                SelectableBody(textOf(item, 'content')),
                const SizedBox(height: 24),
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
                    ),
                  )
                else
                  const Text(
                    'Bạn có thể xem thêm nội dung liên quan trên AI-PMS web.',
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
}) => DeepLinkRouter.openTarget(
  context,
  auth: auth,
  target: target,
  onChanged: onChanged,
  realtime: realtime,
);
