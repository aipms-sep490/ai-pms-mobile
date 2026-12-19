import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/push/device_notification_coordinator.dart';
import '../../core/realtime_hub_manager.dart';
import '../../core/signalr_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../core/upload_policy_helper.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../dashboard/dashboard_model.dart';
import '../meetings/meeting_editor_screen.dart';
import '../workspace/project_decisions_screen.dart';
import '../workspace/tasks_screen.dart';
import '../workspace/workspace_models.dart';
import 'chat_controller.dart';
import 'composer_exit_guard.dart';
import 'chat_members_screen.dart';

class ChatInboxScreen extends StatefulWidget {
  const ChatInboxScreen({super.key, required this.auth, this.realtime});
  final AuthController auth;
  final RealtimeHubManager? realtime;
  @override
  State<ChatInboxScreen> createState() => _ChatInboxScreenState();
}

class _ChatInboxScreenState extends State<ChatInboxScreen> {
  final _searchCtrl = TextEditingController();
  int _revision = 0;
  bool _busy = false;
  bool _openingNew = false;
  final _rows = <Json>[];
  String? _cursor;
  String? _nextCursor;
  String _search = '';
  bool _unreadOnly = false;
  StreamSubscription<ChatHubEvent>? _hubSub;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    _hubSub = widget.realtime?.chatEvents.listen((event) {
      if (!mounted) return;
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      if (const {
        'MessagesChanged',
        'ConversationChanged',
        'ReadStateChanged',
        'ReactionsChanged',
        'AccessRevoked',
      }.contains(event.type)) {
        _refreshDebounce?.cancel();
        _refreshDebounce = Timer(const Duration(milliseconds: 400), () {
          if (!mounted) return;
          setState(() {
            _cursor = null;
            _revision++;
          });
        });
      }
    });
  }

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    _hubSub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<List<Json>> _load() async {
    final cursor = _cursor;
    final query = Uri(queryParameters: {'pageSize': '30', 'cursor': ?cursor})
        .query;
    final page = ChatPage(
      await widget.auth.request('/api/v1/chat/conversations?$query'),
    );
    _cursor = null;
    final rows = {
      for (final row in cursor == null ? <Json>[] : _rows) chatId(row): row,
    };
    for (final row in page.items) {
      rows[chatId(row)] = row;
    }
    _rows
      ..clear()
      ..addAll(rows.values);
    _nextCursor = page.hasMore ? page.cursor : null;
    final totalUnread = _rows.fold<int>(
      0,
      (sum, row) =>
          sum +
          (row['unreadCount'] is num ? (row['unreadCount'] as num).toInt() : 0),
    );
    widget.realtime?.setUnreadChatCount(totalUnread);
    return List.of(_rows);
  }

  Future<void> _open(String path, {Object? body}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final conversation = objectOf(
        await widget.auth.request(path, method: 'POST', body: body),
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ChatThreadScreen(
            auth: widget.auth,
            id: chatId(conversation),
            realtime: widget.realtime,
          ),
        ),
      );
      if (mounted) {
        setState(() {
          _cursor = null;
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _newConversation() async {
    if (_busy || _openingNew) return;
    _openingNew = true;
    final String? kind;
    try {
      kind = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('Nhắn trực tiếp'),
                  subtitle: const Text('Chọn người nhận trong phạm vi của bạn'),
                  onTap: () => Navigator.pop(sheet, 'direct'),
                ),
                ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: const Text('Chat nhóm / đồ án'),
                  subtitle: const Text('Mở không gian trao đổi của nhóm'),
                  onTap: () => Navigator.pop(sheet, 'group'),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      _openingNew = false;
    }
    if (!mounted || kind == null) return;
    if (kind == 'direct') {
      final person = await Navigator.push<Json>(
        context,
        MaterialPageRoute(
          builder: (_) => ChatContactsScreen(auth: widget.auth),
        ),
      );
      if (mounted && person != null) {
        await _open(
          '/api/v1/chat/conversations/direct',
          body: {'recipientUserId': chatId(person, 'userId')},
        );
      }
      return;
    }
    if (widget.auth.user?.isLecturer ?? false) {
      try {
        final roster = await LecturerProjectRoster.load(
          widget.auth,
          pageSize: 30,
        );
        final projects = roster.supervisionProjects;
        if (!mounted) return;
        if (projects.isEmpty) {
          showAppFeedbackSnackBar(
            context,
            'Chưa có đồ án hướng dẫn để mở trò chuyện nhóm.',
            tone: NoticeTone.info,
          );
          return;
        }
        final picked = await showModalBottomSheet<int>(
          context: context,
          useSafeArea: true,
          builder: (sheet) => SafeArea(
            top: false,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 12),
              children: [
                for (final p in projects)
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(textOf(p, 'title')),
                    subtitle: Text(textOf(p, 'code')),
                    onTap: () => Navigator.pop(sheet, idOf(p)),
                  ),
              ],
            ),
          ),
        );
        if (mounted && picked != null) {
          await _open('/api/v1/chat/projects/$picked/conversation');
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(errorText(error))));
        }
      }
      return;
    }
    try {
      final isStudent = widget.auth.user?.isStudent ?? false;
      if (isStudent) {
        final dashboard = StudentDashboard.fromJson(
          await widget.auth.getJson('/api/v1/dashboards/student'),
        );
        if (!mounted) return;
        if (dashboard.project != null) {
          await _open(
            '/api/v1/chat/projects/${dashboard.project!.id}/conversation',
          );
        } else if (dashboard.teamId != null) {
          await _open('/api/v1/chat/teams/${dashboard.teamId}/conversation');
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Bạn chưa có nhóm để trò chuyện.')),
          );
        }
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tài khoản hiện không có nhóm đồ án để trò chuyện.'),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
      }
    }
  }

  bool _matches(Json row) =>
      (!_unreadOnly ||
          (row['unreadCount'] is num && (row['unreadCount'] as num) > 0)) &&
      textOf(row, 'title').toLowerCase().contains(_search);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Trò chuyện'),
      actions: [
        IconButton(
          key: const Key('chat-inbox-popout-bubble-btn'),
          tooltip: 'Mở bong bóng chat nổi',
          onPressed: () async {
            final coord = DeviceNotificationCoordinator.activeInstance;
            if (coord == null) return;
            final opened = await coord.popOutChatBubble(
              conversationId: '',
              conversationTitle: 'Tin nhắn AI-PMS',
              senderName: 'AI-PMS',
              body: '',
              autoExpand: true,
            );
            if (!context.mounted) return;
            if (!opened && coord.isSupported && !coord.status.overlayGranted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text(
                    'Hãy cấp quyền "Hiển thị trên ứng dụng khác" để mở bong bóng chat nổi.',
                  ),
                  action: SnackBarAction(
                    label: 'Cấp quyền',
                    onPressed: () =>
                        unawaited(coord.openOverlayPermissionSettings()),
                  ),
                ),
              );
            }
          },
          icon: const Icon(Icons.picture_in_picture_alt_outlined),
        ),
        IconButton(
          tooltip: 'Cuộc trò chuyện mới',
          onPressed: _busy ? null : _newConversation,
          icon: _busy
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.edit_square),
        ),
      ],
    ),
    body: RemotePage<List<Json>>(
      title: 'Tin nhắn',
      showHeading: false,
      revision: _revision,
      load: _load,
      leading: [
        Surface(
          color: AppColors.chatSubtle,
          borderColor: AppColors.chatBorder,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              FroggyChatMascot(
                variant: FroggyMascotVariant.header,
                interactive: true,
                online: widget.realtime?.chatConnected ?? false,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Trò chuyện cùng F-Froggy',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.chatDeep,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (widget.realtime != null)
                      ListenableBuilder(
                        listenable: widget.realtime!,
                        builder: (context, _) => LiveStatusPill(
                          connected: widget.realtime!.chatConnected,
                          reconnecting:
                              widget.realtime!.chatStatus ==
                              HubConnectionStatus.reconnecting,
                        ),
                      )
                    else
                      const Text(
                        'Trao đổi nhóm & gửi tài liệu nhanh',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSoft,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            hintText: 'Tìm cuộc trò chuyện đã tải',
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
          onChanged: (value) =>
              setState(() => _search = value.trim().toLowerCase()),
        ),
        const SizedBox(height: 8),
        HorizontalChoices(
          children: [
            ChoiceChip(
              label: const Text('Tất cả'),
              selected: !_unreadOnly,
              onSelected: (_) => setState(() => _unreadOnly = false),
            ),
            ChoiceChip(
              label: const Text('Chưa đọc'),
              selected: _unreadOnly,
              onSelected: (_) => setState(() => _unreadOnly = true),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
      content: (context, rows, refresh) => [
        if (rows.isEmpty)
          Surface(
            color: AppColors.chatSubtle.withAlpha(140),
            borderColor: AppColors.chatBorder,
            padding: const EdgeInsets.all(22),
            child: Column(
              children: [
                const FroggyChatMascot(
                  variant: FroggyMascotVariant.welcome,
                  interactive: true,
                  online: true,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Bắt đầu trao đổi cùng F-Froggy',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.chatDeep,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Nhắn với thành viên hoặc mở cuộc trò chuyện nhóm để theo dõi đồ án cùng nhau.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: AppColors.textSoft,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.chatPrimary,
                    foregroundColor: AppColors.onNavy,
                  ),
                  onPressed: _busy ? null : _newConversation,
                  icon: const Icon(Icons.add_comment_outlined),
                  label: const Text('Cuộc trò chuyện mới'),
                ),
              ],
            ),
          ),
        if (rows.isNotEmpty && !rows.any(_matches))
          const EmptyStateCard(
            icon: Icons.search_off_outlined,
            tone: StatusTone.info,
            title: 'Không có cuộc trò chuyện phù hợp',
            subtitle: 'Thử tên khác, đổi bộ lọc hoặc tải thêm cuộc trò chuyện.',
          ),
        for (final row in rows.where(_matches))
          _ConversationRow(
            conversation: row,
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ChatThreadScreen(
                    auth: widget.auth,
                    id: chatId(row),
                    realtime: widget.realtime,
                  ),
                ),
              );
              if (context.mounted) {
                _cursor = null;
                await refresh();
              }
            },
          ),
        if (_nextCursor != null)
          OutlinedButton(
            onPressed: () => setState(() {
              _cursor = _nextCursor;
              _revision++;
            }),
            child: const Text('Tải thêm cuộc trò chuyện'),
          ),
      ],
    ),
  );
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow({required this.conversation, required this.onTap});
  final Json conversation;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final unread = conversation['unreadCount'] is num
        ? conversation['unreadCount'] as num
        : 0;
    final last = conversation['lastMessage'];
    final title = textOf(conversation, 'title');
    final type = textOf(
      conversation,
      'kind',
      textOf(conversation, 'type', ''),
    ).toUpperCase();
    final convStatus = textOf(conversation, 'status', '').toUpperCase();
    final mutedUntilRaw = conversation['mutedUntil'];
    final mutedUntil = mutedUntilRaw is String
        ? parseApiUtcTimestamp(mutedUntilRaw)
        : null;
    final isMuted =
        mutedUntil != null && mutedUntil.isAfter(DateTime.now().toUtc());
    final isGroup =
        type == 'GROUP' ||
        type == 'PROJECT' ||
        type == 'TEAM' ||
        conversation['projectId'] != null ||
        conversation['teamId'] != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: unread > 0 ? AppColors.warmTint : AppColors.surface,
        elevation: unread > 0 ? 1.5 : 1,
        shadowColor: AppColors.cardShadow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: unread > 0 ? AppColors.infoBorder : AppColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InitialsAvatar(
                  name: title,
                  size: 46,
                  isGroup: isGroup,
                  highlighted: unread > 0,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontWeight: unread > 0
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                    color: AppColors.navy,
                                  ),
                            ),
                          ),
                          if (isMuted) ...[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.notifications_off_outlined,
                              size: 16,
                              color: AppColors.textMuted,
                            ),
                          ],
                          if (convStatus == 'READ_ONLY' ||
                              convStatus == 'ARCHIVED') ...[
                            const SizedBox(width: 6),
                            StatusBadge(
                              convStatus == 'ARCHIVED' ? 'Lưu trữ' : 'Chỉ đọc',
                              tone: StatusTone.neutral,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        last is Json
                            ? textOf(last, 'body', 'Tệp đính kèm')
                            : 'Chưa có tin nhắn',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: unread > 0
                              ? AppColors.text
                              : AppColors.textSoft,
                          fontWeight: unread > 0
                              ? FontWeight.w500
                              : FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        displayDate(conversation['updatedAt']),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (unread > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 2),
                    child: Semantics(
                      label: '$unread tin chưa đọc',
                      excludeSemantics: true,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$unread',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.onNavy,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ChatContactsScreen extends StatefulWidget {
  const ChatContactsScreen({super.key, required this.auth});
  final AuthController auth;
  @override
  State<ChatContactsScreen> createState() => _ChatContactsScreenState();
}

class _ChatContactsScreenState extends State<ChatContactsScreen> {
  final _search = TextEditingController();
  String _query = '';
  String? _cursor;
  String? _nextCursor;
  int _revision = 0;
  final _rows = <Json>[];
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Người nhận')),
    body: RemotePage<List<Json>>(
      title: 'Chọn người nhận',
      showHeading: false,
      revision: _revision,
      load: () async {
        final cursor = _cursor;
        final query = Uri(
          queryParameters: {
            'search': _query,
            'pageSize': '30',
            'cursor': ?cursor,
          },
        ).query;
        final page = ChatPage(
          await widget.auth.request('/api/v1/chat/recipients?$query'),
        );
        _cursor = null;
        if (cursor == null) _rows.clear();
        final merged = {
          for (final row in _rows) chatId(row, 'userId'): row,
          for (final row in page.items) chatId(row, 'userId'): row,
        };
        _rows
          ..clear()
          ..addAll(merged.values);
        _nextCursor = page.hasMore ? page.cursor : null;
        return List.of(_rows);
      },
      leading: [
        TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Tìm tên người nhận',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: 'Tìm người nhận',
              icon: const Icon(Icons.arrow_forward),
              onPressed: () => setState(() {
                _query = _search.text.trim();
                _cursor = null;
                _revision++;
              }),
            ),
          ),
          onSubmitted: (value) => setState(() {
            _query = value.trim();
            _cursor = null;
            _revision++;
          }),
        ),
        const SizedBox(height: 16),
      ],
      content: (context, rows, refresh) => [
        if (rows.isEmpty)
          const EmptyStateCard(
            icon: Icons.person_search_outlined,
            title: 'Không tìm thấy người nhận trong phạm vi của bạn.',
          ),
        for (final person in rows)
          Builder(
            builder: (_) {
              final roleRaw = textOf(
                person,
                'role',
                textOf(person, 'roleName', ''),
              );
              final email = textOf(person, 'email', '');
              final subtitleParts = <String>[
                if (roleRaw.isNotEmpty) roleDisplayName(roleRaw),
                if (email.isNotEmpty) email,
              ];
              return RecordTile(
                title: textOf(person, 'fullName'),
                subtitle: subtitleParts.isEmpty
                    ? 'Nhắn tin trực tiếp'
                    : subtitleParts.join(' · '),
                badge: roleRaw.isNotEmpty ? roleDisplayName(roleRaw) : null,
                badgeTone: roleRaw.isNotEmpty
                    ? roleStatusTone(roleRaw)
                    : StatusTone.neutral,
                leadingWidget: InitialsAvatar(
                  name: textOf(person, 'fullName'),
                  size: 40,
                ),
                onTap: () => Navigator.pop(context, person),
              );
            },
          ),
        if (_nextCursor != null)
          OutlinedButton(
            onPressed: () => setState(() {
              _cursor = _nextCursor;
              _revision++;
            }),
            child: const Text('Tải thêm'),
          ),
      ],
    ),
  );
}

class ChatThreadScreen extends StatefulWidget {
  const ChatThreadScreen({
    super.key,
    required this.auth,
    required this.id,
    this.realtime,
  });
  final AuthController auth;
  final String id;
  final RealtimeHubManager? realtime;
  @override
  State<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends State<ChatThreadScreen>
    with WidgetsBindingObserver {
  late final ChatController _chat = ChatController(widget.auth, widget.id);
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _timer;
  final Map<String, Timer> _typingTimers = <String, Timer>{};
  final Set<String> _typingUsers = <String>{};
  StreamSubscription<ChatHubEvent>? _hubSub;
  bool _busy = false;
  bool _sending = false;
  String? _error;
  Json? _reply;
  final _attachments = <Json>[];
  String? _pendingId;
  String? _pendingSignature;
  int _onlineCount = 0;
  DateTime? _lastTypingSent;
  bool _sentTypingTrue = false;
  bool _wasChatConnected = false;
  int _lastSeenMessageCount = 0;
  int _unseenBelowCount = 0;
  String? _highlightedMessageId;
  int _composerCharLen = 0;

  bool get _isAtBottom => !_scroll.hasClients || _scroll.position.pixels < 80;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _chat.addListener(_syncReply);
    _text.addListener(_handleTypingInput);
    _scroll.addListener(_handleScrollPosition);
    _chat.refresh();
    _attachRealtime();
    _startPolling();
  }

  void _handleScrollPosition() {
    if (_isAtBottom && _unseenBelowCount > 0 && mounted) {
      setState(() => _unseenBelowCount = 0);
    }
  }

  void _jumpToMessageId(String targetMessageId) {
    final idx = _chat.messages.indexWhere((m) => chatId(m) == targetMessageId);
    if (idx < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tin nhắn gốc nằm ở trang cũ hơn — bấm "Tin nhắn cũ hơn" để tải.',
          ),
        ),
      );
      return;
    }
    setState(() => _highlightedMessageId = targetMessageId);
    final reverseIdx = _chat.messages.length - 1 - idx;
    if (_scroll.hasClients) {
      final approxOffset = (reverseIdx * 96.0).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(approxOffset);
      } else {
        _scroll.animateTo(
          approxOffset,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    }
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted && _highlightedMessageId == targetMessageId) {
        setState(() => _highlightedMessageId = null);
      }
    });
  }

  void _onHubStatusChanged() {
    final hub = widget.realtime;
    if (hub == null || !mounted) return;
    final connected = hub.chatConnected;
    if (!_wasChatConnected && connected) {
      // Catch up messages missed during disconnect or background pause.
      _chat.refresh(quiet: true, markRead: _isAtBottom);
    }
    _wasChatConnected = connected;
  }

  void _attachRealtime() {
    final hub = widget.realtime;
    if (hub == null) return;
    _wasChatConnected = hub.chatConnected;
    hub.addListener(_onHubStatusChanged);
    unawaited(hub.watchConversation(widget.id));
    _hubSub = hub.chatEvents.listen((event) {
      if (!mounted) return;
      if (event.conversationId != null && event.conversationId != widget.id) {
        return;
      }
      if (event.type == 'AccessRevoked') {
        unawaited(hub.dropConversationWatch(widget.id));
        for (final timer in _typingTimers.values) {
          timer.cancel();
        }
        _typingTimers.clear();
        setState(() {
          _reply = null;
          _attachments.clear();
          _typingUsers.clear();
          _onlineCount = 0;
          _error = null;
        });
        _chat.revokeAccess();
        return;
      }
      if (event.type == 'TypingChanged') {
        final selfId = '${widget.auth.user?.id}';
        final uid = event.userId;
        if (uid != null && uid != selfId) {
          _typingTimers.remove(uid)?.cancel();
          setState(() {
            if (event.isTyping == true) {
              _typingUsers.add(uid);
              _typingTimers[uid] = Timer(const Duration(seconds: 6), () {
                _typingTimers.remove(uid);
                if (mounted) setState(() => _typingUsers.remove(uid));
              });
            } else {
              _typingUsers.remove(uid);
            }
          });
        }
        return;
      }
      if (event.type == 'PresenceChanged') {
        setState(() => _onlineCount = event.onlineUserIds.length);
        return;
      }
      if (event.type == 'MessageLinksChanged' && event.payload != null) {
        _chat.applyMessageLinkUpdate(event.payload!);
        return;
      }
      _chat.refresh(quiet: true, markRead: _isAtBottom);
    });
  }

  void _handleTypingInput() {
    final len = _text.text.length;
    if (len != _composerCharLen && (len >= 3200 || _composerCharLen >= 3200)) {
      if (mounted) setState(() => _composerCharLen = len);
    } else {
      _composerCharLen = len;
    }
    final hub = widget.realtime;
    if (hub == null || !hub.chatConnected) return;
    if (_chat.conversation?['canSend'] != true) return;
    final hasText = _text.text.trim().isNotEmpty;
    final now = DateTime.now();
    if (!hasText) {
      if (_sentTypingTrue) {
        _sentTypingTrue = false;
        _lastTypingSent = null;
        unawaited(hub.setTyping(widget.id, false));
      }
      return;
    }
    if (_lastTypingSent == null ||
        now.difference(_lastTypingSent!) > const Duration(seconds: 3)) {
      _lastTypingSent = now;
      _sentTypingTrue = true;
      unawaited(hub.setTyping(widget.id, true));
    }
  }

  void _syncReply() {
    if (!mounted) return;
    final newLen = _chat.messages.length;
    if (_lastSeenMessageCount > 0 && newLen > _lastSeenMessageCount) {
      if (!_isAtBottom) {
        setState(() => _unseenBelowCount += (newLen - _lastSeenMessageCount));
      }
    }
    _lastSeenMessageCount = newLen;
    if (_reply == null) return;
    Json? current;
    if (_chat.conversation != null) {
      for (final message in _chat.messages) {
        if (message['id'] == _reply!['id'] && message['recalledAt'] == null) {
          current = message;
          break;
        }
      }
    }
    setState(() => _reply = current);
  }

  void _startPolling() {
    _timer?.cancel();
    // SignalR drives instant updates when connected; keep a light fallback timer when offline.
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      if (widget.realtime?.chatConnected == true) return;
      _chat.refresh(quiet: true, markRead: _isAtBottom);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _chat.refresh(quiet: true, markRead: _isAtBottom);
      _startPolling();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final timer in _typingTimers.values) {
      timer.cancel();
    }
    _typingTimers.clear();
    _hubSub?.cancel();
    if (widget.realtime != null) {
      widget.realtime!.removeListener(_onHubStatusChanged);
      if (_sentTypingTrue) {
        unawaited(widget.realtime!.setTyping(widget.id, false));
      }
      unawaited(widget.realtime!.unwatchConversation(widget.id));
    }
    WidgetsBinding.instance.removeObserver(this);
    _chat.removeListener(_syncReply);
    _text.removeListener(_handleTypingInput);
    _scroll.removeListener(_handleScrollPosition);
    _chat.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || _busy || _chat.conversation?['canSend'] != true) return;
    final text = _text.text.trim();
    if (text.isEmpty && _attachments.isEmpty) return;
    if (text.length > 4000) {
      setState(() => _error = 'Tin nhắn tối đa 4000 ký tự.');
      return;
    }
    final ids = _attachments.map((f) => chatId(f)).toList();
    final signature = '$text/${_reply?['id']}/${ids.join(',')}';
    if (_pendingSignature != signature) {
      _pendingSignature = signature;
      _pendingId = const Uuid().v4();
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/chat/conversations/${widget.id}/messages',
        method: 'POST',
        body: {
          'clientMessageId': _pendingId,
          'body': text.isEmpty ? null : text,
          'replyToMessageId': _reply?['id'],
          'attachmentIds': ids,
        },
      );
      if (!mounted) return;
      _text.clear();
      setState(() {
        _reply = null;
        _attachments.clear();
        _pendingId = null;
        _pendingSignature = null;
      });
      await _chat.refresh();
      if (mounted && _scroll.hasClients) {
        if (MediaQuery.disableAnimationsOf(context)) {
          _scroll.jumpTo(0);
        } else {
          _scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _action(
    Future<void> Function() action, {
    bool refreshAfter = true,
  }) async {
    if (_busy || _sending) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (refreshAfter) await _chat.refresh();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload() async => _action(() async {
    if (_attachments.length >=
        UploadPolicyHelper.maxChatAttachmentsPerMessage) {
      throw const ApiException('Mỗi tin nhắn chỉ đính kèm tối đa 10 tệp.');
    }
    final file = await FilePicker.pickFile();
    if (file == null || !mounted) return;
    final policy = await widget.auth.getJson(
      '/api/v1/upload-policies/CHAT_ATTACHMENT',
    );
    final policyMax =
        (policy['maxBytes'] as num?)?.toInt() ??
        UploadPolicyHelper.maxChatAttachmentBytes;
    // Clamp to BE ChatService.Collaboration.cs effective 10 MiB hard cap.
    final maxBytes = math.min(
      policyMax,
      UploadPolicyHelper.maxChatAttachmentBytes,
    );
    final size = await file.length();
    if (size == null || size <= 0 || size > maxBytes) {
      throw ApiException(
        'Chọn tệp không vượt quá ${maxBytes ~/ (1024 * 1024)} MB.',
      );
    }
    final dot = file.name.lastIndexOf('.');
    final extension = dot > 0 && dot < file.name.length - 1
        ? file.name.substring(dot + 1).toLowerCase()
        : '';
    final rawAllowed = policy['allowedExtensions'];
    final allowed = rawAllowed is List
        ? rawAllowed.whereType<String>().map((e) => e.toLowerCase())
        : const <String>[];
    if (extension.isEmpty || !allowed.contains('.$extension')) {
      throw const ApiException(
        'Định dạng tệp chưa được hỗ trợ cho trò chuyện.',
      );
    }
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    const mime = {
      'pdf': 'application/pdf',
      'png': 'image/png',
      'jpg': 'image/jpeg',
      'jpeg': 'image/jpeg',
      'txt': 'text/plain',
      'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xlsx':
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'zip': 'application/zip',
    };
    final attachment = objectOf(
      await widget.auth.request(
        '/api/v1/chat/conversations/${widget.id}/uploads',
        method: 'POST',
        upload: ApiUpload(
          file.name,
          bytes,
          contentType: mime[extension] ?? 'application/octet-stream',
        ),
        requestTimeout: const Duration(seconds: 60),
      ),
    );
    if (mounted) setState(() => _attachments.add(attachment));
  }, refreshAfter: false);

  Future<void> _openAttachment(Json message, Json attachment) async {
    final attachmentId = chatId(attachment);
    final downloadPath =
        '/api/v1/chat/conversations/${widget.id}/messages/${chatId(message)}/attachments/$attachmentId/download';
    await showSafeDocumentPreviewSheet(
      context,
      auth: widget.auth,
      fileName: textOf(attachment, 'fileName', 'Tệp đính kèm'),
      contentType: attachment['contentType'] as String?,
      scanStatus: attachment['scanStatus'] as String?,
      binaryDownloadPath: downloadPath,
    );
  }

  String? _dayKey(Object? rawDate) {
    final dt = parseApiUtcTimestamp(rawDate is String ? rawDate : null)
        ?.toLocal();
    if (dt == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Hôm nay';
    if (diff == 1) return 'Hôm qua';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }

  bool _hasMessageActions(Json message) {
    final canSend = _chat.conversation?['canSend'] == true;
    return canSend ||
        message['canEdit'] == true ||
        message['canRecall'] == true;
  }

  int? _conversationProjectId() {
    final raw = _chat.conversation?['projectId'];
    if (raw is int && raw > 0) return raw;
    if (raw is num && raw.toInt() > 0) return raw.toInt();
    if (raw is String) {
      final parsed = int.tryParse(raw.trim());
      if (parsed != null && parsed > 0) return parsed;
    }
    return null;
  }

  bool get _isV53ProjectChat {
    final kind = textOf(
      _chat.conversation ?? const {},
      'kind',
      '',
    ).toUpperCase();
    return kind == 'PROJECT' && _conversationProjectId() != null;
  }

  bool get _isLegacyProjectChat {
    final kind = textOf(
      _chat.conversation ?? const {},
      'kind',
      '',
    ).toUpperCase();
    return kind.isEmpty && _conversationProjectId() != null;
  }

  Future<void> _promoteToTask(Json message, int projectId) async {
    List<Json> milestones;
    List<Json> sprints = const [];
    List<Json> members = const [];
    List<Json> projectMajors = const [];
    try {
      final results = await Future.wait<Object?>([
        widget.auth.request('/api/v1/milestones/project/$projectId'),
        widget.auth
            .request('/api/v1/projects/$projectId/sprints')
            .catchError((_) => null),
        ProjectRoleContext.resolve(
          widget.auth,
          projectId,
        ).catchError((_) => ProjectRoleContext(projectId: projectId)),
        widget.auth
            .request('/api/v1/projects/$projectId')
            .catchError((_) => null),
      ]);
      final allMilestones = recordsOf(results[0]);
      final openMilestones = allMilestones.where((m) {
        final st = textOf(m, 'status', '').toUpperCase();
        return st != 'COMPLETED' && st != 'CANCELLED';
      }).toList();
      milestones = openMilestones.isNotEmpty ? openMilestones : allMilestones;
      if (results[1] != null) {
        sprints = results[1] is Json && (results[1] as Json)['items'] is List
            ? recordsOf((results[1] as Json)['items'])
            : recordsOf(results[1]);
      }
      members = (results[2] as ProjectRoleContext).teamMembers;
      if (results[3] is Json && (results[3] as Json)['majors'] is List) {
        projectMajors = recordsOf((results[3] as Json)['majors']);
      }
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
      return;
    }
    if (!mounted) return;
    if (milestones.isEmpty) {
      setState(
        () => _error =
            'Đồ án chưa có Mốc tiến độ nào để gắn công việc mới từ tin nhắn.',
      );
      return;
    }

    final bodyText = textOf(message, 'body', '').trim();
    final initialTitle = bodyText.runes.length > 120
        ? String.fromCharCodes(bodyText.runes.take(120))
        : bodyText;
    int selectedMilestoneId = idOf(milestones.first);
    int? selectedSprintId;
    int? selectedMajorId;
    final selectedAssigneeIds = <int>{};
    DateTime? selectedDueAt;
    String priority = 'MEDIUM';
    bool pinWeeklyFocus = true;
    bool showMore = false;
    String? formError;

    final payload = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: [initialTitle, '', bodyText],
        builder: (sheetCtx, ctrls) {
          final titleCtrl = ctrls[0];
          final labelsCtrl = ctrls[1];
          final descCtrl = ctrls[2];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Tạo công việc từ tin nhắn',
              footer: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      child: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('promote-task-submit-btn'),
                      onPressed: () {
                        final title = titleCtrl.text.trim();
                        if (title.isEmpty || title.length > 250) {
                          setSheet(
                            () => formError =
                                'Tiêu đề công việc cần từ 1 đến 250 ký tự.',
                          );
                          return;
                        }
                        final labels = labelsCtrl.text
                            .split(',')
                            .map((s) => s.trim())
                            .where((s) => s.isNotEmpty)
                            .toSet()
                            .toList();
                        final desc = descCtrl.text.trim();
                        Navigator.pop(sheetCtx, <String, dynamic>{
                          'title': title,
                          'milestoneId': selectedMilestoneId,
                          if (desc.isNotEmpty) 'description': desc,
                          'priority': priority,
                          'sprintId': ?selectedSprintId,
                          if (selectedAssigneeIds.isNotEmpty)
                            'assigneeUserIds': selectedAssigneeIds.toList(),
                          if (selectedDueAt != null)
                            'dueAt': selectedDueAt!.toUtc().toIso8601String(),
                          if (selectedMajorId != null)
                            'disciplines': [
                              {'majorId': selectedMajorId, 'role': 'PRIMARY'},
                            ],
                          if (labels.isNotEmpty) 'labels': labels,
                          'pinWeeklyFocus': pinWeeklyFocus,
                        });
                      },
                      child: const Text('Tạo công việc'),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (formError != null) ...[
                    AcademicNotice(
                      message: formError!,
                      tone: NoticeTone.problem,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    key: const Key('promote-task-title-field'),
                    controller: titleCtrl,
                    maxLength: 250,
                    decoration: const InputDecoration(
                      labelText: 'Tên công việc *',
                      hintText: 'Nhập tiêu đề công việc...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    initialValue: selectedMilestoneId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Thuộc Mốc tiến độ *',
                    ),
                    items: [
                      for (final m in milestones)
                        DropdownMenuItem<int>(
                          value: idOf(m),
                          child: Text(
                            textOf(m, 'title', 'Mốc tiến độ'),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheet(() => selectedMilestoneId = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: priority,
                    decoration: const InputDecoration(labelText: 'Độ ưu tiên'),
                    items: const [
                      DropdownMenuItem(value: 'LOW', child: Text('Thấp')),
                      DropdownMenuItem(
                        value: 'MEDIUM',
                        child: Text('Trung bình'),
                      ),
                      DropdownMenuItem(value: 'HIGH', child: Text('Cao')),
                      DropdownMenuItem(
                        value: 'CRITICAL',
                        child: Text('Khẩn cấp'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheet(() => priority = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('promote-task-labels-field'),
                    controller: labelsCtrl,
                    decoration: const InputDecoration(
                      labelText:
                          'Nhãn phân loại (tùy chọn, phân cách dấu phẩy)',
                      hintText: 'Ví dụ: giao-dien, backend, khan-cap',
                    ),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Ghim vào Trọng tâm tuần',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: pinWeeklyFocus,
                    onChanged: (v) => setSheet(() => pinWeeklyFocus = v),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setSheet(() => showMore = !showMore),
                      icon: Icon(
                        showMore ? Icons.expand_less : Icons.tune_outlined,
                        size: 18,
                      ),
                      label: Text(
                        showMore
                            ? 'Thu gọn tùy chọn nâng cao'
                            : 'Mô tả, giao việc, hạn, đợt & chuyên ngành',
                      ),
                    ),
                  ),
                  if (showMore) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: descCtrl,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: 4000,
                      decoration: const InputDecoration(
                        labelText: 'Mô tả chi tiết',
                      ),
                    ),
                    if (sprints.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int?>(
                        initialValue: selectedSprintId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Đợt làm việc',
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Chưa gắn đợt làm việc'),
                          ),
                          for (final sp in sprints)
                            DropdownMenuItem<int?>(
                              value: idOf(sp),
                              child: Text(
                                textOf(sp, 'name', 'Đợt làm việc'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setSheet(() => selectedSprintId = v),
                      ),
                    ],
                    if (projectMajors.length > 1) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int?>(
                        initialValue: selectedMajorId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Chuyên ngành chính (tùy chọn)',
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Mặc định theo người tạo'),
                          ),
                          for (final mj in projectMajors)
                            DropdownMenuItem<int?>(
                              value:
                                  (mj['majorId'] as num?)?.toInt() ?? idOf(mj),
                              child: Text(
                                textOf(
                                  mj,
                                  'majorName',
                                  textOf(mj, 'majorCode', 'Ngành'),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setSheet(() => selectedMajorId = v),
                      ),
                    ],
                    if (members.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Phân công thành viên',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final m in members)
                            Builder(
                              builder: (_) {
                                final uid =
                                    (m['userId'] as num?)?.toInt() ?? idOf(m);
                                if (uid <= 0) return const SizedBox.shrink();
                                return FilterChip(
                                  label: Text(
                                    textOf(
                                      m,
                                      'fullName',
                                      textOf(
                                        m,
                                        'studentName',
                                        'Thành viên nhóm',
                                      ),
                                    ),
                                  ),
                                  selected: selectedAssigneeIds.contains(uid),
                                  onSelected: (v) => setSheet(() {
                                    if (v) {
                                      selectedAssigneeIds.add(uid);
                                    } else {
                                      selectedAssigneeIds.remove(uid);
                                    }
                                  }),
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.event_outlined),
                      title: const Text('Hạn hoàn thành'),
                      subtitle: Text(
                        selectedDueAt == null
                            ? 'Chưa đặt hạn'
                            : displayDate(
                                selectedDueAt!.toUtc().toIso8601String(),
                              ),
                      ),
                      trailing: selectedDueAt != null
                          ? IconButton(
                              tooltip: 'Xóa hạn',
                              icon: const Icon(Icons.clear),
                              onPressed: () =>
                                  setSheet(() => selectedDueAt = null),
                            )
                          : const Icon(Icons.chevron_right),
                      onTap: () async {
                        final now = DateTime.now();
                        final d = await showDatePicker(
                          context: sheetCtx,
                          initialDate:
                              selectedDueAt ?? now.add(const Duration(days: 3)),
                          firstDate: now,
                          lastDate: DateTime(2100),
                        );
                        if (d != null && sheetCtx.mounted) {
                          setSheet(
                            () => selectedDueAt = DateTime(
                              d.year,
                              d.month,
                              d.day,
                              23,
                              59,
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || payload == null) return;

    await _action(() async {
      final created = objectOf(
        await widget.auth.request(
          '/api/v1/chat/conversations/${widget.id}/messages/${chatId(message)}/promote-task',
          method: 'POST',
          body: payload,
        ),
      );
      _chat.applyMessageLinkUpdate({
        ...created,
        'messageId': chatId(message),
        'linkId': created['id'],
      });
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: projectId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Đã tạo công việc ${textOf(created, 'targetCode', '')}: ${textOf(created, 'targetLabel', payload['title'] as String)}',
            ),
          ),
        );
      }
    }, refreshAfter: false);
  }

  Future<void> _promoteToDecision(Json message, int projectId) async {
    final bodyText = textOf(message, 'body', '').trim();
    final initialTitle = bodyText.runes.length > 140
        ? String.fromCharCodes(bodyText.runes.take(140))
        : bodyText;
    String? formError;

    final payload = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: [initialTitle, bodyText],
        builder: (sheetCtx, ctrls) {
          final titleCtrl = ctrls[0];
          final contentCtrl = ctrls[1];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Ghi nhận Quyết định đồ án',
              footer: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      child: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('promote-decision-submit-btn'),
                      onPressed: () {
                        final title = titleCtrl.text.trim();
                        if (title.isEmpty || title.length > 300) {
                          setSheet(
                            () => formError =
                                'Tiêu đề quyết định cần từ 1 đến 300 ký tự.',
                          );
                          return;
                        }
                        final content = contentCtrl.text.trim();
                        Navigator.pop(sheetCtx, <String, dynamic>{
                          'title': title,
                          if (content.isNotEmpty) 'content': content,
                        });
                      },
                      child: const Text('Ghi nhận'),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (formError != null) ...[
                    AcademicNotice(
                      message: formError!,
                      tone: NoticeTone.problem,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    key: const Key('promote-decision-title-field'),
                    controller: titleCtrl,
                    maxLength: 300,
                    decoration: const InputDecoration(
                      labelText: 'Tiêu đề quyết định *',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: contentCtrl,
                    maxLength: 4000,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Chi tiết quyết định (tùy chọn)',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || payload == null) return;

    await _action(() async {
      final created = objectOf(
        await widget.auth.request(
          '/api/v1/chat/conversations/${widget.id}/messages/${chatId(message)}/promote-decision',
          method: 'POST',
          body: payload,
        ),
      );
      _chat.applyMessageLinkUpdate({
        ...created,
        'messageId': chatId(message),
        'linkId': created['id'],
      });
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.project,
      }, projectId: projectId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã ghi nhận Quyết định đồ án từ tin nhắn.'),
          ),
        );
      }
    }, refreshAfter: false);
  }

  Future<void> _promoteToEvidence(Json message, int projectId) async {
    final attachments = recordsOf(message['attachments'] ?? []);
    if (attachments.isEmpty) return;

    List<Json> tasks;
    try {
      final raw = await widget.auth.request(
        '/api/v1/tasks/project/$projectId?page=1&pageSize=50',
      );
      tasks = PageData.fromJson(raw).items
          .where((t) => textOf(t, 'status', '').toUpperCase() != 'CANCELLED')
          .toList();
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
      return;
    }
    if (!mounted) return;
    if (tasks.isEmpty) {
      setState(
        () => _error =
            'Đồ án chưa có Công việc nào để gắn tệp minh chứng từ tin nhắn.',
      );
      return;
    }

    String selectedAttachmentId = '${attachments.first['id']}';
    int selectedTaskId = idOf(tasks.first);

    final payload = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
          title: 'Đẩy tệp vào minh chứng Task',
          footer: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(sheetCtx),
                  child: const Text('Hủy'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  key: const Key('promote-evidence-submit-btn'),
                  onPressed: () => Navigator.pop(sheetCtx, <String, dynamic>{
                    'attachmentId': selectedAttachmentId,
                    'taskId': selectedTaskId,
                  }),
                  child: const Text('Đẩy vào công việc'),
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedAttachmentId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Tệp đính kèm'),
                items: [
                  for (final att in attachments)
                    DropdownMenuItem<String>(
                      value: '${att['id']}',
                      child: Text(
                        textOf(att, 'fileName', 'Tệp #${att['id']}'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setSheet(() => selectedAttachmentId = v);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: selectedTaskId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Gắn vào Công việc',
                ),
                items: [
                  for (final t in tasks)
                    DropdownMenuItem<int>(
                      value: idOf(t),
                      child: Text(
                        '${textOf(t, 'title', 'Công việc #${idOf(t)}')} (${statusText(t['status'])})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setSheet(() => selectedTaskId = v);
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || payload == null) return;

    await _action(() async {
      final created = objectOf(
        await widget.auth.request(
          '/api/v1/chat/conversations/${widget.id}/messages/${chatId(message)}/promote-evidence',
          method: 'POST',
          body: payload,
        ),
      );
      _chat.applyMessageLinkUpdate({
        ...created,
        'messageId': chatId(message),
        'linkId': created['id'],
      });
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.project,
      }, projectId: projectId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã đẩy tệp đính kèm vào minh chứng Công việc.'),
          ),
        );
      }
    }, refreshAfter: false);
  }

  Future<void> _messageMenu(Json message) async {
    final canSend = _chat.conversation?['canSend'] == true;
    if (!_hasMessageActions(message)) return;
    final hasAttachments = recordsOf(message['attachments'] ?? []).isNotEmpty;
    // Exact BE ChatService reaction whitelist.
    const quickEmojis = ['👍', '❤️', '😂', '😮', '😢', '🙏'];
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => KeyboardSafeSheet(
        title: 'Thao tác tin nhắn',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canSend) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final emoji in quickEmojis)
                    ActionChip(
                      tooltip: 'Thả cảm xúc $emoji',
                      label: Text(emoji, style: const TextStyle(fontSize: 18)),
                      onPressed: () => Navigator.pop(sheet, 'react:$emoji'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              const Divider(),
            ],
            if (canSend)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.reply_outlined),
                title: const Text('Trả lời'),
                onTap: () => Navigator.pop(sheet, 'reply'),
              ),
            if (message['canEdit'] == true)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Sửa tin nhắn'),
                onTap: () => Navigator.pop(sheet, 'edit'),
              ),
            if (message['canRecall'] == true)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.undo_outlined),
                title: const Text('Thu hồi'),
                onTap: () => Navigator.pop(sheet, 'recall'),
              ),
            if (canSend && _isV53ProjectChat) ...[
              const Divider(),
              ListTile(
                key: const Key('chat-promote-task-btn'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.add_task_outlined,
                  color: AppColors.primary,
                ),
                title: const Text('Tạo công việc từ tin nhắn'),
                subtitle: const Text('Chọn Mốc tiến độ & ghim Trọng tâm tuần'),
                onTap: () => Navigator.pop(sheet, 'promote_task'),
              ),
              ListTile(
                key: const Key('chat-promote-decision-btn'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.gavel_outlined,
                  color: AppColors.primary,
                ),
                title: const Text('Ghi nhận Quyết định đồ án'),
                onTap: () => Navigator.pop(sheet, 'promote_decision'),
              ),
              if (hasAttachments)
                ListTile(
                  key: const Key('chat-promote-evidence-btn'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.attach_file,
                    color: AppColors.primary,
                  ),
                  title: const Text('Đẩy tệp vào minh chứng công việc'),
                  onTap: () => Navigator.pop(sheet, 'promote_evidence'),
                ),
            ] else if (canSend && _isLegacyProjectChat) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.add_task_outlined),
                title: const Text('Chuyển thành công việc'),
                onTap: () => Navigator.pop(sheet, 'to_task'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.gavel_outlined),
                title: const Text('Lưu thành Quyết định họp'),
                onTap: () => Navigator.pop(sheet, 'to_decision'),
              ),
            ],
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'promote_task') {
      final projectId = _conversationProjectId();
      if (projectId != null) await _promoteToTask(message, projectId);
      return;
    }
    if (choice == 'promote_decision') {
      final projectId = _conversationProjectId();
      if (projectId != null) await _promoteToDecision(message, projectId);
      return;
    }
    if (choice == 'promote_evidence') {
      final projectId = _conversationProjectId();
      if (projectId != null) await _promoteToEvidence(message, projectId);
      return;
    }
    if (choice == 'to_task') {
      final projectId = _conversationProjectId();
      if (projectId == null || projectId <= 0) return;
      final bodyText = textOf(message, 'body', '').trim();
      String? taskTitle;
      if (bodyText.isNotEmpty) {
        final runes = bodyText.runes;
        taskTitle = runes.length > 120
            ? String.fromCharCodes(runes.take(120))
            : bodyText;
      } else {
        taskTitle = await showDialog<String>(
          context: context,
          builder: (_) => const _ChatToTaskTitleDialog(),
        );
        if (!mounted || taskTitle == null || taskTitle.trim().isEmpty) return;
      }
      await _action(() async {
        final created = objectOf(
          await widget.auth.request(
            '/api/v1/projects/$projectId/hub/chat/messages/${chatId(message)}/to-task',
            method: 'POST',
            body: {'title': taskTitle!.trim()},
          ),
        );
        WorkspaceSyncBus.instance.emit(const {
          SyncTopic.tasks,
          SyncTopic.dashboard,
          SyncTopic.project,
        }, projectId: projectId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                created['alreadyExisted'] == true
                    ? 'Tin nhắn này đã được chuyển thành công việc trước đó.'
                    : 'Đã tạo công việc từ tin nhắn: ${textOf(created, 'title')}',
              ),
            ),
          );
        }
      });
      return;
    }
    if (choice == 'to_decision') {
      final projectId = _conversationProjectId();
      if (projectId == null || projectId <= 0) return;
      final bodyText = textOf(message, 'body', '').trim();
      String? content = bodyText.isNotEmpty ? bodyText : null;
      if (content == null) {
        content = await showDialog<String>(
          context: context,
          builder: (_) => const _ChatToTaskTitleDialog(
            dialogTitle: 'Nội dung quyết định',
            fieldLabel: 'Nội dung quyết định',
            emptyError: 'Nhập nội dung quyết định.',
            confirmLabel: 'Lưu quyết định',
          ),
        );
        if (!mounted || content == null || content.trim().isEmpty) return;
      }
      await _action(() async {
        final created = objectOf(
          await widget.auth.request(
            '/api/v1/projects/$projectId/hub/chat/messages/${chatId(message)}/to-decision',
            method: 'POST',
            body: {'content': content!.trim()},
          ),
        );
        WorkspaceSyncBus.instance.emit(const {
          SyncTopic.meetings,
          SyncTopic.project,
        }, projectId: projectId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                created['alreadyExisted'] == true
                    ? 'Tin nhắn này đã được lưu thành Quyết định họp trước đó.'
                    : 'Đã lưu tin nhắn thành Quyết định họp.',
              ),
            ),
          );
        }
      });
      return;
    }
    if (choice == 'reply') {
      setState(() => _reply = message);
      return;
    }
    if (choice == 'edit') {
      final body = await showDialog<String>(
        context: context,
        builder: (_) => ChatEditDialog(initial: textOf(message, 'body', '')),
      );
      if (!mounted || body == null) return;
      await _action(() async {
        await widget.auth.request(
          '/api/v1/chat/conversations/${widget.id}/messages/${chatId(message)}',
          method: 'PATCH',
          body: {'body': body, 'concurrencyToken': message['concurrencyToken']},
        );
      });
    } else if (choice == 'recall') {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Thu hồi tin nhắn?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Thu hồi'),
            ),
          ],
        ),
      );
      if (confirm == true && mounted) {
        await _action(() async {
          await widget.auth.request(
            '/api/v1/chat/conversations/${widget.id}/messages/${chatId(message)}/recall',
            method: 'POST',
            body: {'concurrencyToken': message['concurrencyToken']},
          );
        });
      }
    } else if (choice.startsWith('react:')) {
      final emoji = choice.substring('react:'.length);
      final reacted = recordsOf(message['reactions'] ?? [])
          .any((r) => r['emoji'] == emoji && r['reactedByMe'] == true);
      await _action(() async {
        await widget.auth.request(
          '/api/v1/chat/conversations/${widget.id}/messages/${chatId(message)}/reactions${reacted ? '?emoji=${Uri.encodeComponent(emoji)}' : ''}',
          method: reacted ? 'DELETE' : 'PUT',
          body: reacted ? null : {'emoji': emoji},
        );
      });
    }
  }

  Widget _buildLinkPill(Json link, int? projectId) {
    final type = textOf(link, 'linkType', '').toUpperCase();
    final targetId = (link['targetId'] as num?)?.toInt() ?? 0;
    final secondaryTaskId = (link['secondaryTaskId'] as num?)?.toInt();
    final targetCode = textOf(link, 'targetCode', '');
    final targetLabel = textOf(link, 'targetLabel', '');
    final liveStatus = textOf(link, 'liveStatus', '');
    final isEvidence = type == 'TASK_EVIDENCE' || type == 'EVIDENCE';
    final navTaskId = type == 'TASK'
        ? targetId
        : (isEvidence
              ? (secondaryTaskId != null && secondaryTaskId > 0
                    ? secondaryTaskId
                    : (targetId > 0 ? targetId : null))
              : null);
    final canOpenTask =
        projectId != null &&
        projectId > 0 &&
        navTaskId != null &&
        navTaskId > 0;

    final icon = switch (type) {
      'TASK' => Icons.task_alt_outlined,
      'DECISION' => Icons.gavel_outlined,
      'TASK_EVIDENCE' || 'EVIDENCE' => Icons.attach_file,
      _ => Icons.link_outlined,
    };
    final prefix = switch (type) {
      'TASK' => targetCode.isNotEmpty ? targetCode : 'Công việc',
      'DECISION' => 'Quyết định',
      'TASK_EVIDENCE' || 'EVIDENCE' => 'Minh chứng',
      _ => statusText(type),
    };
    final labelParts = <String>[
      prefix,
      if (targetLabel.isNotEmpty) targetLabel,
      if (liveStatus.isNotEmpty) statusText(liveStatus),
    ];

    final tone = liveStatus.isNotEmpty
        ? StatusBadge.toneForStatus(liveStatus)
        : StatusTone.info;
    final bgColor = switch (tone) {
      StatusTone.success => AppColors.successBg,
      StatusTone.warning => AppColors.warningBg,
      StatusTone.danger => AppColors.dangerSoft,
      StatusTone.info || StatusTone.primary => AppColors.infoBg,
      StatusTone.neutral => AppColors.surfaceMuted,
    };
    final fgColor = switch (tone) {
      StatusTone.success => AppColors.success,
      StatusTone.warning => AppColors.warning,
      StatusTone.danger => AppColors.danger,
      StatusTone.info || StatusTone.primary => AppColors.primary,
      StatusTone.neutral => AppColors.textMuted,
    };

    return Material(
      color: bgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: fgColor.withAlpha(80)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('chat-link-${link['id']}'),
        onTap: canOpenTask
            ? () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => TaskDetailScreen(
                    auth: widget.auth,
                    id: navTaskId,
                    onChanged: () => _chat.refresh(quiet: true),
                  ),
                ),
              )
            : (type == 'DECISION' && projectId != null && projectId > 0)
            ? () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ProjectDecisionsScreen(
                    auth: widget.auth,
                    projectId: projectId,
                    realtime: widget.realtime,
                  ),
                ),
              )
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fgColor),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  labelParts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fgColor,
                  ),
                ),
              ),
              if (canOpenTask ||
                  (type == 'DECISION' &&
                      projectId != null &&
                      projectId > 0)) ...[
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 14, color: fgColor),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleReaction(Json message, String emoji) async {
    final reacted = recordsOf(message['reactions'] ?? [])
        .any((r) => r['emoji'] == emoji && r['reactedByMe'] == true);
    await _action(() async {
      await widget.auth.request(
        '/api/v1/chat/conversations/${widget.id}/messages/${chatId(message)}/reactions${reacted ? '?emoji=${Uri.encodeComponent(emoji)}' : ''}',
        method: reacted ? 'DELETE' : 'PUT',
        body: reacted ? null : {'emoji': emoji},
      );
    });
  }

  Future<void> _openMuteOptionsSheet() async {
    final nowUtc = widget.auth.api.serverNowUtc();
    final until = parseUtcTimestamp(
      textOf(_chat.conversation ?? {}, 'mutedUntil', ''),
    );
    final isMuted = until != null && until.isAfter(nowUtc);
    final chosen = await showModalBottomSheet<Duration?>(
      context: context,
      useSafeArea: true,
      builder: (sheetCtx) => KeyboardSafeSheet(
        title: 'Tắt thông báo cuộc trò chuyện',
        subtitle: isMuted
            ? 'Đang tắt thông báo đến ${displayDate(until.toIso8601String())}'
            : 'Chọn thời gian tạm tắt thông báo cho cuộc trò chuyện này.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isMuted)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.notifications_active_outlined,
                  color: AppColors.confirm,
                ),
                title: const Text('Bật lại thông báo ngay'),
                onTap: () => Navigator.pop(sheetCtx, Duration.zero),
              ),
            for (final entry in const <String, Duration>{
              'Tắt trong 1 giờ': Duration(hours: 1),
              'Tắt trong 8 giờ': Duration(hours: 8),
              'Tắt trong 24 giờ': Duration(hours: 24),
              'Tắt trong 1 tuần': Duration(days: 7),
            }.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.notifications_off_outlined),
                title: Text(entry.key),
                onTap: () => Navigator.pop(sheetCtx, entry.value),
              ),
          ],
        ),
      ),
    );
    if (!mounted || chosen == null) return;
    await _action(() async {
      await widget.auth.request(
        '/api/v1/chat/conversations/${widget.id}/mute',
        method: 'PUT',
        body: {
          'mutedUntil': chosen == Duration.zero
              ? null
              : nowUtc.add(chosen).toIso8601String(),
        },
      );
    });
  }

  Future<void> _openChatAiAssistSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _ChatAiAssistSheet(
        auth: widget.auth,
        conversationId: widget.id,
        projectId: _conversationProjectId(),
        initialDraft: _text.text.trim(),
        onUseText: (val) {
          _text.text = val;
          _text.selection = TextSelection.collapsed(offset: val.length);
        },
        onJumpToMessage: (mid) {
          Navigator.pop(context);
          _jumpToMessageId(mid);
        },
      ),
    );
  }

  Widget _messageBubble(Json message) {
    final own = message['senderId'] == '${widget.auth.user?.id}';
    final msgId = chatId(message);
    final isHighlighted = _highlightedMessageId == msgId;
    final recalled = message['recalledAt'] != null;
    final reactions = recordsOf(message['reactions'] ?? []);
    final links = recordsOf(message['links'] ?? []);
    final projectId = _conversationProjectId();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(
        alignment: own ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width.clamp(0, 680) - 32,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Column(
                  crossAxisAlignment: own
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    if (!own)
                      Padding(
                        padding: const EdgeInsets.only(left: 12, bottom: 4),
                        child: Text(
                          textOf(message, 'senderName'),
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                    Material(
                      color: isHighlighted
                          ? AppColors.warningBg
                          : own
                          ? AppColors.primarySoft
                          : AppColors.surface,
                      elevation: own ? 0 : 1,
                      shadowColor: AppColors.cardShadow,
                      surfaceTintColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(18),
                          topRight: const Radius.circular(18),
                          bottomLeft: Radius.circular(own ? 18 : 6),
                          bottomRight: Radius.circular(own ? 6 : 18),
                        ),
                        side: BorderSide(
                          color: isHighlighted
                              ? AppColors.warning
                              : own
                              ? AppColors.infoBorder
                              : AppColors.border,
                          width: isHighlighted ? 1.6 : 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onLongPress:
                            recalled ||
                                _busy ||
                                _sending ||
                                !_hasMessageActions(message)
                            ? null
                            : () => _messageMenu(message),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (message['reply'] is Json) ...[
                                InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () {
                                    final rid = chatId(
                                      message['reply'] as Json,
                                    );
                                    if (rid.isNotEmpty) _jumpToMessageId(rid);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(
                                      10,
                                      6,
                                      10,
                                      6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: own
                                          ? AppColors.surface.withAlpha(155)
                                          : AppColors.surfaceMuted,
                                      borderRadius: BorderRadius.circular(10),
                                      border: const Border(
                                        left: BorderSide(
                                          color: AppColors.primary,
                                          width: 3,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      '↳ ${textOf(message['reply'] as Json, 'body', 'Tin nhắn không còn khả dụng')}',
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (recalled ||
                                  textOf(message, 'body', '').isNotEmpty)
                                SelectableBody(
                                  recalled
                                      ? 'Tin nhắn đã được thu hồi.'
                                      : textOf(message, 'body', ''),
                                  style: Theme.of(context).textTheme.bodyLarge
                                      ?.copyWith(
                                        fontStyle: recalled
                                            ? FontStyle.italic
                                            : FontStyle.normal,
                                        color: recalled
                                            ? AppColors.textMuted
                                            : AppColors.text,
                                      ),
                                ),
                              if (!recalled)
                                for (final attachment in recordsOf(
                                  message['attachments'] ?? [],
                                ))
                                  Builder(
                                    builder: (context) {
                                      final fname = textOf(
                                        attachment,
                                        'fileName',
                                        'Tệp đính kèm',
                                      );
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: AcademicFileRow(
                                          fileName: fname,
                                          contentType:
                                              attachment['contentType']
                                                  as String?,
                                          sizeBytes:
                                              (attachment['sizeBytes'] ??
                                                      attachment['fileSizeBytes'])
                                                  as num?,
                                          scanStatus:
                                              attachment['scanStatus']
                                                  as String?,
                                          onTap: () => _openAttachment(
                                            message,
                                            attachment,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                              if (!recalled && links.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final link in links)
                                      _buildLinkPill(link, projectId),
                                  ],
                                ),
                              ],
                              if (!recalled && reactions.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    for (final r in reactions)
                                      Builder(
                                        builder: (_) {
                                          final emoji = textOf(r, 'emoji', '');
                                          final mine = r['reactedByMe'] == true;
                                          return InkWell(
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                            onTap:
                                                _busy ||
                                                    _sending ||
                                                    emoji.isEmpty ||
                                                    _chat.conversation?['canSend'] !=
                                                        true
                                                ? null
                                                : () => _toggleReaction(
                                                    message,
                                                    emoji,
                                                  ),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 9,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: mine
                                                    ? AppColors.infoBg
                                                    : (own
                                                          ? AppColors.surface
                                                                .withAlpha(200)
                                                          : AppColors
                                                                .surfaceMuted),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                                border: Border.all(
                                                  color: mine
                                                      ? AppColors.primary
                                                      : AppColors.border,
                                                ),
                                              ),
                                              child: Text(
                                                '$emoji ${r['count']}',
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: mine
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Text(
                        '${displayDate(message['createdAt'])}${message['editedAt'] != null ? ' · Đã sửa' : ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              if (!recalled && _hasMessageActions(message))
                IconButton(
                  tooltip: 'Thao tác tin nhắn',
                  color: AppColors.textMuted,
                  onPressed: _busy || _sending
                      ? null
                      : () => _messageMenu(message),
                  icon: const Icon(Icons.more_horiz, size: 18),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ComposerExitGuard(
    controller: _text,
    sending: _sending || _busy,
    hasContext: _reply != null || _attachments.isNotEmpty,
    child: Scaffold(
      appBar: AppBar(
        title: ListenableBuilder(
          listenable: _chat,
          builder: (context, _) => Row(
            children: [
              FroggyChatMascot(
                variant: FroggyMascotVariant.badge,
                online: _onlineCount > 1,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  textOf(_chat.conversation ?? {}, 'title', 'Trò chuyện'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            key: const Key('chat-popout-bubble-btn'),
            tooltip: 'Ghim thành bong bóng chat nổi',
            icon: const Icon(Icons.picture_in_picture_alt_outlined),
            onPressed: () async {
              final coord = DeviceNotificationCoordinator.activeInstance;
              final title = textOf(
                _chat.conversation ?? {},
                'title',
                'Trò chuyện',
              );
              final latest = _chat.messages.isNotEmpty
                  ? _chat.messages.last
                  : null;
              final sender = latest != null
                  ? textOf(latest, 'senderName', title)
                  : title;
              final body = latest != null
                  ? textOf(latest, 'body', 'Mở bong bóng chat nhanh')
                  : 'Mở bong bóng chat nhanh';
              if (coord == null) return;
              final opened = await coord.popOutChatBubble(
                conversationId: widget.id,
                conversationTitle: title,
                senderName: sender,
                body: body,
                autoExpand: false,
              );
              if (!context.mounted) return;
              if (opened) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Đã ghim bong bóng "$title" ra ngoài màn hình.',
                    ),
                  ),
                );
              } else if (coord.isSupported && !coord.status.overlayGranted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text(
                      'Hãy cấp quyền "Hiển thị trên ứng dụng khác" để nổi bong bóng ngoài máy.',
                    ),
                    action: SnackBarAction(
                      label: 'Cấp quyền',
                      onPressed: () =>
                          unawaited(coord.openOverlayPermissionSettings()),
                    ),
                  ),
                );
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Bong bóng chat nổi hỗ trợ trên thiết bị Android.',
                    ),
                  ),
                );
              }
            },
          ),
          PopupMenuButton<String>(
            tooltip: 'Tùy chọn cuộc trò chuyện',
            onSelected: (value) async {
              if (value == 'members') {
                await Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ChatMembersScreen(auth: widget.auth, id: widget.id),
                  ),
                );
              } else {
                await _openMuteOptionsSheet();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'members',
                child: Text('Thành viên & trạng thái đọc'),
              ),
              PopupMenuItem(value: 'mute', child: Text('Tắt / bật thông báo…')),
            ],
          ),
          IconButton(
            key: const Key('chat-ai-assist-btn'),
            tooltip: 'Tóm tắt bằng Octo-AI',
            icon: const OctoAiMascot(variant: OctoMascotVariant.badge),
            onPressed: _openChatAiAssistSheet,
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _chat,
          builder: (context, _) => LayoutBuilder(
            builder: (context, viewport) => Column(
              children: [
                if ((_chat.loading && _chat.messages.isEmpty) || _busy)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Đang xử lý cuộc trò chuyện',
                  ),
                if (_typingUsers.isNotEmpty || _onlineCount > 1)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    color: AppColors.chatSubtle,
                    child: Row(
                      children: [
                        const FroggyChatMascot(
                          variant: FroggyMascotVariant.badge,
                          online: true,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _typingUsers.length > 1
                                ? '${_typingUsers.length} người đang nhập tin nhắn…'
                                : _typingUsers.isNotEmpty
                                ? 'Ai đó đang nhập tin nhắn…'
                                : '$_onlineCount thành viên đang xem cuộc trò chuyện',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.chatPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_error != null || _chat.error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: Notice(
                      _error ?? _chat.error!,
                      retry: () {
                        setState(() => _error = null);
                        _chat.refresh();
                      },
                    ),
                  ),
                Expanded(
                  child: Stack(
                    children: [
                      RefreshIndicator(
                        onRefresh: () => _chat.refresh(),
                        child: ListView.builder(
                          controller: _scroll,
                          reverse: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          itemCount: _chat.messages.length + 1,
                          itemBuilder: (context, index) {
                            if (index == _chat.messages.length) {
                              return Center(
                                child: _chat.hasMore
                                    ? TextButton(
                                        onPressed: _chat.loading
                                            ? null
                                            : () => _chat.refresh(older: true),
                                        child: const Text('Tin nhắn cũ hơn'),
                                      )
                                    : Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 20,
                                        ),
                                        child:
                                            _chat.loading &&
                                                _chat.messages.isEmpty
                                            ? const AipmsFoxLoader(
                                                variant:
                                                    FoxLoaderVariant.inline,
                                                title:
                                                    'Đang tải cuộc trò chuyện…',
                                                subtitle: 'Đồng bộ tin nhắn mới nhất của nhóm…',
                                              )
                                            : _chat.messages.isEmpty
                                            ? const Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  FroggyChatMascot(
                                                    variant: FroggyMascotVariant
                                                        .welcome,
                                                    interactive: true,
                                                    online: true,
                                                  ),
                                                  SizedBox(height: 10),
                                                  Text(
                                                    'Chưa có tin nhắn. Gửi lời chào đầu tiên cùng F-Froggy!',
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                      color: AppColors.textSoft,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : const Text(
                                                'Bắt đầu cuộc trò chuyện',
                                                style: TextStyle(
                                                  color: AppColors.textMuted,
                                                  fontSize: 12.5,
                                                ),
                                              ),
                                      ),
                              );
                            }
                            final msgIdx = _chat.messages.length - 1 - index;
                            final message = _chat.messages[msgIdx];
                            final currentDay = _dayKey(message['createdAt']);
                            final prevDay = msgIdx > 0
                                ? _dayKey(
                                    _chat.messages[msgIdx - 1]['createdAt'],
                                  )
                                : null;
                            final showDayHeader =
                                currentDay != null && currentDay != prevDay;
                            if (!showDayHeader) return _messageBubble(message);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceMuted,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                        border: Border.all(
                                          color: AppColors.border,
                                        ),
                                      ),
                                      child: Text(
                                        currentDay,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                _messageBubble(message),
                              ],
                            );
                          },
                        ),
                      ),
                      if (_unseenBelowCount > 0)
                        Positioned(
                          right: 16,
                          bottom: 12,
                          child: FilledButton.icon(
                            key: const Key('chat-unseen-pill-btn'),
                            onPressed: () {
                              setState(() => _unseenBelowCount = 0);
                              if (_scroll.hasClients) {
                                _scroll.animateTo(
                                  0,
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOut,
                                );
                              }
                            },
                            icon: const Icon(Icons.arrow_downward, size: 16),
                            label: Text('$_unseenBelowCount tin mới'),
                          ),
                        ),
                    ],
                  ),
                ),
                DecoratedBox(
                  decoration: const BoxDecoration(
                    color: AppColors.surface,
                    border: Border(top: BorderSide(color: AppColors.border)),
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: math.min(
                        viewport.maxHeight,
                        math.max(76.0, viewport.maxHeight * .36),
                      ),
                    ),
                    child: SingleChildScrollView(
                      reverse: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_reply != null)
                            Material(
                              color: AppColors.warmTint,
                              shape: const Border(
                                left: BorderSide(
                                  color: AppColors.primary,
                                  width: 3,
                                ),
                                bottom: BorderSide(color: AppColors.border),
                              ),
                              child: ListTile(
                                title: Text(
                                  'Trả lời ${textOf(_reply!, 'senderName')}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                                subtitle: Text(
                                  textOf(_reply!, 'body', 'Tệp đính kèm'),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: IconButton(
                                  tooltip: 'Bỏ trả lời',
                                  onPressed: _sending
                                      ? null
                                      : () => setState(() => _reply = null),
                                  icon: const Icon(Icons.close),
                                ),
                              ),
                            ),
                          if (_attachments.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                              child: HorizontalChoices(
                                children: [
                                  for (final attachment in _attachments)
                                    InputChip(
                                      label: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 220,
                                        ),
                                        child: Text(
                                          textOf(attachment, 'fileName'),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      deleteButtonTooltipMessage:
                                          'Gỡ tệp ${textOf(attachment, 'fileName')}',
                                      onDeleted: _sending
                                          ? null
                                          : () => setState(
                                              () => _attachments.remove(
                                                attachment,
                                              ),
                                            ),
                                    ),
                                ],
                              ),
                            ),
                          if (_chat.conversation != null &&
                              _chat.conversation?['canSend'] != true)
                            const Padding(
                              padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                              child: Text(
                                'Bạn chỉ có thể đọc trong cuộc trò chuyện này.',
                                style: TextStyle(color: AppColors.textMuted),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                IconButton(
                                  tooltip: 'Đính kèm tệp',
                                  onPressed:
                                      _busy ||
                                          _sending ||
                                          _chat.conversation?['canSend'] != true
                                      ? null
                                      : _upload,
                                  icon: const Icon(Icons.attach_file),
                                ),
                                Expanded(
                                  child: TextField(
                                    controller: _text,
                                    enabled:
                                        !_sending &&
                                        _chat.conversation?['canSend'] == true,
                                    minLines: 1,
                                    maxLines: 4,
                                    maxLength: 4000,
                                    decoration: InputDecoration(
                                      hintText:
                                          _chat.conversation?['canSend'] == true
                                          ? 'Tin nhắn'
                                          : 'Cuộc trò chuyện chỉ đọc',
                                      counterText: _composerCharLen >= 3200
                                          ? '$_composerCharLen/4000'
                                          : '',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton.filled(
                                  tooltip: 'Gửi tin nhắn',
                                  onPressed:
                                      _sending ||
                                          _busy ||
                                          _chat.conversation?['canSend'] != true
                                      ? null
                                      : _send,
                                  icon: _sending
                                      ? const SizedBox.square(
                                          dimension: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.arrow_upward),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _ChatAiAssistSheet extends StatefulWidget {
  const _ChatAiAssistSheet({
    required this.auth,
    required this.conversationId,
    required this.projectId,
    required this.initialDraft,
    required this.onUseText,
    required this.onJumpToMessage,
  });

  final AuthController auth;
  final String conversationId;
  final int? projectId;
  final String initialDraft;
  final ValueChanged<String> onUseText;
  final ValueChanged<String> onJumpToMessage;

  @override
  State<_ChatAiAssistSheet> createState() => _ChatAiAssistSheetState();
}

class _ChatAiAssistSheetState extends State<_ChatAiAssistSheet> {
  int _tab = 0; // 0=SUMMARY, 1=ASK_THREAD, 2=SUGGEST/POLISH
  int _messageCount = 40;
  String _tone = 'Chuyên nghiệp';
  final _askCtrl = TextEditingController();
  late final _draftCtrl = TextEditingController(text: widget.initialDraft);
  bool _busy = false;
  String? _error;
  Json? _summaryData;
  Json? _askData;
  Json? _suggestData;

  @override
  void initState() {
    super.initState();
    _runSummary();
  }

  @override
  void dispose() {
    _askCtrl.dispose();
    _draftCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSummary() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = objectOf(
        await widget.auth.request(
          '/api/v1/chat/conversations/${widget.conversationId}/ai/summary',
          method: 'POST',
          body: {'messageCount': _messageCount},
          requestTimeout: const Duration(seconds: 90),
        ),
      );
      if (mounted) setState(() => _summaryData = res);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runAssist({
    required String mode,
    String? query,
    String? draftText,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = objectOf(
        await widget.auth.request(
          '/api/v1/chat/conversations/${widget.conversationId}/ai/assist',
          method: 'POST',
          body: {
            'mode': mode,
            if (query != null && query.isNotEmpty) 'query': query,
            if (draftText != null && draftText.isNotEmpty)
              'draftText': draftText,
            if (mode == 'POLISH_DRAFT') 'tone': _tone,
            'messageCount': _messageCount,
          },
          requestTimeout: const Duration(seconds: 90),
        ),
      );
      if (!mounted) return;
      setState(() {
        if (mode == 'ASK_THREAD') {
          _askData = res;
        } else {
          _suggestData = res;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summaryData;
    final smartReplies = summary != null && summary['smartReplies'] is List
        ? (summary['smartReplies'] as List).whereType<String>().toList()
        : const <String>[];
    final decisions = summary != null && summary['decisions'] is List
        ? (summary['decisions'] as List).whereType<String>().toList()
        : const <String>[];
    final blockers = summary != null && summary['blockers'] is List
        ? (summary['blockers'] as List).whereType<String>().toList()
        : const <String>[];
    final openQuestions = summary != null && summary['openQuestions'] is List
        ? (summary['openQuestions'] as List).whereType<String>().toList()
        : const <String>[];
    final actions = summary != null && summary['actionItems'] is List
        ? (summary['actionItems'] as List)
        : const [];
    final suggestedMeeting =
        summary != null && summary['suggestedMeeting'] is Map
        ? objectOf(summary['suggestedMeeting'])
        : null;

    return KeyboardSafeSheet(
      key: const Key('chat-ai-assist-sheet'),
      title: 'Trợ lý Trò chuyện Octo-AI',
      subtitle: 'Tóm tắt mạch trao đổi, hỏi đáp trích dẫn & gợi ý câu trả lời',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HorizontalChoices(
            children: [
              ChoiceChip(
                key: const Key('chat-ai-tab-summary'),
                label: const Text('Tóm tắt'),
                selected: _tab == 0,
                onSelected: (_) => setState(() => _tab = 0),
              ),
              ChoiceChip(
                key: const Key('chat-ai-tab-ask'),
                label: const Text('Hỏi hội thoại'),
                selected: _tab == 1,
                onSelected: (_) => setState(() => _tab = 1),
              ),
              ChoiceChip(
                key: const Key('chat-ai-tab-reply'),
                label: const Text('Gợi ý & Chuốt câu'),
                selected: _tab == 2,
                onSelected: (_) => setState(() => _tab = 2),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: LinearProgressIndicator(),
            ),
          if (_error != null) ...[Notice(_error!), const SizedBox(height: 10)],
          if (_tab == 0) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Số tin gần nhất:',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
                for (final cnt in const [20, 40, 80])
                  ChoiceChip(
                    label: Text('$cnt tin'),
                    selected: _messageCount == cnt,
                    onSelected: _busy
                        ? null
                        : (_) {
                            setState(() => _messageCount = cnt);
                            _runSummary();
                          },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (summary != null) ...[
              if (textOf(summary, 'summary', '').isNotEmpty)
                Surface(
                  accentColor: AppColors.primary,
                  child: ContentSection(
                    'Tóm tắt trao đổi',
                    textOf(summary, 'summary'),
                  ),
                ),
              if (decisions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Surface(
                  child: ContentSection(
                    'Quyết định đã nêu',
                    decisions.map((e) => '• $e').join('\n'),
                  ),
                ),
              ],
              if (blockers.isNotEmpty) ...[
                const SizedBox(height: 10),
                Surface(
                  accentColor: AppColors.danger,
                  child: ContentSection(
                    'Vướng mắc',
                    blockers.map((e) => '• $e').join('\n'),
                  ),
                ),
              ],
              if (openQuestions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Surface(
                  child: ContentSection(
                    'Câu hỏi còn mở',
                    openQuestions.map((e) => '• $e').join('\n'),
                  ),
                ),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Surface(
                  child: ContentSection(
                    'Đầu việc gợi ý',
                    actions.map((e) => '• $e').join('\n'),
                  ),
                ),
              ],
              if (suggestedMeeting != null && widget.projectId != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => MeetingEditorScreen(
                          auth: widget.auth,
                          projectId: widget.projectId!,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.event_available_outlined, size: 18),
                  label: Text(
                    'Tạo lịch họp: ${textOf(suggestedMeeting, 'title', 'Họp nhóm')}',
                  ),
                ),
              ],
              if (smartReplies.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Chạm để điền phản hồi nhanh:',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final reply in smartReplies)
                      ActionChip(
                        label: Text(reply),
                        onPressed: () {
                          widget.onUseText(reply);
                          Navigator.pop(context);
                        },
                      ),
                  ],
                ),
              ],
            ],
          ] else if (_tab == 1) ...[
            TextField(
              key: const Key('chat-ai-ask-field'),
              controller: _askCtrl,
              maxLength: 500,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Đặt câu hỏi về cuộc trò chuyện',
                hintText: 'Ví dụ: Nhóm đã chốt deadline phần nào?',
              ),
              onSubmitted: (_) {
                final q = _askCtrl.text.trim();
                if (q.isNotEmpty) _runAssist(mode: 'ASK_THREAD', query: q);
              },
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('chat-ai-ask-submit'),
              onPressed: _busy
                  ? null
                  : () {
                      final q = _askCtrl.text.trim();
                      if (q.isNotEmpty) {
                        _runAssist(mode: 'ASK_THREAD', query: q);
                      }
                    },
              icon: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('Hỏi Octo-AI'),
            ),
            if (_askData != null) ...[
              const SizedBox(height: 12),
              Surface(
                accentColor: AppColors.info,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableBody(textOf(_askData!, 'answer')),
                    if (_askData!['references'] is List &&
                        (_askData!['references'] as List).isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Trích dẫn tin nhắn (chạm để nhảy tới):',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final ref in recordsOf(_askData!['references']))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              final mid = textOf(ref, 'messageId', '');
                              if (mid.isNotEmpty) widget.onJumpToMessage(mid);
                            },
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceMuted,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                '${textOf(ref, 'senderName')}: “${textOf(ref, 'excerpt')}” →',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ] else ...[
            FilledButton.icon(
              key: const Key('chat-ai-suggest-replies-btn'),
              onPressed: _busy
                  ? null
                  : () => _runAssist(mode: 'SUGGEST_REPLIES'),
              icon: const Icon(Icons.quickreply_outlined, size: 18),
              label: const Text('Gợi ý 3 câu trả lời phù hợp'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('chat-ai-polish-draft-field'),
              controller: _draftCtrl,
              maxLength: 2000,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Bản nháp muốn AI chuốt lại',
                hintText: 'Nhập nội dung cần chỉnh văn phong...',
              ),
            ),
            const SizedBox(height: 8),
            HorizontalChoices(
              children: [
                for (final t in const [
                  'Chuyên nghiệp',
                  'Thân thiện',
                  'Ngắn gọn',
                ])
                  ChoiceChip(
                    label: Text(t),
                    selected: _tone == t,
                    onSelected: (_) => setState(() => _tone = t),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('chat-ai-polish-submit-btn'),
              onPressed: _busy
                  ? null
                  : () {
                      final d = _draftCtrl.text.trim();
                      if (d.isNotEmpty) {
                        _runAssist(mode: 'POLISH_DRAFT', draftText: d);
                      }
                    },
              icon: const Icon(Icons.auto_fix_high_outlined, size: 18),
              label: const Text('Chuốt văn phong bản nháp'),
            ),
            if (_suggestData != null) ...[
              const SizedBox(height: 12),
              if (textOf(_suggestData!, 'answer', '').isNotEmpty)
                Surface(
                  accentColor: AppColors.primary,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SelectableBody(textOf(_suggestData!, 'answer')),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: () {
                            widget.onUseText(textOf(_suggestData!, 'answer'));
                            Navigator.pop(context);
                          },
                          icon: const Icon(Icons.check, size: 16),
                          label: const Text('Chèn vào ô nhập'),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_suggestData!['suggestions'] is List &&
                  (_suggestData!['suggestions'] as List).isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final s
                    in (_suggestData!['suggestions'] as List)
                        .whereType<String>())
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: OutlinedButton(
                      onPressed: () {
                        widget.onUseText(s);
                        Navigator.pop(context);
                      },
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(s),
                      ),
                    ),
                  ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

class ChatEditDialog extends StatefulWidget {
  const ChatEditDialog({super.key, required this.initial});
  final String initial;
  @override
  State<ChatEditDialog> createState() => _ChatEditDialogState();
}

class _ChatEditDialogState extends State<ChatEditDialog> {
  late final _text = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _text.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'Nhập nội dung tin nhắn.');
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Sửa tin nhắn'),
    content: TextField(
      controller: _text,
      maxLength: 4000,
      minLines: 2,
      maxLines: 6,
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      decoration: InputDecoration(
        labelText: 'Nội dung tin nhắn',
        errorText: _error,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Lưu')),
    ],
  );
}

class _ChatToTaskTitleDialog extends StatefulWidget {
  const _ChatToTaskTitleDialog({
    this.dialogTitle = 'Tên công việc mới',
    this.fieldLabel = 'Tiêu đề công việc',
    this.emptyError = 'Nhập tiêu đề công việc.',
    this.confirmLabel = 'Tạo',
  });

  final String dialogTitle;
  final String fieldLabel;
  final String emptyError;
  final String confirmLabel;

  @override
  State<_ChatToTaskTitleDialog> createState() => _ChatToTaskTitleDialogState();
}

class _ChatToTaskTitleDialogState extends State<_ChatToTaskTitleDialog> {
  final _title = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.dialogTitle),
    content: TextField(
      controller: _title,
      maxLength: 500,
      decoration: InputDecoration(
        labelText: widget.fieldLabel,
        errorText: _error,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: () {
          final text = _title.text.trim();
          if (text.isEmpty) {
            setState(() => _error = widget.emptyError);
            return;
          }
          Navigator.pop(context, text);
        },
        child: Text(widget.confirmLabel),
      ),
    ],
  );
}
