import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../core/upload_policy_helper.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../supervisor/supervisor_screens.dart';
import '../workspace/tasks_screen.dart';
import '../workspace/workspace_models.dart';

String _broadcastStatusLabel(String? raw, {bool forStudent = false}) {
  return switch ((raw ?? '').trim().toUpperCase()) {
    'UNREAD' => 'Chưa xem',
    'ACKNOWLEDGED' => 'Đã tiếp nhận',
    'SUBMITTED' => forStudent ? 'Đã gửi · Chờ duyệt' : 'Chờ duyệt',
    'VERIFIED' => 'Đã xác nhận đạt',
    'NEEDS_REVISION' => 'Cần bổ sung',
    final other => statusText(other),
  };
}

StatusTone _broadcastStatusTone(String? raw) {
  return switch ((raw ?? '').trim().toUpperCase()) {
    'VERIFIED' => StatusTone.success,
    'SUBMITTED' => StatusTone.warning,
    'NEEDS_REVISION' => StatusTone.danger,
    'ACKNOWLEDGED' => StatusTone.info,
    _ => StatusTone.neutral,
  };
}

String _senderRoleLabel(String? raw) {
  return switch ((raw ?? '').trim().toUpperCase()) {
    'PRIMARY' => 'GVHD Chính',
    'DISCIPLINE_MENTOR' => 'Cố vấn chuyên ngành',
    final other => other.isEmpty ? 'Giảng viên' : roleDisplayName(other),
  };
}

/// V5.3 Pillar 3 (Lecturer): Multi-group Supervisor Broadcasts console.
///
/// Backed by:
/// - `GET /api/v1/lecturer/broadcasts`
/// - `POST /api/v1/lecturer/broadcasts`
/// - `POST /api/v1/lecturer/broadcasts/{broadcastId}/targets/{targetId}/verify`
/// - `POST /api/v1/lecturer/broadcasts/{broadcastId}/targets/{targetId}/remind`
class LecturerBroadcastsScreen extends StatefulWidget {
  const LecturerBroadcastsScreen({
    super.key,
    required this.auth,
    this.onChanged,
    this.initialBroadcastId,
  });

  final AuthController auth;
  final VoidCallback? onChanged;
  final int? initialBroadcastId;

  @override
  State<LecturerBroadcastsScreen> createState() =>
      _LecturerBroadcastsScreenState();
}

class _LecturerBroadcastsScreenState extends State<LecturerBroadcastsScreen>
    with SyncBusMixin<LecturerBroadcastsScreen> {
  int _revision = 0;
  bool _mutating = false;
  bool _failed = false;
  String? _notice;

  @override
  Set<SyncTopic> get syncTopics => const {
    SyncTopic.dashboard,
    SyncTopic.project,
    SyncTopic.tasks,
  };

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted) setState(() => _revision++);
  }

  Future<List<Json>> _load() async {
    final raw = await widget.auth.request('/api/v1/lecturer/broadcasts');
    return recordsOf(raw);
  }

  Future<void> _openCreateSheet() async {
    if (_mutating) return;
    List<Json> activeProjects;
    try {
      final roster = await LecturerProjectRoster.load(
        widget.auth,
        pageSize: 30,
      );
      activeProjects = roster.supervisionProjects.where((p) {
        final st = textOf(p, 'status', 'ACTIVE').toUpperCase();
        return st == 'ACTIVE' || st.isEmpty;
      }).toList();
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
      return;
    }

    if (!mounted) return;
    if (activeProjects.isEmpty) {
      setState(() {
        _failed = false;
        _notice = 'Hiện không có đồ án đang thực hiện nào thuộc phạm vi hướng dẫn để gửi mốc kiểm tra chung.';
      });
      return;
    }

    final selectedIds = activeProjects
        .take(30)
        .map((p) => idOf(p, 'id') > 0 ? idOf(p, 'id') : idOf(p, 'projectId'))
        .where((id) => id > 0)
        .toSet();
    final primaryProjectIds = activeProjects
        .where(
          (p) =>
              textOf(p, 'assignmentRole', 'PRIMARY').toUpperCase() !=
              'DISCIPLINE_MENTOR',
        )
        .map((p) => idOf(p, 'id') > 0 ? idOf(p, 'id') : idOf(p, 'projectId'))
        .where((id) => id > 0)
        .toSet();
    final mentorProjectIds = activeProjects
        .where(
          (p) =>
              textOf(p, 'assignmentRole', '').toUpperCase() ==
              'DISCIPLINE_MENTOR',
        )
        .map((p) => idOf(p, 'id') > 0 ? idOf(p, 'id') : idOf(p, 'projectId'))
        .where((id) => id > 0)
        .toSet();
    bool requireAttachment = false;
    DateTime? dueAt;
    String? formError;

    final result = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: const ['', ''],
        builder: (sheetCtx, ctrls) {
          final titleCtrl = ctrls[0];
          final instructionsCtrl = ctrls[1];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Tạo mốc kiểm tra chung',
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
                      key: const Key('create-broadcast-submit-btn'),
                      onPressed: () {
                        final title = titleCtrl.text.trim();
                        final instructions = instructionsCtrl.text.trim();
                        if (selectedIds.isEmpty) {
                          setSheet(
                            () => formError =
                                'Vui lòng chọn ít nhất 1 nhóm đồ án.',
                          );
                          return;
                        }
                        if (selectedIds.length > 30) {
                          setSheet(
                            () =>
                                formError = 'Chỉ chọn tối đa 30 nhóm mỗi đợt.',
                          );
                          return;
                        }
                        if (title.isEmpty || title.length > 250) {
                          setSheet(
                            () => formError = 'Tiêu đề cần từ 1 đến 250 ký tự.',
                          );
                          return;
                        }
                        if (instructions.isEmpty ||
                            instructions.length > 3000) {
                          setSheet(
                            () => formError =
                                'Hướng dẫn cần từ 1 đến 3000 ký tự.',
                          );
                          return;
                        }
                        Navigator.pop(sheetCtx, <String, dynamic>{
                          'projectIds': selectedIds.toList(),
                          'title': title,
                          'instructions': instructions,
                          'requireAttachment': requireAttachment,
                          if (dueAt != null)
                            'dueAt': dueAt!.toUtc().toIso8601String(),
                        });
                      },
                      child: Text('Gửi (${selectedIds.length} nhóm)'),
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
                    key: const Key('broadcast-title-field'),
                    controller: titleCtrl,
                    maxLength: 250,
                    decoration: const InputDecoration(
                      labelText: 'Tiêu đề mốc kiểm tra *',
                      hintText: 'Ví dụ: Nộp kiểm tra bản nháp Chặng 2',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('broadcast-instructions-field'),
                    controller: instructionsCtrl,
                    maxLength: 3000,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Hướng dẫn & yêu cầu *',
                      hintText:
                          'Mô tả rõ đầu mục cần nhóm kiểm tra và nộp lại...',
                    ),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Bắt buộc đính kèm tệp minh chứng',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Nhóm phải chọn hoặc tải tệp minh chứng khi gửi phản hồi.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    value: requireAttachment,
                    onChanged: (v) => setSheet(() => requireAttachment = v),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final now = DateTime.now();
                            final picked = await showDatePicker(
                              context: sheetCtx,
                              initialDate:
                                  dueAt ?? now.add(const Duration(days: 5)),
                              firstDate: now,
                              lastDate: now.add(const Duration(days: 365)),
                            );
                            if (picked != null && sheetCtx.mounted) {
                              final pickedTime = await showTimePicker(
                                context: sheetCtx,
                                initialTime: dueAt != null
                                    ? TimeOfDay.fromDateTime(dueAt!)
                                    : const TimeOfDay(hour: 23, minute: 59),
                              );
                              if (!sheetCtx.mounted) return;
                              final hour = pickedTime?.hour ?? 23;
                              final minute = pickedTime?.minute ?? 59;
                              setSheet(
                                () => dueAt = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                  hour,
                                  minute,
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.event_outlined, size: 18),
                          label: Text(
                            dueAt == null
                                ? 'Chọn hạn chót (tùy chọn)'
                                : 'Hạn: ${dueAt!.day.toString().padLeft(2, '0')}/${dueAt!.month.toString().padLeft(2, '0')}/${dueAt!.year} ${dueAt!.hour.toString().padLeft(2, '0')}:${dueAt!.minute.toString().padLeft(2, '0')}',
                          ),
                        ),
                      ),
                      if (dueAt != null) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Bỏ hạn chót',
                          onPressed: () => setSheet(() => dueAt = null),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Nhóm đồ án nhận thông báo (${selectedIds.length}/${activeProjects.length})',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setSheet(() {
                          if (selectedIds.length == activeProjects.length) {
                            selectedIds.clear();
                          } else {
                            selectedIds
                              ..clear()
                              ..addAll(
                                activeProjects
                                    .take(30)
                                    .map(
                                      (p) => idOf(p, 'id') > 0
                                          ? idOf(p, 'id')
                                          : idOf(p, 'projectId'),
                                    )
                                    .where((id) => id > 0),
                              );
                          }
                        }),
                        child: Text(
                          selectedIds.length == activeProjects.length
                              ? 'Bỏ chọn hết'
                              : 'Chọn tất cả',
                        ),
                      ),
                    ],
                  ),
                  if (primaryProjectIds.isNotEmpty &&
                      mentorProjectIds.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          label: Text(
                            'Chỉ GVHD Chính (${primaryProjectIds.length})',
                          ),
                          onPressed: () => setSheet(() {
                            selectedIds
                              ..clear()
                              ..addAll(primaryProjectIds.take(30));
                          }),
                        ),
                        ActionChip(
                          label: Text(
                            'Chỉ Cố vấn (${mentorProjectIds.length})',
                          ),
                          onPressed: () => setSheet(() {
                            selectedIds
                              ..clear()
                              ..addAll(mentorProjectIds.take(30));
                          }),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  for (final p in activeProjects)
                    Builder(
                      builder: (context) {
                        final pid = idOf(p, 'id') > 0
                            ? idOf(p, 'id')
                            : idOf(p, 'projectId');
                        final checked = selectedIds.contains(pid);
                        final roleTag = _senderRoleLabel(
                          p['assignmentRole'] as String?,
                        );
                        return CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: checked,
                          onChanged: (v) => setSheet(() {
                            if (v == true) {
                              if (selectedIds.length < 30) selectedIds.add(pid);
                            } else {
                              selectedIds.remove(pid);
                            }
                          }),
                          title: Text(
                            textOf(p, 'title', 'Đồ án #$pid'),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            () {
                              final code = textOf(
                                p,
                                'code',
                                textOf(p, 'projectCode', '#$pid'),
                              );
                              final team = textOf(p, 'teamName', '');
                              return [
                                code,
                                if (team.isNotEmpty) team,
                                roleTag,
                              ].join(' · ');
                            }(),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || result == null) return;

    setState(() {
      _mutating = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/lecturer/broadcasts',
        method: 'POST',
        body: result,
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.dashboard,
        SyncTopic.project,
      });
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã gửi mốc kiểm tra chung tới các nhóm được chọn.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _verifyTarget(
    int broadcastId,
    Json target,
    String decision,
  ) async {
    if (_mutating) return;
    final targetId = idOf(target);
    final token = textOf(target, 'concurrencyToken', '');
    final isApprove = decision == 'VERIFIED';

    final submittedNote = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: [!isApprove ? textOf(target, 'reviewerNote', '') : ''],
        builder: (sheetCtx, ctrls) {
          final noteCtrl = ctrls[0];
          String? formError;
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: isApprove
                  ? 'Xác nhận đạt mốc kiểm tra'
                  : 'Yêu cầu nhóm bổ sung',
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
                      key: const Key('broadcast-verify-submit-btn'),
                      style: isApprove
                          ? ActionIntent.confirm.style
                          : ActionIntent.danger.style,
                      onPressed: () {
                        final note = noteCtrl.text.trim();
                        if (!isApprove && note.isEmpty) {
                          setSheet(
                            () => formError =
                                'Vui lòng nêu rõ nội dung cần nhóm bổ sung.',
                          );
                          return;
                        }
                        Navigator.pop(sheetCtx, note);
                      },
                      child: Text(
                        isApprove ? 'Xác nhận đạt' : 'Gửi yêu cầu sửa',
                      ),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Nhóm: ${textOf(target, 'teamName', textOf(target, 'projectCode', '#$targetId'))}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.text,
                    ),
                  ),
                  if (formError != null) ...[
                    const SizedBox(height: 10),
                    AcademicNotice(
                      message: formError!,
                      tone: NoticeTone.problem,
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('broadcast-verify-note-field'),
                    controller: noteCtrl,
                    maxLength: 1000,
                    maxLines: 3,
                    onChanged: (_) {
                      if (formError != null) setSheet(() => formError = null);
                    },
                    decoration: InputDecoration(
                      labelText: isApprove
                          ? 'Nhận xét xác nhận (tùy chọn)'
                          : 'Nội dung cần nhóm bổ sung *',
                      hintText: isApprove
                          ? 'Ví dụ: Hồ sơ đầy đủ, tiếp tục triển khai Chặng kế tiếp.'
                          : 'Ví dụ: Bổ sung biểu đồ kiến trúc và file SRS bản cập nhật.',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || submittedNote == null) return;

    setState(() {
      _mutating = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/lecturer/broadcasts/$broadcastId/targets/$targetId/verify',
        method: 'POST',
        body: {
          'decision': decision,
          if (submittedNote.isNotEmpty) 'note': submittedNote,
          'concurrencyToken': token,
        },
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: idOf(target, 'projectId'));
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = isApprove
              ? 'Đã xác nhận đạt cho nhóm ${textOf(target, 'teamName', '')}.'
              : 'Đã gửi yêu cầu bổ sung tới nhóm ${textOf(target, 'teamName', '')}.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        final shouldReload = error is ApiException && error.requiresReload;
        setState(() {
          _failed = true;
          _notice = shouldReload
              ? 'Dữ liệu vừa được cập nhật ở thiết bị khác — đã tải lại bản mới nhất.'
              : errorText(error);
          if (shouldReload) _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _remindTarget(int broadcastId, Json target) async {
    if (_mutating) return;
    final targetId = idOf(target);
    setState(() {
      _mutating = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/lecturer/broadcasts/$broadcastId/targets/$targetId/remind',
        method: 'POST',
      );
      if (mounted) {
        setState(() {
          _failed = false;
          _notice =
              'Đã gửi nhắc nhở tới nhóm ${textOf(target, 'teamName', textOf(target, 'projectCode', ''))}.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mốc kiểm tra chung')),
      body: RemotePage<List<Json>>(
        key: ValueKey(_revision),
        title: 'Mốc kiểm tra chung',
        showHeading: false,
        load: _load,
        content: (context, broadcasts, refresh) {
          final totalSubmitted = broadcasts.fold<int>(
            0,
            (acc, b) => acc + ((b['submittedCount'] as num?)?.toInt() ?? 0),
          );
          final totalOverdue = broadcasts.fold<int>(
            0,
            (acc, b) => acc + ((b['overdueCount'] as num?)?.toInt() ?? 0),
          );

          return [
            if (_notice != null) ...[
              AcademicNotice(
                message: _notice!,
                tone: _failed ? NoticeTone.problem : NoticeTone.info,
              ),
              const SizedBox(height: 12),
            ],
            StaggeredFadeSlide(
              index: 0,
              child: AcademicHeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'MỐC KIỂM TRA CHUNG ĐA NHÓM',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Giao một lần, theo dõi tiến độ phản hồi theo từng nhóm đang hướng dẫn.',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        StatusBadge(
                          '${broadcasts.length} đợt đã gửi',
                          tone: StatusTone.primary,
                        ),
                        StatusBadge(
                          '$totalSubmitted chờ duyệt',
                          tone: totalSubmitted > 0
                              ? StatusTone.warning
                              : StatusTone.neutral,
                        ),
                        if (totalOverdue > 0)
                          StatusBadge(
                            '$totalOverdue quá hạn',
                            tone: StatusTone.danger,
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const Key('create-broadcast-btn'),
                        onPressed: _mutating ? null : _openCreateSheet,
                        icon: const Icon(Icons.campaign_outlined, size: 18),
                        label: const Text('Tạo mốc kiểm tra chung'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (broadcasts.isEmpty)
              const EmptyStateCard(
                icon: Icons.campaign_outlined,
                title: 'Chưa có mốc kiểm tra chung nào',
                subtitle: 'Tạo mốc kiểm tra để đồng bộ yêu cầu tới tối đa 30 nhóm đang hoạt động.',
              )
            else
              for (final b in broadcasts) ...[
                _LecturerBroadcastCard(
                  auth: widget.auth,
                  broadcast: b,
                  highlighted:
                      widget.initialBroadcastId != null &&
                      idOf(b) == widget.initialBroadcastId,
                  mutating: _mutating,
                  onVerify: (target, decision) =>
                      _verifyTarget(idOf(b), target, decision),
                  onRemind: (target) => _remindTarget(idOf(b), target),
                ),
                const SizedBox(height: 12),
              ],
          ];
        },
      ),
    );
  }
}

class _LecturerBroadcastCard extends StatelessWidget {
  const _LecturerBroadcastCard({
    required this.auth,
    required this.broadcast,
    this.highlighted = false,
    required this.mutating,
    required this.onVerify,
    required this.onRemind,
  });

  final AuthController auth;
  final Json broadcast;
  final bool highlighted;
  final bool mutating;
  final void Function(Json target, String decision) onVerify;
  final void Function(Json target) onRemind;

  @override
  Widget build(BuildContext context) {
    final targets = broadcast['targets'] is List
        ? recordsOf(broadcast['targets'])
        : const <Json>[];
    final submitted = (broadcast['submittedCount'] as num?)?.toInt() ?? 0;
    final verified = (broadcast['verifiedCount'] as num?)?.toInt() ?? 0;
    final needsRev = (broadcast['needsRevisionCount'] as num?)?.toInt() ?? 0;
    final overdue = (broadcast['overdueCount'] as num?)?.toInt() ?? 0;
    final unread = (broadcast['unreadCount'] as num?)?.toInt() ?? 0;
    final ack = (broadcast['acknowledgedCount'] as num?)?.toInt() ?? 0;
    final total =
        (broadcast['totalTargets'] as num?)?.toInt() ?? targets.length;
    final requireAttachment = broadcast['requireAttachment'] == true;

    return Card(
      margin: EdgeInsets.zero,
      shape: highlighted
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
              side: const BorderSide(color: AppColors.primary, width: 1.8),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                StatusBadge(
                  _senderRoleLabel(broadcast['senderRole'] as String?),
                  tone: StatusTone.info,
                ),
                StatusBadge(
                  'Đạt $verified/$total',
                  tone: verified == total && total > 0
                      ? StatusTone.success
                      : StatusTone.neutral,
                ),
                if (submitted > 0)
                  StatusBadge(
                    'Chờ duyệt: $submitted',
                    tone: StatusTone.warning,
                  ),
                if (needsRev > 0)
                  StatusBadge('Cần sửa: $needsRev', tone: StatusTone.danger),
                if (overdue > 0)
                  StatusBadge('Quá hạn: $overdue', tone: StatusTone.danger),
                if (ack > 0)
                  StatusBadge('Đã tiếp nhận: $ack', tone: StatusTone.info),
                if (unread > 0)
                  StatusBadge('Chưa xem: $unread', tone: StatusTone.neutral),
                if (requireAttachment)
                  const StatusBadge(
                    'Bắt buộc tệp',
                    tone: StatusTone.warning,
                    icon: Icons.attach_file,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              textOf(broadcast, 'title'),
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              textOf(broadcast, 'instructions'),
              style: const TextStyle(
                fontSize: 13.5,
                color: AppColors.textMuted,
              ),
            ),
            if (broadcast['dueAt'] != null) ...[
              const SizedBox(height: 6),
              Text(
                'Hạn chót: ${displayDate(broadcast['dueAt'])}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMuted,
                ),
              ),
            ],
            if (targets.isNotEmpty) ...[
              const Divider(height: 20),
              for (final target in targets)
                _BroadcastTargetRow(
                  auth: auth,
                  target: target,
                  mutating: mutating,
                  onVerify: (decision) => onVerify(target, decision),
                  onRemind: () => onRemind(target),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BroadcastTargetRow extends StatelessWidget {
  const _BroadcastTargetRow({
    required this.auth,
    required this.target,
    required this.mutating,
    required this.onVerify,
    required this.onRemind,
  });

  final AuthController auth;
  final Json target;
  final bool mutating;
  final void Function(String decision) onVerify;
  final VoidCallback onRemind;

  @override
  Widget build(BuildContext context) {
    final status = textOf(target, 'status', 'UNREAD').toUpperCase();
    final targetId = idOf(target);
    final responseNote = textOf(target, 'responseNote', '');
    final reviewerNote = textOf(target, 'reviewerNote', '');
    final evidenceFileId = (target['evidenceFileId'] as num?)?.toInt();
    final evidenceFileName = textOf(target, 'evidenceFileName', '');
    final linkedTaskId = (target['linkedTaskId'] as num?)?.toInt();
    final projectId = idOf(target, 'projectId');
    final canVerify = status == 'SUBMITTED';
    final canRemind =
        status == 'UNREAD' ||
        status == 'ACKNOWLEDGED' ||
        status == 'NEEDS_REVISION';
    final lastRemindedAt = parseApiUtcTimestamp(target['lastRemindedAt']);
    final remindCooldown =
        lastRemindedAt != null &&
        auth.api.serverNowUtc().difference(lastRemindedAt) <
            const Duration(hours: 12);
    final remainingHours = lastRemindedAt == null
        ? 0
        : (12 - auth.api.serverNowUtc().difference(lastRemindedAt).inHours)
              .clamp(1, 12);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AcademicTokens.radiusControl),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: projectId > 0
                    ? () => Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => SupervisorProjectDetailScreen(
                            auth: auth,
                            projectId: projectId,
                            onChanged: () {},
                          ),
                        ),
                      )
                    : null,
                child: Text(
                  '${textOf(target, 'projectCode', '#$projectId')} · ${textOf(target, 'teamName', textOf(target, 'projectTitle', ''))}${projectId > 0 ? ' ›' : ''}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: projectId > 0 ? AppColors.primary : AppColors.text,
                  ),
                ),
              ),
              StatusBadge(
                _broadcastStatusLabel(status),
                tone: _broadcastStatusTone(status),
              ),
            ],
          ),
          if (responseNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Phản hồi nhóm: $responseNote',
              style: const TextStyle(fontSize: 13, color: AppColors.text),
            ),
          ],
          if (reviewerNote.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Nhận xét GV: $reviewerNote',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textMuted,
              ),
            ),
          ],
          if (evidenceFileId != null && evidenceFileId > 0) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: () => showSafeDocumentPreviewSheet(
                context,
                auth: auth,
                fileName: evidenceFileName.isNotEmpty
                    ? evidenceFileName
                    : 'Tệp minh chứng',
                safePreviewPath: '/api/v1/files/$evidenceFileId/safe-preview',
                binaryDownloadPath: '/api/v1/files/$evidenceFileId/download',
                streamPdfFileId: evidenceFileId,
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.description_outlined,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      evidenceFileName.isNotEmpty
                          ? evidenceFileName
                          : 'Xem tệp minh chứng',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (canVerify) ...[
                FilledButton(
                  key: Key('broadcast-approve-$targetId'),
                  style: ActionIntent.confirm.style,
                  onPressed: mutating ? null : () => onVerify('VERIFIED'),
                  child: const Text('Xác nhận đạt'),
                ),
                OutlinedButton(
                  key: Key('broadcast-revise-$targetId'),
                  onPressed: mutating ? null : () => onVerify('NEEDS_REVISION'),
                  child: const Text('Yêu cầu bổ sung'),
                ),
              ],
              if (canRemind)
                OutlinedButton.icon(
                  key: Key('broadcast-remind-$targetId'),
                  onPressed: mutating || remindCooldown ? null : onRemind,
                  icon: const Icon(
                    Icons.notifications_active_outlined,
                    size: 16,
                  ),
                  label: Text(
                    remindCooldown
                        ? 'Đã nhắc (chờ ~${remainingHours}h)'
                        : 'Nhắc nhở',
                  ),
                ),
              if (linkedTaskId != null && linkedTaskId > 0)
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => TaskDetailScreen(
                        auth: auth,
                        id: linkedTaskId,
                        onChanged: () {},
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.task_alt_outlined, size: 16),
                  label: const Text('Mở công việc liên kết'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// V5.3 Pillar 3 (Project view): Project Supervisor Broadcasts list.
///
/// Backed by:
/// - `GET /api/v1/projects/{projectId}/broadcasts`
/// - `POST /api/v1/projects/{projectId}/broadcasts/{targetId}/acknowledge` (StudentOnly)
/// - `POST /api/v1/projects/{projectId}/broadcasts/{targetId}/respond` (StudentOnly)
class ProjectBroadcastsScreen extends StatefulWidget {
  const ProjectBroadcastsScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.onChanged,
    this.initialBroadcastId,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback? onChanged;
  final int? initialBroadcastId;

  @override
  State<ProjectBroadcastsScreen> createState() =>
      _ProjectBroadcastsScreenState();
}

class _ProjectBroadcastsScreenState extends State<ProjectBroadcastsScreen>
    with SyncBusMixin<ProjectBroadcastsScreen> {
  int _revision = 0;
  bool _mutating = false;
  bool _failed = false;
  String? _notice;
  bool _projectActive = true;
  bool _isStageReviewer = false;

  bool get _isStudent => widget.auth.user?.isStudent ?? false;
  bool get _isLecturer => widget.auth.user?.isLecturer ?? false;

  @override
  Set<SyncTopic> get syncTopics => const {
    SyncTopic.project,
    SyncTopic.tasks,
    SyncTopic.dashboard,
  };

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted) setState(() => _revision++);
  }

  Future<List<Json>> _load() async {
    final results = await Future.wait<Object?>([
      widget.auth.request('/api/v1/projects/${widget.projectId}/broadcasts'),
      widget.auth
          .request('/api/v1/projects/${widget.projectId}')
          .catchError((_) => null),
      if (_isLecturer)
        ProjectRoleContext.resolve(widget.auth, widget.projectId)
      else
        Future<ProjectRoleContext?>.value(null),
    ]);
    final proj = results[1] is Map ? objectOf(results[1]) : null;
    final roleCtx = results[2] as ProjectRoleContext?;
    final st = proj != null ? textOf(proj, 'status', '').toUpperCase() : '';
    if (mounted) {
      setState(() {
        _projectActive = st.isEmpty || st == 'ACTIVE';
        _isStageReviewer = roleCtx?.isStageReviewer ?? false;
      });
    }
    return recordsOf(results[0]);
  }

  Future<void> _acknowledge(Json item) async {
    if (_mutating) return;
    final targetId = idOf(item, 'targetId');
    final hasLinkedTask = (item['linkedTaskId'] as num?) != null;

    List<Json> milestones = const [];
    try {
      final raw = await widget.auth.request(
        '/api/v1/milestones/project/${widget.projectId}',
      );
      milestones = recordsOf(raw);
    } catch (_) {
      milestones = const [];
    }
    if (!mounted) return;

    bool createTask = !hasLinkedTask;
    bool pinWeeklyFocus = !hasLinkedTask;
    final broadcastDue = parseApiUtcTimestamp(item['dueAt']);
    int? selectedMilestoneId;
    for (final m in milestones) {
      final st = textOf(m, 'status', '').toUpperCase();
      if (st == 'COMPLETED' || st == 'CANCELLED') continue;
      final mDue = parseApiUtcTimestamp(m['dueDate'] ?? m['endDate']);
      if (broadcastDue == null || mDue == null || !broadcastDue.isAfter(mDue)) {
        selectedMilestoneId = idOf(m);
        break;
      }
    }

    final body = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
          title: 'Tiếp nhận mốc kiểm tra',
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
                  key: const Key('broadcast-ack-submit-btn'),
                  onPressed: () => Navigator.pop(sheetCtx, <String, dynamic>{
                    'createTask': createTask,
                    'pinWeeklyFocus': createTask && pinWeeklyFocus,
                    if (createTask && selectedMilestoneId != null)
                      'milestoneId': selectedMilestoneId,
                  }),
                  child: const Text('Xác nhận tiếp nhận'),
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                textOf(item, 'title'),
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 8),
              if (!hasLinkedTask) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Tự động tạo Công việc (Task) tương ứng',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Giúp nhóm phân công và đính kèm minh chứng thuận tiện.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  value: createTask,
                  onChanged: (v) => setSheet(() {
                    createTask = v;
                    if (!v) pinWeeklyFocus = false;
                  }),
                ),
                if (createTask) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Ghim luôn vào Trọng tâm tuần',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    value: pinWeeklyFocus,
                    onChanged: (v) => setSheet(() => pinWeeklyFocus = v),
                  ),
                  if (milestones.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      initialValue: selectedMilestoneId,
                      decoration: const InputDecoration(
                        labelText: 'Thuộc Mốc tiến độ',
                      ),
                      items: [
                        for (final m in milestones)
                          DropdownMenuItem<int>(
                            value: idOf(m),
                            child: Text(
                              textOf(m, 'title', 'Mốc #${idOf(m)}'),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setSheet(() => selectedMilestoneId = v),
                    ),
                  ],
                ],
              ] else
                const Text(
                  'Mốc kiểm tra này đã có công việc liên kết. Xác nhận để đánh dấu nhóm đã nắm yêu cầu.',
                  style: TextStyle(fontSize: 13.5, color: AppColors.textMuted),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || body == null) return;

    setState(() {
      _mutating = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/broadcasts/$targetId/acknowledge',
        method: 'POST',
        body: body,
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.tasks,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = body['createTask'] == true
              ? 'Đã tiếp nhận mốc kiểm tra và tạo công việc tương ứng.'
              : 'Đã xác nhận tiếp nhận mốc kiểm tra.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _respond(Json item) async {
    if (_mutating) return;
    final targetId = idOf(item, 'targetId');
    final requireAttachment = item['requireAttachment'] == true;
    final linkedTaskId = (item['linkedTaskId'] as num?)?.toInt();
    final token = textOf(item, 'concurrencyToken', '');

    List<Json> projectFiles = const [];
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/files?page=1&pageSize=40',
      );
      projectFiles = PageData.fromJson(raw).items;
    } catch (_) {
      projectFiles = const [];
    }
    if (!mounted) return;

    int? selectedFileId = (item['evidenceFileId'] as num?)?.toInt();
    bool uploading = false;
    String? formError;

    final payload = await showModalBottomSheet<Json>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: [textOf(item, 'responseNote', '')],
        builder: (sheetCtx, ctrls) {
          final noteCtrl = ctrls[0];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Gửi phản hồi mốc kiểm tra',
              footer: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: uploading
                          ? null
                          : () => Navigator.pop(sheetCtx),
                      child: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      key: const Key('broadcast-respond-submit-btn'),
                      onPressed: uploading
                          ? null
                          : () {
                              final note = noteCtrl.text.trim();
                              if (note.isEmpty || note.length > 2000) {
                                setSheet(
                                  () => formError = 'Vui lòng nhập nội dung phản hồi từ 1 đến 2000 ký tự.',
                                );
                                return;
                              }
                              if (requireAttachment && selectedFileId == null) {
                                setSheet(
                                  () => formError = 'Mốc kiểm tra này bắt buộc đính kèm tệp minh chứng thuộc đồ án.',
                                );
                                return;
                              }
                              Navigator.pop(sheetCtx, <String, dynamic>{
                                'responseNote': note,
                                'evidenceFileId': ?selectedFileId,
                                'concurrencyToken': token,
                              });
                            },
                      child: const Text('Gửi phản hồi'),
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
                    key: const Key('broadcast-respond-note-field'),
                    controller: noteCtrl,
                    maxLength: 2000,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Nội dung phản hồi cho giảng viên *',
                      hintText: 'Tóm tắt những phần nhóm đã hoàn thành và kiểm tra...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          requireAttachment
                              ? 'Tệp minh chứng (bắt buộc)'
                              : 'Tệp minh chứng (tùy chọn)',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        key: const Key('broadcast-respond-upload-btn'),
                        onPressed: uploading
                            ? null
                            : () async {
                                try {
                                  final picked = await FilePicker.pickFile();
                                  if (picked == null || !sheetCtx.mounted) {
                                    return;
                                  }
                                  final size = await picked.length();
                                  final checked =
                                      UploadPolicyHelper.validateProjectFile(
                                        picked.name,
                                        size ?? 0,
                                      );
                                  if (checked.error != null) {
                                    setSheet(() => formError = checked.error);
                                    return;
                                  }
                                  final bytes = await picked.readAsBytes();
                                  if (!sheetCtx.mounted) return;
                                  setSheet(() {
                                    uploading = true;
                                    formError = null;
                                  });
                                  final hasTask =
                                      linkedTaskId != null && linkedTaskId > 0;
                                  if (!hasTask) {
                                    setSheet(
                                      () => formError = 'Cần chọn "Tiếp nhận -> Tạo công việc" trước để tải tệp mới trực tiếp, hoặc chọn tệp có sẵn bên dưới.',
                                    );
                                    return;
                                  }
                                  final created = await widget.auth.request(
                                    '/api/v1/files',
                                    method: 'POST',
                                    body: {
                                      'ParentType': 'TASK',
                                      'ParentId': '$linkedTaskId',
                                    },
                                    upload: ApiUpload(
                                      picked.name,
                                      bytes,
                                      field: 'File',
                                      contentType: checked.mimeType!,
                                    ),
                                  );
                                  if (!sheetCtx.mounted) return;
                                  final newFile = objectOf(created);
                                  final newId = idOf(newFile);
                                  setSheet(() {
                                    if (newId > 0) {
                                      projectFiles = [newFile, ...projectFiles];
                                      selectedFileId = newId;
                                    }
                                    uploading = false;
                                  });
                                } catch (err) {
                                  if (sheetCtx.mounted) {
                                    setSheet(() {
                                      formError = errorText(err);
                                      uploading = false;
                                    });
                                  }
                                }
                              },
                        icon: const Icon(Icons.upload_file_outlined, size: 16),
                        label: Text(
                          uploading ? 'Đang tải...' : 'Đính kèm minh chứng',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (projectFiles.isEmpty)
                    const Text(
                      'Chưa có tệp nào trong kho tài liệu đồ án. Bạn có thể tải tệp lên một Công việc/Báo cáo hoặc chọn "Tiếp nhận -> Tạo công việc" trước để tải trực tiếp.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    )
                  else
                    DropdownButtonFormField<int?>(
                      key: const Key('broadcast-evidence-dropdown'),
                      initialValue:
                          projectFiles.any((f) => idOf(f) == selectedFileId)
                          ? selectedFileId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Chọn tệp trong đồ án',
                      ),
                      items: [
                        if (!requireAttachment)
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Không đính kèm tệp'),
                          ),
                        for (final f in projectFiles)
                          DropdownMenuItem<int?>(
                            value: idOf(f),
                            child: Text(
                              textOf(f, 'fileName', 'Tệp #${idOf(f)}'),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setSheet(() => selectedFileId = v),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || payload == null) return;

    setState(() {
      _mutating = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/broadcasts/$targetId/respond',
        method: 'POST',
        body: payload,
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã gửi phản hồi mốc kiểm tra tới giảng viên.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        final shouldReload = error is ApiException && error.requiresReload;
        setState(() {
          _failed = true;
          _notice = shouldReload
              ? 'Dữ liệu vừa được cập nhật ở thiết bị khác — đã tải lại bản mới nhất.'
              : errorText(error);
          if (shouldReload) _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mốc kiểm tra chung'),
        actions: [
          if (_isLecturer && !_isStageReviewer)
            TextButton(
              onPressed: () => Navigator.push(
                context,
                AppPageRoute<void>(
                  builder: (_) => LecturerBroadcastsScreen(
                    auth: widget.auth,
                    onChanged: widget.onChanged,
                  ),
                ),
              ),
              child: const Text('Quản lý tất cả'),
            ),
        ],
      ),
      body: RemotePage<List<Json>>(
        key: ValueKey(_revision),
        title: 'Mốc kiểm tra chung',
        showHeading: false,
        load: _load,
        content: (context, items, refresh) {
          return [
            if (_notice != null) ...[
              AcademicNotice(
                message: _notice!,
                tone: _failed ? NoticeTone.problem : NoticeTone.info,
              ),
              const SizedBox(height: 12),
            ],
            if (items.isEmpty)
              const EmptyStateCard(
                icon: Icons.campaign_outlined,
                title: 'Chưa có mốc kiểm tra chung nào',
                subtitle: 'Khi GVHD Chính hoặc Cố vấn chuyên ngành gửi mốc kiểm tra chung, mục này sẽ hiển thị tại đây.',
              )
            else
              for (final item in items) ...[
                _ProjectBroadcastCard(
                  auth: widget.auth,
                  projectId: widget.projectId,
                  item: item,
                  highlighted:
                      widget.initialBroadcastId != null &&
                      (idOf(item, 'broadcastId') == widget.initialBroadcastId ||
                          idOf(item, 'targetId') == widget.initialBroadcastId ||
                          idOf(item) == widget.initialBroadcastId),
                  isStudent: _isStudent && _projectActive,
                  mutating: _mutating,
                  onAcknowledge: () => _acknowledge(item),
                  onRespond: () => _respond(item),
                ),
                const SizedBox(height: 12),
              ],
          ];
        },
      ),
    );
  }
}

class _ProjectBroadcastCard extends StatelessWidget {
  const _ProjectBroadcastCard({
    required this.auth,
    required this.projectId,
    required this.item,
    this.highlighted = false,
    required this.isStudent,
    required this.mutating,
    required this.onAcknowledge,
    required this.onRespond,
  });

  final AuthController auth;
  final int projectId;
  final Json item;
  final bool highlighted;
  final bool isStudent;
  final bool mutating;
  final VoidCallback onAcknowledge;
  final VoidCallback onRespond;

  @override
  Widget build(BuildContext context) {
    final targetId = idOf(item, 'targetId');
    final status = textOf(item, 'status', 'UNREAD').toUpperCase();
    final requireAttachment = item['requireAttachment'] == true;
    final reviewerNote = textOf(item, 'reviewerNote', '');
    final responseNote = textOf(item, 'responseNote', '');
    final evidenceFileId = (item['evidenceFileId'] as num?)?.toInt();
    final evidenceFileName = textOf(item, 'evidenceFileName', '');
    final linkedTaskId = (item['linkedTaskId'] as num?)?.toInt();
    final canAcknowledge =
        isStudent &&
        (status == 'UNREAD' || (linkedTaskId == null && status != 'VERIFIED'));
    final canRespond =
        isStudent && status != 'SUBMITTED' && status != 'VERIFIED';

    return Card(
      margin: EdgeInsets.zero,
      shape: highlighted
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AcademicTokens.radiusCard),
              side: const BorderSide(color: AppColors.primary, width: 1.8),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                StatusBadge(
                  _broadcastStatusLabel(status, forStudent: true),
                  tone: _broadcastStatusTone(status),
                ),
                StatusBadge(
                  _senderRoleLabel(item['senderRole'] as String?),
                  tone: StatusTone.info,
                ),
                if (requireAttachment)
                  const StatusBadge(
                    'Bắt buộc tệp',
                    tone: StatusTone.warning,
                    icon: Icons.attach_file,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              textOf(item, 'title'),
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${textOf(item, 'lecturerName', 'Giảng viên')}${item['dueAt'] != null ? ' · Hạn ${displayDate(item['dueAt'])}' : ''}',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              textOf(item, 'instructions'),
              style: const TextStyle(fontSize: 13.5, color: AppColors.text),
            ),
            if (reviewerNote.isNotEmpty) ...[
              const SizedBox(height: 10),
              AcademicNotice(
                message: 'Nhận xét giảng viên: $reviewerNote',
                tone: status == 'NEEDS_REVISION'
                    ? NoticeTone.problem
                    : NoticeTone.info,
              ),
            ],
            if (responseNote.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Phản hồi đã gửi: $responseNote',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
              ),
            ],
            if (evidenceFileId != null && evidenceFileId > 0) ...[
              const SizedBox(height: 8),
              InkWell(
                onTap: () => showSafeDocumentPreviewSheet(
                  context,
                  auth: auth,
                  fileName: evidenceFileName.isNotEmpty
                      ? evidenceFileName
                      : 'Minh chứng #$evidenceFileId',
                  safePreviewPath: '/api/v1/files/$evidenceFileId/safe-preview',
                  binaryDownloadPath: '/api/v1/files/$evidenceFileId/download',
                  streamPdfFileId: evidenceFileId,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.description_outlined,
                      size: 16,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        evidenceFileName.isNotEmpty
                            ? evidenceFileName
                            : 'Xem tệp minh chứng',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (canAcknowledge || canRespond || linkedTaskId != null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (canAcknowledge)
                    OutlinedButton.icon(
                      key: Key('broadcast-ack-$targetId'),
                      onPressed: mutating ? null : onAcknowledge,
                      icon: const Icon(Icons.done_all_outlined, size: 16),
                      label: const Text('Tiếp nhận'),
                    ),
                  if (canRespond)
                    FilledButton.icon(
                      key: Key('broadcast-respond-$targetId'),
                      onPressed: mutating ? null : onRespond,
                      icon: const Icon(Icons.send_outlined, size: 16),
                      label: Text(
                        status == 'NEEDS_REVISION'
                            ? 'Gửi lại phản hồi'
                            : 'Gửi phản hồi',
                      ),
                    ),
                  if (linkedTaskId != null && linkedTaskId > 0)
                    TextButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => TaskDetailScreen(
                            auth: auth,
                            id: linkedTaskId,
                            onChanged: () {},
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.task_alt_outlined, size: 16),
                      label: const Text('Mở công việc liên kết'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
