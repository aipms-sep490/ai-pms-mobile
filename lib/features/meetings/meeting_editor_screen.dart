import 'package:material_ui/material_ui.dart';

import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

/// Quick meeting scheduler backed by `POST /api/v1/projects/{projectId}/meetings`.
class MeetingEditorScreen extends StatefulWidget {
  const MeetingEditorScreen({
    super.key,
    required this.auth,
    required this.projectId,
  });

  final AuthController auth;
  final int projectId;

  @override
  State<MeetingEditorScreen> createState() => _MeetingEditorScreenState();
}

class _MeetingEditorScreenState extends State<MeetingEditorScreen> {
  final _form = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _agendaCtrl = TextEditingController();
  final _locationCtrl = TextEditingController();
  final _urlCtrl = TextEditingController();

  DateTime _startLocal = DateTime.now().add(const Duration(hours: 2));
  int _durationMinutes = 60;
  String _channelChoice = 'IN_APP_VIDEO'; // IN_APP_VIDEO | ONSITE | EXTERNAL
  bool _saving = false;
  bool _dirty = false;
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _agendaCtrl.dispose();
    _locationCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirmDiscard(bool didPop) async {
    if (didPop || _saving) return;
    if (!_dirty) {
      if (mounted && Navigator.canPop(context)) Navigator.pop(context);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Bỏ lịch họp đang soạn?'),
        content: const Text('Thông tin lịch họp chưa lưu sẽ bị bỏ.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Tiếp tục soạn'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Bỏ bản soạn'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      setState(() => _dirty = false);
      Navigator.pop(context);
    }
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = await showDatePicker(
      context: context,
      initialDate: _startLocal.isBefore(today) ? today : _startLocal,
      firstDate: today,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startLocal),
    );
    if (!mounted || time == null) return;
    setState(() {
      _startLocal = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      _dirty = true;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    if (_startLocal.isBefore(
      DateTime.now().subtract(const Duration(minutes: 5)),
    )) {
      setState(
        () => _error = 'Thời gian bắt đầu không được nằm trong quá khứ.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final startUtc = _startLocal.toUtc();
      final endUtc = startUtc.add(Duration(minutes: _durationMinutes));
      // Backend MeetingDeliveryRules strictly allows ONSITE, REMOTE, or HYBRID.
      final deliveryMode = _channelChoice == 'ONSITE' ? 'ONSITE' : 'REMOTE';
      final videoChannel = switch (_channelChoice) {
        'IN_APP_VIDEO' => 'IN_APP_VIDEO',
        'EXTERNAL' => 'EXTERNAL_LINK',
        _ => 'NONE',
      };
      final created = objectOf(
        await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/meetings',
          method: 'POST',
          body: {
            'title': _titleCtrl.text.trim(),
            'agenda': _agendaCtrl.text.trim().isEmpty
                ? null
                : _agendaCtrl.text.trim(),
            'startAt': startUtc.toIso8601String(),
            'endAt': endUtc.toIso8601String(),
            'location':
                _channelChoice == 'ONSITE' &&
                    _locationCtrl.text.trim().isNotEmpty
                ? _locationCtrl.text.trim()
                : null,
            'onlineUrl':
                _channelChoice == 'EXTERNAL' && _urlCtrl.text.trim().isNotEmpty
                ? _urlCtrl.text.trim()
                : null,
            'meetingDeliveryMode': deliveryMode,
            'videoChannel': videoChannel,
          },
        ),
      );
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.dashboard,
        SyncTopic.project,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _dirty = false;
          _saving = false;
        });
        Navigator.pop(context, created);
      }
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving && !_dirty,
    onPopInvokedWithResult: (didPop, _) => _confirmDiscard(didPop),
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Tạo lịch họp'),
        automaticallyImplyLeading: !_saving,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Form(
              key: _form,
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                children: [
                  if (_error != null) ...[
                    Notice(_error!),
                    const SizedBox(height: 14),
                  ],
                  FormSectionCard(
                    title: 'Thông tin cuộc họp',
                    icon: Icons.event_outlined,
                    children: [
                      TextFormField(
                        key: const Key('meeting-title-field'),
                        controller: _titleCtrl,
                        enabled: !_saving,
                        maxLength: 255,
                        onChanged: (_) => setState(() => _dirty = true),
                        decoration: const InputDecoration(
                          labelText: 'Tiêu đề cuộc họp (bắt buộc)',
                          hintText: 'Ví dụ: Họp rà soát tiến độ tuần 7',
                        ),
                        validator: (v) => (v?.trim().isEmpty ?? true)
                            ? 'Nhập tiêu đề cuộc họp.'
                            : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _agendaCtrl,
                        enabled: !_saving,
                        minLines: 2,
                        maxLines: 5,
                        maxLength: 2000,
                        onChanged: (_) => setState(() => _dirty = true),
                        decoration: const InputDecoration(
                          labelText: 'Nội dung họp',
                          hintText: 'Các đầu mục cần trao đổi & quyết định…',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FormSectionCard(
                    title: 'Thời gian & hình thức',
                    icon: Icons.schedule_outlined,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.calendar_today_outlined,
                          color: AppColors.primary,
                        ),
                        title: const Text('Bắt đầu (giờ thiết bị)'),
                        subtitle: Text(
                          displayDate(_startLocal.toUtc().toIso8601String()),
                        ),
                        trailing: const Icon(Icons.edit_outlined, size: 18),
                        onTap: _saving ? null : _pickDateTime,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Thời lượng',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      HorizontalChoices(
                        children: [
                          for (final mins in const [30, 45, 60, 90])
                            ChoiceChip(
                              label: Text('$mins phút'),
                              selected: _durationMinutes == mins,
                              onSelected: _saving
                                  ? null
                                  : (_) =>
                                        setState(() => _durationMinutes = mins),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Hình thức tổ chức',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      HorizontalChoices(
                        children: [
                          ChoiceChip(
                            label: const Text('Phòng video tích hợp'),
                            selected: _channelChoice == 'IN_APP_VIDEO',
                            onSelected: _saving
                                ? null
                                : (_) => setState(
                                    () => _channelChoice = 'IN_APP_VIDEO',
                                  ),
                          ),
                          ChoiceChip(
                            label: const Text('Trực tiếp'),
                            selected: _channelChoice == 'ONSITE',
                            onSelected: _saving
                                ? null
                                : (_) =>
                                      setState(() => _channelChoice = 'ONSITE'),
                          ),
                          ChoiceChip(
                            label: const Text('Liên kết ngoài'),
                            selected: _channelChoice == 'EXTERNAL',
                            onSelected: _saving
                                ? null
                                : (_) => setState(
                                    () => _channelChoice = 'EXTERNAL',
                                  ),
                          ),
                        ],
                      ),
                      if (_channelChoice == 'ONSITE') ...[
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _locationCtrl,
                          enabled: !_saving,
                          maxLength: 255,
                          onChanged: (_) => setState(() => _dirty = true),
                          decoration: const InputDecoration(
                            labelText: 'Địa điểm (bắt buộc)',
                            hintText: 'Ví dụ: Phòng học P.302 hoặc Thư viện',
                          ),
                          validator: (v) =>
                              _channelChoice == 'ONSITE' &&
                                  (v?.trim().isEmpty ?? true)
                              ? 'Nhập địa điểm cho buổi họp trực tiếp.'
                              : null,
                        ),
                      ],
                      if (_channelChoice == 'EXTERNAL') ...[
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _urlCtrl,
                          enabled: !_saving,
                          maxLength: 1000,
                          keyboardType: TextInputType.url,
                          onChanged: (_) => setState(() => _dirty = true),
                          decoration: const InputDecoration(
                            labelText: 'Liên kết họp (https://…)',
                            hintText: 'https://meet.google.com/…',
                          ),
                          validator: (v) {
                            if (_channelChoice != 'EXTERNAL') return null;
                            final uri = externalUri(v);
                            if (uri == null || uri.scheme != 'https') {
                              return 'Nhập liên kết https hợp lệ (phải bắt đầu bằng https://).';
                            }
                            return null;
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: FilledButton.icon(
            key: const Key('meeting-save-btn'),
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.onNavy,
                    ),
                  )
                : const Icon(Icons.event_available_outlined, size: 18),
            label: Text(_saving ? 'Đang tạo lịch…' : 'Tạo lịch họp'),
          ),
        ),
      ),
    ),
  );
}

/// Opens a full keyboard-safe bottom sheet for updating meeting notes,
/// minutes, decisions, and blockers via `PUT /api/v1/meetings/{id}/notes`.
Future<Json?> showMeetingNotesSheet(
  BuildContext context, {
  required String initialNotes,
  required String initialMinutes,
  required String initialDecisions,
  required String initialBlockers,
}) => showModalBottomSheet<Json>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => _MeetingNotesSheet(
    initialNotes: initialNotes,
    initialMinutes: initialMinutes,
    initialDecisions: initialDecisions,
    initialBlockers: initialBlockers,
  ),
);

class _MeetingNotesSheet extends StatefulWidget {
  const _MeetingNotesSheet({
    required this.initialNotes,
    required this.initialMinutes,
    required this.initialDecisions,
    required this.initialBlockers,
  });

  final String initialNotes;
  final String initialMinutes;
  final String initialDecisions;
  final String initialBlockers;

  @override
  State<_MeetingNotesSheet> createState() => _MeetingNotesSheetState();
}

class _MeetingNotesSheetState extends State<_MeetingNotesSheet> {
  late final _notesCtrl = TextEditingController(text: widget.initialNotes);
  late final _minutesCtrl = TextEditingController(text: widget.initialMinutes);
  late final _decisionsCtrl = TextEditingController(
    text: widget.initialDecisions,
  );
  late final _blockersCtrl = TextEditingController(
    text: widget.initialBlockers,
  );

  @override
  void dispose() {
    _notesCtrl.dispose();
    _minutesCtrl.dispose();
    _decisionsCtrl.dispose();
    _blockersCtrl.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop<Json>(context, {
    'meetingNotes': _notesCtrl.text.trim().isEmpty
        ? null
        : _notesCtrl.text.trim(),
    'minutes': _minutesCtrl.text.trim().isEmpty
        ? null
        : _minutesCtrl.text.trim(),
    'decisions': _decisionsCtrl.text.trim().isEmpty
        ? null
        : _decisionsCtrl.text.trim(),
    'blockers': _blockersCtrl.text.trim().isEmpty
        ? null
        : _blockersCtrl.text.trim(),
  });

  @override
  Widget build(BuildContext context) => KeyboardSafeSheet(
    title: 'Cập nhật ghi chú & biên bản',
    subtitle: 'Nội dung được lưu theo phiên bản biên bản của cuộc họp.',
    footer: Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: AcademicAction(
            buttonKey: const Key('meeting-notes-save-btn'),
            label: 'Lưu biên bản',
            intent: ActionIntent.primary,
            onPressed: _save,
          ),
        ),
      ],
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('meeting-notes-input'),
          controller: _notesCtrl,
          minLines: 2,
          maxLines: 4,
          maxLength: 4000,
          decoration: const InputDecoration(labelText: 'Ghi chú cuộc họp'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _minutesCtrl,
          minLines: 3,
          maxLines: 6,
          maxLength: 10000,
          decoration: const InputDecoration(labelText: 'Biên bản chi tiết'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _decisionsCtrl,
          minLines: 2,
          maxLines: 4,
          maxLength: 4000,
          decoration: const InputDecoration(labelText: 'Quyết định đã chốt'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _blockersCtrl,
          minLines: 2,
          maxLines: 4,
          maxLength: 4000,
          decoration: const InputDecoration(labelText: 'Vướng mắc'),
        ),
      ],
    ),
  );
}

/// Dialog for quickly updating meeting notes/minutes/decisions/blockers
/// via `PUT /api/v1/meetings/{id}/notes`.
class MeetingNotesDialog extends StatefulWidget {
  const MeetingNotesDialog({
    super.key,
    required this.initialNotes,
    required this.initialMinutes,
    required this.initialDecisions,
    required this.initialBlockers,
  });

  final String initialNotes;
  final String initialMinutes;
  final String initialDecisions;
  final String initialBlockers;

  @override
  State<MeetingNotesDialog> createState() => _MeetingNotesDialogState();
}

class _MeetingNotesDialogState extends State<MeetingNotesDialog> {
  late final _notesCtrl = TextEditingController(text: widget.initialNotes);
  late final _minutesCtrl = TextEditingController(text: widget.initialMinutes);
  late final _decisionsCtrl = TextEditingController(
    text: widget.initialDecisions,
  );
  late final _blockersCtrl = TextEditingController(
    text: widget.initialBlockers,
  );

  @override
  void dispose() {
    _notesCtrl.dispose();
    _minutesCtrl.dispose();
    _decisionsCtrl.dispose();
    _blockersCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Cập nhật ghi chú & biên bản'),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('meeting-notes-input'),
            controller: _notesCtrl,
            minLines: 2,
            maxLines: 4,
            maxLength: 4000,
            decoration: const InputDecoration(labelText: 'Ghi chú cuộc họp'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _minutesCtrl,
            minLines: 2,
            maxLines: 5,
            maxLength: 10000,
            decoration: const InputDecoration(labelText: 'Biên bản chi tiết'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _decisionsCtrl,
            minLines: 1,
            maxLines: 3,
            maxLength: 4000,
            decoration: const InputDecoration(labelText: 'Quyết định đã chốt'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _blockersCtrl,
            minLines: 1,
            maxLines: 3,
            maxLength: 4000,
            decoration: const InputDecoration(labelText: 'Vướng mắc'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        key: const Key('meeting-notes-save-btn'),
        onPressed: () => Navigator.pop<Json>(context, {
          'meetingNotes': _notesCtrl.text.trim().isEmpty
              ? null
              : _notesCtrl.text.trim(),
          'minutes': _minutesCtrl.text.trim().isEmpty
              ? null
              : _minutesCtrl.text.trim(),
          'decisions': _decisionsCtrl.text.trim().isEmpty
              ? null
              : _decisionsCtrl.text.trim(),
          'blockers': _blockersCtrl.text.trim().isEmpty
              ? null
              : _blockersCtrl.text.trim(),
        }),
        child: const Text('Lưu biên bản'),
      ),
    ],
  );
}
