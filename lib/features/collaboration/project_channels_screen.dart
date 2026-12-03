import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

/// 3-Channel Context Chat (`GENERAL` | `IT` | `MKT`) with `Chat-to-Task` & `Chat-to-Decision`.
class ProjectChannelsScreen extends StatefulWidget {
  const ProjectChannelsScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.projectTitle,
    this.initialScope = 'GENERAL',
  });

  final AuthController auth;
  final int projectId;
  final String? projectTitle;
  final String initialScope;

  @override
  State<ProjectChannelsScreen> createState() => _ProjectChannelsScreenState();
}

class _ProjectChannelsScreenState extends State<ProjectChannelsScreen> {
  late String _scope = widget.initialScope;
  final _composerCtrl = TextEditingController();
  List<Json> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  bool _accessDenied = false;
  String? _error;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _loadSeq++;
    _composerCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
      _accessDenied = false;
    });
    try {
      final raw = await widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/hub/channels/$_scope',
      );
      if (!mounted || seq != _loadSeq) return;
      final list = raw['messages'] is List
          ? recordsOf(raw['messages'])
          : const <Json>[];
      setState(() {
        _messages = list;
        _loading = false;
        _accessDenied = false;
      });
    } catch (error) {
      if (!mounted || seq != _loadSeq) return;
      final denied =
          error is ApiException &&
          (error.statusCode == 403 || error.errorCode == 'SCOPE_ACCESS_DENIED');
      setState(() {
        // Clear previous channel buffer immediately so cross-scope messages never leak.
        _messages = const [];
        _accessDenied = denied;
        _error = errorText(error);
        _loading = false;
      });
    }
  }

  Future<void> _send() async {
    final body = _composerCtrl.text.trim();
    if (_sending || _accessDenied || body.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/hub/channels/$_scope/messages',
        method: 'POST',
        body: {'body': body},
      );
      if (!mounted) return;
      _composerCtrl.clear();
      await _load();
    } catch (error) {
      if (mounted) {
        final denied =
            error is ApiException &&
            (error.statusCode == 403 ||
                error.errorCode == 'SCOPE_ACCESS_DENIED');
        setState(() {
          if (denied) {
            _messages = const [];
            _accessDenied = true;
          }
          _error = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _messageActions(Json message) async {
    final msgId = '${message['id']}';
    final bodyText = textOf(message, 'body', '').trim();
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_task_outlined),
              title: const Text('Chuyển thành công việc'),
              onTap: () => Navigator.pop(sheet, 'to_task'),
            ),
            ListTile(
              leading: const Icon(Icons.gavel_outlined),
              title: const Text('Lưu thành Quyết định họp'),
              onTap: () => Navigator.pop(sheet, 'to_decision'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    setState(() => _sending = true);
    try {
      if (choice == 'to_task') {
        final created = objectOf(
          await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/hub/chat/messages/$msgId/to-task',
            method: 'POST',
            body: {
              if (bodyText.isNotEmpty)
                'title': bodyText.length > 120
                    ? bodyText.substring(0, 120)
                    : bodyText,
            },
          ),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                created['alreadyExisted'] == true
                    ? 'Tin nhắn này đã được chuyển thành công việc trước đó.'
                    : 'Đã tạo công việc: ${textOf(created, 'title')}',
              ),
            ),
          );
        }
      } else if (choice == 'to_decision') {
        final created = objectOf(
          await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/hub/chat/messages/$msgId/to-decision',
            method: 'POST',
            body: {if (bodyText.isNotEmpty) 'content': bodyText},
          ),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                created['alreadyExisted'] == true
                    ? 'Tin nhắn này đã được lưu thành Quyết định trước đó.'
                    : 'Đã lưu thành Quyết định họp.',
              ),
            ),
          );
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selfId = widget.auth.user?.id;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.projectTitle != null && widget.projectTitle!.isNotEmpty
              ? 'Kênh đồ án · ${widget.projectTitle}'
              : 'Kênh thảo luận đồ án',
        ),
        actions: [
          IconButton(
            tooltip: 'Làm mới kênh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: HorizontalChoices(
                    children: [
                      for (final entry in const {
                        'GENERAL': 'Chung (GENERAL)',
                        'IT': 'Kỹ thuật (IT)',
                        'MKT': 'Marketing (MKT)',
                      }.entries)
                        ChoiceChip(
                          key: ValueKey('channel/${entry.key}'),
                          label: Text(entry.value),
                          selected: _scope == entry.key,
                          onSelected: _sending
                              ? null
                              : (_) {
                                  if (_scope == entry.key) return;
                                  setState(() => _scope = entry.key);
                                  _load();
                                },
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _accessDenied
                      ? Padding(
                          padding: const EdgeInsets.all(20),
                          child: Surface(
                            color: AppColors.dangerSoft,
                            borderColor: AppColors.dangerBorder,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(
                                      Icons.lock_outline,
                                      color: AppColors.danger,
                                    ),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Kênh bị giới hạn phạm vi chuyên ngành',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.danger,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _error ??
                                      'Bạn không thuộc phạm vi chuyên ngành của kênh $_scope.',
                                ),
                              ],
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              if (_error != null) ...[
                                Notice(_error!, retry: _load),
                                const SizedBox(height: 12),
                              ],
                              if (_messages.isEmpty)
                                Surface(
                                  child: Text(
                                    'Chưa có tin nhắn trong kênh $_scope. Hãy bắt đầu thảo luận hoặc chuyển tin nhắn thành công việc / quyết định.',
                                  ),
                                ),
                              for (final msg in _messages)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(16),
                                    onLongPress: _sending
                                        ? null
                                        : () => _messageActions(msg),
                                    onTap: _sending
                                        ? null
                                        : () => _messageActions(msg),
                                    child: Surface(
                                      color: msg['senderId'] == selfId
                                          ? AppColors.primarySoft
                                          : AppColors.surface,
                                      borderColor: msg['senderId'] == selfId
                                          ? AppColors.attentionBorder
                                          : AppColors.border,
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  msg['senderId'] == selfId
                                                      ? 'Bạn'
                                                      : textOf(
                                                          msg,
                                                          'senderFullName',
                                                          'Thành viên #${msg['senderId']}',
                                                        ),
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 13.5,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                displayDate(msg['createdAt']),
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: AppColors.textMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            textOf(msg, 'body'),
                                            style: const TextStyle(
                                              fontSize: 15,
                                              height: 1.45,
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
                if (!_accessDenied) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('channel-composer-input'),
                            controller: _composerCtrl,
                            enabled: !_sending && !_loading,
                            minLines: 1,
                            maxLines: 4,
                            maxLength: 4000,
                            decoration: InputDecoration(
                              hintText: 'Nhắn trong kênh $_scope…',
                              counterText: '',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          key: const Key('channel-composer-send'),
                          tooltip: 'Gửi tin nhắn',
                          onPressed: _sending || _loading ? null : _send,
                          icon: _sending
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.send_outlined),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
