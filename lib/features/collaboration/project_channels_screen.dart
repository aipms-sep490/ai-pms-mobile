import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../chat/composer_exit_guard.dart';
import '../workspace/project_decisions_screen.dart';
import '../workspace/tasks_screen.dart';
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
  final _scrollCtrl = ScrollController();
  List<Json> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  bool _accessDenied = false;
  bool _projectActive = true;
  String? _error;
  int _loadSeq = 0;
  List<String> _availableScopes = const ['GENERAL', 'IT', 'MKT'];
  Map<int, String> _memberNames = const <int, String>{};

  static String _scopeDisplayLabel(String scope) =>
      switch (scope.toUpperCase()) {
        'GENERAL' => 'Chung',
        'IT' => 'Kỹ thuật',
        'MKT' => 'Marketing',
        final other => other,
      };

  @override
  void initState() {
    super.initState();
    _detectProjectScopes();
    _load();
  }

  Future<void> _detectProjectScopes() async {
    try {
      final project = await widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}',
      );
      if (!mounted) return;
      final status = textOf(project, 'status', '').toUpperCase();
      final isActive = status.isEmpty || status == 'ACTIVE';

      final track = textOf(project, 'trackCode', '').toUpperCase();
      List<String>? scopes;
      if (track == 'IT_ONLY') {
        scopes = const ['GENERAL', 'IT'];
      } else if (track == 'MKT_ONLY') {
        scopes = const ['GENERAL', 'MKT'];
      } else if (track == 'IT_MKT') {
        scopes = const ['GENERAL', 'IT', 'MKT'];
      } else {
        final majors = project['majors'] is List
            ? recordsOf(project['majors'])
            : const <Json>[];
        final codes = majors
            .map(
              (m) =>
                  textOf(m, 'majorCode', textOf(m, 'code', '')).toUpperCase(),
            )
            .where((c) => c.isNotEmpty)
            .toSet();
        if (codes.isNotEmpty) {
          final hasMkt = codes.any(
            (c) => c.contains('MKT') || c.contains('MAR') || c.contains('IB'),
          );
          final hasIt = codes.any(
            (c) =>
                c.contains('SE') ||
                c.contains('IT') ||
                c.contains('AI') ||
                c.contains('IA') ||
                c.contains('CS'),
          );
          final detected = <String>[
            'GENERAL',
            if (hasIt) 'IT',
            if (hasMkt) 'MKT',
          ];
          if (detected.length > 1) scopes = detected;
        }
      }

      final names = <int, String>{};
      try {
        final roleCtx = await ProjectRoleContext.resolve(
          widget.auth,
          widget.projectId,
          project: project,
        );
        for (final m in roleCtx.teamMembers) {
          final uid =
              (m['userId'] as num?)?.toInt() ??
              (m['studentUserId'] as num?)?.toInt() ??
              0;
          final name = textOf(
            m,
            'fullName',
            textOf(m, 'studentName', textOf(m, 'userName', '')),
          );
          if (uid > 0 && name.isNotEmpty) names[uid] = name;
        }
      } catch (_) {}

      if (!mounted) return;
      final prevScope = _scope;
      setState(() {
        _projectActive = isActive;
        if (names.isNotEmpty) _memberNames = names;
        if (scopes != null) {
          _availableScopes = scopes;
          if (!_availableScopes.contains(_scope)) {
            _scope = 'GENERAL';
          }
        }
      });
      if (_scope != prevScope) {
        await _load();
      }
    } catch (_) {
      // Preserve default 3 scopes if project detail lookup is unavailable.
    }
  }

  @override
  void dispose() {
    _loadSeq++;
    _composerCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final max = _scrollCtrl.position.maxScrollExtent;
      if (max <= 0) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scrollCtrl.jumpTo(max);
      } else {
        _scrollCtrl.animateTo(
          max,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _switchScope(String nextScope) async {
    if (_scope == nextScope || _sending) return;
    if (_composerCtrl.text.trim().isNotEmpty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: const Text('Đổi kênh thảo luận?'),
          content: Text(
            'Bạn đang soạn tin nhắn ở kênh $_scope. Chuyển sang kênh $nextScope sẽ xóa nội dung nháp này.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Ở lại'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Đổi kênh'),
            ),
          ],
        ),
      );
      if (!mounted || proceed != true) return;
      _composerCtrl.clear();
    }
    setState(() => _scope = nextScope);
    await _load();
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
      _scrollToBottom();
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
      isScrollControlled: true,
      builder: (sheet) => KeyboardSafeSheet(
        title: 'Thao tác tin nhắn',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.add_task_outlined),
              title: const Text('Chuyển thành công việc'),
              subtitle: const Text(
                'Tạo công việc mới từ nội dung tin nhắn này',
              ),
              onTap: () => Navigator.pop(sheet, 'to_task'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.gavel_outlined),
              title: const Text('Lưu thành Quyết định họp'),
              subtitle: const Text(
                'Ghi nhận nhanh vào sổ Quyết định của đồ án',
              ),
              onTap: () => Navigator.pop(sheet, 'to_decision'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.edit_note_outlined),
              title: const Text('Lưu Quyết định (chỉnh sửa / gắn cuộc họp)'),
              subtitle: const Text(
                'Chỉnh nội dung hoặc chọn cuộc họp liên quan',
              ),
              onTap: () => Navigator.pop(sheet, 'to_decision_custom'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'to_task') {
      List<Json> milestones = const [];
      try {
        final raw = await widget.auth.request(
          '/api/v1/milestones/project/${widget.projectId}',
        );
        milestones = recordsOf(raw).where((m) {
          final st = textOf(m, 'status', '').toUpperCase();
          return st != 'COMPLETED' && st != 'CANCELLED';
        }).toList();
      } catch (_) {}
      if (!mounted) return;
      final defaultTitle = bodyText.length > 200
          ? bodyText.substring(0, 200)
          : bodyText;
      int? selectedMilestoneId = milestones.isNotEmpty
          ? idOf(milestones.first)
          : null;
      final confirmed = await showModalBottomSheet<Json>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheetCtx) => TextControllerScope(
          initialValues: [defaultTitle],
          builder: (sheetCtx, ctrls) {
            final titleCtrl = ctrls[0];
            String? formError;
            return StatefulBuilder(
              builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
                title: 'Chuyển tin nhắn thành công việc',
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
                        key: const Key('channel-to-task-confirm-btn'),
                        onPressed: () {
                          final t = titleCtrl.text.trim();
                          if (t.isEmpty) {
                            setSheet(
                              () => formError = 'Nhập tiêu đề công việc.',
                            );
                            return;
                          }
                          Navigator.pop(sheetCtx, <String, dynamic>{
                            'title': t,
                            'milestoneId': ?selectedMilestoneId,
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
                    TextField(
                      controller: titleCtrl,
                      maxLength: 200,
                      decoration: InputDecoration(
                        labelText: 'Tên công việc *',
                        errorText: formError,
                      ),
                    ),
                    if (milestones.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int?>(
                        initialValue: selectedMilestoneId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Mốc tiến độ (tùy chọn)',
                        ),
                        items: [
                          for (final m in milestones)
                            DropdownMenuItem<int?>(
                              value: idOf(m),
                              child: Text(
                                textOf(m, 'title', 'Mốc #${idOf(m)}'),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) =>
                            setSheet(() => selectedMilestoneId = v),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      );
      if (!mounted || confirmed == null) return;
      setState(() => _sending = true);
      try {
        final created = objectOf(
          await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/hub/chat/messages/$msgId/to-task',
            method: 'POST',
            body: confirmed,
          ),
        );
        WorkspaceSyncBus.instance.emit(const {
          SyncTopic.tasks,
          SyncTopic.dashboard,
          SyncTopic.project,
        }, projectId: widget.projectId);
        if (mounted) {
          final createdId =
              (created['taskId'] as num?)?.toInt() ?? idOf(created);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                created['alreadyExisted'] == true
                    ? 'Tin nhắn này đã được chuyển thành công việc trước đó.'
                    : 'Đã tạo công việc: ${textOf(created, 'title')}',
              ),
              action: createdId > 0
                  ? SnackBarAction(
                      label: 'Mở ngay',
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => TaskDetailScreen(
                            auth: widget.auth,
                            id: createdId,
                            onChanged: () {},
                          ),
                        ),
                      ),
                    )
                  : null,
            ),
          );
        }
      } catch (error) {
        if (mounted) {
          showAppFeedbackSnackBar(
            context,
            errorText(error),
            tone: NoticeTone.problem,
          );
        }
      } finally {
        if (mounted) setState(() => _sending = false);
      }
      return;
    }
    if (choice == 'to_decision' || choice == 'to_decision_custom') {
      Json? confirmed;
      if (choice == 'to_decision') {
        confirmed = <String, dynamic>{
          if (bodyText.isNotEmpty) 'content': bodyText,
        };
      } else {
        List<Json> meetings = const [];
        try {
          final raw = await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/meetings?page=1&pageSize=20',
          );
          if (raw is Json && raw['items'] is List) {
            meetings = recordsOf(raw['items'])
                .where((m) => m['status'] != 'CANCELLED')
                .toList();
          }
        } catch (_) {}
        if (!mounted) return;
        int? selectedMeetingId = meetings.isNotEmpty
            ? idOf(meetings.first)
            : null;
        confirmed = await showModalBottomSheet<Json>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (sheetCtx) => TextControllerScope(
            initialValues: [bodyText],
            builder: (sheetCtx, ctrls) {
              final contentCtrl = ctrls[0];
              String? formError;
              return StatefulBuilder(
                builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
                  title: 'Lưu thành Quyết định đồ án',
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
                          key: const Key('channel-to-decision-confirm-btn'),
                          onPressed: () {
                            final c = contentCtrl.text.trim();
                            if (c.isEmpty) {
                              setSheet(
                                () => formError = 'Nhập nội dung quyết định.',
                              );
                              return;
                            }
                            Navigator.pop(sheetCtx, <String, dynamic>{
                              'content': c,
                              'meetingId': ?selectedMeetingId,
                            });
                          },
                          child: const Text('Lưu quyết định'),
                        ),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: contentCtrl,
                        minLines: 2,
                        maxLines: 5,
                        maxLength: 4000,
                        decoration: InputDecoration(
                          labelText: 'Nội dung quyết định *',
                          errorText: formError,
                        ),
                      ),
                      if (meetings.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        DropdownButtonFormField<int?>(
                          initialValue: selectedMeetingId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Gắn vào cuộc họp (tùy chọn)',
                          ),
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('Quyết định chung của đồ án'),
                            ),
                            for (final m in meetings)
                              DropdownMenuItem<int?>(
                                value: idOf(m),
                                child: Text(
                                  textOf(m, 'title', 'Cuộc họp #${idOf(m)}'),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) =>
                              setSheet(() => selectedMeetingId = v),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        );
        if (!mounted || confirmed == null) return;
      }
      setState(() => _sending = true);
      try {
        final created = objectOf(
          await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/hub/chat/messages/$msgId/to-decision',
            method: 'POST',
            body: confirmed,
          ),
        );
        WorkspaceSyncBus.instance.emit(const {
          SyncTopic.meetings,
          SyncTopic.project,
        }, projectId: widget.projectId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                created['alreadyExisted'] == true
                    ? 'Tin nhắn này đã được lưu thành Quyết định trước đó.'
                    : 'Đã lưu thành Quyết định đồ án.',
              ),
              action: SnackBarAction(
                label: 'Mở sổ',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ProjectDecisionsScreen(
                      auth: widget.auth,
                      projectId: widget.projectId,
                    ),
                  ),
                ),
              ),
            ),
          );
        }
      } catch (error) {
        if (mounted) {
          showAppFeedbackSnackBar(
            context,
            errorText(error),
            tone: NoticeTone.problem,
          );
        }
      } finally {
        if (mounted) setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selfId = widget.auth.user?.id;
    return ComposerExitGuard(
      controller: _composerCtrl,
      sending: _sending,
      hasContext: false,
      child: Scaffold(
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
              child: LayoutBuilder(
                builder: (context, viewport) {
                  final compactHeight = viewport.maxHeight < 180;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!compactHeight) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                          child: HorizontalChoices(
                            children: [
                              for (final entry in const {
                                'GENERAL': 'Chung',
                                'IT': 'Kỹ thuật (IT)',
                                'MKT': 'Marketing (MKT)',
                              }.entries)
                                if (_availableScopes.contains(entry.key))
                                  ChoiceChip(
                                    key: ValueKey('channel/${entry.key}'),
                                    label: Text(entry.value),
                                    selected: _scope == entry.key,
                                    onSelected: _sending
                                        ? null
                                        : (_) => _switchScope(entry.key),
                                  ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                      ],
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                            'Bạn không thuộc phạm vi chuyên ngành của kênh ${_scopeDisplayLabel(_scope)}.',
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: _load,
                                child: ListView(
                                  controller: _scrollCtrl,
                                  keyboardDismissBehavior:
                                      ScrollViewKeyboardDismissBehavior.onDrag,
                                  padding: const EdgeInsets.all(16),
                                  children: [
                                    if (_error != null) ...[
                                      Notice(_error!, retry: _load),
                                      const SizedBox(height: 12),
                                    ],
                                    if (_messages.isEmpty)
                                      Surface(
                                        child: Text(
                                          'Chưa có tin nhắn trong kênh ${_scopeDisplayLabel(_scope)}. Hãy bắt đầu thảo luận hoặc chuyển tin nhắn thành công việc / quyết định.',
                                        ),
                                      ),
                                    for (final msg in _messages)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 10,
                                        ),
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          onLongPress:
                                              _sending || !_projectActive
                                              ? null
                                              : () => _messageActions(msg),
                                          child: Surface(
                                            color: msg['senderId'] == selfId
                                                ? AppColors.primarySoft
                                                : AppColors.surface,
                                            borderColor:
                                                msg['senderId'] == selfId
                                                ? AppColors.infoBorder
                                                : AppColors.border,
                                            padding: const EdgeInsets.all(14),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                SizedBox(
                                                  width: double.infinity,
                                                  child: Wrap(
                                                    alignment: WrapAlignment
                                                        .spaceBetween,
                                                    crossAxisAlignment:
                                                        WrapCrossAlignment
                                                            .center,
                                                    spacing: 8,
                                                    runSpacing: 4,
                                                    children: [
                                                      Text(
                                                        () {
                                                          final sid =
                                                              (msg['senderId']
                                                                      as num?)
                                                                  ?.toInt() ??
                                                              0;
                                                          if (sid == selfId) {
                                                            return 'Bạn';
                                                          }
                                                          final explicit =
                                                              textOf(
                                                                msg,
                                                                'senderFullName',
                                                                '',
                                                              );
                                                          if (explicit
                                                              .isNotEmpty) {
                                                            return explicit;
                                                          }
                                                          return _memberNames[sid] ??
                                                              'Thành viên #$sid';
                                                        }(),
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          fontSize: 13.5,
                                                        ),
                                                      ),
                                                      Text(
                                                        displayDate(
                                                          msg['createdAt'],
                                                        ),
                                                        style: const TextStyle(
                                                          fontSize: 12,
                                                          color: AppColors
                                                              .textMuted,
                                                        ),
                                                      ),
                                                      if (_projectActive)
                                                        IconButton(
                                                          tooltip: 'Chuyển thành công việc hoặc quyết định',
                                                          visualDensity:
                                                              VisualDensity
                                                                  .compact,
                                                          onPressed: _sending
                                                              ? null
                                                              : () =>
                                                                    _messageActions(
                                                                      msg,
                                                                    ),
                                                          icon: const Icon(
                                                            Icons.more_horiz,
                                                            size: 18,
                                                            color: AppColors
                                                                .textMuted,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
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
                      if (!_accessDenied && _projectActive) ...[
                        const Divider(height: 1),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: viewport.maxHeight * 0.72,
                          ),
                          child: SingleChildScrollView(
                            reverse: true,
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                12,
                                compactHeight ? 4 : 10,
                                12,
                                compactHeight ? 4 : 12,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const Key('channel-composer-input'),
                                      controller: _composerCtrl,
                                      enabled: !_sending && !_loading,
                                      minLines: 1,
                                      maxLines: compactHeight ? 2 : 4,
                                      maxLength: 4000,
                                      decoration: InputDecoration(
                                        hintText:
                                            'Nhắn trong kênh ${_scopeDisplayLabel(_scope)}…',
                                        counterText: '',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton.filled(
                                    key: const Key('channel-composer-send'),
                                    tooltip: 'Gửi tin nhắn',
                                    onPressed: _sending || _loading
                                        ? null
                                        : _send,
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
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
