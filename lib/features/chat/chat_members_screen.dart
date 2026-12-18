import 'package:material_ui/material_ui.dart';

import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'chat_controller.dart';

class ChatMembersScreen extends StatefulWidget {
  const ChatMembersScreen({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;
  @override
  State<ChatMembersScreen> createState() => _ChatMembersScreenState();
}

class _ChatMembersScreenState extends State<ChatMembersScreen> {
  final _rows = <Json>[];
  String? _before;
  String? _next;
  int _revision = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Thành viên')),
    body: RemotePage<List<Json>>(
      title: 'Người tham gia',
      showHeading: false,
      revision: _revision,
      load: () async {
        final cursor = _before;
        _before = null;
        final query = Uri(
          queryParameters: {'pageSize': '50', 'cursor': ?cursor},
        ).query;
        final page = ChatPage(
          await widget.auth.request(
            '/api/v1/chat/conversations/${widget.id}/members?$query',
          ),
        );
        if (cursor == null) _rows.clear();
        final merged = {
          for (final row in _rows) chatId(row, 'userId'): row,
          for (final row in page.items) chatId(row, 'userId'): row,
        };
        _rows
          ..clear()
          ..addAll(merged.values);
        _next = page.hasMore ? page.cursor : null;
        return List.of(_rows);
      },
      content: (context, rows, refresh) => [
        if (rows.isEmpty)
          const EmptyStateCard(
            icon: Icons.groups_outlined,
            title: 'Chưa có thành viên để hiển thị.',
          ),
        for (final row in rows)
          Builder(
            builder: (_) {
              final rawSeq = row['lastReadSequence'];
              final seqNum = rawSeq is num
                  ? rawSeq.toInt()
                  : int.tryParse('${rawSeq ?? ''}') ?? 0;
              final hasRead = row['lastReadAt'] != null || seqNum > 0;
              return RecordTile(
                title: textOf(row, 'fullName'),
                subtitle: row['lastReadAt'] != null
                    ? 'Đã xem lúc ${displayDate(row['lastReadAt'])}'
                    : !hasRead
                    ? 'Chưa có trạng thái đọc'
                    : 'Đã xem tin nhắn mới nhất',
                leadingWidget: InitialsAvatar(
                  name: textOf(row, 'fullName'),
                  size: 40,
                ),
                badge: hasRead ? 'Đã xem' : 'Chưa đọc',
                badgeTone: hasRead ? StatusTone.success : StatusTone.neutral,
              );
            },
          ),
        if (_next != null)
          OutlinedButton(
            onPressed: () => setState(() {
              _before = _next;
              _revision++;
            }),
            child: const Text('Tải thêm'),
          ),
      ],
    ),
  );
}
