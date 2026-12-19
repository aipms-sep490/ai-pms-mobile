import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

const _meetingAiTimeout = Duration(seconds: 90);

enum _CopilotTab { transcript, summary, ask, coach }

const _quickAskPrompts = [
  'Tóm tắt nhanh 5 phút gần nhất',
  'Đã chốt việc gì và ai phụ trách?',
  'Có vướng mắc hay rủi ro nào vừa nêu?',
  'GVHD vừa góp ý hoặc yêu cầu sửa gì?',
  'Còn nội dung chương trình họp nào chưa bàn?',
];

/// Full Meeting AI Copilot screen integrating all 9 `MeetingVideoAiController`
/// endpoints: workspace feed, manual transcript, audio clip STT, highlight,
/// delete, insights history, live/full summarize, Q&A ask, and AI coach.
class MeetingAiCopilotScreen extends StatelessWidget {
  const MeetingAiCopilotScreen({
    super.key,
    required this.auth,
    required this.meetingId,
    this.projectId,
    this.meetingTitle,
    this.concurrencyToken,
    this.isLiveRoom = false,
    this.onApplyMinutesToNotes,
    this.onApplySupervisorFeedback,
    this.onChanged,
  });

  final AuthController auth;
  final int meetingId;
  final int? projectId;
  final String? meetingTitle;
  final String? concurrencyToken;
  final bool isLiveRoom;
  final Future<void> Function(String minutes)? onApplyMinutesToNotes;
  final ValueChanged<String>? onApplySupervisorFeedback;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Trợ lý họp AI')),
    body: MeetingAiCopilotBody(
      auth: auth,
      meetingId: meetingId,
      projectId: projectId,
      meetingTitle: meetingTitle,
      concurrencyToken: concurrencyToken,
      isLiveRoom: isLiveRoom,
      onApplyMinutesToNotes: onApplyMinutesToNotes,
      onApplySupervisorFeedback: onApplySupervisorFeedback,
      onChanged: onChanged,
    ),
  );
}

/// Opens the Meeting AI Copilot in a tall draggable sheet from `VideoMeetingScreen`.
Future<void> showMeetingAiCopilotSheet(
  BuildContext context, {
  required AuthController auth,
  required int meetingId,
  int? projectId,
  String? meetingTitle,
  String? concurrencyToken,
  VoidCallback? onChanged,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (sheet) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
    child: SizedBox(
      height: MediaQuery.sizeOf(sheet).height * 0.86,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
            child: Row(
              children: [
                const Icon(
                  Icons.auto_awesome_outlined,
                  size: 20,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Trợ lý họp AI',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng Trợ lý họp AI',
                  onPressed: () => Navigator.pop(sheet),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: MeetingAiCopilotBody(
              auth: auth,
              meetingId: meetingId,
              projectId: projectId,
              meetingTitle: meetingTitle,
              concurrencyToken: concurrencyToken,
              isLiveRoom: true,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    ),
  ),
);

class MeetingAiCopilotBody extends StatefulWidget {
  const MeetingAiCopilotBody({
    super.key,
    required this.auth,
    required this.meetingId,
    this.projectId,
    this.meetingTitle,
    this.concurrencyToken,
    this.isLiveRoom = false,
    this.onApplyMinutesToNotes,
    this.onApplySupervisorFeedback,
    this.onChanged,
  });

  final AuthController auth;
  final int meetingId;
  final int? projectId;
  final String? meetingTitle;
  final String? concurrencyToken;
  final bool isLiveRoom;
  final Future<void> Function(String minutes)? onApplyMinutesToNotes;
  final ValueChanged<String>? onApplySupervisorFeedback;
  final VoidCallback? onChanged;

  @override
  State<MeetingAiCopilotBody> createState() => _MeetingAiCopilotBodyState();
}

class _MeetingAiCopilotBodyState extends State<MeetingAiCopilotBody>
    with WidgetsBindingObserver {
  static const _maxAudioBytes =
      15 * 1024 * 1024; // 15 MiB matching BE MeetingAudioClipLimit

  final _noteCtrl = TextEditingController();
  final _askCtrl = TextEditingController();
  final _transcriptSearchCtrl = TextEditingController();

  _CopilotTab _tab = _CopilotTab.summary;
  bool _loading = true;
  bool _busy = false;
  bool _highlightOnly = false;
  bool _noteHighlighted = false;
  String _transcriptSearch = '';
  String _speakerFilter = '';
  int? _focusedSegmentId;
  bool _aiAvailable = true;
  bool _audioSttConfigured = false;
  bool _inForeground = true;

  String? _error;
  String? _notice;
  bool _noticeFailed = false;

  int? _resolvedProjectId;
  String? _resolvedToken;
  int? _lastSegmentId;
  final _segments = <Json>[];
  final _speakerStats = <Json>[];
  final _insights = <Json>[];
  int? _selectedInsightId;

  final _qaHistory = <Json>[];
  Json? _coachResult;
  String? _coachBusyMode;
  String? _summaryBusyMode;
  final _createdActionKeys = <String>{};
  final _createdTaskKeys = <String>{};
  final _savedDecisions = <String>{};
  Timer? _pollTimer;

  String get _base => '/api/v1/meetings/${widget.meetingId}/video/ai';
  bool get _isLecturer => widget.auth.user?.isLecturer ?? false;
  int? get _currentUserId => widget.auth.user?.id;

  Json? get _activeInsight {
    if (_insights.isEmpty) return null;
    if (_selectedInsightId != null) {
      for (final item in _insights) {
        if (idOf(item) == _selectedInsightId) return item;
      }
    }
    return _insights.first;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resolvedProjectId = widget.projectId;
    _resolvedToken = widget.concurrencyToken;
    _tab = widget.isLiveRoom ? _CopilotTab.transcript : _CopilotTab.summary;
    _loadAll();
    if (widget.isLiveRoom) {
      _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
        if (mounted && _inForeground && !_busy && !_loading) {
          _loadWorkspace(incremental: true);
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _inForeground = state == AppLifecycleState.resumed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _noteCtrl.dispose();
    _askCtrl.dispose();
    _transcriptSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await Future.wait([
        _loadWorkspace(incremental: false),
        _loadInsights(),
        if (_resolvedProjectId == null || _resolvedToken == null)
          _loadMeetingMeta(),
      ]);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMeetingMeta() async {
    try {
      final meeting = await widget.auth.getJson(
        '/api/v1/meetings/${widget.meetingId}',
      );
      if (!mounted) return;
      _resolvedProjectId ??= meeting['projectId'] is int
          ? meeting['projectId'] as int
          : null;
      _resolvedToken ??= meeting['concurrencyToken'] as String?;
    } catch (_) {
      // Optional enrichment when launched from VideoMeetingScreen.
    }
  }

  Future<void> _loadWorkspace({required bool incremental}) async {
    final query = incremental && _lastSegmentId != null && _lastSegmentId! > 0
        ? '?afterSegmentId=$_lastSegmentId'
        : '';
    try {
      final raw = await widget.auth.request('$_base/workspace$query');
      if (!mounted || raw is! Map) return;
      final feed = objectOf(raw);
      final incoming = recordsOf(feed['segments'] ?? const []);
      setState(() {
        _aiAvailable = feed['aiAvailable'] != false;
        _audioSttConfigured = feed['audioSttConfigured'] == true;
        if (feed['speakerStats'] is List) {
          _speakerStats
            ..clear()
            ..addAll(recordsOf(feed['speakerStats']));
        }
        if (incremental) {
          final byId = {for (final seg in _segments) idOf(seg): seg};
          for (final seg in incoming) {
            byId[idOf(seg)] = seg;
          }
          _segments
            ..clear()
            ..addAll(byId.values);
        } else {
          _segments
            ..clear()
            ..addAll(incoming);
        }
        if (feed['lastSegmentId'] is num) {
          _lastSegmentId = (feed['lastSegmentId'] as num).toInt();
        } else if (_segments.isNotEmpty) {
          _lastSegmentId = idOf(_segments.last);
        }
        if (feed['latestInsight'] is Map && _insights.isEmpty) {
          final latest = objectOf(feed['latestInsight']);
          _insights.add(latest);
          _selectedInsightId ??= idOf(latest);
        }
      });
    } catch (error) {
      if (error is ApiException &&
          (error.statusCode == 401 || error.statusCode == 403)) {
        _pollTimer?.cancel();
      }
      if (!incremental && mounted) rethrow;
    }
  }

  Future<void> _loadInsights() async {
    try {
      final raw = await widget.auth.request('$_base/insights?limit=10');
      if (!mounted || raw == null) return;
      final list = recordsOf(raw);
      setState(() {
        _insights
          ..clear()
          ..addAll(list);
        if (_insights.isNotEmpty) {
          _selectedInsightId ??= idOf(_insights.first);
        }
      });
    } catch (_) {
      // Workspace error is surfaced if AI feature is disabled/denied.
    }
  }

  Future<void> _appendManualNote() async {
    final content = _noteCtrl.text.trim();
    if (_busy || content.isEmpty) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final created = objectOf(
        await widget.auth.request(
          '$_base/transcript',
          method: 'POST',
          body: {
            'content': content,
            'language': 'vi-VN',
            'source': 'MANUAL_NOTE',
            'isHighlighted': _noteHighlighted,
          },
        ),
      );
      if (!mounted) return;
      _noteCtrl.clear();
      setState(() {
        _noteHighlighted = false;
        _segments.add(created);
        // Do NOT advance _lastSegmentId here so concurrent speakers' earlier segments are never skipped.
        _noticeFailed = false;
        _notice = 'Đã thêm ghi chú vào lời thoại cuộc họp.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uploadAudioClip() async {
    if (_busy) return;
    try {
      final file = await FilePicker.pickFile();
      if (file == null || !mounted) return;
      final dot = file.name.lastIndexOf('.');
      final ext = dot > 0 && dot < file.name.length - 1
          ? file.name.substring(dot + 1).toLowerCase()
          : '';
      const mimeMap = {
        'wav': 'audio/wav',
        'mp3': 'audio/mpeg',
        'm4a': 'audio/mp4',
        'ogg': 'audio/ogg',
        'webm': 'audio/webm',
      };
      if (!mimeMap.containsKey(ext)) {
        setState(() {
          _noticeFailed = true;
          _notice = 'Chọn tệp âm thanh WAV, MP3, M4A, OGG hoặc WebM.';
        });
        return;
      }
      final fileSize = await file.length();
      if (fileSize != null && fileSize > _maxAudioBytes) {
        if (mounted) {
          setState(() {
            _noticeFailed = true;
            _notice = 'Tệp âm thanh vượt quá giới hạn 15 MB.';
          });
        }
        return;
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxAudioBytes) {
        if (mounted) {
          setState(() {
            _noticeFailed = true;
            _notice = 'Tệp âm thanh vượt quá giới hạn 15 MB.';
          });
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _busy = true;
        _notice = null;
      });
      final created = objectOf(
        await widget.auth.request(
          '$_base/transcribe-audio',
          method: 'POST',
          body: {'language': 'vi-VN'},
          upload: ApiUpload(
            file.name,
            bytes,
            field: 'file',
            contentType: mimeMap[ext]!,
          ),
          requestTimeout: _meetingAiTimeout,
        ),
      );
      if (!mounted) return;
      setState(() {
        _segments.add(created);
        _noticeFailed = false;
        _notice = 'Đã gỡ băng đoạn âm thanh vào lời thoại.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleHighlight(Json segment) async {
    if (_busy) return;
    final segId = idOf(segment);
    final next = segment['isHighlighted'] != true;
    setState(() => _busy = true);
    try {
      final updated = objectOf(
        await widget.auth.request(
          '$_base/transcript/$segId/highlight',
          method: 'PATCH',
          body: {'isHighlighted': next},
        ),
      );
      if (!mounted) return;
      setState(() {
        final idx = _segments.indexWhere((s) => idOf(s) == segId);
        if (idx >= 0) _segments[idx] = updated;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteSegment(Json segment) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Xóa đoạn ghi chú này?'),
        content: const Text(
          'Đoạn lời thoại này sẽ bị gỡ khỏi mạch hội thoại cuộc họp.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: ActionIntent.danger.style,
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final segId = idOf(segment);
    setState(() => _busy = true);
    try {
      await widget.auth.request('$_base/transcript/$segId', method: 'DELETE');
      if (!mounted) return;
      setState(() {
        _segments.removeWhere((s) => idOf(s) == segId);
        _noticeFailed = false;
        _notice = 'Đã xóa đoạn lời thoại.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _generateSummary(String mode) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _summaryBusyMode = mode;
      _notice = null;
    });
    try {
      final insight = objectOf(
        await widget.auth.request(
          '$_base/summarize',
          method: 'POST',
          body: {'mode': mode, if (mode == 'LIVE_PULSE') 'recentMinutes': 10},
          requestTimeout: _meetingAiTimeout,
        ),
      );
      if (!mounted) return;
      setState(() {
        _insights.removeWhere((x) => idOf(x) == idOf(insight));
        _insights.insert(0, insight);
        _selectedInsightId = idOf(insight);
        _tab = _CopilotTab.summary;
        _noticeFailed = false;
        _notice = mode == 'LIVE_PULSE'
            ? 'Đã tạo tóm tắt nhanh.'
            : 'Đã tạo biên bản cuộc họp đầy đủ.';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _summaryBusyMode = null;
        });
      }
    }
  }

  Future<void> _askMeetingAi([String? preset]) async {
    final question = (preset ?? _askCtrl.text).trim();
    if (_busy || question.isEmpty) return;
    if (preset != null) _askCtrl.text = preset;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final answer = objectOf(
        await widget.auth.request(
          '$_base/ask',
          method: 'POST',
          body: {'question': question, 'recentMinutes': null},
          requestTimeout: _meetingAiTimeout,
        ),
      );
      if (!mounted) return;
      _askCtrl.clear();
      setState(() {
        _qaHistory.insert(0, answer);
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runCoach(String mode) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _coachBusyMode = mode;
      _notice = null;
    });
    try {
      final result = objectOf(
        await widget.auth.request(
          '$_base/coach',
          method: 'POST',
          body: {'mode': mode, 'recentMinutes': null},
          requestTimeout: _meetingAiTimeout,
        ),
      );
      if (!mounted) return;
      setState(() {
        _coachResult = result;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _coachBusyMode = null;
        });
      }
    }
  }

  Future<void> _createActionItemFromAi(Json item, String key) async {
    final projectId = _resolvedProjectId;
    if (_busy || projectId == null || projectId <= 0) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final rawDue = item['dueAt'] is String
          ? (item['dueAt'] as String).trim()
          : '';
      final parsedDue = rawDue.isNotEmpty ? parseApiUtcTimestamp(rawDue) : null;
      final includeDue =
          parsedDue != null &&
          !parsedDue.isBefore(widget.auth.api.serverNowUtc());
      await widget.auth.request(
        '/api/v1/projects/$projectId/action-items',
        method: 'POST',
        body: {
          'sourceType': 'MEETING',
          'meetingId': widget.meetingId,
          'title': textOf(item, 'title', 'Mục hành động'),
          if (textOf(item, 'description', '').isNotEmpty)
            'description': item['description'],
          if (item['ownerId'] is int || item['assigneeUserId'] is int)
            'ownerId': item['ownerId'] ?? item['assigneeUserId'],
          if (includeDue) 'dueAt': rawDue,
        },
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: projectId);
      if (mounted) {
        setState(() {
          _createdActionKeys.add(key);
          _noticeFailed = false;
          _notice = 'Đã tạo việc cần làm từ gợi ý AI.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createTaskFromAi(Json item, String key) async {
    final projectId = _resolvedProjectId;
    if (_busy || projectId == null || projectId <= 0) return;
    List<Json> milestones = const [];
    try {
      final raw = await widget.auth.request(
        '/api/v1/milestones/project/$projectId',
      );
      milestones = recordsOf(raw).where((m) {
        final st = textOf(m, 'status', '').toUpperCase();
        return st != 'COMPLETED' && st != 'CANCELLED';
      }).toList();
    } catch (_) {}
    if (!mounted) return;
    if (milestones.isEmpty) {
      setState(() {
        _noticeFailed = true;
        _notice = 'Đồ án chưa có Mốc tiến độ đang mở để tạo công việc mới.';
      });
      return;
    }
    int selectedMilestoneId = idOf(milestones.first);
    final chosenMilestone = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
          title: 'Tạo công việc từ gợi ý AI',
          subtitle: textOf(item, 'title'),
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
                  onPressed: () => Navigator.pop(sheetCtx, selectedMilestoneId),
                  child: const Text('Tạo công việc'),
                ),
              ),
            ],
          ),
          child: DropdownButtonFormField<int>(
            initialValue: selectedMilestoneId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Chọn mốc tiến độ *'),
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
        ),
      ),
    );
    if (!mounted || chosenMilestone == null) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final rawDue = item['dueAt'] is String
          ? (item['dueAt'] as String).trim()
          : '';
      final parsedDue = rawDue.isNotEmpty ? parseApiUtcTimestamp(rawDue) : null;
      final includeDue =
          parsedDue != null &&
          !parsedDue.isBefore(widget.auth.api.serverNowUtc());
      final rawOwner = item['assigneeUserId'] ?? item['ownerId'];
      final ownerUid = rawOwner is num
          ? rawOwner.toInt()
          : int.tryParse('${rawOwner ?? ''}');
      await widget.auth.request(
        '/api/v1/tasks',
        method: 'POST',
        body: {
          'title': textOf(item, 'title', 'Công việc mới'),
          'milestoneId': chosenMilestone,
          if (textOf(item, 'description', '').isNotEmpty)
            'description': item['description'],
          'priority': textOf(item, 'priority', 'MEDIUM').toUpperCase(),
          'assigneeUserIds': ownerUid != null && ownerUid > 0
              ? [ownerUid]
              : const <int>[],
          if (includeDue) 'dueAt': rawDue,
        },
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.tasks,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: projectId);
      if (mounted) {
        setState(() {
          _createdTaskKeys.add(key);
          _noticeFailed = false;
          _notice = 'Đã tạo công việc từ gợi ý AI.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyMinutesDirectly(String formattedMinutes) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      if (widget.onApplyMinutesToNotes != null) {
        await widget.onApplyMinutesToNotes!(formattedMinutes);
      } else {
        final fresh = await widget.auth.getJson(
          '/api/v1/meetings/${widget.meetingId}',
        );
        final existingNotes = textOf(fresh, 'meetingNotes', '').trim();
        await widget.auth.request(
          '/api/v1/meetings/${widget.meetingId}/notes',
          method: 'PUT',
          body: {
            'meetingNotes': existingNotes.isEmpty
                ? formattedMinutes
                : existingNotes,
            'minutes': formattedMinutes,
            'decisions': textOf(fresh, 'decisions', '').isEmpty
                ? null
                : fresh['decisions'],
            'blockers': textOf(fresh, 'blockers', '').isEmpty
                ? null
                : fresh['blockers'],
            'concurrencyToken': fresh['concurrencyToken'],
          },
        );
        _resolvedToken = null;
        widget.onChanged?.call();
        WorkspaceSyncBus.instance.emit(const {
          SyncTopic.meetings,
          SyncTopic.project,
        }, projectId: _resolvedProjectId);
      }
      if (mounted) {
        setState(() {
          _noticeFailed = false;
          _notice = 'Đã áp dụng biên bản AI vào ghi chú & biên bản cuộc họp.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _jumpToSegment(int segmentId) {
    setState(() {
      _focusedSegmentId = segmentId;
      _highlightOnly = false;
      _speakerFilter = '';
      _transcriptSearch = '';
      _transcriptSearchCtrl.clear();
      _tab = _CopilotTab.transcript;
    });
  }

  Future<void> _saveDecisionFromAi(String decision, String decisionKey) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      var token = _resolvedToken;
      if (token == null || token.isEmpty) {
        final fresh = await widget.auth.getJson(
          '/api/v1/meetings/${widget.meetingId}',
        );
        token = fresh['concurrencyToken'] as String?;
        _resolvedToken = token;
      }
      await widget.auth.request(
        '/api/v1/meetings/${widget.meetingId}/decisions',
        method: 'POST',
        body: {'content': decision, 'concurrencyToken': token ?? ''},
      );
      // BE rotates meeting.ConcurrencyToken on every decision write; invalidate so next save fetches fresh token.
      _resolvedToken = null;
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.meetings,
        SyncTopic.project,
      }, projectId: _resolvedProjectId);
      if (mounted) {
        setState(() {
          _savedDecisions.add(decisionKey);
          _noticeFailed = false;
          _notice = 'Đã lưu quyết định vào hồ sơ cuộc họp.';
        });
      }
    } catch (error) {
      if (error is ApiException && error.requiresReload) {
        _resolvedToken = null;
      }
      if (mounted) {
        setState(() {
          _noticeFailed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              children: const [SkeletonList(itemCount: 3)],
            ),
          ),
        ),
      );
    }
    return SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_busy)
                const LinearProgressIndicator(
                  minHeight: 2.5,
                  color: AppColors.primary,
                  backgroundColor: AppColors.primarySoft,
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: HorizontalChoices(
                  children: [
                    ChoiceChip(
                      label: Text('Lời thoại (${_segments.length})'),
                      selected: _tab == _CopilotTab.transcript,
                      onSelected: (_) =>
                          setState(() => _tab = _CopilotTab.transcript),
                    ),
                    ChoiceChip(
                      label: Text('Tóm tắt AI (${_insights.length})'),
                      selected: _tab == _CopilotTab.summary,
                      onSelected: (_) =>
                          setState(() => _tab = _CopilotTab.summary),
                    ),
                    ChoiceChip(
                      label: const Text('Hỏi AI'),
                      selected: _tab == _CopilotTab.ask,
                      onSelected: (_) => setState(() => _tab = _CopilotTab.ask),
                    ),
                    ChoiceChip(
                      label: const Text('Cố vấn AI'),
                      selected: _tab == _CopilotTab.coach,
                      onSelected: (_) =>
                          setState(() => _tab = _CopilotTab.coach),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  color: AppColors.primary,
                  onRefresh: _loadAll,
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
                    children: [
                      if (_error != null) ...[
                        Notice(_error!, retry: _busy ? null : _loadAll),
                        const SizedBox(height: 14),
                      ],
                      if (!_aiAvailable) ...[
                        const AcademicNotice(
                          tone: NoticeTone.info,
                          title: 'Dịch vụ AI tạm thời dự phòng',
                          message: 'Lời thoại và ghi chú tay vẫn hoạt động bình thường. Tóm tắt AI có thể dùng chế độ dự phòng.',
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (_notice != null) ...[
                        FeedbackBanner(_notice!, failed: _noticeFailed),
                        const SizedBox(height: 14),
                      ],
                      ...switch (_tab) {
                        _CopilotTab.transcript => _buildTranscriptTab(),
                        _CopilotTab.summary => _buildSummaryTab(),
                        _CopilotTab.ask => _buildAskTab(),
                        _CopilotTab.coach => _buildCoachTab(),
                      },
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTranscriptTab() {
    final speakers = _segments
        .map((s) => textOf(s, 'speakerName', '').trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    final visible = _segments.where((s) {
      if (_highlightOnly && s['isHighlighted'] != true) return false;
      if (_speakerFilter.isNotEmpty &&
          textOf(s, 'speakerName', '').trim() != _speakerFilter) {
        return false;
      }
      if (_transcriptSearch.isNotEmpty) {
        final q = _transcriptSearch.toLowerCase();
        final hay =
            '${textOf(s, 'speakerName', '')} ${textOf(s, 'content', '')}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
    return [
      FormSectionCard(
        title: 'Ghi chú trực tiếp vào lời thoại',
        subtitle: widget.meetingTitle,
        icon: Icons.edit_note_outlined,
        children: [
          TextField(
            key: const Key('meeting-ai-note-input'),
            controller: _noteCtrl,
            enabled: !_busy,
            minLines: 2,
            maxLines: 4,
            maxLength: 2000,
            decoration: const InputDecoration(
              hintText: 'Ghi nhanh ý chính, quyết định hoặc góp ý trong họp…',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                label: const Text('Đánh dấu quan trọng'),
                selected: _noteHighlighted,
                onSelected: _busy
                    ? null
                    : (v) => setState(() => _noteHighlighted = v),
              ),
              FilledButton.icon(
                key: const Key('meeting-ai-note-submit'),
                onPressed: _busy ? null : _appendManualNote,
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                label: const Text('Lưu ghi chú'),
              ),
              if (_audioSttConfigured)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _uploadAudioClip,
                  icon: const Icon(Icons.graphic_eq_outlined, size: 18),
                  label: const Text('Gỡ băng audio'),
                ),
            ],
          ),
        ],
      ),
      if (_speakerStats.isNotEmpty) ...[
        const SizedBox(height: 14),
        Surface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tỷ lệ phát biểu',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
              const SizedBox(height: 10),
              for (final stat in _speakerStats) ...[
                ProgressBarRow(
                  label: textOf(stat, 'speakerName', 'Thành viên'),
                  valueLabel:
                      '${(stat['sharePercent'] as num? ?? 0).round()}% (${stat['segmentCount'] ?? 0} đoạn)',
                  progress: ((stat['sharePercent'] as num? ?? 0) / 100)
                      .clamp(0.0, 1.0)
                      .toDouble(),
                  color: AppColors.info,
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ],
      const SizedBox(height: 16),
      Row(
        children: [
          const Expanded(
            child: SectionHeader(
              'Mạch hội thoại',
              icon: Icons.subtitles_outlined,
            ),
          ),
          FilterChip(
            label: const Text('Quan trọng'),
            selected: _highlightOnly,
            onSelected: (v) => setState(() => _highlightOnly = v),
          ),
        ],
      ),
      if (_segments.length > 1) ...[
        const SizedBox(height: 8),
        TextField(
          key: const Key('meeting-ai-transcript-search'),
          controller: _transcriptSearchCtrl,
          decoration: InputDecoration(
            hintText: 'Tìm trong lời thoại…',
            prefixIcon: const Icon(Icons.search, size: 18),
            isDense: true,
            suffixIcon: _transcriptSearch.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Xóa tìm kiếm',
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () => setState(() {
                      _transcriptSearchCtrl.clear();
                      _transcriptSearch = '';
                    }),
                  ),
          ),
          onChanged: (v) => setState(() => _transcriptSearch = v.trim()),
        ),
        if (speakers.length > 1) ...[
          const SizedBox(height: 6),
          HorizontalChoices(
            children: [
              ChoiceChip(
                label: const Text('Mọi người'),
                selected: _speakerFilter.isEmpty,
                onSelected: (_) => setState(() => _speakerFilter = ''),
              ),
              for (final sp in speakers)
                ChoiceChip(
                  label: Text(sp),
                  selected: _speakerFilter == sp,
                  onSelected: (_) => setState(() => _speakerFilter = sp),
                ),
            ],
          ),
        ],
      ],
      const SizedBox(height: 10),
      if (visible.isEmpty)
        EmptyStateCard(
          icon: Icons.subtitles_outlined,
          tone: StatusTone.info,
          title: _highlightOnly
              ? 'Chưa có đoạn nào được đánh dấu quan trọng.'
              : 'Chưa có lời thoại cho cuộc họp này.',
          subtitle: 'Thêm ghi chú tay ở trên hoặc bật phụ đề khi họp để AI tổng hợp biên bản chính xác.',
        )
      else
        for (final seg in visible.reversed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Surface(
              padding: const EdgeInsets.all(14),
              accentColor: idOf(seg) == _focusedSegmentId
                  ? AppColors.primary
                  : seg['isHighlighted'] == true
                  ? AppColors.warning
                  : null,
              color: idOf(seg) == _focusedSegmentId
                  ? AppColors.infoBg
                  : seg['isHighlighted'] == true
                  ? AppColors.warningBg
                  : AppColors.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InitialsAvatar(
                        name: textOf(seg, 'speakerName', 'Thành viên'),
                        size: 34,
                        highlighted: seg['isHighlighted'] == true,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              textOf(seg, 'speakerName', 'Thành viên'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                            Text(
                              '${displayDate(seg['spokenAt'])} · ${_sourceLabel(textOf(seg, 'source', ''))}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: seg['isHighlighted'] == true
                            ? 'Bỏ đánh dấu'
                            : 'Đánh dấu quan trọng',
                        onPressed: _busy ? null : () => _toggleHighlight(seg),
                        icon: Icon(
                          seg['isHighlighted'] == true
                              ? Icons.star
                              : Icons.star_outline,
                          size: 20,
                          color: seg['isHighlighted'] == true
                              ? AppColors.warning
                              : AppColors.textMuted,
                        ),
                      ),
                      if (_currentUserId != null &&
                          seg['createdBy'] == _currentUserId)
                        IconButton(
                          tooltip: 'Xóa đoạn lời thoại',
                          onPressed: _busy ? null : () => _deleteSegment(seg),
                          icon: const Icon(
                            Icons.delete_outline,
                            size: 20,
                            color: AppColors.danger,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SelectableBody(textOf(seg, 'content')),
                ],
              ),
            ),
          ),
    ];
  }

  List<Widget> _buildSummaryTab() {
    final active = _activeInsight;
    final decisions = active != null && active['decisions'] is List
        ? (active['decisions'] as List).whereType<String>().toList()
        : const <String>[];
    final actions = active != null && active['actionItems'] is List
        ? recordsOf(active['actionItems'])
        : const <Json>[];
    final risks = active != null && active['blockersAndRisks'] is List
        ? (active['blockersAndRisks'] as List).whereType<String>().toList()
        : const <String>[];
    final openQuestions = active != null && active['openQuestions'] is List
        ? (active['openQuestions'] as List).whereType<String>().toList()
        : const <String>[];
    final agendaCoverage = active != null && active['agendaCoverage'] is List
        ? recordsOf(active['agendaCoverage'])
        : const <Json>[];
    final keyTopics = active != null && active['keyTopics'] is List
        ? recordsOf(active['keyTopics'])
        : const <Json>[];
    final speakerInsights = active != null && active['speakerInsights'] is List
        ? recordsOf(active['speakerInsights'])
        : const <Json>[];
    final suggestedNextQuestions =
        active != null && active['suggestedNextQuestions'] is List
        ? (active['suggestedNextQuestions'] as List)
              .whereType<String>()
              .toList()
        : const <String>[];
    final nextMeetingSuggestion =
        active != null && active['nextMeetingSuggestion'] is Map
        ? objectOf(active['nextMeetingSuggestion'])
        : null;
    final insightSegCount =
        (active?['transcriptSegmentCount'] as num?)?.toInt() ?? 0;
    final newSegmentsSinceSummary =
        active != null && _segments.length > insightSegCount
        ? _segments.length - insightSegCount
        : 0;
    final formattedMinutes = active == null
        ? ''
        : textOf(active, 'formattedMinutes', '');

    return [
      NavyHeroCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'TÓM TẮT & BIÊN BẢN AI',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
                color: AppColors.amber,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.meetingTitle ?? 'Cuộc họp #${widget.meetingId}',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.onNavy,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('meeting-ai-full-minutes-btn'),
              onPressed: _busy ? null : () => _generateSummary('FULL_MINUTES'),
              icon: const Icon(Icons.summarize_outlined, size: 18),
              label: Text(
                _summaryBusyMode == 'FULL_MINUTES'
                    ? 'Đang tạo biên bản…'
                    : 'Tạo biên bản đầy đủ',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('meeting-ai-live-pulse-btn'),
              style: navyHeroOutlinedButtonStyle(fullWidth: true),
              onPressed: _busy ? null : () => _generateSummary('LIVE_PULSE'),
              icon: const Icon(Icons.bolt_outlined, size: 18),
              label: Text(
                _summaryBusyMode == 'LIVE_PULSE'
                    ? 'Đang cập nhật nhanh…'
                    : 'Tóm tắt nhanh',
              ),
            ),
          ],
        ),
      ),
      if (_insights.length > 1) ...[
        const SizedBox(height: 12),
        HorizontalChoices(
          children: [
            for (final item in _insights)
              ChoiceChip(
                label: Text(
                  '${_insightTypeLabel(textOf(item, 'insightType', ''))} · ${displayDate(item['createdAt'])}',
                ),
                selected: idOf(item) == idOf(active ?? const {}),
                onSelected: (_) =>
                    setState(() => _selectedInsightId = idOf(item)),
              ),
          ],
        ),
      ],
      const SizedBox(height: 14),
      if (active == null)
        const EmptyStateCard(
          icon: Icons.auto_awesome_outlined,
          tone: StatusTone.primary,
          title: 'Chưa có bản tóm tắt AI nào được tạo cho cuộc họp này.',
          subtitle: 'Nhấn "Tạo biên bản đầy đủ" hoặc "Tóm tắt nhanh" phía trên để AI tổng hợp từ lời thoại và nội dung họp.',
        )
      else ...[
        if (newSegmentsSinceSummary > 0) ...[
          Surface(
            accentColor: AppColors.info,
            color: AppColors.infoBg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '+$newSegmentsSinceSummary lượt nói mới từ sau bản tóm tắt này',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _generateSummary('LIVE_PULSE'),
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Cập nhật tóm tắt nhanh'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        Surface(
          accentColor: AppColors.primary,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusBadge(
                    _insightTypeLabel(textOf(active, 'insightType', 'SUMMARY')),
                    tone: StatusTone.primary,
                  ),
                  if (active['status'] == 'FALLBACK')
                    const StatusBadge(
                      'Chế độ dự phòng',
                      tone: StatusTone.warning,
                    ),
                  Text(
                    displayDate(active['createdAt']),
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (textOf(active, 'currentTopic', '').isNotEmpty) ...[
                Text(
                  'Chủ đề hiện tại: ${active['currentTopic']}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (textOf(active, 'executiveSummary', '').isNotEmpty)
                ContentSection(
                  'Tóm tắt điều hành',
                  active['executiveSummary'] as String,
                ),
              if (formattedMinutes.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const Key('meeting-ai-apply-minutes-btn'),
                      onPressed: _busy
                          ? null
                          : () => _applyMinutesDirectly(formattedMinutes),
                      icon: const Icon(Icons.note_add_outlined, size: 18),
                      label: const Text('Áp dụng vào biên bản'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(text: formattedMinutes),
                        );
                        setState(() {
                          _noticeFailed = false;
                          _notice = 'Đã sao chép biên bản AI.';
                        });
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Sao chép biên bản'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (decisions.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionHeader(
            'Quyết định chính',
            icon: Icons.gavel_outlined,
            trailing: StatusBadge('${decisions.length}'),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < decisions.length; i++)
            Builder(
              builder: (context) {
                final decisionKey = '${idOf(active)}-$i';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Surface(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SelectableBody('• ${decisions[i]}'),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: _savedDecisions.contains(decisionKey)
                              ? const StatusBadge(
                                  'Đã lưu quyết định',
                                  tone: StatusTone.success,
                                )
                              : OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _saveDecisionFromAi(
                                          decisions[i],
                                          decisionKey,
                                        ),
                                  icon: const Icon(
                                    Icons.bookmark_add_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Lưu quyết định'),
                                ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionHeader(
            'Việc cần làm AI đề xuất',
            icon: Icons.checklist_outlined,
            trailing: StatusBadge('${actions.length}'),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < actions.length; i++)
            Builder(
              builder: (context) {
                final item = actions[i];
                final key = '${idOf(active)}-$i';
                final created = _createdActionKeys.contains(key);
                final createdTask = _createdTaskKeys.contains(key);
                final owner = textOf(item, 'ownerName', '');
                final priority = textOf(item, 'priority', 'MEDIUM');
                final evidenceQuote = textOf(item, 'evidenceQuote', '').trim();
                final sourceSegmentId = (item['sourceSegmentId'] as num?)
                    ?.toInt();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Surface(
                    padding: const EdgeInsets.all(14),
                    accentColor: statusTonePalette(
                      StatusBadge.toneForStatus(priority),
                    ).$1,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              textOf(item, 'title'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                            StatusBadge(
                              statusText(priority),
                              tone: StatusBadge.toneForStatus(priority),
                            ),
                          ],
                        ),
                        if (textOf(item, 'description', '').isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            item['description'] as String,
                            style: const TextStyle(color: AppColors.textSoft),
                          ),
                        ],
                        if (owner.isNotEmpty || item['dueAt'] != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            [
                              if (owner.isNotEmpty) 'Phụ trách: $owner',
                              if (item['dueAt'] != null)
                                'Hạn: ${displayDate(item['dueAt'])}',
                            ].join(' · '),
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                        if (evidenceQuote.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap:
                                sourceSegmentId != null && sourceSegmentId > 0
                                ? () => _jumpToSegment(sourceSegmentId)
                                : null,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceMuted,
                                borderRadius: BorderRadius.circular(8),
                                border: const Border(
                                  left: BorderSide(
                                    color: AppColors.primary,
                                    width: 3,
                                  ),
                                ),
                              ),
                              child: Text(
                                '“$evidenceQuote”${sourceSegmentId != null && sourceSegmentId > 0 ? ' · Xem lời thoại →' : ''}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontStyle: FontStyle.italic,
                                  color: AppColors.textSoft,
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (_resolvedProjectId != null) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.end,
                            children: [
                              if (createdTask)
                                const StatusBadge(
                                  'Đã tạo Task',
                                  tone: StatusTone.success,
                                )
                              else
                                OutlinedButton.icon(
                                  key: Key('meeting-ai-create-task-$i'),
                                  onPressed: _busy
                                      ? null
                                      : () => _createTaskFromAi(item, key),
                                  icon: const Icon(
                                    Icons.playlist_add_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Tạo Task'),
                                ),
                              if (created)
                                const StatusBadge(
                                  'Đã tạo việc cần làm',
                                  tone: StatusTone.success,
                                )
                              else
                                FilledButton.icon(
                                  key: Key('meeting-ai-create-action-$i'),
                                  onPressed: _busy
                                      ? null
                                      : () =>
                                            _createActionItemFromAi(item, key),
                                  icon: const Icon(Icons.add_task, size: 16),
                                  label: const Text('Tạo việc cần làm'),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
        if (risks.isNotEmpty) ...[
          const SizedBox(height: 14),
          Surface(
            accentColor: AppColors.danger,
            child: ContentSection(
              'Rủi ro & vướng mắc',
              risks.map((e) => '• $e').join('\n'),
            ),
          ),
        ],
        if (openQuestions.isNotEmpty) ...[
          const SizedBox(height: 14),
          Surface(
            child: ContentSection(
              'Câu hỏi còn mở',
              openQuestions.map((e) => '• $e').join('\n'),
            ),
          ),
        ],
        if (keyTopics.isNotEmpty) ...[
          const SizedBox(height: 14),
          FormSectionCard(
            title: 'Chủ đề thảo luận chính',
            icon: Icons.topic_outlined,
            trailing: StatusBadge('${keyTopics.length}'),
            children: [
              for (final topic in keyTopics)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        textOf(topic, 'title'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      if (textOf(topic, 'summary', '').isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          textOf(topic, 'summary'),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSoft,
                          ),
                        ),
                      ],
                      if (topic['speakers'] is List &&
                          (topic['speakers'] as List).isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Tham gia: ${(topic['speakers'] as List).join(', ')}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ],
        if (speakerInsights.isNotEmpty) ...[
          const SizedBox(height: 14),
          FormSectionCard(
            title: 'Tóm tắt đóng góp theo người nói',
            icon: Icons.record_voice_over_outlined,
            children: [
              for (final si in speakerInsights)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        textOf(si, 'speakerName', 'Thành viên'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      if (textOf(si, 'summary', '').isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          textOf(si, 'summary'),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSoft,
                          ),
                        ),
                      ],
                      if (si['keyContributions'] is List)
                        for (final c
                            in (si['keyContributions'] as List)
                                .whereType<String>())
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              '• $c',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        if (nextMeetingSuggestion != null &&
            textOf(nextMeetingSuggestion, 'title', '').isNotEmpty) ...[
          const SizedBox(height: 14),
          Surface(
            accentColor: AppColors.info,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Gợi ý buổi họp tiếp theo',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  textOf(nextMeetingSuggestion, 'title'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                if (textOf(nextMeetingSuggestion, 'purpose', '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      textOf(nextMeetingSuggestion, 'purpose'),
                      style: const TextStyle(color: AppColors.textSoft),
                    ),
                  ),
                if (textOf(
                  nextMeetingSuggestion,
                  'suggestedTimeNote',
                  '',
                ).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Thời gian đề xuất: ${textOf(nextMeetingSuggestion, 'suggestedTimeNote')}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (suggestedNextQuestions.isNotEmpty) ...[
          const SizedBox(height: 14),
          FormSectionCard(
            title: 'Câu hỏi gợi ý tiếp theo',
            icon: Icons.help_outline,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in suggestedNextQuestions)
                    ActionChip(
                      label: Text(q),
                      onPressed: _busy
                          ? null
                          : () {
                              setState(() => _tab = _CopilotTab.ask);
                              _askMeetingAi(q);
                            },
                    ),
                ],
              ),
            ],
          ),
        ],
        if (agendaCoverage.isNotEmpty) ...[
          const SizedBox(height: 14),
          FormSectionCard(
            title: 'Mức độ phủ nội dung họp',
            icon: Icons.fact_check_outlined,
            children: [
              for (final ag in agendaCoverage)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            textOf(ag, 'item'),
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: AppColors.navy,
                            ),
                          ),
                          StatusBadge(
                            _agendaLabel(textOf(ag, 'status', '')),
                            tone: switch (textOf(ag, 'status', '')) {
                              'COVERED' => StatusTone.success,
                              'PARTIAL' => StatusTone.warning,
                              _ => StatusTone.danger,
                            },
                          ),
                        ],
                      ),
                      if (textOf(ag, 'note', '').isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          ag['note'] as String,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSoft,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    ];
  }

  List<Widget> _buildAskTab() => [
    FormSectionCard(
      title: 'Hỏi AI về cuộc họp này',
      subtitle: 'Dựa trực tiếp trên lời thoại, nội dung họp và bối cảnh đồ án',
      icon: Icons.question_answer_outlined,
      children: [
        TextField(
          key: const Key('meeting-ai-ask-input'),
          controller: _askCtrl,
          enabled: !_busy,
          minLines: 1,
          maxLines: 3,
          maxLength: 1000,
          decoration: const InputDecoration(
            hintText: 'Nhập câu hỏi về nội dung cuộc họp…',
          ),
          onSubmitted: (_) => _askMeetingAi(),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const Key('meeting-ai-ask-submit'),
          onPressed: _busy ? null : () => _askMeetingAi(),
          icon: const Icon(Icons.auto_awesome_outlined, size: 18),
          label: const Text('Hỏi AI'),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final prompt in _quickAskPrompts)
              ActionChip(
                label: Text(prompt),
                onPressed: _busy ? null : () => _askMeetingAi(prompt),
              ),
          ],
        ),
      ],
    ),
    const SizedBox(height: 16),
    if (_qaHistory.isEmpty)
      const EmptyStateCard(
        icon: Icons.forum_outlined,
        tone: StatusTone.info,
        title: 'Chưa có câu hỏi nào.',
        subtitle:
            'Chọn một gợi ý nhanh ở trên hoặc gõ câu hỏi bạn cần tra cứu.',
      )
    else
      for (final qa in _qaHistory)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Surface(
            accentColor: AppColors.info,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  textOf(qa, 'question'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 8),
                SelectableBody(textOf(qa, 'answer')),
                if (qa['citations'] is List &&
                    (qa['citations'] as List).isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Trích dẫn lời thoại:',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final cite in recordsOf(qa['citations']))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Text(
                          '${textOf(cite, 'speakerName')}: "${textOf(cite, 'excerpt')}"',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSoft,
                          ),
                        ),
                      ),
                    ),
                ],
                if (qa['followUpQuestions'] is List &&
                    (qa['followUpQuestions'] as List).isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final q
                          in (qa['followUpQuestions'] as List)
                              .whereType<String>()
                              .take(3))
                        ActionChip(
                          label: Text(q),
                          onPressed: _busy ? null : () => _askMeetingAi(q),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
  ];

  List<Widget> _buildCoachTab() {
    final coach = _coachResult;
    final findings = coach != null && coach['findings'] is List
        ? recordsOf(coach['findings'])
        : const <Json>[];
    final draftText = coach == null ? '' : textOf(coach, 'draftText', '');
    final prompts = coach != null && coach['suggestedPrompts'] is List
        ? (coach['suggestedPrompts'] as List).whereType<String>().toList()
        : const <String>[];

    return [
      QuickActionGrid(
        items: [
          QuickActionItem(
            label: _coachBusyMode == 'CATCH_UP'
                ? 'Đang tóm tắt…'
                : 'Bắt kịp nhanh',
            subtitle: 'Tóm tắt mạch gần nhất',
            icon: Icons.bolt_outlined,
            tone: StatusTone.primary,
            onTap: _busy ? null : () => _runCoach('CATCH_UP'),
          ),
          QuickActionItem(
            label: _coachBusyMode == 'AGENDA_CHECK'
                ? 'Đang rà soát…'
                : 'Soi nội dung họp',
            subtitle: 'Mục chưa bàn & gợi ý',
            icon: Icons.fact_check_outlined,
            tone: StatusTone.info,
            onTap: _busy ? null : () => _runCoach('AGENDA_CHECK'),
          ),
          QuickActionItem(
            label: _coachBusyMode == 'TASK_AUDIT'
                ? 'Đang đối chiếu…'
                : 'Đối chiếu công việc',
            subtitle: 'So khớp công việc quá hạn',
            icon: Icons.checklist_outlined,
            tone: StatusTone.warning,
            onTap: _busy ? null : () => _runCoach('TASK_AUDIT'),
          ),
          if (_isLecturer)
            QuickActionItem(
              label: _coachBusyMode == 'SUPERVISOR_FEEDBACK_DRAFT'
                  ? 'Đang soạn nháp…'
                  : 'Nháp nhận xét GVHD',
              subtitle: 'Soạn nhận xét chuyên môn',
              icon: Icons.rate_review_outlined,
              tone: StatusTone.success,
              onTap: _busy
                  ? null
                  : () => _runCoach('SUPERVISOR_FEEDBACK_DRAFT'),
            ),
        ],
      ),
      const SizedBox(height: 16),
      if (coach == null)
        const EmptyStateCard(
          icon: Icons.psychology_outlined,
          tone: StatusTone.primary,
          title: 'Chọn chế độ Cố vấn AI phía trên',
          subtitle: 'AI sẽ rà soát lời thoại so với nội dung họp, tiến độ công việc và đề xuất điểm cần chốt ngay.',
        )
      else ...[
        Surface(
          accentColor: AppColors.primary,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                textOf(coach, 'headline', 'Phân tích Cố vấn AI'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              SelectableBody(textOf(coach, 'summary')),
              if (draftText.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: SelectableBody(draftText),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (widget.onApplySupervisorFeedback != null)
                      FilledButton.icon(
                        key: const Key('meeting-ai-apply-feedback-btn'),
                        onPressed: () {
                          widget.onApplySupervisorFeedback!(draftText);
                          Navigator.pop(context);
                        },
                        icon: const Icon(Icons.rate_review_outlined, size: 18),
                        label: const Text('Dùng làm nhận xét'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: draftText));
                        setState(() {
                          _noticeFailed = false;
                          _notice = 'Đã sao chép bản nháp nhận xét.';
                        });
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Sao chép nháp'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (findings.isNotEmpty) ...[
          const SizedBox(height: 14),
          SectionHeader(
            'Phát hiện & lưu ý',
            icon: Icons.lightbulb_outline,
            trailing: StatusBadge('${findings.length}'),
          ),
          const SizedBox(height: 8),
          for (final f in findings)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Surface(
                padding: const EdgeInsets.all(14),
                accentColor: statusTonePalette(
                  StatusBadge.toneForStatus(f['severity'] as String?),
                ).$1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          textOf(f, 'title'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        StatusBadge(
                          statusText(f['severity']),
                          tone: StatusBadge.toneForStatus(
                            f['severity'] as String?,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      textOf(f, 'detail'),
                      style: const TextStyle(color: AppColors.textSoft),
                    ),
                  ],
                ),
              ),
            ),
        ],
        if (prompts.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in prompts)
                ActionChip(
                  avatar: const Icon(Icons.question_answer_outlined, size: 16),
                  label: Text(p),
                  onPressed: _busy
                      ? null
                      : () {
                          setState(() => _tab = _CopilotTab.ask);
                          _askMeetingAi(p);
                        },
                ),
            ],
          ),
        ],
      ],
    ];
  }
}

String _sourceLabel(String raw) => switch (raw.toUpperCase()) {
  'WEB_SPEECH' => 'Phụ đề trực tiếp',
  'AUDIO_STT' => 'Gỡ băng âm thanh',
  'MANUAL_NOTE' => 'Ghi chú tay',
  '' => 'Lời thoại',
  _ => statusText(raw),
};

String _insightTypeLabel(String raw) => switch (raw.toUpperCase()) {
  'LIVE_PULSE' => 'Tóm tắt nhanh',
  'FULL_MINUTES' => 'Biên bản đầy đủ',
  'COACH_CHECK' => 'Cố vấn AI',
  'SUMMARY' || '' => 'Tóm tắt cuộc họp',
  _ => statusText(raw),
};

String _agendaLabel(String raw) => switch (raw.toUpperCase()) {
  'COVERED' => 'Đã trao đổi',
  'PARTIAL' => 'Một phần',
  'MISSED' => 'Chưa bàn',
  '' => 'Nội dung họp',
  _ => statusText(raw),
};
