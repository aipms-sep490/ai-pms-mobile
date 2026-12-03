import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/web_app_config.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

/// M-12: Discipline Mentor reference notes (`PUT .../mentor-note`) + Read-only 20% process score
/// completion summary for Primary Supervisor (strictly ZERO numeric score editing or finalize on mobile).
class MentorProcessNotesScreen extends StatefulWidget {
  const MentorProcessNotesScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback? onChanged;

  @override
  State<MentorProcessNotesScreen> createState() =>
      _MentorProcessNotesScreenState();
}

class _MentorProcessNotesScreenState extends State<MentorProcessNotesScreen> {
  int _revision = 0;
  bool _saving = false;
  String? _notice;
  bool _failed = false;

  Future<Json> _load() => widget.auth.getJson(
    '/api/v1/projects/${widget.projectId}/individual-process-scores',
  );

  Future<void> _editMentorNote({
    required Object gateInstanceId,
    required Object studentId,
    required String studentName,
    required String initialNote,
    String? concurrencyToken,
  }) async {
    if (_saving) return;
    final savedText = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _MentorNoteEditSheet(
        studentName: studentName,
        initialNote: initialNote,
      ),
    );
    if (!mounted || savedText == null) return;

    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/gates/$gateInstanceId/individual-process-scores/$studentId/mentor-note',
        method: 'PUT',
        body: {
          'mentorReferenceNotes': savedText,
          if (concurrencyToken != null && concurrencyToken.isNotEmpty)
            'concurrencyToken': concurrencyToken,
        },
      );
      widget.onChanged?.call();
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã lưu ghi chú tham khảo cho $studentName.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openWebScoring() async {
    final uri = resolveWebAppUri('/supervisor/projects/${widget.projectId}');
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ghi chú Mentor & điểm 20%')),
    body: RemotePage<Json>(
      title: 'Quá trình 20%',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, data, refresh) {
        final isMentor =
            data['isDisciplineMentor'] == true ||
            textOf(data, 'myRole', '').toUpperCase().contains('MENTOR');
        final gates = data['gates'] is List
            ? recordsOf(data['gates'])
            : data['items'] is List
            ? recordsOf(data['items'])
            : const <Json>[];

        return [
          if (_notice != null) ...[
            Semantics(
              liveRegion: true,
              child: Surface(
                color: _failed ? AppColors.dangerSoft : AppColors.successBg,
                borderColor: _failed
                    ? AppColors.dangerBorder
                    : AppColors.successBorder,
                padding: const EdgeInsets.all(14),
                child: Text(
                  _notice!,
                  style: TextStyle(
                    color: _failed ? AppColors.danger : AppColors.success,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          AttentionBanner(
            title: isMentor
                ? 'Quyền Cố vấn chuyên môn (Discipline Mentor)'
                : 'Bảng điểm quá trình 20% (chế độ đọc trên di động)',
            message: isMentor
                ? 'Bạn có thể gửi nhận xét tham khảo cho sinh viên thuộc chuyên ngành phụ trách. Việc nhập điểm số và chốt điểm thuộc GVHD Chính trên web.'
                : 'Việc nhập ma trận điểm số 20% và chốt điểm (Finalize) được tối ưu trên AI-PMS web.',
            icon: Icons.school_outlined,
            action: OutlinedButton.icon(
              onPressed: _openWebScoring,
              icon: const Icon(Icons.open_in_new, size: 17),
              label: const Text('Mở bảng chấm 20% trên Web'),
            ),
          ),
          const SizedBox(height: 18),
          if (gates.isEmpty)
            const Surface(
              child: Text('Chưa có dữ liệu điểm quá trình theo cổng G1–G3.'),
            ),
          for (final gate in gates)
            Builder(
              builder: (context) {
                final gateId = gate['gateInstanceId'] ?? gate['id'];
                final gateCode = textOf(
                  gate,
                  'gateCode',
                  textOf(gate, 'code', 'Gate'),
                );
                final finalized = gate['isFinalized'] == true;
                final scores = gate['scores'] is List
                    ? recordsOf(gate['scores'])
                    : gate['students'] is List
                    ? recordsOf(gate['students'])
                    : const <Json>[];

                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionHeader(
                        '$gateCode · ${textOf(gate, 'gateName', 'Cổng kiểm duyệt')}',
                        trailing: StatusBadge(
                          finalized ? 'Đã chốt điểm' : 'Đang mở',
                          tone: finalized
                              ? StatusTone.success
                              : StatusTone.warning,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (scores.isEmpty)
                        const Surface(
                          child: Text(
                            'Chưa có bản ghi sinh viên cho cổng này.',
                          ),
                        ),
                      for (final row in scores)
                        Builder(
                          builder: (context) {
                            final studentId = row['studentId'] ?? row['userId'];
                            final name = textOf(
                              row,
                              'studentFullName',
                              textOf(row, 'fullName', 'Sinh viên #$studentId'),
                            );
                            final mentorNote = textOf(
                              row,
                              'mentorReferenceNotes',
                              '',
                            );
                            final canEditNote =
                                !finalized &&
                                (row['canEditMentorNote'] == true ||
                                    (isMentor &&
                                        row['canEditMentorNote'] != false));
                            final score = row['score'] ?? row['processScore'];

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Surface(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 15,
                                            ),
                                          ),
                                        ),
                                        if (score is num)
                                          StatusBadge(
                                            '${score.toStringAsFixed(1)}/10',
                                            tone: StatusTone.info,
                                          ),
                                      ],
                                    ),
                                    if (textOf(
                                      row,
                                      'majorName',
                                      '',
                                    ).isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        textOf(row, 'majorName'),
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    Text(
                                      mentorNote.isEmpty
                                          ? 'Chưa có ghi chú tham khảo từ Mentor.'
                                          : 'Ghi chú Mentor: $mentorNote',
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        height: 1.45,
                                      ),
                                    ),
                                    if (canEditNote &&
                                        gateId != null &&
                                        studentId != null) ...[
                                      const SizedBox(height: 10),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: OutlinedButton.icon(
                                          key: ValueKey(
                                            'edit-mentor-note-$gateId-$studentId',
                                          ),
                                          onPressed: _saving
                                              ? null
                                              : () => _editMentorNote(
                                                  gateInstanceId: gateId,
                                                  studentId: studentId,
                                                  studentName: name,
                                                  initialNote: mentorNote,
                                                  concurrencyToken:
                                                      row['concurrencyToken']
                                                          as String?,
                                                ),
                                          icon: const Icon(
                                            Icons.edit_note_outlined,
                                            size: 18,
                                          ),
                                          label: const Text(
                                            'Ghi chú tham khảo (Mentor)',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                );
              },
            ),
        ];
      },
    ),
  );
}

class _MentorNoteEditSheet extends StatefulWidget {
  const _MentorNoteEditSheet({
    required this.studentName,
    required this.initialNote,
  });

  final String studentName;
  final String initialNote;

  @override
  State<_MentorNoteEditSheet> createState() => _MentorNoteEditSheetState();
}

class _MentorNoteEditSheetState extends State<_MentorNoteEditSheet> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialNote,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + inset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Ghi chú tham khảo của Mentor',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            Text(
              'Sinh viên: ${widget.studentName} · GVHD Chính sẽ tham khảo khi chấm 20% quá trình trên web.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('mentor-note-field'),
              controller: _ctrl,
              minLines: 3,
              maxLines: 6,
              maxLength: 2000,
              decoration: const InputDecoration(
                labelText: 'Nhận xét chuyên môn tham khảo',
                hintText: 'Đánh giá mức độ đóng góp chuyên môn của sinh viên…',
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  key: const Key('mentor-note-save-btn'),
                  onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
                  child: const Text('Lưu ghi chú'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
