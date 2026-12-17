import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/push/device_notification_coordinator.dart';
import '../../core/realtime_hub_manager.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'chat_controller.dart';
import 'chat_screen.dart';

/// Draggable Messenger-style in-app floating Chat Bubble docked along the workspace edge.
/// Shows live unread count + animated incoming message preview pill; tapping opens quick chat list
/// and lets users pop any conversation out into an outside-app Android Chat Head bubble.
class InAppChatBubbleOverlay extends StatefulWidget {
  const InAppChatBubbleOverlay({
    super.key,
    required this.auth,
    this.realtime,
    this.coordinator,
  });

  final AuthController auth;
  final RealtimeHubManager? realtime;
  final DeviceNotificationCoordinator? coordinator;

  @override
  State<InAppChatBubbleOverlay> createState() => _InAppChatBubbleOverlayState();
}

class _InAppChatBubbleOverlayState extends State<InAppChatBubbleOverlay> {
  static const double _bubbleSize = 56;
  static const double _margin = 14;

  bool _dockRight = true;
  double _topFraction = 0.85;
  Offset? _dragOffset;

  DeviceNotificationCoordinator? get _coord =>
      widget.coordinator ?? DeviceNotificationCoordinator.activeInstance;

  @override
  Widget build(BuildContext context) {
    final listenables = <Listenable>[?widget.realtime, ?_coord];

    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final coord = _coord;
        final enabled =
            (coord == null ||
            (coord.status.chatBubbleEnabled && coord.inAppBubbleVisible));
        if (!enabled) return const SizedBox.shrink();

        final unread = widget.realtime?.unreadChatCount ?? 0;
        final preview = coord?.activePreview;

        return LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final maxH = constraints.maxHeight;
            if (maxW < 120 || maxH < 120) return const SizedBox.shrink();

            final minY = _margin;
            final maxY = (maxH - _bubbleSize - _margin).clamp(minY, maxH);
            final snappedX = _dockRight
                ? (maxW - _bubbleSize - _margin)
                : _margin;
            final snappedY = (_topFraction * maxH).clamp(minY, maxY);

            final left = (_dragOffset?.dx ?? snappedX).clamp(
              _margin,
              maxW - _bubbleSize - _margin,
            );
            final top = (_dragOffset?.dy ?? snappedY).clamp(minY, maxY);

            final reduceMotion = MediaQuery.disableAnimationsOf(context);
            final previewWidth = (maxW - _bubbleSize - (_margin * 3)).clamp(
              140.0,
              240.0,
            );
            final previewLeft = _dockRight
                ? (left - previewWidth - 8).clamp(_margin, maxW - previewWidth)
                : (left + _bubbleSize + 8).clamp(_margin, maxW - previewWidth);

            return Stack(
              children: [
                if (preview != null && _dragOffset == null)
                  Positioned(
                    left: previewLeft,
                    top: (top - 2).clamp(minY, maxH - 76),
                    width: previewWidth,
                    child: Material(
                      key: const Key('in-app-chat-bubble-preview'),
                      color: AppColors.surface,
                      elevation: 6,
                      shadowColor: AppColors.cardShadow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.infoBorder),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          coord?.clearPreview();
                          _openConversation(preview.conversationId);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      preview.senderName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      preview.body,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        height: 1.3,
                                        color: AppColors.text,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Đóng xem trước',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 32,
                                  minHeight: 32,
                                ),
                                icon: const Icon(
                                  Icons.close,
                                  size: 16,
                                  color: AppColors.textMuted,
                                ),
                                onPressed: () => coord?.clearPreview(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                AnimatedPositioned(
                  duration: _dragOffset != null || reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutBack,
                  left: left,
                  top: top,
                  child: RepaintBoundary(
                    child: GestureDetector(
                      onPanStart: (_) {
                        setState(() => _dragOffset = Offset(left, top));
                      },
                      onPanUpdate: (details) {
                        final current = _dragOffset ?? Offset(left, top);
                        setState(() {
                          _dragOffset = Offset(
                            (current.dx + details.delta.dx).clamp(
                              _margin,
                              maxW - _bubbleSize - _margin,
                            ),
                            (current.dy + details.delta.dy).clamp(minY, maxY),
                          );
                        });
                      },
                      onPanEnd: (_) {
                        final end = _dragOffset ?? Offset(left, top);
                        setState(() {
                          _dockRight = (end.dx + _bubbleSize / 2) >= maxW / 2;
                          _topFraction = (end.dy / maxH).clamp(0.08, 0.88);
                          _dragOffset = null;
                        });
                      },
                      child: Semantics(
                        button: true,
                        label: unread > 0
                            ? 'Bong bóng chat nổi ($unread tin nhắn chưa đọc)'
                            : 'Bong bóng chat nổi',
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Material(
                              key: const Key('in-app-chat-bubble-fab'),
                              color: AppColors.surface,
                              elevation: 6,
                              shadowColor: AppColors.cardShadow,
                              shape: const CircleBorder(
                                side: BorderSide(
                                  color: AppColors.primary,
                                  width: 2.5,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => showQuickChatBubbleSheet(
                                  context,
                                  auth: widget.auth,
                                  realtime: widget.realtime,
                                  coordinator: coord,
                                ),
                                child: SizedBox(
                                  width: _bubbleSize,
                                  height: _bubbleSize,
                                  child: Center(
                                    child: FroggyChatMascot(
                                      variant: FroggyMascotVariant.badge,
                                      online: widget.realtime?.isLive == true,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (unread > 0)
                              Positioned(
                                right: -3,
                                top: -3,
                                child: Container(
                                  key: const Key('in-app-chat-bubble-badge'),
                                  constraints: const BoxConstraints(
                                    minWidth: 22,
                                    minHeight: 22,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.danger,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: AppColors.surface,
                                      width: 2,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    unread > 99 ? '99+' : '$unread',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.surface,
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
              ],
            );
          },
        );
      },
    );
  }

  void _openConversation(String conversationId) {
    if (conversationId.isEmpty || conversationId == '0') {
      Navigator.push(
        context,
        AppPageRoute<void>(
          builder: (_) =>
              ChatInboxScreen(auth: widget.auth, realtime: widget.realtime),
        ),
      );
      return;
    }
    Navigator.push(
      context,
      AppPageRoute<void>(
        builder: (_) => ChatThreadScreen(
          auth: widget.auth,
          id: conversationId,
          realtime: widget.realtime,
        ),
      ),
    );
  }
}

/// Quick-access Chat Bubble sheet opened when tapping the floating in-app chat bubble.
Future<void> showQuickChatBubbleSheet(
  BuildContext context, {
  required AuthController auth,
  RealtimeHubManager? realtime,
  DeviceNotificationCoordinator? coordinator,
}) async {
  final coord = coordinator ?? DeviceNotificationCoordinator.activeInstance;
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetCtx) => _QuickChatBubbleSheetBody(
      auth: auth,
      realtime: realtime,
      coordinator: coord,
      parentContext: context,
    ),
  );
}

class _QuickChatBubbleSheetBody extends StatefulWidget {
  const _QuickChatBubbleSheetBody({
    required this.auth,
    required this.parentContext,
    this.realtime,
    this.coordinator,
  });

  final AuthController auth;
  final BuildContext parentContext;
  final RealtimeHubManager? realtime;
  final DeviceNotificationCoordinator? coordinator;

  @override
  State<_QuickChatBubbleSheetBody> createState() =>
      _QuickChatBubbleSheetBodyState();
}

class _QuickChatBubbleSheetBodyState extends State<_QuickChatBubbleSheetBody> {
  bool _loading = true;
  String? _error;
  List<Json> _conversations = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = ChatPage(
        await widget.auth.request('/api/v1/chat/conversations?pageSize=15'),
      );
      if (!mounted) return;
      setState(() {
        _conversations = page.items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _popOutOutsideApp(Json conv) async {
    final coord = widget.coordinator;
    if (coord == null) return;
    final messenger = ScaffoldMessenger.of(widget.parentContext);
    final convId = chatId(conv);
    final title = textOf(conv, 'title', 'Trò chuyện');
    final lastMsg = conv['lastMessage'] is Json
        ? conv['lastMessage'] as Json
        : const <String, dynamic>{};
    final sender = textOf(lastMsg, 'senderName', title);
    final body = textOf(lastMsg, 'body', 'Chạm để nhắn nhanh ngoài ứng dụng');
    final opened = await coord.popOutChatBubble(
      conversationId: convId,
      conversationTitle: title,
      senderName: sender,
      body: body,
      autoExpand: false,
    );
    if (!mounted) return;
    Navigator.pop(context);
    if (!opened && coord.isSupported && !coord.status.overlayGranted) {
      messenger.showSnackBar(
        SnackBar(
          content: const Text(
            'Hãy cấp quyền "Hiển thị trên ứng dụng khác" để nổi bong bóng chat ngoài máy.',
          ),
          action: SnackBarAction(
            label: 'Cấp quyền',
            onPressed: () => unawaited(coord.openOverlayPermissionSettings()),
          ),
        ),
      );
    } else if (opened) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Đã ghim bong bóng chat "$title" ra ngoài màn hình.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final coord = widget.coordinator;
    return KeyboardSafeSheet(
      title: 'Bong bóng chat nhanh',
      subtitle: 'Chạm hội thoại để mở ngay hoặc ghim nổi ra ngoài màn hình.',
      footer: Row(
        children: [
          if (coord != null)
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('quick-bubble-hide-btn'),
                onPressed: () {
                  coord.setInAppBubbleVisible(false);
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.visibility_off_outlined, size: 18),
                label: const Text('Ẩn tạm'),
              ),
            ),
          if (coord != null) const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              key: const Key('quick-bubble-open-inbox-btn'),
              onPressed: () {
                Navigator.pop(context);
                widget.realtime?.clearChatUnread();
                Navigator.push(
                  widget.parentContext,
                  AppPageRoute<void>(
                    builder: (_) => ChatInboxScreen(
                      auth: widget.auth,
                      realtime: widget.realtime,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.forum_outlined, size: 18),
              label: const Text('Tất cả tin nhắn'),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (coord != null &&
              coord.isSupported &&
              !coord.status.overlayGranted) ...[
            const AcademicNotice(
              tone: NoticeTone.info,
              title: 'Bật bong bóng chat ngoài màn hình',
              message: 'Cấp quyền "Hiển thị trên ứng dụng khác" để bong bóng tin nhắn tự nổi ngay cả khi bạn thoát AI-PMS.',
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('quick-bubble-grant-overlay-btn'),
                onPressed: () =>
                    unawaited(coord.openOverlayPermissionSettings()),
                icon: const Icon(
                  Icons.picture_in_picture_alt_outlined,
                  size: 18,
                ),
                label: const Text('Cấp quyền ngay'),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null) ...[
            const AcademicNotice(
              tone: NoticeTone.problem,
              message: 'Chưa tải được danh sách tin nhắn.',
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Thử lại'),
              ),
            ),
          ] else if (_conversations.isEmpty)
            const EmptyStateCard(
              icon: Icons.chat_bubble_outline,
              tone: StatusTone.info,
              title: 'Chưa có cuộc trò chuyện nào',
              subtitle: 'Mở "Tất cả tin nhắn" để bắt đầu nhắn tin nhóm đồ án.',
            )
          else
            for (final conv in _conversations.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _QuickConversationRow(
                  conversation: conv,
                  canPopOutside: coord != null && coord.isSupported,
                  onTap: () {
                    final convId = chatId(conv);
                    Navigator.pop(context);
                    Navigator.push(
                      widget.parentContext,
                      AppPageRoute<void>(
                        builder: (_) => ChatThreadScreen(
                          auth: widget.auth,
                          id: convId,
                          realtime: widget.realtime,
                        ),
                      ),
                    );
                  },
                  onPopOut: () => _popOutOutsideApp(conv),
                ),
              ),
        ],
      ),
    );
  }
}

class _QuickConversationRow extends StatelessWidget {
  const _QuickConversationRow({
    required this.conversation,
    required this.canPopOutside,
    required this.onTap,
    required this.onPopOut,
  });

  final Json conversation;
  final bool canPopOutside;
  final VoidCallback onTap;
  final VoidCallback onPopOut;

  @override
  Widget build(BuildContext context) {
    final title = textOf(conversation, 'title', 'Trò chuyện');
    final unread = conversation['unreadCount'] is num
        ? (conversation['unreadCount'] as num).toInt()
        : 0;
    final lastMsg = conversation['lastMessage'] is Json
        ? conversation['lastMessage'] as Json
        : null;
    final preview = lastMsg != null
        ? '${textOf(lastMsg, 'senderName', '')}: ${textOf(lastMsg, 'body', 'Tệp đính kèm')}'
        : 'Chưa có tin nhắn';

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
        side: BorderSide(
          color: unread > 0 ? AppColors.infoBorder : AppColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              InitialsAvatar(name: title, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                        ),
                        if (unread > 0) ...[
                          const SizedBox(width: 6),
                          StatusBadge('$unread mới', tone: StatusTone.primary),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (canPopOutside)
                IconButton(
                  tooltip: 'Ghim ra bong bóng ngoài máy',
                  constraints: const BoxConstraints(
                    minWidth: AcademicTokens.minTouch,
                    minHeight: AcademicTokens.minTouch,
                  ),
                  icon: const Icon(
                    Icons.picture_in_picture_alt_outlined,
                    size: 20,
                    color: AppColors.primary,
                  ),
                  onPressed: onPopOut,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
