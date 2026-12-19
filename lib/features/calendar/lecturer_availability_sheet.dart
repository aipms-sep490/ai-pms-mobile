import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

/// Opens the Lecturer personal availability-blocks sheet (`V5.2`).
/// Uses `GET/POST/DELETE /api/v1/lecturer/availability-blocks`.
Future<void> showLecturerAvailabilitySheet(
  BuildContext context, {
  required AuthController auth,
  int? initialSemesterId,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => _LecturerAvailabilitySheet(
    auth: auth,
    initialSemesterId: initialSemesterId,
  ),
);

class _LecturerAvailabilitySheet extends StatefulWidget {
  const _LecturerAvailabilitySheet({
    required this.auth,
    this.initialSemesterId,
  });

  final AuthController auth;
  final int? initialSemesterId;

  @override
  State<_LecturerAvailabilitySheet> createState() =>
      _LecturerAvailabilitySheetState();
}

class _LecturerAvailabilitySheetState
    extends State<_LecturerAvailabilitySheet> {
  final _reasonCtrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  int? _deletingId;
  int _shakeTrigger = 0;
  String? _error;
  String? _notice;
  bool _noticeError = false;

  List<Json> _semesters = const [];
  int? _semesterId;
  List<Json> _blocks = const [];

  late DateTime _startLocal;
  late DateTime _endLocal;
  bool _userPickedTime = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 9, 0);
    _startLocal = tomorrow;
    _endLocal = tomorrow.add(const Duration(hours: 2));
    _bootstrap();
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  int? _intOf(Object? raw) => raw is int
      ? (raw > 0 ? raw : null)
      : raw is num && raw.toInt() > 0
      ? raw.toInt()
      : null;

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var semesterId = widget.initialSemesterId;
      final semesters = <Json>[];
      try {
        final rawSem = await widget.auth.request(
          '/api/v1/academic/semesters?page=1&pageSize=20',
        );
        if (rawSem is Json && rawSem['items'] is List) {
          semesters.addAll(recordsOf(rawSem['items']));
        } else if (rawSem is List) {
          semesters.addAll(recordsOf(rawSem));
        }
      } catch (_) {
        // Fallback to supervisor dashboard semester context below.
      }

      if (semesterId == null && semesters.isNotEmpty) {
        Json? active;
        for (final s in semesters) {
          if (textOf(s, 'status', '').toUpperCase() == 'ACTIVE') {
            active = s;
            break;
          }
        }
        semesterId = _intOf((active ?? semesters.first)['id']);
      }

      if (semesterId == null) {
        try {
          final dash = await widget.auth.getJson(
            '/api/v1/dashboards/supervisor?page=1&pageSize=5',
          );
          final ctxObj = dash['context'] is Json
              ? dash['context'] as Json
              : null;
          final semObj = (ctxObj != null && ctxObj['selectedSemester'] is Json
              ? ctxObj['selectedSemester']
              : dash['semester']);
          if (semObj is Json) {
            semesterId = _intOf(semObj['id']);
          }
          if (semesterId == null) {
            final projWrap = dash['projects'];
            final projList = projWrap is Json && projWrap['items'] is List
                ? recordsOf(projWrap['items'])
                : projWrap is List
                ? recordsOf(projWrap)
                : const <Json>[];
            for (final p in projList) {
              final sid = _intOf(p['semesterId'] ?? p['academicSemesterId']);
              if (sid != null) {
                semesterId = sid;
                break;
              }
            }
          }
        } catch (_) {}
      }

      if (!mounted) return;
      _semesters = semesters;
      _semesterId = semesterId;
      if (semesterId == null) {
        setState(() {
          _blocks = const [];
          _loading = false;
        });
        return;
      }
      await _loadBlocks(semesterId);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = errorText(error);
        _loading = false;
      });
    }
  }

  Future<void> _loadBlocks(int semesterId) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.auth.request(
        '/api/v1/lecturer/availability-blocks?semesterId=$semesterId',
      );
      final rows = raw is List
          ? recordsOf(raw)
          : raw is Json && raw['items'] is List
          ? recordsOf(raw['items'])
          : const <Json>[];
      if (!mounted) return;
      if (!_userPickedTime && rows.isNotEmpty) {
        bool overlaps(DateTime s, DateTime e) {
          final su = s.toUtc();
          final eu = e.toUtc();
          for (final row in rows) {
            final rs = parseApiUtcTimestamp(textOf(row, 'startAt', ''));
            final re = parseApiUtcTimestamp(textOf(row, 'endAt', ''));
            if (rs != null && re != null && su.isBefore(re) && eu.isAfter(rs)) {
              return true;
            }
          }
          return false;
        }

        var candidateStart = _startLocal;
        var candidateEnd = _endLocal;
        for (var i = 0; i < 7 && overlaps(candidateStart, candidateEnd); i++) {
          candidateStart = candidateStart.add(const Duration(days: 1));
          candidateEnd = candidateEnd.add(const Duration(days: 1));
        }
        _startLocal = candidateStart;
        _endLocal = candidateEnd;
      }
      setState(() {
        _semesterId = semesterId;
        _blocks = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = errorText(error);
        _loading = false;
      });
    }
  }

  Future<void> _pickDateTime({required bool isStart}) async {
    final current = isStart ? _startLocal : _endLocal;
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (!mounted || pickedDate == null) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (!mounted || pickedTime == null) return;
    final next = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    setState(() {
      _userPickedTime = true;
      if (isStart) {
        _startLocal = next;
        if (!_endLocal.isAfter(_startLocal)) {
          _endLocal = _startLocal.add(const Duration(hours: 2));
        }
      } else {
        _endLocal = next;
      }
      _notice = null;
    });
  }

  String _formatLocal(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}/${two(dt.month)}/${dt.year} · ${two(dt.hour)}:${two(dt.minute)}';
  }

  Future<void> _addBlock() async {
    final semesterId = _semesterId;
    if (_saving || semesterId == null) return;
    if (!_endLocal.isAfter(_startLocal)) {
      HapticFeedback.heavyImpact();
      setState(() {
        _shakeTrigger++;
        _noticeError = true;
        _notice = 'Thời điểm kết thúc phải sau thời điểm bắt đầu.';
      });
      return;
    }
    final nowLocal = widget.auth.api.serverNowUtc().toLocal();
    if (_endLocal.isBefore(nowLocal)) {
      HapticFeedback.heavyImpact();
      setState(() {
        _shakeTrigger++;
        _noticeError = true;
        _notice = 'Khung giờ bận đã kết thúc trong quá khứ. Vui lòng chọn khung giờ mới.';
      });
      return;
    }
    final startUtc = _startLocal.toUtc();
    final endUtc = _endLocal.toUtc();
    for (final existing in _blocks) {
      final exStart = parseApiUtcTimestamp(existing['startAt']);
      final exEnd = parseApiUtcTimestamp(existing['endAt']);
      if (exStart != null &&
          exEnd != null &&
          startUtc.isBefore(exEnd) &&
          endUtc.isAfter(exStart)) {
        HapticFeedback.heavyImpact();
        setState(() {
          _shakeTrigger++;
          _noticeError = true;
          _notice = 'Khung giờ bận bị trùng với lịch bận đã đăng ký trước đó.';
        });
        return;
      }
    }

    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      final reason = _reasonCtrl.text.trim();
      await widget.auth.request(
        '/api/v1/lecturer/availability-blocks',
        method: 'POST',
        body: {
          'academicSemesterId': semesterId,
          'startAt': _startLocal.toUtc().toIso8601String(),
          'endAt': _endLocal.toUtc().toIso8601String(),
          if (reason.isNotEmpty) 'reason': reason,
        },
      );
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      _reasonCtrl.clear();
      setState(() {
        _noticeError = false;
        _notice = 'Đã thêm khung giờ bận vào lịch cá nhân.';
      });
      await _loadBlocks(semesterId);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _noticeError = true;
        _notice = errorText(error);
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteBlock(Json block) async {
    final blockId = _intOf(block['id']);
    final semesterId = _semesterId;
    if (blockId == null || _deletingId != null || semesterId == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa khung giờ bận?'),
        content: Text(
          'Khung giờ ${displayDate(block['startAt'])} → ${displayDate(block['endAt'])} sẽ được gỡ khỏi lịch bận cá nhân.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            key: const Key('confirm-delete-availability-btn'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() {
      _deletingId = blockId;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/lecturer/availability-blocks/$blockId',
        method: 'DELETE',
      );
      HapticFeedback.selectionClick();
      if (!mounted) return;
      setState(() {
        _noticeError = false;
        _notice = 'Đã xóa khung giờ bận.';
      });
      await _loadBlocks(semesterId);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _noticeError = true;
        _notice = errorText(error);
      });
    } finally {
      if (mounted) setState(() => _deletingId = null);
    }
  }

  @override
  Widget build(BuildContext context) => KeyboardSafeSheet(
    title: 'Lịch bận cá nhân (GV)',
    maxHeightFraction: 0.9,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FeedbackBanner(
          'Khai báo khung giờ bận để Bộ môn tránh xếp trùng lịch Phản biện Chặng và Đề xuất Hội đồng.',
          tone: StatusTone.info,
        ),
        const SizedBox(height: 12),
        if (_semesters.length > 1) ...[
          HorizontalChoices(
            children: [
              for (final sem in _semesters)
                ChoiceChip(
                  label: Text(
                    textOf(
                      sem,
                      'code',
                      textOf(sem, 'name', 'HK #${sem['id']}'),
                    ),
                  ),
                  selected: _intOf(sem['id']) == _semesterId,
                  onSelected: (_) {
                    final nextId = _intOf(sem['id']);
                    if (nextId != null && nextId != _semesterId) {
                      _loadBlocks(nextId);
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (_notice != null) ...[
          ErrorShakeBox(
            trigger: _noticeError ? _shakeTrigger : 0,
            child: FeedbackBanner(
              _notice!,
              tone: _noticeError ? StatusTone.danger : StatusTone.success,
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (_loading)
          const ShimmerSkeleton(itemCount: 3, includeHero: false)
        else if (_error != null)
          Notice(
            _error!,
            retry: () =>
                _semesterId != null ? _loadBlocks(_semesterId!) : _bootstrap(),
          )
        else if (_semesterId == null)
          const EmptyStateCard(
            icon: Icons.event_busy_outlined,
            tone: StatusTone.warning,
            title: 'Chưa xác định được học kỳ hiện hành.',
            subtitle: 'Hãy đảm bảo tài khoản đang gắn với một học kỳ hoạt động trước khi khai báo lịch bận.',
          )
        else ...[
          FormSectionCard(
            title: 'Thêm khung giờ bận',
            icon: Icons.add_alarm_outlined,
            children: [
              OutlinedButton.icon(
                key: const Key('availability-start-btn'),
                onPressed: _saving ? null : () => _pickDateTime(isStart: true),
                icon: const Icon(Icons.schedule_outlined, size: 18),
                label: Text('Bắt đầu: ${_formatLocal(_startLocal)}'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('availability-end-btn'),
                onPressed: _saving ? null : () => _pickDateTime(isStart: false),
                icon: const Icon(Icons.event_available_outlined, size: 18),
                label: Text('Kết thúc: ${_formatLocal(_endLocal)}'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('availability-reason-field'),
                controller: _reasonCtrl,
                enabled: !_saving,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Lý do bận (tùy chọn)',
                  hintText: 'VD: Lịch giảng lớp SE1801, công tác…',
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                key: const Key('availability-add-btn'),
                onPressed: _saving ? null : _addBlock,
                icon: const Icon(Icons.add_circle_outline, size: 18),
                label: Text(_saving ? 'Đang lưu…' : 'Thêm lịch bận'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SectionHeader(
            'Khung giờ đã khai báo',
            icon: Icons.event_busy_outlined,
            trailing: StatusBadge('${_blocks.length}'),
          ),
          const SizedBox(height: 8),
          if (_blocks.isEmpty)
            const EmptyStateCard(
              key: Key('availability-blocks-empty'),
              icon: Icons.event_available_outlined,
              tone: StatusTone.success,
              title: 'Chưa có khung giờ bận nào trong học kỳ này.',
              subtitle: 'Bạn có thể thêm lịch bận ở trên để hệ thống xếp lịch tự động tránh khung giờ trùng.',
            )
          else
            for (final block in _blocks)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Surface(
                  key: Key('availability-block-${block['id']}'),
                  accentColor: AppColors.warning,
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${displayDate(block['startAt'])} → ${displayDate(block['endAt'])}',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                            if (textOf(block, 'reason', '').isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                textOf(block, 'reason', ''),
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSoft,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        key: Key('delete-availability-block-${block['id']}'),
                        tooltip: 'Xóa khung giờ bận',
                        onPressed: _deletingId != null
                            ? null
                            : () => _deleteBlock(block),
                        icon: const Icon(
                          Icons.delete_outline,
                          color: AppColors.danger,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ],
    ),
  );
}
