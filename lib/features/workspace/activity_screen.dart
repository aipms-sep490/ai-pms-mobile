import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/push/device_notification_coordinator.dart';
import '../../core/push/native_notification_bridge.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/impact_diff_sheet.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/paged_records.dart';
import '../../ui/remote_page.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../ai/ai_screen.dart';
import '../gates_final/document_annotations_sheet.dart';
import '../meetings/meeting_ai_copilot_screen.dart';
import '../meetings/meeting_editor_screen.dart';
import '../meetings/video_meeting_screen.dart';
import '../meetings/video_presence_sheet.dart';
import 'project_quick_actions_screen.dart';
import 'report_editor_screen.dart';
import 'weekly_focus_screen.dart';
import 'workspace_models.dart';

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.meetings,
    required this.onChanged,
  });
  final AuthController auth;
  final int projectId;
  final bool meetings;
  final VoidCallback onChanged;
  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  String _status = '';
  String _search = '';
  String _reportType = '';
  String _deliveryMode = '';
  bool _lateOnly = false;
  DateTime? _fromDate;
  DateTime? _toDate;
  int _revision = 0;
  ProjectRoleContext? _roleCtx;

  int get _extraFilterCount =>
      (_search.isNotEmpty ? 1 : 0) +
      (_reportType.isNotEmpty ? 1 : 0) +
      (_deliveryMode.isNotEmpty ? 1 : 0) +
      (_lateOnly ? 1 : 0) +
      (_fromDate != null ? 1 : 0) +
      (_toDate != null ? 1 : 0);

  Future<void> _openFilterSheet() async {
    var draftSearch = _search;
    var draftType = _reportType;
    var draftMode = _deliveryMode;
    var draftLateOnly = _lateOnly;
    var draftFrom = _fromDate;
    var draftTo = _toDate;
    final searchCtrl = TextEditingController(text: _search);
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
          title: widget.meetings ? 'Lọc lịch họp' : 'Lọc báo cáo tiến độ',
          footer: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    setState(() {
                      _search = '';
                      _reportType = '';
                      _deliveryMode = '';
                      _lateOnly = false;
                      _fromDate = null;
                      _toDate = null;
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
                      _reportType = draftType;
                      _deliveryMode = draftMode;
                      _lateOnly = draftLateOnly;
                      _fromDate = draftFrom;
                      _toDate = draftTo;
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
                controller: searchCtrl,
                decoration: InputDecoration(
                  labelText: widget.meetings
                      ? 'Tìm tiêu đề / địa điểm cuộc họp'
                      : 'Tìm theo người nộp hoặc nội dung kỳ',
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (v) => draftSearch = v,
              ),
              const SizedBox(height: 12),
              if (widget.meetings) ...[
                const Text(
                  'Hình thức tổ chức',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final entry in const {
                      '': 'Tất cả',
                      'REMOTE': 'Trực tuyến',
                      'ONSITE': 'Trực tiếp',
                      'HYBRID': 'Kết hợp',
                    }.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: draftMode == entry.key,
                        onSelected: (_) =>
                            setSheet(() => draftMode = entry.key),
                      ),
                  ],
                ),
              ] else ...[
                const Text(
                  'Loại báo cáo',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final entry in const {
                      '': 'Tất cả',
                      'WEEKLY': 'Báo cáo tuần',
                      'MONTHLY': 'Báo cáo tháng',
                    }.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: draftType == entry.key,
                        onSelected: (_) =>
                            setSheet(() => draftType = entry.key),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Chỉ hiện báo cáo nộp muộn'),
                  value: draftLateOnly,
                  onChanged: (v) => setSheet(() => draftLateOnly = v),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: sheetCtx,
                        initialDate: draftFrom ?? DateTime.now(),
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null && sheetCtx.mounted) {
                        setSheet(() => draftFrom = picked);
                      }
                    },
                    icon: const Icon(Icons.date_range_outlined, size: 17),
                    label: Text(
                      draftFrom == null
                          ? 'Từ ngày'
                          : 'Từ ${draftFrom!.day}/${draftFrom!.month}/${draftFrom!.year}',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: sheetCtx,
                        initialDate: draftTo ?? DateTime.now(),
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null && sheetCtx.mounted) {
                        setSheet(() => draftTo = picked);
                      }
                    },
                    icon: const Icon(Icons.event_outlined, size: 17),
                    label: Text(
                      draftTo == null
                          ? 'Đến ngày'
                          : 'Đến ${draftTo!.day}/${draftTo!.month}/${draftTo!.year}',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    searchCtrl.dispose();
  }

  bool _matchesRow(Json row) {
    if (_search.isNotEmpty) {
      final q = _search.toLowerCase();
      final hay = widget.meetings
          ? '${textOf(row, 'title', '')} ${textOf(row, 'location', '')} ${textOf(row, 'agenda', '')}'
                .toLowerCase()
          : '${textOf(row, 'submittedByName', '')} ${textOf(row, 'summary', '')} ${textOf(row, 'reportType', '')}'
                .toLowerCase();
      if (!hay.contains(q)) return false;
    }
    if (widget.meetings) {
      if (_deliveryMode.isNotEmpty &&
          textOf(row, 'meetingDeliveryMode', '').toUpperCase() !=
              _deliveryMode) {
        return false;
      }
    } else {
      if (_reportType.isNotEmpty &&
          textOf(row, 'reportType', '').toUpperCase() != _reportType) {
        return false;
      }
      if (_lateOnly && row['isLate'] != true) return false;
    }
    if (_fromDate != null || _toDate != null) {
      final raw = widget.meetings ? row['startAt'] : row['periodStart'];
      final dt = parseApiUtcTimestamp(raw)?.toLocal();
      if (dt != null) {
        if (_fromDate != null &&
            dt.isBefore(
              DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day),
            )) {
          return false;
        }
        if (_toDate != null &&
            dt.isAfter(
              DateTime(_toDate!.year, _toDate!.month, _toDate!.day, 23, 59, 59),
            )) {
          return false;
        }
      }
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    if (widget.meetings && widget.projectId > 0) {
      _resolveRole();
    }
  }

  Future<void> _resolveRole() async {
    final ctx = await ProjectRoleContext.resolve(widget.auth, widget.projectId);
    if (mounted) setState(() => _roleCtx = ctx);
  }

  Future<void> _createReport() async {
    final result = await Navigator.push<Json>(
      context,
      AppPageRoute(
        builder: (_) =>
            ReportEditorScreen(auth: widget.auth, projectId: widget.projectId),
      ),
    );
    if (!mounted) return;
    if (result != null) {
      widget.onChanged();
      setState(() => _revision++);
    }
  }

  Future<void> _createMeeting() async {
    final result = await Navigator.push<Json>(
      context,
      AppPageRoute(
        builder: (_) =>
            MeetingEditorScreen(auth: widget.auth, projectId: widget.projectId),
      ),
    );
    if (!mounted) return;
    if (result != null) {
      widget.onChanged();
      setState(() => _revision++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCreateReport =
        !widget.meetings && (widget.auth.user?.isStudent ?? false);
    final role = _roleCtx;
    final hasResolvedAuthority =
        role != null &&
        (role.teamMembers.isNotEmpty ||
            role.isPrimarySupervisor ||
            role.isDisciplineMentor ||
            role.isStageReviewer ||
            role.isDepartmentStaff);
    final canCreateMeeting =
        widget.meetings &&
        (hasResolvedAuthority
            ? role.canManageMeetings
            : ((widget.auth.user?.isStudent ?? false) ||
                  (widget.auth.user?.isLecturer ?? false)));
    return PagedRecords(
      auth: widget.auth,
      revision: _revision,
      path:
          '/api/v1/projects/${widget.projectId}/${widget.meetings ? 'meetings' : 'progress-reports'}${_status.isEmpty ? '' : '?status=$_status'}',
      title: widget.meetings ? 'Lịch họp' : 'Báo cáo & phản hồi',
      showHeading: false,
      emptyText: widget.meetings ? 'Không có lịch họp phù hợp.' : 'Chưa có báo cáo phù hợp. Bạn có thể tạo báo cáo tiến độ gọn ngay trên ứng dụng.',
      leading: [
        if (canCreateMeeting || canCreateReport) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (canCreateMeeting)
                FilledButton.icon(
                  key: const Key('create-meeting-btn'),
                  onPressed: _createMeeting,
                  icon: const Icon(Icons.add_circle_outline),
                  label: const Text('Tạo lịch họp'),
                ),
              if (canCreateReport)
                FilledButton.icon(
                  key: const Key('create-progress-report-btn'),
                  onPressed: _createReport,
                  icon: const Icon(Icons.edit_note_outlined),
                  label: const Text('Soạn báo cáo gọn'),
                ),
              OutlinedButton.icon(
                key: Key(
                  widget.meetings
                      ? 'meetings-filter-btn'
                      : 'reports-filter-btn',
                ),
                onPressed: _openFilterSheet,
                icon: const Icon(Icons.tune_outlined, size: 18),
                label: Text(
                  _extraFilterCount > 0 ? 'Lọc ($_extraFilterCount)' : 'Lọc',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ] else ...[
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              key: Key(
                widget.meetings ? 'meetings-filter-btn' : 'reports-filter-btn',
              ),
              onPressed: _openFilterSheet,
              icon: const Icon(Icons.tune_outlined, size: 18),
              label: Text(
                _extraFilterCount > 0 ? 'Lọc ($_extraFilterCount)' : 'Lọc',
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        HorizontalChoices(
          children: [
            for (final entry
                in (widget.meetings
                        ? const {
                            '': 'Tất cả',
                            'SCHEDULED': 'Đã lên lịch',
                            'COMPLETED': 'Đã kết thúc',
                            'CANCELLED': 'Đã hủy',
                          }
                        : {
                            '': 'Tất cả',
                            if (widget.auth.user?.isStudent ?? false)
                              'DRAFT': 'Bản nháp',
                            'SUBMITTED': 'Đã nộp',
                            'REVIEWED': 'Đã phản hồi',
                          })
                    .entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _status == entry.key,
                onSelected: (_) => setState(() => _status = entry.key),
              ),
          ],
        ),
        const SizedBox(height: 16),
      ],
      filter: _extraFilterCount > 0 ? _matchesRow : null,
      item: (context, row, refresh) {
        final meetingTime = widget.meetings
            ? parseApiUtcTimestamp(row['startAt'])?.toLocal()
            : null;
        final isLate = !widget.meetings && row['isLate'] == true;
        final attCount = (row['attachmentCount'] as num?)?.toInt() ?? 0;
        final reportMetaParts = <String>[
          textOf(row, 'submittedByName'),
          'Đến ${displayDate(row['periodEnd'])}',
          if (row['submittedAt'] != null)
            'Nộp ${displayDate(row['submittedAt'])}',
          if (row['dueAt'] != null && row['submittedAt'] == null)
            'Hạn ${displayDate(row['dueAt'])}',
          if (attCount > 0) '$attCount tệp',
        ];
        final deliveryModeRaw = widget.meetings
            ? textOf(row, 'meetingDeliveryMode', '').toUpperCase()
            : '';
        final modeLabel = switch (deliveryModeRaw) {
          'ONSITE' => 'Trực tiếp',
          'HYBRID' => 'Kết hợp',
          'REMOTE' => 'Trực tuyến',
          _ => '',
        };
        return RecordTile(
          title: widget.meetings
              ? humanizeDisplayText(textOf(row, 'title'))
              : '${statusText(row['reportType'])} · ${displayDate(row['periodStart'])}',
          leadingWidget: meetingTime == null
              ? null
              : DateBadge(
                  day: meetingTime.day.toString().padLeft(2, '0'),
                  month: 'Th${meetingTime.month}',
                  urgent: row['status'] == 'CANCELLED',
                ),
          badge: statusText(row['status']),
          badgeTone: StatusBadge.toneForStatus(row['status'] as String?),
          secondaryBadge: isLate
              ? 'Nộp muộn'
              : (modeLabel.isNotEmpty ? modeLabel : null),
          secondaryBadgeTone: isLate ? StatusTone.danger : StatusTone.info,
          subtitle: widget.meetings
              ? [
                  displayDate(row['startAt']),
                  if (textOf(row, 'location', '').isNotEmpty)
                    textOf(row, 'location'),
                ].join(' · ')
              : reportMetaParts.join(' · '),
          icon: widget.meetings
              ? Icons.event_outlined
              : Icons.fact_check_outlined,
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => widget.meetings
                    ? MeetingDetailScreen(
                        auth: widget.auth,
                        id: idOf(row),
                        onChanged: widget.onChanged,
                      )
                    : ReportDetailScreen(
                        auth: widget.auth,
                        id: idOf(row),
                        onChanged: widget.onChanged,
                      ),
              ),
            );
            if (mounted) await refresh();
          },
        );
      },
    );
  }
}

class MeetingDetailScreen extends StatefulWidget {
  const MeetingDetailScreen({
    super.key,
    required this.auth,
    required this.id,
    required this.onChanged,
  });
  final AuthController auth;
  final int id;
  final VoidCallback onChanged;
  @override
  State<MeetingDetailScreen> createState() => _MeetingDetailScreenState();
}

class _MeetingDetailScreenState extends State<MeetingDetailScreen> {
  final _feedbackCtrl = TextEditingController();
  int _revision = 0;
  bool _saving = false;
  String? _message;
  bool _failed = false;
  bool _choosingRsvp = false;

  @override
  void dispose() {
    _feedbackCtrl.dispose();
    super.dispose();
  }

  Future<void> _chooseRsvp(Json mine) async {
    if (_saving || _choosingRsvp) return;
    setState(() => _choosingRsvp = true);
    try {
      final selected = await showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        builder: (sheet) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Phản hồi tham gia',
                    style: Theme.of(sheet).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  for (final entry in const {
                    'ACCEPTED': 'Tham gia',
                    'TENTATIVE': 'Chưa chắc',
                    'DECLINED': 'Từ chối',
                  }.entries)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.value),
                      trailing: mine['status'] == entry.key
                          ? const Icon(Icons.check_circle_outline)
                          : null,
                      onTap: mine['status'] == entry.key
                          ? null
                          : () => Navigator.pop(sheet, entry.key),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      if (mounted && selected != null) await _respond(mine, selected);
    } finally {
      if (mounted) setState(() => _choosingRsvp = false);
    }
  }

  Future<(Json, Json, Json, List<Json>, ProjectRoleContext)> _load() async {
    final meeting = await widget.auth.getJson('/api/v1/meetings/${widget.id}');
    final projectId = idOf(meeting, 'projectId');
    final data = await Future.wait<Object?>([
      widget.auth.getJson('/api/v1/meetings/${widget.id}/collaboration'),
      widget.auth.getJson('/api/v1/projects/$projectId'),
      widget.auth
          .request('/api/v1/meetings/${widget.id}/decisions?page=1&pageSize=20')
          .catchError((_) => null),
    ]);
    final collaboration = objectOf(data[0]);
    final project = objectOf(data[1]);
    final roleContext = await ProjectRoleContext.resolve(
      widget.auth,
      projectId,
      project: project,
    ).catchError((_) => ProjectRoleContext(projectId: projectId));
    final participants = recordsOf(meeting['participants']);
    recordsOf(meeting['feedbacks']);
    final myRsvp = collaboration['myRsvp'] != null
        ? objectOf(collaboration['myRsvp'])
        : null;
    final selfUid = widget.auth.user?.id;
    if (selfUid != null) {
      var myAttendedOrDeclined =
          textOf(myRsvp ?? const {}, 'status', '').toUpperCase() == 'DECLINED';
      for (final p in participants) {
        if ((p['userId'] as num?)?.toInt() != selfUid) continue;
        final att = textOf(p, 'attendanceStatus', '').trim().toUpperCase();
        final rsvp = textOf(p, 'rsvpStatus', '').trim().toUpperCase();
        if (att == 'ATTENDED' ||
            att == 'PRESENT' ||
            att == 'JOINED' ||
            rsvp == 'DECLINED') {
          myAttendedOrDeclined = true;
          break;
        }
      }
      if (myAttendedOrDeclined) {
        unawaited(
          DeviceNotificationCoordinator.activeInstance?.markMeetingAttended(
            widget.id,
            attended: true,
          ),
        );
      }
    }
    final rawDecisions = data[2];
    final decisions = rawDecisions is Json && rawDecisions['items'] is List
        ? recordsOf(rawDecisions['items'])
        : rawDecisions is List
        ? recordsOf(rawDecisions)
        : const <Json>[];
    return (meeting, collaboration, project, decisions, roleContext);
  }

  Future<void> _lockMeetingNotes(Json meeting, Json collaboration) async {
    if (_saving) return;
    final token = textOf(
      meeting,
      'concurrencyToken',
      textOf(collaboration, 'concurrencyToken', ''),
    );
    final decision = await showImpactDiffSheet(
      context,
      title: 'Xác nhận & Khóa biên bản họp?',
      summary: 'Sau khi khóa, biên bản cuộc họp này sẽ trở thành tài liệu xác nhận chính thức và không thể chỉnh sửa.',
      beforeLabel: 'Chưa khóa biên bản',
      afterLabel: 'Biên bản đã khóa (LOCKED)',
      consequences: const [
        'Biên bản và các quyết định ghi nhận trong cuộc họp được khóa cố định.',
        'Nhóm sinh viên vẫn có thể xem lại biên bản và danh sách quyết định.',
      ],
      confirmLabel: 'Khóa biên bản',
      confirmIntent: ActionIntent.confirm,
    );
    if (!mounted || decision == null || !decision.confirmed) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/meetings/${widget.id}/notes/lock',
        method: 'POST',
        body: {'concurrencyToken': token},
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: idOf(meeting, 'projectId'));
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã xác nhận và khóa biên bản cuộc họp.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
          _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _unlockMeetingNotes(Json meeting, Json collaboration) async {
    if (_saving) return;
    final token = textOf(
      meeting,
      'concurrencyToken',
      textOf(collaboration, 'concurrencyToken', ''),
    );
    String? formError;
    final reason = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: const [''],
        builder: (sheetCtx, ctrls) {
          final ctrl = ctrls[0];
          return StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Mở khóa biên bản họp',
              subtitle: 'Nêu rõ lý do mở khóa (tối thiểu 10 ký tự) để lưu lịch sử đối chiếu.',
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
                      key: const Key('unlock-meeting-notes-confirm-btn'),
                      style: ActionIntent.danger.style,
                      onPressed: () {
                        final text = ctrl.text.trim();
                        if (text.length < 10) {
                          setSheet(
                            () => formError =
                                'Vui lòng nhập lý do tối thiểu 10 ký tự.',
                          );
                          return;
                        }
                        Navigator.pop(sheetCtx, text);
                      },
                      child: const Text('Mở khóa biên bản'),
                    ),
                  ),
                ],
              ),
              child: TextField(
                key: const Key('unlock-meeting-notes-reason-field'),
                controller: ctrl,
                minLines: 2,
                maxLines: 4,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: 'Lý do mở khóa *',
                  hintText:
                      'Ví dụ: Cần bổ sung quyết định điều chỉnh phạm vi...',
                  errorText: formError,
                ),
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || reason == null) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/meetings/${widget.id}/notes/unlock',
        method: 'POST',
        body: {'concurrencyToken': token, 'reason': reason},
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: idOf(meeting, 'projectId'));
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã mở khóa biên bản cuộc họp.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
          _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addParticipantSheet(
    Json meeting,
    List<Json> existingParticipants,
    ProjectRoleContext roleContext,
  ) async {
    if (_saving) return;
    final existingIds = existingParticipants
        .map((p) => (p['userId'] as num?)?.toInt() ?? 0)
        .toSet();
    final candidates = <Json>[];
    final seen = <int>{};
    for (final m in roleContext.teamMembers) {
      final uid = (m['userId'] as num?)?.toInt() ?? idOf(m);
      if (uid > 0 && !existingIds.contains(uid) && seen.add(uid)) {
        candidates.add({
          'userId': uid,
          'fullName': textOf(
            m,
            'fullName',
            textOf(m, 'studentName', 'Thành viên #$uid'),
          ),
          'role': m['isLeader'] == true ? 'Trưởng nhóm' : 'Thành viên',
        });
      }
    }
    final rawSup = await widget.auth
        .request(
          '/api/v1/projects/${idOf(meeting, 'projectId')}/supervisor-assignments',
        )
        .catchError((_) => null);
    final sups = rawSup is List
        ? recordsOf(rawSup)
        : rawSup is Json && rawSup['items'] is List
        ? recordsOf(rawSup['items'])
        : const <Json>[];
    for (final sup in sups) {
      if (textOf(sup, 'status', 'ACTIVE').toUpperCase() == 'RELEASED') {
        continue;
      }
      final uid =
          (sup['supervisorId'] as num?)?.toInt() ??
          (sup['userId'] as num?)?.toInt() ??
          0;
      if (uid > 0 && !existingIds.contains(uid) && seen.add(uid)) {
        candidates.add({
          'userId': uid,
          'fullName': textOf(
            sup,
            'supervisorName',
            textOf(sup, 'fullName', 'Giảng viên #$uid'),
          ),
          'role': 'Giảng viên hướng dẫn',
        });
      }
    }
    if (!mounted) return;
    if (candidates.isEmpty) {
      if (mounted) {
        showAppFeedbackSnackBar(
          context,
          'Tất cả thành viên và giảng viên của đồ án đều đã có trong danh sách tham gia.',
          tone: NoticeTone.info,
        );
      }
      return;
    }
    final pickedUid = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => KeyboardSafeSheet(
        title: 'Thêm người tham gia họp',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final c in candidates)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: InitialsAvatar(name: textOf(c, 'fullName'), size: 36),
                title: Text(textOf(c, 'fullName')),
                subtitle: Text(textOf(c, 'role')),
                trailing: const Icon(Icons.person_add_alt_1_outlined),
                onTap: () =>
                    Navigator.pop(sheetCtx, (c['userId'] as num).toInt()),
              ),
          ],
        ),
      ),
    );
    if (!mounted || pickedUid == null) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/meetings/${widget.id}/participants',
        method: 'POST',
        body: {'userId': pickedUid, 'attendanceStatus': 'INVITED'},
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã thêm người tham gia vào lịch họp.';
          _revision++;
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
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeParticipant(int userId, String fullName) async {
    if (_saving || userId <= 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Gỡ người tham gia?'),
        content: Text('Gỡ "$fullName" khỏi danh sách cuộc họp này?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: ActionIntent.danger.style,
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Gỡ'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/meetings/${widget.id}/participants/$userId',
        method: 'DELETE',
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã gỡ "$fullName" khỏi lịch họp.';
          _revision++;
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
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _recordDecision(Json meeting, Json collaboration) async {
    if (_saving) return;
    String? validationError;
    final content = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => TextControllerScope(
        initialValues: const [''],
        builder: (sheetCtx, ctrls) {
          final ctrl = ctrls[0];
          return StatefulBuilder(
            builder: (sheetCtx, update) => KeyboardSafeSheet(
              title: 'Ghi nhận quyết định họp',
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
                      onPressed: () {
                        final text = ctrl.text.trim();
                        if (text.isEmpty) {
                          update(
                            () => validationError = 'Nhập nội dung quyết định.',
                          );
                          return;
                        }
                        Navigator.pop(sheetCtx, text);
                      },
                      child: const Text('Lưu quyết định'),
                    ),
                  ),
                ],
              ),
              child: TextField(
                controller: ctrl,
                minLines: 2,
                maxLines: 5,
                maxLength: 4000,
                decoration: InputDecoration(
                  labelText: 'Nội dung quyết định (lưu lịch sử bất biến)',
                  hintText:
                      'Ví dụ: Chốt đổi kiến trúc cache sang Redis cho Sprint 3',
                  errorText: validationError,
                ),
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || content == null) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final token = textOf(
        meeting,
        'concurrencyToken',
        textOf(collaboration, 'concurrencyToken', ''),
      );
      await widget.auth.request(
        '/api/v1/meetings/${widget.id}/decisions',
        method: 'POST',
        body: {'content': content, 'concurrencyToken': token},
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.project,
      }, projectId: idOf(meeting, 'projectId'));
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã ghi nhận quyết định vào nhật ký cuộc họp.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
          if (error is ApiException && error.requiresReload) {
            _revision++;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _showNotesHistory() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SizedBox(
        height: MediaQuery.sizeOf(sheet).height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Lịch sử phiên bản biên bản',
                      style: Theme.of(sheet).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.pop(sheet),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: PagedRecords(
                auth: widget.auth,
                title: 'Lịch sử biên bản',
                showHeading: false,
                path: '/api/v1/meetings/${widget.id}/notes/history',
                emptyText: 'Chưa có phiên bản biên bản nào được lưu.',
                item: (context, ver, _) {
                  final isLocked =
                      ver['isLocked'] == true || ver['lockedAt'] != null;
                  final authorName = textOf(
                    ver,
                    'changedByName',
                    textOf(ver, 'editedByName', ''),
                  );
                  final changedById = (ver['changedBy'] as num?)?.toInt();
                  final displayAuthor = authorName.isNotEmpty
                      ? authorName
                      : (changedById != null && changedById > 0
                            ? 'Người dùng #$changedById'
                            : '');
                  final whenRaw =
                      ver['changedAt'] ?? ver['createdAt'] ?? ver['editedAt'];
                  return RecordTile(
                    title:
                        'Phiên bản v${ver['versionNumber'] ?? ver['version'] ?? 1}',
                    icon: Icons.history_outlined,
                    badge: isLocked ? 'Đã khóa' : null,
                    badgeTone: StatusTone.success,
                    subtitle: [
                      if (displayAuthor.isNotEmpty) 'Người sửa: $displayAuthor',
                      if (whenRaw != null) displayDate(whenRaw),
                      if (textOf(ver, 'meetingNotes', '').isNotEmpty)
                        'Ghi chú: ${textOf(ver, 'meetingNotes')}',
                      if (textOf(ver, 'minutes', '').isNotEmpty &&
                          textOf(ver, 'minutes', '').trim() !=
                              textOf(ver, 'meetingNotes', '').trim())
                        'Biên bản: ${textOf(ver, 'minutes')}',
                      if (textOf(ver, 'decisions', '').isNotEmpty)
                        'Quyết định: ${textOf(ver, 'decisions')}',
                      if (textOf(ver, 'blockers', '').isNotEmpty)
                        'Vướng mắc: ${textOf(ver, 'blockers')}',
                    ].join('\n'),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _respond(Json mine, String status) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/meetings/${widget.id}/rsvp',
        method: 'PUT',
        body: {
          'status': status,
          'concurrencyToken': textOf(mine, 'concurrencyToken', ''),
        },
      );
      widget.onChanged();
      if (status.toUpperCase() == 'DECLINED') {
        unawaited(
          DeviceNotificationCoordinator.activeInstance?.markMeetingAttended(
            widget.id,
            attended: true,
          ),
        );
      } else if (status.toUpperCase() == 'ACCEPTED') {
        unawaited(
          DeviceNotificationCoordinator.activeInstance?.markMeetingAttended(
            widget.id,
            attended: false,
          ),
        );
      }
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.calendar,
        SyncTopic.dashboard,
      });
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã cập nhật phản hồi tham gia.';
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
          _revision++;
        });
      }
    }
  }

  Future<void> _submitMeetingFeedback(Json meeting) async {
    final text = _feedbackCtrl.text.trim();
    if (_saving) return;
    if (text.isEmpty) {
      setState(() {
        _failed = true;
        _message = 'Nhập nội dung nhận xét trước khi gửi.';
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final token = meeting['concurrencyToken'] as String?;
      final query = token == null || token.isEmpty
          ? ''
          : '?${Uri(queryParameters: {'concurrencyToken': token}).query}';
      await widget.auth.request(
        '/api/v1/meetings/${widget.id}/feedback$query',
        method: 'POST',
        body: {'feedbackText': text},
      );
      _feedbackCtrl.clear();
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: idOf(meeting, 'projectId'));
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã gửi nhận xét cuộc họp.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
          if (error is ApiException && error.requiresReload) {
            _revision++;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveNotes(Json meeting, {String? minutesOverride}) async {
    if (_saving) return;
    Json? payload;
    if (minutesOverride != null) {
      final existingNotes = textOf(meeting, 'meetingNotes', '').trim();
      payload = {
        'meetingNotes': existingNotes.isEmpty ? minutesOverride : existingNotes,
        'minutes': minutesOverride,
        'decisions': textOf(meeting, 'decisions', '').isEmpty
            ? null
            : meeting['decisions'],
        'blockers': textOf(meeting, 'blockers', '').isEmpty
            ? null
            : meeting['blockers'],
      };
    } else {
      payload = await showMeetingNotesSheet(
        context,
        initialNotes: textOf(meeting, 'meetingNotes', ''),
        initialMinutes: textOf(meeting, 'minutes', ''),
        initialDecisions: textOf(meeting, 'decisions', ''),
        initialBlockers: textOf(meeting, 'blockers', ''),
      );
      if (!mounted || payload == null) return;
      // Keep meetingNotes & minutes synchronized for Web <-> Mobile consistency.
      final n = (payload['meetingNotes'] as String?)?.trim() ?? '';
      final m = (payload['minutes'] as String?)?.trim() ?? '';
      if (n.isNotEmpty && m.isEmpty) {
        payload = {...payload, 'minutes': n};
      } else if (m.isNotEmpty && n.isEmpty) {
        payload = {...payload, 'meetingNotes': m};
      }
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/meetings/${widget.id}/notes',
        method: 'PUT',
        body: {...payload, 'concurrencyToken': meeting['concurrencyToken']},
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.dashboard,
        SyncTopic.project,
      });
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã lưu ghi chú và biên bản cuộc họp.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
          if (error is ApiException && error.requiresReload) {
            _revision++;
          }
        });
      }
      if (minutesOverride != null) rethrow;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool _canManageAttendance(
    Json meeting,
    Json collaboration,
    Json project,
    bool isLecturer,
    ProjectRoleContext roleContext,
  ) {
    final uid = widget.auth.user?.id;
    if (uid == null) return false;
    if (roleContext.isStageReviewer) return false;
    if (roleContext.canManageMeetings) {
      return true;
    }
    if ((isLecturer &&
            !roleContext.isStageReviewer &&
            roleContext.teamMembers.isEmpty &&
            !roleContext.isDepartmentStaff) ||
        (widget.auth.user?.isAdmin ?? false)) {
      return true;
    }
    if (meeting['createdBy'] == uid) return true;
    if (collaboration['canEditNotes'] == true) return true;
    final team = project['team'];
    if (team is Json) {
      if (team['leaderUserId'] == uid || team['isLeader'] == true) return true;
      final members = team['members'];
      if (members is List) {
        for (final m in recordsOf(members)) {
          final mUid = m['userId'] ?? m['id'];
          final role = textOf(m, 'role', '').toUpperCase();
          if (mUid == uid && (m['isLeader'] == true || role == 'LEADER')) {
            return true;
          }
        }
      }
    }
    final projMembers = project['members'];
    if (projMembers is List) {
      for (final m in recordsOf(projMembers)) {
        final mUid = m['userId'] ?? m['id'];
        final role = textOf(m, 'role', '').toUpperCase();
        if (mUid == uid && (m['isLeader'] == true || role == 'LEADER')) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> _markAttendance(Json meeting, List<Json> participants) async {
    if (_saving || participants.isEmpty) return;
    final initial = <int, String>{};
    for (final p in participants) {
      final uid = (p['userId'] as num?)?.toInt() ?? 0;
      if (uid <= 0) continue;
      final current = textOf(p, 'attendanceStatus', '').trim().toUpperCase();
      initial[uid] =
          const {
            'ATTENDED',
            'ABSENT',
            'INVITED',
            'ACCEPTED',
            'DECLINED',
          }.contains(current)
          ? current
          : 'INVITED';
    }
    if (initial.isEmpty) return;

    final result = await showModalBottomSheet<Map<int, String>>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) {
        final draft = Map<int, String>.from(initial);
        return StatefulBuilder(
          builder: (sheetCtx, setSheet) {
            final attendedCount = draft.values
                .where((v) => v == 'ATTENDED')
                .length;
            return KeyboardSafeSheet(
              title: 'Điểm danh cuộc họp',
              subtitle: 'Trưởng nhóm, người chủ trì hoặc GVHD đánh dấu Có mặt / Vắng mặt cho thành viên.',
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
                    child: FilledButton.icon(
                      key: const Key('attendance-save-btn'),
                      onPressed: () => Navigator.pop(sheetCtx, draft),
                      icon: const Icon(Icons.fact_check_outlined, size: 18),
                      label: Text('Lưu ($attendedCount/${draft.length})'),
                    ),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('attendance-mark-all-present-btn'),
                      onPressed: () => setSheet(() {
                        for (final uid in draft.keys) {
                          draft[uid] = 'ATTENDED';
                        }
                      }),
                      icon: const Icon(Icons.done_all, size: 18),
                      label: const Text('Đánh dấu có mặt đủ tất cả'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final person in participants)
                    () {
                      final uid = (person['userId'] as num?)?.toInt() ?? 0;
                      if (uid <= 0 || !draft.containsKey(uid)) {
                        return const SizedBox.shrink();
                      }
                      final selected = draft[uid] ?? 'INVITED';
                      final rsvp = textOf(person, 'rsvpStatus', '');
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Surface(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  InitialsAvatar(
                                    name: textOf(person, 'fullName'),
                                    size: 34,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          textOf(person, 'fullName'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navy,
                                          ),
                                        ),
                                        if (rsvp.isNotEmpty)
                                          Text(
                                            'Phản hồi trước họp: ${statusText(rsvp)}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  ChoiceChip(
                                    key: Key('att-present-$uid'),
                                    label: const Text('Có mặt'),
                                    selected: selected == 'ATTENDED',
                                    onSelected: (_) =>
                                        setSheet(() => draft[uid] = 'ATTENDED'),
                                  ),
                                  ChoiceChip(
                                    key: Key('att-absent-$uid'),
                                    label: const Text('Vắng mặt'),
                                    selected: selected == 'ABSENT',
                                    onSelected: (_) =>
                                        setSheet(() => draft[uid] = 'ABSENT'),
                                  ),
                                  ChoiceChip(
                                    key: Key('att-accepted-$uid'),
                                    label: const Text('Đã nhận lời'),
                                    selected: selected == 'ACCEPTED',
                                    onSelected: (_) =>
                                        setSheet(() => draft[uid] = 'ACCEPTED'),
                                  ),
                                  ChoiceChip(
                                    key: Key('att-declined-$uid'),
                                    label: const Text('Từ chối'),
                                    selected: selected == 'DECLINED',
                                    onSelected: (_) =>
                                        setSheet(() => draft[uid] = 'DECLINED'),
                                  ),
                                  ChoiceChip(
                                    key: Key('att-pending-$uid'),
                                    label: const Text('Chưa điểm danh'),
                                    selected: selected == 'INVITED',
                                    onSelected: (_) =>
                                        setSheet(() => draft[uid] = 'INVITED'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }(),
                ],
              ),
            );
          },
        );
      },
    );

    if (!mounted || result == null) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/meetings/${widget.id}/notes',
        method: 'PUT',
        body: {
          'meetingNotes': textOf(meeting, 'meetingNotes', '').isEmpty
              ? null
              : meeting['meetingNotes'],
          'minutes': textOf(meeting, 'minutes', '').isEmpty
              ? null
              : meeting['minutes'],
          'decisions': textOf(meeting, 'decisions', '').isEmpty
              ? null
              : meeting['decisions'],
          'blockers': textOf(meeting, 'blockers', '').isEmpty
              ? null
              : meeting['blockers'],
          'attendances': [
            for (final entry in result.entries)
              {'userId': entry.key, 'attendanceStatus': entry.value},
          ],
          'concurrencyToken': meeting['concurrencyToken'],
        },
      );
      final selfUid = widget.auth.user?.id;
      if (selfUid != null && result.containsKey(selfUid)) {
        final myAtt = result[selfUid]?.toUpperCase();
        unawaited(
          DeviceNotificationCoordinator.activeInstance?.markMeetingAttended(
            widget.id,
            attended: myAtt == 'ATTENDED' || myAtt == 'DECLINED',
          ),
        );
      }
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: idOf(meeting, 'projectId'));
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã lưu điểm danh cuộc họp.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
          if (error is ApiException && error.requiresReload) {
            _revision++;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _transitionMeeting(
    Json meeting, {
    required bool complete,
  }) async {
    if (_saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(complete ? 'Hoàn tất cuộc họp?' : 'Hủy lịch họp?'),
        content: Text(
          complete ? 'Cuộc họp sẽ chuyển sang trạng thái Đã kết thúc.' : 'Lịch họp sẽ chuyển sang trạng thái Đã hủy và giữ lại trong lịch sử.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: complete
                ? null
                : FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(complete ? 'Hoàn tất' : 'Xác nhận hủy'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final token = meeting['concurrencyToken'] as String?;
      final query = token == null || token.isEmpty
          ? ''
          : '?${Uri(queryParameters: {'concurrencyToken': token}).query}';
      await widget.auth.request(
        '/api/v1/meetings/${widget.id}/${complete ? 'complete' : 'cancel'}$query',
        method: 'POST',
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.dashboard,
        SyncTopic.project,
      });
      if (mounted) {
        setState(() {
          _failed = false;
          _message = complete ? 'Đã hoàn tất cuộc họp.' : 'Đã hủy lịch họp.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
          if (error is ApiException && error.requiresReload) {
            _revision++;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Chi tiết lịch họp'),
        automaticallyImplyLeading: !_saving,
      ),
      body: RemotePage<(Json, Json, Json, List<Json>, ProjectRoleContext)>(
        title: 'Lịch họp',
        showHeading: false,
        revision: _revision,
        load: _load,
        content: (context, data, refresh) {
          final (meeting, collaboration, project, decisionItems, roleContext) =
              data;
          final projectId = idOf(meeting, 'projectId');
          final mine = collaboration['myRsvp'] == null
              ? null
              : objectOf(collaboration['myRsvp']);
          final canRespond =
              mine != null &&
              mine['userId'] == widget.auth.user?.id &&
              textOf(mine, 'concurrencyToken', '').isNotEmpty &&
              project['status'] == 'ACTIVE' &&
              meeting['status'] == 'SCHEDULED';
          final isLecturer = widget.auth.user?.isLecturer ?? false;
          final location = textOf(meeting, 'location', '');
          final participants = recordsOf(meeting['participants']);
          final externalMeetingUri = meeting['status'] == 'SCHEDULED'
              ? externalUri(meeting['onlineUrl'])
              : null;
          final hasVideo = meeting['videoChannel'] == 'IN_APP_VIDEO';
          final notesSections = <(String, String)>[
            for (final entry in const {
              'agenda': 'Nội dung họp',
              'meetingNotes': 'Ghi chú',
              'minutes': 'Biên bản',
              'decisions': 'Quyết định',
              'blockers': 'Vướng mắc',
            }.entries)
              if (textOf(meeting, entry.key, '').isNotEmpty)
                (entry.value, meeting[entry.key] as String),
          ];
          final notesLockedAt =
              collaboration['notesLockedAt'] ?? meeting['notesLockedAt'];
          final notesLocked = notesLockedAt != null;
          final notesVersion =
              (collaboration['notesVersion'] as num?)?.toInt() ?? 0;
          final projectActive = project['status'] == 'ACTIVE';
          final hasResolvedRoleAuthority =
              roleContext.teamMembers.isNotEmpty ||
              roleContext.isPrimarySupervisor ||
              roleContext.isDisciplineMentor ||
              roleContext.isStageReviewer ||
              roleContext.isDepartmentStaff;
          final canLockNotes =
              (isLecturer || roleContext.isTeamLeader) &&
              !roleContext.isStageReviewer &&
              !notesLocked &&
              meeting['status'] == 'COMPLETED' &&
              (collaboration['canLockNotes'] == true ||
                  meeting['canLockNotes'] == true);
          final canRecordDecision =
              projectActive &&
              !notesLocked &&
              meeting['status'] == 'COMPLETED' &&
              !roleContext.isStageReviewer &&
              (!hasResolvedRoleAuthority || roleContext.canManageMeetings);
          final canEditMeetingNotes =
              projectActive &&
              meeting['status'] != 'CANCELLED' &&
              !notesLocked &&
              !roleContext.isStageReviewer &&
              (!hasResolvedRoleAuthority ||
                  roleContext.canManageMeetings ||
                  roleContext.isTeamMember ||
                  collaboration['canEditNotes'] == true);
          final canMarkAttendance =
              projectActive &&
              !notesLocked &&
              meeting['status'] != 'CANCELLED' &&
              participants.isNotEmpty &&
              _canManageAttendance(
                meeting,
                collaboration,
                project,
                isLecturer,
                roleContext,
              );
          final canManageLifecycle =
              !roleContext.isStageReviewer &&
              (!hasResolvedRoleAuthority ||
                  roleContext.canManageMeetings ||
                  meeting['createdBy'] == widget.auth.user?.id);
          final attendedCount = participants
              .where(
                (p) =>
                    textOf(p, 'attendanceStatus', '').toUpperCase() ==
                    'ATTENDED',
              )
              .length;
          final absentCount = participants
              .where(
                (p) =>
                    textOf(p, 'attendanceStatus', '').toUpperCase() == 'ABSENT',
              )
              .length;
          final unmarkedCount =
              (participants.length - attendedCount - absentCount).clamp(
                0,
                participants.length,
              );
          final markedAttendanceCount = attendedCount + absentCount;
          final startUtc = parseApiUtcTimestamp(
            textOf(meeting, 'startAt', textOf(meeting, 'scheduledStartAt', '')),
          );
          final notifCoord = DeviceNotificationCoordinator.activeInstance;

          return [
            if (_message != null) ...[
              FeedbackBanner(_message!, failed: _failed),
              const SizedBox(height: 14),
            ],
            AcademicHeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'LỊCH HỌP ĐỒ ÁN',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                          color: AppColors.primary,
                        ),
                      ),
                      StatusBadge(
                        statusText(meeting['status']),
                        tone: StatusBadge.toneForStatus(
                          meeting['status'] as String?,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    humanizeDisplayText(textOf(meeting, 'title')),
                    style: const TextStyle(
                      fontSize: 20,
                      height: 1.3,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatusBadge(
                        '${displayDate(meeting['startAt'] ?? meeting['scheduledStartAt'])} – ${displayDate(meeting['endAt'] ?? meeting['scheduledEndAt'])}',
                        icon: Icons.schedule_outlined,
                        tone: StatusTone.info,
                      ),
                      if (location.isNotEmpty)
                        StatusBadge(
                          location,
                          icon: Icons.place_outlined,
                          tone: StatusTone.neutral,
                        ),
                      if (notesVersion > 0)
                        StatusBadge(
                          'Biên bản v$notesVersion',
                          icon: Icons.history_outlined,
                          tone: StatusTone.neutral,
                        ),
                    ],
                  ),
                  if (hasVideo || externalMeetingUri != null) ...[
                    const SizedBox(height: 14),
                    if (hasVideo) ...[
                      AcademicAction(
                        label: meeting['status'] == 'SCHEDULED'
                            ? 'Vào phòng họp video'
                            : 'Xem phòng họp',
                        intent: ActionIntent.primary,
                        glyph: const Icon(Icons.video_call_outlined, size: 18),
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => VideoMeetingScreen(
                                auth: widget.auth,
                                meetingId: widget.id,
                                projectId: idOf(meeting, 'projectId'),
                                meetingTitle: textOf(meeting, 'title'),
                                concurrencyToken:
                                    meeting['concurrencyToken'] as String?,
                                participants: participants,
                              ),
                            ),
                          );
                          if (mounted) await refresh();
                        },
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const Key('meeting-video-presence-btn'),
                        onPressed: () => showVideoPresenceSheet(
                          context,
                          auth: widget.auth,
                          meetingId: widget.id,
                          knownParticipants: participants,
                        ),
                        icon: const Icon(Icons.sensors_outlined, size: 18),
                        label: const Text('Dữ liệu hiện diện phòng họp'),
                      ),
                    ],
                    if (hasVideo && externalMeetingUri != null)
                      const SizedBox(height: 10),
                    if (externalMeetingUri != null)
                      ExternalLinkButton(uri: externalMeetingUri),
                  ],
                ],
              ),
            ),
            if (mine != null) ...[
              const SizedBox(height: 12),
              Surface(
                accentColor: statusTonePalette(
                  StatusBadge.toneForStatus(mine['status'] as String?),
                ).$1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Phản hồi tham gia của bạn',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                        StatusBadge(
                          statusText(mine['status']),
                          tone: StatusBadge.toneForStatus(
                            mine['status'] as String?,
                          ),
                        ),
                      ],
                    ),
                    if (canRespond) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _saving || _choosingRsvp
                            ? null
                            : () => _chooseRsvp(mine),
                        icon: const Icon(Icons.how_to_reg_outlined),
                        label: const Text('Phản hồi tham gia'),
                      ),
                      if (_saving)
                        const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Text(
                            'Đang cập nhật phản hồi…',
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
            if (meeting['status'] == 'SCHEDULED' && notifCoord != null) ...[
              const SizedBox(height: 12),
              ListenableBuilder(
                listenable: notifCoord,
                builder: (context, _) {
                  final muted = notifCoord.isMeetingMuted(widget.id);
                  final selfUid = widget.auth.user?.id;
                  final backendAttended =
                      selfUid != null &&
                      participants.any((p) {
                        if ((p['userId'] as num?)?.toInt() != selfUid) {
                          return false;
                        }
                        final att = textOf(
                          p,
                          'attendanceStatus',
                          '',
                        ).toUpperCase();
                        return att == 'ATTENDED' ||
                            att == 'PRESENT' ||
                            att == 'JOINED';
                      });
                  final attended =
                      backendAttended ||
                      notifCoord.isMeetingAttended(widget.id);
                  final activeAlarm = notifCoord.activeMeetingAlarm;
                  final isRingingThis = activeAlarm?.meetingId == widget.id;
                  final isRingingStartSoon =
                      isRingingThis &&
                      (activeAlarm?.isStartSoonUnattended ?? false);
                  final startSoonOn =
                      notifCoord.status.meetingStartSoonAlertEnabled;
                  String fmtLocal(DateTime dt) =>
                      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} · ${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
                  final trigger30Local = startUtc
                      ?.subtract(const Duration(minutes: 30))
                      .toLocal();
                  final trigger2Local = startUtc
                      ?.subtract(const Duration(minutes: 2))
                      .toLocal();
                  final trigger30Line = trigger30Local == null
                      ? '• Trước 30 phút'
                      : '• Trước 30 phút: ${fmtLocal(trigger30Local)}';
                  final trigger2Line = attended
                      ? '• Trước 2 phút: Đã tham dự (tự tắt nhắc khẩn)'
                      : !startSoonOn
                      ? '• Trước 2 phút: Đang tắt trong Cài đặt'
                      : trigger2Local == null
                      ? '• Trước 2 phút (nếu chưa tham dự)'
                      : '• Trước 2 phút (nếu chưa tham dự): ${fmtLocal(trigger2Local)}';
                  final cardAccent = isRingingStartSoon
                      ? AppColors.danger
                      : isRingingThis
                      ? AppColors.warning
                      : muted
                      ? AppColors.borderStrong
                      : AppColors.primary;
                  final cardBg = isRingingStartSoon
                      ? AppColors.dangerSoft
                      : isRingingThis
                      ? AppColors.warningBg
                      : AppColors.surface;
                  final iconColor = isRingingStartSoon
                      ? AppColors.danger
                      : isRingingThis
                      ? AppColors.warning
                      : muted
                      ? AppColors.textMuted
                      : AppColors.primary;
                  return Surface(
                    key: const Key('meeting-alarm-bell-card'),
                    accentColor: cardAccent,
                    color: cardBg,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: iconColor.withAlpha(24),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                isRingingThis
                                    ? Icons.notifications_active
                                    : muted
                                    ? Icons.notifications_off_outlined
                                    : Icons.alarm_on_outlined,
                                size: 20,
                                color: iconColor,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        isRingingStartSoon
                                            ? 'Sắp bắt đầu — Bạn chưa tham dự!'
                                            : isRingingThis
                                            ? 'Chuông báo họp đang reo!'
                                            : 'Chuông báo lịch họp (30p & 2p)',
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.navy,
                                        ),
                                      ),
                                      if (attended && !muted && !isRingingThis)
                                        const StatusBadge(
                                          'Đã tham dự',
                                          tone: StatusTone.success,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    muted
                                        ? 'Đã tắt chuông nhắc cho cuộc họp này.'
                                        : '$trigger30Line\n$trigger2Line',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      height: 1.4,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (isRingingThis)
                              FilledButton.icon(
                                key: const Key('meeting-bell-silence-btn'),
                                style: ActionIntent.danger.style,
                                onPressed: () =>
                                    notifCoord.silenceMeetingAlarm(),
                                icon: const Icon(
                                  Icons.notifications_off_outlined,
                                  size: 18,
                                ),
                                label: const Text('Tắt chuông ngay'),
                              )
                            else ...[
                              OutlinedButton.icon(
                                key: const Key('meeting-bell-toggle-btn'),
                                onPressed: () =>
                                    notifCoord.toggleMeetingMute(widget.id),
                                icon: Icon(
                                  muted
                                      ? Icons.notifications_active_outlined
                                      : Icons.notifications_off_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  muted
                                      ? 'Bật lại chuông'
                                      : 'Tắt chuông lịch này',
                                ),
                              ),
                              if (!muted && notifCoord.isSupported)
                                TextButton.icon(
                                  key: const Key('meeting-bell-test-btn'),
                                  onPressed: () =>
                                      notifCoord.triggerTestMeetingAlarmBell(
                                        meetingId: widget.id,
                                        title: humanizeDisplayText(
                                          textOf(meeting, 'title'),
                                        ),
                                        projectId: projectId,
                                      ),
                                  icon: const Icon(
                                    Icons.volume_up_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Nghe thử 30p'),
                                ),
                              if (!muted &&
                                  !attended &&
                                  startSoonOn &&
                                  notifCoord.isSupported)
                                TextButton.icon(
                                  key: const Key(
                                    'meeting-bell-test-start-soon-btn',
                                  ),
                                  onPressed: () =>
                                      notifCoord.triggerTestMeetingAlarmBell(
                                        meetingId: widget.id,
                                        title: humanizeDisplayText(
                                          textOf(meeting, 'title'),
                                        ),
                                        projectId: projectId,
                                        reminderStage:
                                            MeetingReminderStage.startSoon2m,
                                      ),
                                  icon: const Icon(
                                    Icons.notifications_active_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Nghe thử 2p'),
                                ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: 14),
            QuickActionGrid(
              items: [
                QuickActionItem(
                  label: 'Chuẩn bị họp với AI',
                  subtitle: 'Gợi ý nội dung & trọng tâm',
                  icon: Icons.auto_awesome_outlined,
                  tone: StatusTone.primary,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => AiDocumentScreen(
                        auth: widget.auth,
                        title: 'Chuẩn bị họp',
                        projectId: projectId,
                        load: () => widget.auth.request(
                          '/api/v1/projects/$projectId/ai/workflow-assistance?mode=MEETING_BRIEF&meetingId=${widget.id}',
                          requestTimeout: const Duration(seconds: 90),
                        ),
                      ),
                    ),
                  ),
                ),
                QuickActionItem(
                  label: 'Tóm tắt AI sau họp',
                  subtitle: 'Lời thoại, biên bản & Cố vấn AI',
                  icon: Icons.summarize_outlined,
                  tone: StatusTone.info,
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => MeetingAiCopilotScreen(
                          auth: widget.auth,
                          meetingId: widget.id,
                          projectId: projectId,
                          meetingTitle: textOf(meeting, 'title'),
                          concurrencyToken:
                              meeting['concurrencyToken'] as String?,
                          onApplyMinutesToNotes:
                              projectActive &&
                                  meeting['status'] != 'CANCELLED' &&
                                  !notesLocked
                              ? (minutes) => _saveNotes(
                                  meeting,
                                  minutesOverride: minutes,
                                )
                              : null,
                          onApplySupervisorFeedback:
                              isLecturer && meeting['status'] != 'CANCELLED'
                              ? (draft) {
                                  _feedbackCtrl.text = draft;
                                  if (mounted) {
                                    setState(() {
                                      _failed = false;
                                      _message = 'Đã điền nháp nhận xét AI vào ô nhận xét giảng viên bên dưới.';
                                    });
                                  }
                                }
                              : null,
                          onChanged: widget.onChanged,
                        ),
                      ),
                    );
                    if (mounted) await refresh();
                  },
                ),
                QuickActionItem(
                  label: 'Việc sau họp',
                  subtitle: 'Đầu việc phát sinh sau họp',
                  icon: Icons.checklist_outlined,
                  tone: StatusTone.success,
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => ActionItemsScreen(
                          auth: widget.auth,
                          projectId: projectId,
                          meetingId: widget.id,
                          onChanged: widget.onChanged,
                        ),
                      ),
                    );
                    if (mounted) await refresh();
                  },
                ),
                if (canMarkAttendance)
                  QuickActionItem(
                    key: const Key('meeting-attendance-quick-btn'),
                    label: 'Điểm danh nhóm',
                    subtitle: markedAttendanceCount > 0
                        ? 'Có mặt $attendedCount/${participants.length} thành viên'
                        : 'Đánh dấu có mặt / vắng',
                    icon: Icons.fact_check_outlined,
                    tone: StatusTone.primary,
                    onTap: _saving
                        ? null
                        : () => _markAttendance(meeting, participants),
                  ),
                if (canEditMeetingNotes)
                  QuickActionItem(
                    label: 'Ghi biên bản',
                    subtitle: 'Ghi chú, quyết định, vướng mắc',
                    icon: Icons.edit_note_outlined,
                    tone: StatusTone.warning,
                    onTap: _saving ? null : () => _saveNotes(meeting),
                  ),
                if (notesVersion > 0)
                  QuickActionItem(
                    label: 'Lịch sử biên bản',
                    subtitle: 'Xem $notesVersion phiên bản đã lưu',
                    icon: Icons.history_outlined,
                    tone: StatusTone.neutral,
                    onTap: _showNotesHistory,
                  ),
              ],
            ),
            if (meeting['status'] == 'SCHEDULED' &&
                project['status'] == 'ACTIVE' &&
                canManageLifecycle) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const Key('meeting-edit-btn'),
                    onPressed: _saving
                        ? null
                        : () async {
                            final updated = await Navigator.push<Json>(
                              context,
                              AppPageRoute(
                                builder: (_) => MeetingEditorScreen(
                                  auth: widget.auth,
                                  projectId: projectId,
                                  existingMeeting: meeting,
                                ),
                              ),
                            );
                            if (updated != null && mounted) {
                              widget.onChanged();
                              setState(() {
                                _failed = false;
                                _message = 'Đã cập nhật thông tin lịch họp.';
                                _revision++;
                              });
                            }
                          },
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Sửa lịch họp'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('meeting-complete-btn'),
                    onPressed: _saving
                        ? null
                        : () => _transitionMeeting(meeting, complete: true),
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text('Hoàn tất họp'),
                  ),
                  TextButton.icon(
                    key: const Key('meeting-cancel-btn'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                    ),
                    onPressed: _saving
                        ? null
                        : () => _transitionMeeting(meeting, complete: false),
                    icon: const Icon(Icons.cancel_outlined, size: 18),
                    label: const Text('Hủy lịch họp'),
                  ),
                ],
              ),
            ],
            if (notesLocked) ...[
              const SizedBox(height: 14),
              AcademicNotice(
                tone: NoticeTone.success,
                message:
                    'Biên bản đã được xác nhận & khóa lúc ${displayDate(notesLockedAt)}.',
              ),
              if (collaboration['canUnlockNotes'] == true ||
                  meeting['canUnlockNotes'] == true) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const Key('unlock-meeting-notes-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.dangerBorder),
                    ),
                    onPressed: _saving
                        ? null
                        : () => _unlockMeetingNotes(meeting, collaboration),
                    icon: const Icon(Icons.lock_open_outlined, size: 18),
                    label: const Text('Mở khóa biên bản'),
                  ),
                ),
              ],
            ] else if (canLockNotes) ...[
              const SizedBox(height: 14),
              AcademicAction(
                buttonKey: const Key('lock-meeting-notes-btn'),
                label: _saving ? 'Đang khóa…' : 'Xác nhận & Khóa biên bản',
                intent: ActionIntent.confirm,
                loading: _saving,
                onPressed: () => _lockMeetingNotes(meeting, collaboration),
              ),
            ],
            if (decisionItems.isNotEmpty || canRecordDecision) ...[
              const SizedBox(height: 18),
              SectionHeader(
                'Nhật ký quyết định',
                icon: Icons.gavel_outlined,
                trailing: Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge('${decisionItems.length} mục'),
                    if (canRecordDecision)
                      TextButton.icon(
                        onPressed: _saving
                            ? null
                            : () => _recordDecision(meeting, collaboration),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Ghi quyết định'),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (decisionItems.isEmpty)
                const EmptyStateCard(
                  icon: Icons.gavel_outlined,
                  title: 'Chưa có quyết định nào được ghi nhận.',
                )
              else
                for (final d in decisionItems)
                  RecordTile(
                    title: textOf(d, 'content', textOf(d, 'summary')),
                    icon: Icons.gavel_outlined,
                    badge:
                        d['supersededByDecisionId'] != null ||
                            textOf(d, 'status', '').toUpperCase() ==
                                'SUPERSEDED'
                        ? 'Đã thay thế'
                        : 'Hiệu lực',
                    badgeTone:
                        d['supersededByDecisionId'] != null ||
                            textOf(d, 'status', '').toUpperCase() ==
                                'SUPERSEDED'
                        ? StatusTone.neutral
                        : StatusTone.success,
                    subtitle:
                        '${textOf(d, 'decidedByName', textOf(d, 'createdByFullName', 'Thành viên'))} · ${displayDate(d['decidedAt'] ?? d['createdAt'])}',
                  ),
            ],
            if (notesSections.isNotEmpty) ...[
              const SizedBox(height: 14),
              Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < notesSections.length; i++) ...[
                      if (i > 0)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 14),
                          child: Divider(),
                        ),
                      ContentSection(notesSections[i].$1, notesSections[i].$2),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            SectionHeader(
              'Người tham gia & Điểm danh',
              icon: Icons.groups_outlined,
              trailing: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusBadge(
                    markedAttendanceCount > 0
                        ? 'Có mặt $attendedCount/${participants.length}'
                        : '${participants.length}',
                    tone: markedAttendanceCount > 0
                        ? StatusTone.success
                        : StatusTone.neutral,
                  ),
                  if (meeting['status'] == 'SCHEDULED' &&
                      projectActive &&
                      canManageLifecycle)
                    TextButton.icon(
                      key: const Key('meeting-add-participant-btn'),
                      onPressed: _saving
                          ? null
                          : () => _addParticipantSheet(
                              meeting,
                              participants,
                              roleContext,
                            ),
                      icon: const Icon(
                        Icons.person_add_alt_1_outlined,
                        size: 18,
                      ),
                      label: const Text('Thêm'),
                    ),
                  if (canMarkAttendance)
                    TextButton.icon(
                      key: const Key('meeting-attendance-btn'),
                      onPressed: _saving
                          ? null
                          : () => _markAttendance(meeting, participants),
                      icon: const Icon(Icons.fact_check_outlined, size: 18),
                      label: const Text('Điểm danh'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (participants.isNotEmpty) ...[
              Surface(
                padding: const EdgeInsets.all(14),
                child: SegmentedDistributionBar(
                  key: const Key('meeting-attendance-distribution-bar'),
                  title: 'Tổng quan điểm danh',
                  showZeroSegmentsInLegend: true,
                  segments: [
                    DistributionSegment(
                      label: 'Có mặt',
                      count: attendedCount,
                      color: AppColors.success,
                    ),
                    DistributionSegment(
                      label: 'Vắng mặt',
                      count: absentCount,
                      color: AppColors.danger,
                    ),
                    DistributionSegment(
                      label: 'Chưa điểm danh',
                      count: unmarkedCount,
                      color: AppColors.borderStrong,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (participants.isEmpty)
              const EmptyStateCard(
                icon: Icons.person_outline,
                title: 'Chưa có danh sách người tham gia.',
              )
            else
              for (final person in participants)
                () {
                  final attRaw = textOf(
                    person,
                    'attendanceStatus',
                    '',
                  ).toUpperCase();
                  final hasMarkedAtt =
                      attRaw == 'ATTENDED' || attRaw == 'ABSENT';
                  final rsvpRaw = textOf(person, 'rsvpStatus', '');
                  final uid = (person['userId'] as num?)?.toInt() ?? 0;
                  final canRemoveThis =
                      meeting['status'] == 'SCHEDULED' &&
                      projectActive &&
                      canManageLifecycle &&
                      uid > 0 &&
                      uid != widget.auth.user?.id;
                  return RecordTile(
                    title: textOf(person, 'fullName'),
                    subtitle: textOf(person, 'role', '').isNotEmpty
                        ? statusText(person['role'])
                        : textOf(person, 'email', 'Thành viên cuộc họp'),
                    leadingWidget: InitialsAvatar(
                      name: textOf(person, 'fullName'),
                      size: 40,
                    ),
                    badge: hasMarkedAtt
                        ? statusText(attRaw)
                        : statusText(rsvpRaw),
                    badgeTone: StatusBadge.toneForStatus(
                      hasMarkedAtt ? attRaw : rsvpRaw,
                    ),
                    secondaryBadge: hasMarkedAtt && rsvpRaw.isNotEmpty
                        ? 'Phản hồi: ${statusText(rsvpRaw)}'
                        : null,
                    secondaryBadgeTone: hasMarkedAtt && rsvpRaw.isNotEmpty
                        ? StatusBadge.toneForStatus(rsvpRaw)
                        : StatusTone.neutral,
                    onTap: canRemoveThis && !_saving
                        ? () => _removeParticipant(
                            uid,
                            textOf(person, 'fullName', 'Thành viên #$uid'),
                          )
                        : null,
                  );
                }(),
            if (collaboration['emailDeliveries'] is List &&
                (collaboration['emailDeliveries'] as List).isNotEmpty) ...[
              const SizedBox(height: 14),
              Surface(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    'Nhật ký gửi email mời họp (${(collaboration['emailDeliveries'] as List).length})',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  children: [
                    for (final del in recordsOf(
                      collaboration['emailDeliveries'],
                    ))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${statusText(del['notificationType'])} · Người dùng #${del['userId']}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        subtitle: Text(
                          'Thử ${del['attemptCount'] ?? 1} lần${del['sentAt'] != null ? ' · ${displayDate(del['sentAt'])}' : ''}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: StatusBadge(
                          statusText(del['status']),
                          tone: StatusBadge.toneForStatus(
                            del['status'] as String?,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            ...feedbackSections(recordsOf(meeting['feedbacks'])),
            if (isLecturer &&
                !roleContext.isStageReviewer &&
                meeting['status'] != 'CANCELLED') ...[
              const SizedBox(height: 14),
              FormSectionCard(
                title: 'Viết nhận xét giảng viên',
                icon: Icons.rate_review_outlined,
                children: [
                  TextField(
                    controller: _feedbackCtrl,
                    enabled: !_saving,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                      hintText: 'Nhập nhận xét ngắn cho buổi họp…',
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _saving
                        ? null
                        : () => _submitMeetingFeedback(meeting),
                    icon: const Icon(Icons.send_outlined, size: 18),
                    label: Text(_saving ? 'Đang gửi…' : 'Gửi nhận xét'),
                  ),
                ],
              ),
            ],
          ];
        },
      ),
    ),
  );
}

class ReportDetailScreen extends StatefulWidget {
  const ReportDetailScreen({
    super.key,
    required this.auth,
    required this.id,
    this.onChanged,
  });
  final AuthController auth;
  final int id;
  final VoidCallback? onChanged;

  @override
  State<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends State<ReportDetailScreen> {
  final _feedbackCtrl = TextEditingController();
  int _revision = 0;
  bool _saving = false;
  String? _notice;
  bool _failed = false;

  @override
  void dispose() {
    _feedbackCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitFeedback(Json report) async {
    final text = _feedbackCtrl.text.trim();
    if (_saving) return;
    if (text.isEmpty) {
      setState(() {
        _failed = true;
        _notice = 'Nhập nội dung nhận xét trước khi gửi.';
      });
      return;
    }
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      final token = report['concurrencyToken'] as String?;
      final query = token == null || token.isEmpty
          ? ''
          : '?${Uri(queryParameters: {'concurrencyToken': token}).query}';
      await widget.auth.request(
        '/api/v1/progress-reports/${widget.id}/feedback$query',
        method: 'POST',
        body: {'feedbackText': text},
      );
      _feedbackCtrl.clear();
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.reports,
        SyncTopic.dashboard,
        SyncTopic.project,
      });
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã gửi nhận xét cho báo cáo tiến độ.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          if (error is ApiException && error.requiresReload) {
            _revision++;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Báo cáo tiến độ'),
        automaticallyImplyLeading: !_saving,
      ),
      body: RemotePage<(Json, List<Json>, List<Json>, Map<int, Json>, ProjectRoleContext?)>(
        title: 'Báo cáo & phản hồi',
        showHeading: false,
        revision: _revision,
        load: () async {
          final results = await Future.wait<Object?>([
            widget.auth.getJson('/api/v1/progress-reports/${widget.id}'),
            widget.auth
                .request('/api/v1/progress-reports/${widget.id}/evidence')
                .catchError((_) => null),
          ]);
          final report = objectOf(results[0]);
          recordsOf(report['feedbacks']);
          final rawEv = results[1];
          final evFiles = <Json>[];
          final meetingMinutes = <Json>[];
          if (rawEv is List) {
            evFiles.addAll(recordsOf(rawEv));
          } else if (rawEv is Json) {
            if (rawEv['meetingMinutes'] is List) {
              meetingMinutes.addAll(recordsOf(rawEv['meetingMinutes']));
            }
            if (rawEv['attachedFiles'] is List) {
              evFiles.addAll(recordsOf(rawEv['attachedFiles']));
            } else if (rawEv['files'] is List) {
              evFiles.addAll(recordsOf(rawEv['files']));
            } else if (rawEv['items'] is List) {
              evFiles.addAll(recordsOf(rawEv['items']));
            } else if (rawEv['directFiles'] is List ||
                rawEv['bundledFiles'] is List) {
              if (rawEv['directFiles'] is List) {
                evFiles.addAll(recordsOf(rawEv['directFiles']));
              }
              if (rawEv['bundledFiles'] is List) {
                evFiles.addAll(recordsOf(rawEv['bundledFiles']));
              }
            }
          }
          if (evFiles.isEmpty && report['files'] is List) {
            evFiles.addAll(recordsOf(report['files']));
          }
          final pid = (report['projectId'] as num?)?.toInt() ?? 0;
          final meta = await Future.wait<Object?>([
            pid > 0 && evFiles.isNotEmpty
                ? fetchDocumentAnnotationSummary(
                    widget.auth,
                    pid,
                    targetType: 'PROJECT_FILE',
                    targetIds: evFiles.map(idOf).where((id) => id > 0).toList(),
                  )
                : Future<Map<int, Json>>.value(const <int, Json>{}),
            pid > 0 && (widget.auth.user?.isLecturer ?? false)
                ? ProjectRoleContext.resolve(widget.auth, pid)
                : Future<ProjectRoleContext?>.value(null),
          ]);
          final annSummaries = meta[0] as Map<int, Json>;
          final reportRoleCtx = meta[1] as ProjectRoleContext?;
          return (report, evFiles, meetingMinutes, annSummaries, reportRoleCtx);
        },
        content: (context, bundle, refresh) {
          final (
            report,
            evidenceFiles,
            meetingMinutes,
            annSummaries,
            reportRoleCtx,
          ) = bundle;
          final isDraft = report['status'] == 'DRAFT';
          final isStudent = widget.auth.user?.isStudent ?? false;
          final isLecturer = widget.auth.user?.isLecturer ?? false;
          final isPureMentor =
              (reportRoleCtx?.isDisciplineMentor ?? false) &&
              !(reportRoleCtx?.isPrimarySupervisor ?? false);
          final projectId = (report['projectId'] as num?)?.toInt() ?? 0;
          final issuesText = textOf(report, 'issuesAndRisks', '');
          final risksText = textOf(report, 'risks', '');
          final duplicateRisk =
              issuesText.isNotEmpty &&
              risksText.isNotEmpty &&
              issuesText.trim() == risksText.trim();
          final bodyEntries = <(String, String)>[
            for (final entry in const {
              'summary': 'Tóm tắt',
              'completedWork': 'Đã hoàn thành',
              'inProgressWork': 'Đang thực hiện',
              'plannedWork': 'Kế hoạch',
              'issuesAndRisks': 'Vấn đề và rủi ro',
              'blockers': 'Vướng mắc',
              'risks': 'Rủi ro',
              'nextActions': 'Bước tiếp theo',
            }.entries)
              if (textOf(report, entry.key, '').isNotEmpty &&
                  !(entry.key == 'risks' && duplicateRisk))
                (entry.value, report[entry.key] as String),
          ];
          return [
            if (_notice != null) ...[
              FeedbackBanner(_notice!, failed: _failed),
              const SizedBox(height: 14),
            ],
            AcademicHeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'BÁO CÁO TIẾN ĐỘ',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                          color: AppColors.primary,
                        ),
                      ),
                      StatusBadge(
                        statusText(report['status']),
                        tone: StatusBadge.toneForStatus(
                          report['status'] as String?,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    statusText(report['reportType']),
                    style: const TextStyle(
                      fontSize: 20,
                      height: 1.3,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${displayDate(report['periodStart'])} – ${displayDate(report['periodEnd'])}',
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatusBadge(
                        'Người báo cáo: ${textOf(report, 'submittedByName')}',
                        icon: Icons.person_outline,
                        tone: StatusTone.neutral,
                      ),
                      if (report['isLate'] == true)
                        const StatusBadge(
                          'Nộp muộn',
                          icon: Icons.schedule,
                          tone: StatusTone.danger,
                        ),
                      if (report['submittedAt'] != null)
                        StatusBadge(
                          'Nộp: ${displayDate(report['submittedAt'])}',
                          icon: Icons.send_outlined,
                          tone: StatusTone.info,
                        ),
                      if (report['dueAt'] != null)
                        StatusBadge(
                          'Hạn: ${displayDate(report['dueAt'])}',
                          icon: Icons.event_outlined,
                          tone: StatusTone.neutral,
                        ),
                      if ((report['attachmentCount'] as num? ?? 0) > 0)
                        StatusBadge(
                          '${report['attachmentCount']} tệp đính kèm',
                          icon: Icons.attach_file,
                          tone: StatusTone.primary,
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isDraft && isStudent) ...[
                        AcademicAction(
                          label: 'Sửa & nộp báo cáo',
                          intent: ActionIntent.primary,
                          glyph: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: () async {
                            final saved = await Navigator.push<Json>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ReportEditorScreen(
                                  auth: widget.auth,
                                  projectId: projectId,
                                  existingReport: report,
                                ),
                              ),
                            );
                            if (saved != null && mounted) {
                              widget.onChanged?.call();
                              setState(() => _revision++);
                            }
                          },
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (!isPureMentor)
                        OutlinedButton.icon(
                          key: const Key('report-ai-summary-btn'),
                          label: const Text(
                            'Tóm tắt báo cáo bằng AI',
                            softWrap: true,
                          ),
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 18,
                          ),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => AiDocumentScreen(
                                auth: widget.auth,
                                title: 'Tóm tắt báo cáo',
                                load: () => widget.auth.request(
                                  '/api/v1/projects/$projectId/reports/${widget.id}/summary',
                                  requestTimeout: const Duration(seconds: 90),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (projectId > 0) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => ActionItemsScreen(
                                auth: widget.auth,
                                projectId: projectId,
                                progressReportId: widget.id,
                                onChanged: () {
                                  widget.onChanged?.call();
                                  if (mounted) setState(() => _revision++);
                                },
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.checklist_outlined, size: 18),
                          label: const Text('Xem việc cần làm từ báo cáo'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (report['weeklyFocusComparison'] is Json) ...[
              const SizedBox(height: 14),
              WeeklyFocusComparisonSection(
                comparison: report['weeklyFocusComparison'] as Json,
                frozen: !isDraft,
              ),
            ],
            if (evidenceFiles.isNotEmpty) ...[
              const SizedBox(height: 14),
              Surface(
                key: const Key('report-detail-evidence-section'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionHeader(
                      'Minh chứng đính kèm',
                      icon: Icons.attach_file_outlined,
                      trailing: StatusBadge('${evidenceFiles.length} tệp'),
                    ),
                    const SizedBox(height: 8),
                    for (final file in evidenceFiles)
                      Builder(
                        builder: (context) {
                          final fid = idOf(file);
                          final fName = textOf(file, 'fileName', 'Tệp #$fid');
                          final ct = file['contentType'] as String?;
                          final scan = file['scanStatus'] as String?;
                          final size =
                              (file['sizeBytes'] ?? file['fileSizeBytes'])
                                  as num?;
                          return Row(
                            children: [
                              Expanded(
                                child: AcademicFileRow(
                                  key: ValueKey('report-evidence-file-$fid'),
                                  fileName: fName,
                                  contentType: ct,
                                  sizeBytes: size,
                                  scanStatus: scan,
                                  annotationBadge: buildAnnotationSummaryBadge(
                                    annSummaries[fid],
                                  ),
                                  onTap: fid > 0
                                      ? () => showSafeDocumentPreviewSheet(
                                          context,
                                          auth: widget.auth,
                                          fileName: fName,
                                          contentType: ct,
                                          scanStatus: scan,
                                          safePreviewPath:
                                              '/api/v1/files/$fid/safe-preview',
                                          binaryDownloadPath:
                                              '/api/v1/files/$fid/download',
                                          streamPdfFileId: fid,
                                          onOpenDocumentAnnotations:
                                              (report['projectId'] as num?) !=
                                                  null
                                              ? () async {
                                                  final changed =
                                                      await showDocumentAnnotationsSheet(
                                                        context,
                                                        auth: widget.auth,
                                                        projectId:
                                                            (report['projectId']
                                                                    as num)
                                                                .toInt(),
                                                        targetType:
                                                            'PROJECT_FILE',
                                                        targetId: fid,
                                                        documentTitle: fName,
                                                      );
                                                  if (changed && mounted) {
                                                    await refresh();
                                                  }
                                                }
                                              : null,
                                        )
                                      : null,
                                ),
                              ),
                              if (fid > 0 && projectId > 0)
                                IconButton(
                                  key: ValueKey('report-file-annotate-$fid'),
                                  tooltip: 'Nhận xét tài liệu',
                                  onPressed: () async {
                                    final changed =
                                        await showDocumentAnnotationsSheet(
                                          context,
                                          auth: widget.auth,
                                          projectId: projectId,
                                          targetType: 'PROJECT_FILE',
                                          targetId: fid,
                                          documentTitle: fName,
                                        );
                                    if (changed && mounted) await refresh();
                                  },
                                  icon: const Icon(
                                    Icons.rate_review_outlined,
                                    size: 20,
                                    color: AppColors.primary,
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                  ],
                ),
              ),
            ],
            if (meetingMinutes.isNotEmpty) ...[
              const SizedBox(height: 14),
              Surface(
                key: const Key('report-detail-meeting-minutes-section'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionHeader(
                      'Biên bản họp liên quan trong kỳ',
                      icon: Icons.event_note_outlined,
                      trailing: StatusBadge('${meetingMinutes.length} buổi'),
                    ),
                    const SizedBox(height: 8),
                    for (final mtg in meetingMinutes)
                      Builder(
                        builder: (context) {
                          final mid =
                              (mtg['meetingId'] as num?)?.toInt() ?? idOf(mtg);
                          final mTitle = textOf(
                            mtg,
                            'title',
                            textOf(mtg, 'meetingTitle', 'Cuộc họp #$mid'),
                          );
                          final fullText = textOf(mtg, 'fullMinutesText', '');
                          final preview = textOf(mtg, 'summaryPreview', '');
                          return ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            childrenPadding: const EdgeInsets.only(bottom: 10),
                            title: Text(
                              mTitle,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                            subtitle: Text(
                              [
                                if (mtg['startAt'] != null)
                                  displayDate(mtg['startAt']),
                                if (mtg['isLocked'] == true) 'Đã khóa',
                                if (textOf(mtg, 'sourceLabel', '').isNotEmpty)
                                  textOf(mtg, 'sourceLabel'),
                              ].join(' · '),
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                            children: [
                              if (fullText.isNotEmpty || preview.isNotEmpty)
                                SelectableBody(
                                  fullText.isNotEmpty ? fullText : preview,
                                ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  if (fullText.isNotEmpty)
                                    OutlinedButton.icon(
                                      onPressed: () {
                                        Clipboard.setData(
                                          ClipboardData(text: fullText),
                                        );
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                  'Đã sao chép biên bản họp.',
                                                ),
                                              ),
                                            );
                                      },
                                      icon: const Icon(
                                        Icons.copy_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('Sao chép'),
                                    ),
                                  if (mid > 0)
                                    TextButton.icon(
                                      onPressed: () => Navigator.push(
                                        context,
                                        MaterialPageRoute<void>(
                                          builder: (_) => MeetingDetailScreen(
                                            auth: widget.auth,
                                            id: mid,
                                            onChanged: () =>
                                                widget.onChanged?.call(),
                                          ),
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.open_in_new,
                                        size: 16,
                                      ),
                                      label: const Text('Mở cuộc họp'),
                                    ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                  ],
                ),
              ),
            ],
            if (bodyEntries.isNotEmpty) ...[
              const SizedBox(height: 14),
              Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < bodyEntries.length; i++) ...[
                      if (i > 0)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 14),
                          child: Divider(),
                        ),
                      ContentSection(bodyEntries[i].$1, bodyEntries[i].$2),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            ...feedbackSections(recordsOf(report['feedbacks'])),
            if (isLecturer &&
                !(reportRoleCtx?.isStageReviewer ?? false) &&
                !isDraft) ...[
              const SizedBox(height: 14),
              FormSectionCard(
                title: 'Viết nhận xét giảng viên',
                icon: Icons.rate_review_outlined,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final quick in const [
                        'Tiến độ tốt, tiếp tục giữ nhịp.',
                        'Cần bổ sung minh chứng rõ hơn.',
                        'Ưu tiên xử lý sớm vướng mắc tồn đọng.',
                        'Cập nhật chi tiết kế hoạch tuần tới.',
                      ])
                        ActionChip(
                          label: Text(
                            quick,
                            style: const TextStyle(fontSize: 12),
                          ),
                          onPressed: _saving
                              ? null
                              : () {
                                  final cur = _feedbackCtrl.text.trim();
                                  _feedbackCtrl.text = cur.isEmpty
                                      ? quick
                                      : '$cur\n$quick';
                                },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('report-feedback-input'),
                    controller: _feedbackCtrl,
                    enabled: !_saving,
                    minLines: 2,
                    maxLines: 5,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                      hintText: 'Nhập nhận xét ngắn cho báo cáo tiến độ…',
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const Key('report-feedback-submit'),
                    onPressed: _saving ? null : () => _submitFeedback(report),
                    icon: const Icon(Icons.send_outlined, size: 18),
                    label: Text(_saving ? 'Đang gửi…' : 'Gửi nhận xét'),
                  ),
                ],
              ),
            ],
          ];
        },
      ),
    ),
  );
}

List<Widget> feedbackSections(List<Json> feedbacks) => [
  SectionHeader(
    'Phản hồi giảng viên',
    icon: Icons.rate_review_outlined,
    trailing: StatusBadge('${feedbacks.length}'),
  ),
  const SizedBox(height: 10),
  if (feedbacks.isEmpty)
    const EmptyStateCard(
      icon: Icons.chat_bubble_outline,
      title: 'Chưa có phản hồi.',
    ),
  for (final feedback in feedbacks)
    Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Surface(
        accentColor: AppColors.primary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                InitialsAvatar(
                  name: textOf(feedback, 'supervisorName'),
                  size: 36,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        textOf(feedback, 'supervisorName'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        displayDate(feedback['createdAt']),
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
            const SizedBox(height: 12),
            SelectableBody(textOf(feedback, 'feedbackText')),
          ],
        ),
      ),
    ),
];

class ExternalLinkButton extends StatefulWidget {
  const ExternalLinkButton({super.key, required this.uri});
  final Uri uri;
  @override
  State<ExternalLinkButton> createState() => _ExternalLinkButtonState();
}

class _ExternalLinkButtonState extends State<ExternalLinkButton> {
  String? _error;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FilledButton.icon(
        icon: const Icon(Icons.open_in_new),
        label: const Text('Mở liên kết họp'),
        onPressed: () async {
          setState(() => _error = null);
          try {
            final opened = await launchUrl(
              widget.uri,
              mode: LaunchMode.externalApplication,
            );
            if (!opened && mounted) {
              setState(
                () => _error = 'Không mở được liên kết ngoài. Bạn có thể sao chép địa chỉ bên dưới.',
              );
            }
          } catch (_) {
            if (mounted) {
              setState(
                () => _error = 'Không mở được liên kết ngoài. Bạn có thể sao chép địa chỉ bên dưới.',
              );
            }
          }
        },
      ),
      if (_error != null) ...[
        const SizedBox(height: 8),
        AcademicNotice(tone: NoticeTone.problem, message: _error!),
        const SizedBox(height: 4),
        SelectableText(widget.uri.toString()),
      ],
    ],
  );
}
