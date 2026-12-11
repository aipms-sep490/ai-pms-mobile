import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_motion.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/paged_records.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../gates_final/final_lock_screen.dart';
import '../workspace/workspace_models.dart';

/// V5.2 Champion Box Voting screen (`Đánh giá chéo — Champion Box Voting`).
///
/// Supports all 5 V5.2 states: `NO_OPEN_ROUND`, `EXEMPT`, `OPEN`, `SUBMITTED`,
/// and `CLOSED / CLOSED_BY_OVERRIDE` (with anonymous Champion celebration for
/// students and 2-column System vs Box Voting comparison for GVHD / Mentor MKT).
class PeerEvaluationScreen extends StatefulWidget {
  const PeerEvaluationScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback onChanged;

  @override
  State<PeerEvaluationScreen> createState() => _PeerEvaluationScreenState();
}

class _PeerEvaluationScreenState extends State<PeerEvaluationScreen> {
  int _revision = 0;

  bool get _isStudent => widget.auth.user?.isStudent ?? false;

  void _openFinalHandover(BuildContext context) {
    Navigator.push(
      context,
      AppPageRoute<void>(
        builder: (_) => FinalLockScreen(
          auth: widget.auth,
          projectId: widget.projectId,
          onChanged: widget.onChanged,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Champion Box Voting')),
    body: PagedRecords(
      auth: widget.auth,
      title: 'Đánh giá chéo',
      showHeading: false,
      revision: _revision,
      path: '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds',
      emptyText: 'Chưa mở đợt Đánh giá chéo (Champion Box Voting). Đợt bỏ phiếu mở sau Chặng 3 & Mốc 4.',
      item: (context, round, refresh) {
        final status = textOf(round, 'status', 'OPEN').toUpperCase();
        final isExempt = status == 'EXEMPT';
        final isClosed = status == 'CLOSED' || status == 'CLOSED_BY_OVERRIDE';
        final canSubmit = round['canSubmit'] == true && !isExempt && !isClosed;

        if (isExempt) {
          return _ExemptVotingCard(
            title: textOf(round, 'title', 'Đánh giá chéo Mốc 4'),
            onGoToFinal: () => _openFinalHandover(context),
          );
        }

        return RecordTile(
          title: textOf(round, 'title', 'Đánh giá chéo Mốc 4'),
          icon: isClosed
              ? Icons.emoji_events_outlined
              : Icons.how_to_vote_outlined,
          badge: statusText(status),
          badgeTone: StatusBadge.toneForStatus(status),
          secondaryBadge: canSubmit ? 'Quỹ 100đ · 1 Champion' : null,
          secondaryBadgeTone: StatusTone.primary,
          subtitle: [
            if (round['opensAt'] != null)
              'Mở: ${displayDate(round['opensAt'])}',
            if (round['closesAt'] != null)
              'Đóng: ${displayDate(round['closesAt'])}',
            if (isClosed)
              _isStudent
                  ? 'Chạm để xem vinh danh Champion 🏆'
                  : 'Chạm để xem bảng đối chiếu 2 cột',
          ].join('\n'),
          onTap: () async {
            if (isClosed || !_isStudent) {
              await Navigator.push(
                context,
                AppPageRoute<void>(
                  builder: (_) => _BoxVotingSummaryScreen(
                    auth: widget.auth,
                    projectId: widget.projectId,
                    round: round,
                    isStudent: _isStudent,
                    onGoToFinal: () => _openFinalHandover(context),
                  ),
                ),
              );
            } else {
              await Navigator.push(
                context,
                AppPageRoute<void>(
                  builder: (_) => _ChampionBoxVotingFormScreen(
                    auth: widget.auth,
                    projectId: widget.projectId,
                    round: round,
                    onChanged: widget.onChanged,
                  ),
                ),
              );
            }
            if (mounted) setState(() => _revision++);
          },
        );
      },
    ),
  );
}

class _ExemptVotingCard extends StatelessWidget {
  const _ExemptVotingCard({required this.title, required this.onGoToFinal});

  final String title;
  final VoidCallback onGoToFinal;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Surface(
      key: const Key('box-voting-exempt-card'),
      accentColor: AppColors.info,
      color: AppColors.infoBg,
      borderColor: AppColors.infoBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.verified_outlined, color: AppColors.info, size: 22),
              StatusBadge('Miễn đánh giá chéo', tone: StatusTone.info),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Nhóm có dưới 2 thành viên hoạt động nên được miễn bước Champion Box Voting.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: AppColors.textSoft,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('box-exempt-goto-final-btn'),
            onPressed: onGoToFinal,
            icon: const Icon(Icons.arrow_forward, size: 18),
            label: const Text('Sang Bàn giao cuối kỳ'),
          ),
        ],
      ),
    ),
  );
}

class _ChampionBoxVotingFormScreen extends StatefulWidget {
  const _ChampionBoxVotingFormScreen({
    required this.auth,
    required this.projectId,
    required this.round,
    required this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final Json round;
  final VoidCallback onChanged;

  @override
  State<_ChampionBoxVotingFormScreen> createState() =>
      _ChampionBoxVotingFormScreenState();
}

class _ChampionBoxVotingFormScreenState
    extends State<_ChampionBoxVotingFormScreen> {
  final _points = <int, int>{};
  final _schedule = <int, int>{};
  final _quality = <int, int>{};
  final _collab = <int, int>{};
  final _comments = <int, TextEditingController>{};

  int? _championUserId;
  String? _concurrencyToken;
  String _submissionStatus = 'DRAFT';
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;
  bool _dirty = false;
  bool _justSubmitted = false;
  int _shakeTrigger = 0;
  String? _error;
  String? _notice;

  int get _roundId => idOf(widget.round);

  String get _roundStatus =>
      textOf(widget.round, 'status', 'OPEN').toUpperCase();

  /// Excludes self (`SELF_EVALUATION_FORBIDDEN`) and waived/withdrawn members.
  List<Json> get _roster {
    final all = widget.round['roster'] is List
        ? recordsOf(widget.round['roster'])
        : const <Json>[];
    final selfId = widget.auth.user?.id;
    return all.where((m) {
      if (m['isWaived'] == true) return false;
      final uid = idOf(m, 'userId');
      if (selfId != null && selfId > 0 && uid == selfId) return false;
      return true;
    }).toList();
  }

  bool get _isExempt => _roundStatus == 'EXEMPT' || _roster.isEmpty;

  bool get _readOnly =>
      _isExempt ||
      widget.round['canSubmit'] != true ||
      _submissionStatus == 'SUBMITTED' ||
      _loadFailed;

  int get _totalPoints =>
      _roster.fold<int>(0, (sum, m) => sum + (_points[idOf(m, 'userId')] ?? 0));

  int get _lowThreshold => _roster.isEmpty ? 0 : (70 / _roster.length).floor();

  @override
  void initState() {
    super.initState();
    _initDefaults();
    if (_isExempt) {
      _loading = false;
    } else {
      _loadMine();
    }
  }

  void _initDefaults() {
    final members = _roster;
    if (members.isEmpty) return;
    final base = 100 ~/ members.length;
    final rem = 100 % members.length;
    for (var i = 0; i < members.length; i++) {
      final uid = idOf(members[i], 'userId');
      _points[uid] = base + (i < rem ? 1 : 0);
      _schedule[uid] = 4;
      _quality[uid] = 4;
      _collab[uid] = 4;
      _comments[uid] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final ctrl in _comments.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  static int _clampAxis(Object? raw, {int fallback = 4}) {
    if (raw is num) return raw.round().clamp(1, 5);
    return fallback;
  }

  Future<void> _loadMine() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
      _error = null;
    });
    try {
      final data = await widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/peer-evaluations/mine?roundId=$_roundId',
      );
      if (!mounted) return;
      final submission = data['submission'] is Json
          ? data['submission'] as Json
          : null;
      setState(() {
        _submissionStatus = textOf(data, 'status', 'DRAFT').toUpperCase();
        _concurrencyToken = submission?['concurrencyToken'] as String?;
        if (submission != null && submission['items'] is List) {
          final items = recordsOf(submission['items']);
          final hasAllocations = items.any((r) => r['allocationPoints'] is num);
          for (final row in items) {
            final uid = idOf(row, 'targetUserId');
            if (!_points.containsKey(uid)) continue;
            if (hasAllocations && row['allocationPoints'] is num) {
              _points[uid] = (row['allocationPoints'] as num).round().clamp(
                0,
                100,
              );
            }
            if (row['isChampionVote'] == true) {
              _championUserId = uid;
            }
            final fallbackRating = _clampAxis(row['rating'], fallback: 4);
            _schedule[uid] = _clampAxis(
              row['scheduleScore'],
              fallback: fallbackRating,
            );
            _quality[uid] = _clampAxis(
              row['qualityScore'],
              fallback: fallbackRating,
            );
            _collab[uid] = _clampAxis(
              row['collabScore'],
              fallback: fallbackRating,
            );
            _comments.putIfAbsent(uid, TextEditingController.new).text = textOf(
              row,
              'comment',
              '',
            );
          }
        }
        _dirty = false;
        _loadFailed = false;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = errorText(error);
          _loadFailed = true;
          _loading = false;
        });
      }
    }
  }

  void _splitEqually() {
    if (_readOnly || _saving || _roster.isEmpty) return;
    HapticFeedback.selectionClick();
    final n = _roster.length;
    final base = 100 ~/ n;
    final rem = 100 % n;
    setState(() {
      for (var i = 0; i < n; i++) {
        _points[idOf(_roster[i], 'userId')] = base + (i < rem ? 1 : 0);
      }
      _dirty = true;
      _error = null;
    });
  }

  void _setPoints(int uid, int value) {
    if (_readOnly || _saving) return;
    final clamped = value.clamp(0, 100);
    if (_points[uid] == clamped) return;
    HapticFeedback.selectionClick();
    setState(() {
      _points[uid] = clamped;
      _dirty = true;
      _error = null;
    });
  }

  void _toggleChampion(int uid) {
    if (_readOnly || _saving) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _championUserId = _championUserId == uid ? null : uid;
      _dirty = true;
      _error = null;
    });
  }

  String? _validateForSubmit() {
    if (_totalPoints != 100) {
      return 'Tổng quỹ phân bổ phải đúng 100 điểm (hiện tại $_totalPoints/100).';
    }
    final validChamp =
        _championUserId != null &&
        _roster.any((m) => idOf(m, 'userId') == _championUserId);
    if (!validChamp) {
      return 'Vui lòng bầu đúng 1 thành viên Champion (★) trước khi gửi phiếu kín.';
    }
    for (final member in _roster) {
      final uid = idOf(member, 'userId');
      final pts = _points[uid] ?? 0;
      final note = _comments[uid]?.text.trim() ?? '';
      if (pts < _lowThreshold && note.length < 30) {
        return 'Phân bổ $ptsđ (< $_lowThresholdđ) cho ${textOf(member, 'fullName')} cần giải trình tối thiểu 30 ký tự (${note.length}/30).';
      }
    }
    return null;
  }

  Future<void> _save({required bool submit}) async {
    if (_saving || _readOnly) return;
    if (submit) {
      final validation = _validateForSubmit();
      if (validation != null) {
        setState(() {
          _error = validation;
          _shakeTrigger++;
        });
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    var draftSaved = false;
    try {
      final payloadItems = <Map<String, Object?>>[
        for (final member in _roster)
          () {
            final uid = idOf(member, 'userId');
            final s = _schedule[uid] ?? 4;
            final q = _quality[uid] ?? 4;
            final c = _collab[uid] ?? 4;
            final avgRating = ((s + q + c) / 3).round().clamp(1, 5);
            final note = _comments[uid]?.text.trim() ?? '';
            return <String, Object?>{
              'targetUserId': uid,
              'allocationPoints': _points[uid] ?? 0,
              'isChampionVote': _championUserId == uid,
              'scheduleScore': s,
              'qualityScore': q,
              'collabScore': c,
              'rating': avgRating,
              'comment': note.isEmpty ? null : note,
            };
          }(),
      ];

      final saved = objectOf(
        await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds/$_roundId/mine',
          method: 'PUT',
          body: {'concurrencyToken': _concurrencyToken, 'items': payloadItems},
        ),
      );
      draftSaved = true;
      _concurrencyToken = saved['concurrencyToken'] as String?;

      if (submit) {
        final submitted = objectOf(
          await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds/$_roundId/mine/submit',
            method: 'POST',
            body: {'concurrencyToken': _concurrencyToken ?? ''},
          ),
        );
        _submissionStatus = textOf(
          submitted,
          'status',
          'SUBMITTED',
        ).toUpperCase();
        HapticFeedback.mediumImpact();
      }
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _dirty = false;
          _justSubmitted = submit;
          _notice = submit
              ? 'Đã gửi phiếu kín Champion Box Voting thành công.'
              : 'Đã lưu bản nháp phân bổ điểm.';
        });
      }
    } catch (error) {
      if (draftSaved) {
        widget.onChanged();
        WorkspaceSyncBus.instance.emit(const {
          SyncTopic.project,
          SyncTopic.dashboard,
        }, projectId: widget.projectId);
      }
      if (mounted) {
        setState(() {
          if (draftSaved) _dirty = false;
          _shakeTrigger++;
          _error = draftSaved
              ? 'Bản nháp đã lưu nhưng chưa gửi được: ${errorText(error)}'
              : errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmDiscard(bool didPop) async {
    if (didPop || _saving) return;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Bỏ thay đổi chưa lưu?'),
        content: const Text('Điểm phân bổ và nhận xét chưa lưu sẽ bị bỏ.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Tiếp tục'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Bỏ thay đổi'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) {
      setState(() => _dirty = false);
      Navigator.pop(context);
    }
  }

  Widget _buildStickyBudgetBar(BuildContext context) {
    final total = _totalPoints;
    final remaining = 100 - total;
    final exact = total == 100;
    final over = total > 100;
    final fillColor = exact
        ? AppColors.success
        : over
        ? AppColors.danger
        : AppColors.primary;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ErrorShakeBox(
            trigger: _shakeTrigger,
            child: AnimatedScale(
              scale: exact ? 1.01 : 1.0,
              duration: AppMotion.duration(context, AppMotion.quick),
              curve: AppMotion.celebrate,
              child: AnimatedContainer(
                key: const Key('box-voting-budget-bar'),
                duration: AppMotion.duration(context, AppMotion.standard),
                curve: AppMotion.standardCurve,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: exact
                      ? AppColors.successBg
                      : over
                      ? AppColors.dangerSoft
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: exact
                        ? AppColors.successBorder
                        : over
                        ? AppColors.dangerBorder
                        : AppColors.border,
                    width: exact || over ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Đã chia $total/100 điểm',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                color: exact
                                    ? AppColors.success
                                    : over
                                    ? AppColors.danger
                                    : AppColors.navy,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              exact
                                  ? 'Tròn quỹ 100 điểm · Sẵn sàng gửi'
                                  : remaining > 0
                                  ? 'Còn lại $remaining điểm cần chia'
                                  : 'Vượt quá ${remaining.abs()} điểm',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSoft,
                              ),
                            ),
                          ],
                        ),
                        if (!_readOnly)
                          OutlinedButton.icon(
                            key: const Key('box-voting-equal-btn'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                            onPressed: _saving ? null : _splitEqually,
                            icon: const Icon(Icons.balance_outlined, size: 17),
                            label: const Text('Chia đều'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: (total / 100).clamp(0.0, 1.0),
                        minHeight: 8,
                        color: fillColor,
                        backgroundColor: AppColors.surfaceMuted,
                        semanticsLabel: 'Tiến độ chia quỹ 100 điểm',
                        semanticsValue: '${total.clamp(0, 100)}',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAxisRow({
    required int uid,
    required String axisKey,
    required String label,
    required int value,
    required ValueChanged<int> onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textSoft,
          ),
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var star = 1; star <= 5; star++)
              Semantics(
                button: true,
                selected: value == star,
                label: '$label $star trên 5',
                child: InkWell(
                  key: Key('box-axis-$uid-$axisKey-$star'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: _readOnly || _saving
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          onChanged(star);
                        },
                  child: AnimatedContainer(
                    duration: AppMotion.duration(context, AppMotion.quick),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: value == star
                          ? AppColors.primarySoft
                          : AppColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: value == star
                            ? AppColors.primary
                            : AppColors.border,
                      ),
                    ),
                    child: Text(
                      '$star',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: value == star
                            ? AppColors.primary
                            : AppColors.textSoft,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving && !_dirty,
    onPopInvokedWithResult: (didPop, _) => _confirmDiscard(didPop),
    child: Scaffold(
      appBar: AppBar(
        title: Text(textOf(widget.round, 'title', 'Champion Box Voting')),
        automaticallyImplyLeading: !_saving,
      ),
      body: _loading
          ? const Padding(
              padding: EdgeInsets.all(20),
              child: ShimmerSkeleton(itemCount: 3),
            )
          : SafeArea(
              child: Column(
                children: [
                  if (!_isExempt &&
                      !_loadFailed &&
                      _submissionStatus != 'SUBMITTED')
                    _buildStickyBudgetBar(context),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: ListView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
                          children: [
                            if (_error != null) ...[
                              Notice(
                                _error!,
                                retry: _loadFailed && !_loading
                                    ? _loadMine
                                    : null,
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (_justSubmitted ||
                                _submissionStatus == 'SUBMITTED') ...[
                              Surface(
                                key: const Key('box-voting-submitted-card'),
                                color: AppColors.successBg,
                                borderColor: AppColors.successBorder,
                                child: Column(
                                  children: [
                                    const CheckmarkDrawBadge(
                                      semanticLabel: 'Đã gửi phiếu kín',
                                    ),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'Đã gửi phiếu kín thành công',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.success,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      _notice ?? 'Phiếu đánh giá chéo của bạn đã được ghi nhận bảo mật và không thể chỉnh sửa.',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        height: 1.45,
                                        color: AppColors.textSoft,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                            ] else if (_notice != null) ...[
                              FeedbackBanner(_notice!),
                              const SizedBox(height: 12),
                            ],
                            if (_isExempt)
                              _ExemptVotingCard(
                                title: textOf(
                                  widget.round,
                                  'title',
                                  'Đánh giá chéo Mốc 4',
                                ),
                                onGoToFinal: () => Navigator.pushReplacement(
                                  context,
                                  AppPageRoute<void>(
                                    builder: (_) => FinalLockScreen(
                                      auth: widget.auth,
                                      projectId: widget.projectId,
                                      onChanged: widget.onChanged,
                                    ),
                                  ),
                                ),
                              )
                            else if (_loadFailed)
                              const EmptyStateCard(
                                icon: Icons.cloud_off_outlined,
                                tone: StatusTone.warning,
                                title: 'Chưa tải được phiếu hiện tại. Bấm Thử lại để tránh ghi đè dữ liệu cũ.',
                              )
                            else
                              for (var i = 0; i < _roster.length; i++)
                                StaggeredFadeSlide(
                                  index: i,
                                  child: _buildTeammateCard(
                                    context,
                                    _roster[i],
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
      bottomNavigationBar: _readOnly || _loading
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact =
                        constraints.maxWidth < 340 ||
                        MediaQuery.textScalerOf(context).scale(14) > 20;
                    final saveDraftBtn = OutlinedButton(
                      key: const Key('box-voting-save-draft-btn'),
                      onPressed: _saving ? null : () => _save(submit: false),
                      child: const Text('Lưu nháp'),
                    );
                    final submitBtn = FilledButton.icon(
                      key: const Key('peer-eval-submit-btn'),
                      onPressed: _saving ? null : () => _save(submit: true),
                      icon: const Icon(Icons.lock_outline, size: 18),
                      label: Text(_saving ? 'Đang gửi…' : 'Gửi phiếu kín'),
                    );
                    if (compact) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          submitBtn,
                          const SizedBox(height: 8),
                          saveDraftBtn,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: saveDraftBtn),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: submitBtn),
                      ],
                    );
                  },
                ),
              ),
            ),
    ),
  );

  Widget _buildTeammateCard(BuildContext context, Json member) {
    final uid = idOf(member, 'userId');
    final fullName = textOf(member, 'fullName');
    final majorCode = textOf(member, 'majorCode', '');
    final pts = _points[uid] ?? 0;
    final isChampion = _championUserId == uid;
    final lowPoints = pts < _lowThreshold;
    final commentCtrl = _comments.putIfAbsent(uid, TextEditingController.new);
    final noteLength = commentCtrl.text.trim().length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Surface(
        accentColor: lowPoints
            ? AppColors.attentionBorder
            : isChampion
            ? AppColors.primary
            : AppColors.teal,
        borderColor: lowPoints
            ? AppColors.attentionBorder
            : isChampion
            ? AppColors.primary
            : AppColors.border,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InitialsAvatar(
                        name: fullName,
                        size: 38,
                        highlighted: isChampion,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              fullName,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (majorCode.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              MajorTag(majorCode, code: majorCode),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  AnimatedScale(
                    scale: isChampion ? 1.05 : 1.0,
                    duration: AppMotion.duration(context, AppMotion.standard),
                    curve: AppMotion.celebrate,
                    child: AnimatedRotation(
                      turns: isChampion ? -0.008 : 0.0,
                      duration: AppMotion.duration(context, AppMotion.standard),
                      curve: AppMotion.celebrate,
                      child: OutlinedButton.icon(
                        key: Key('box-champion-$uid'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          backgroundColor: isChampion
                              ? AppColors.warningBg
                              : AppColors.surface,
                          foregroundColor: isChampion
                              ? AppColors.warning
                              : AppColors.textSoft,
                          side: BorderSide(
                            color: isChampion
                                ? AppColors.attentionBorder
                                : AppColors.borderStrong,
                            width: isChampion ? 1.6 : 1,
                          ),
                        ),
                        onPressed: _readOnly || _saving
                            ? null
                            : () => _toggleChampion(uid),
                        icon: Icon(
                          isChampion ? Icons.star : Icons.star_border,
                          size: 18,
                          color: isChampion
                              ? AppColors.warning
                              : AppColors.textMuted,
                        ),
                        label: Text(isChampion ? 'Champion' : 'Bầu Champion'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                IconButton.outlined(
                  key: Key('box-dec-$uid'),
                  tooltip: 'Giảm điểm cho $fullName',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: _readOnly || _saving || pts <= 0
                      ? null
                      : () => _setPoints(uid, pts - 5),
                  icon: const Icon(Icons.remove),
                ),
                Expanded(
                  child: Slider(
                    key: Key('box-slider-$uid'),
                    value: pts.toDouble(),
                    min: 0,
                    max: 100,
                    divisions: 100,
                    label: '$ptsđ',
                    activeColor: lowPoints
                        ? AppColors.warning
                        : AppColors.primary,
                    onChanged: _readOnly || _saving
                        ? null
                        : (v) => _setPoints(uid, v.round()),
                  ),
                ),
                IconButton.outlined(
                  key: Key('box-inc-$uid'),
                  tooltip: 'Tăng điểm cho $fullName',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: _readOnly || _saving || pts >= 100
                      ? null
                      : () => _setPoints(uid, pts + 5),
                  icon: const Icon(Icons.add),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 46,
                  child: Text(
                    '$ptsđ',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: lowPoints ? AppColors.warning : AppColors.navy,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 16),
            _buildAxisRow(
              uid: uid,
              axisKey: 'schedule',
              label: 'Đúng hạn',
              value: _schedule[uid] ?? 4,
              onChanged: (v) => setState(() {
                _schedule[uid] = v;
                _dirty = true;
              }),
            ),
            _buildAxisRow(
              uid: uid,
              axisKey: 'quality',
              label: 'Chất lượng',
              value: _quality[uid] ?? 4,
              onChanged: (v) => setState(() {
                _quality[uid] = v;
                _dirty = true;
              }),
            ),
            _buildAxisRow(
              uid: uid,
              axisKey: 'collab',
              label: 'Phối hợp',
              value: _collab[uid] ?? 4,
              onChanged: (v) => setState(() {
                _collab[uid] = v;
                _dirty = true;
              }),
            ),
            const SizedBox(height: 10),
            AnimatedSize(
              duration: AppMotion.duration(context, AppMotion.standard),
              curve: AppMotion.standardCurve,
              alignment: Alignment.topCenter,
              child: lowPoints
                  ? Container(
                      key: Key('box-low-reason-wrap-$uid'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.warningBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.attentionBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Text(
                                'Giải trình bắt buộc (< $_lowThresholdđ)',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.warning,
                                ),
                              ),
                              StatusBadge(
                                '$noteLength/30',
                                tone: noteLength >= 30
                                    ? StatusTone.success
                                    : StatusTone.warning,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            key: Key('box-reason-$uid'),
                            controller: commentCtrl,
                            enabled: !_readOnly && !_saving,
                            minLines: 2,
                            maxLines: 4,
                            maxLength: 2000,
                            onChanged: (_) => setState(() => _dirty = true),
                            decoration: const InputDecoration(
                              hintText: 'Nêu lý do khách quan phân bổ thấp (tối thiểu 30 ký tự)…',
                            ),
                          ),
                        ],
                      ),
                    )
                  : TextField(
                      key: Key('box-reason-$uid'),
                      controller: commentCtrl,
                      enabled: !_readOnly && !_saving,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 2000,
                      onChanged: (_) {
                        if (!_dirty) setState(() => _dirty = true);
                      },
                      decoration: InputDecoration(
                        labelText: isChampion
                            ? 'Lời ghi nhận cho Champion (tùy chọn)'
                            : 'Ghi chú đóng góp (tùy chọn)',
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BoxVotingSummaryScreen extends StatelessWidget {
  const _BoxVotingSummaryScreen({
    required this.auth,
    required this.projectId,
    required this.round,
    required this.isStudent,
    required this.onGoToFinal,
  });

  final AuthController auth;
  final int projectId;
  final Json round;
  final bool isStudent;
  final VoidCallback onGoToFinal;

  Future<Json> _load() async {
    final roundId = idOf(round);
    try {
      return await auth.getJson(
        '/api/v1/projects/$projectId/peer-evaluations/rounds/$roundId/summary',
      );
    } on ApiException catch (e) {
      // TODO(BE-V5.2): `/summary` returns 404 until Backend V5.2 Phase 6 is deployed.
      if (e.statusCode == 404 || e.statusCode == 501 || e.statusCode == 410) {
        return const {'_pendingBackend': true};
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(textOf(round, 'title', 'Tổng hợp Box Voting'))),
    body: RemotePage<Json>(
      title: 'Tổng hợp Box Voting',
      showHeading: false,
      load: _load,
      content: (context, summary, refresh) {
        if (summary['_pendingBackend'] == true) {
          return [
            EmptyStateCard(
              icon: Icons.emoji_events_outlined,
              tone: StatusTone.info,
              title: 'Chưa có dữ liệu tổng hợp Box Voting.',
              subtitle: 'Bảng vinh danh Champion và đối chiếu 2 cột sẽ hiển thị ngay khi Backend V5.2 kích hoạt `/summary`.',
              action: isStudent
                  ? FilledButton.icon(
                      onPressed: onGoToFinal,
                      icon: const Icon(Icons.arrow_forward, size: 18),
                      label: const Text('Sang Bàn giao cuối kỳ'),
                    )
                  : null,
            ),
          ];
        }

        final status = textOf(summary, 'status', 'CLOSED').toUpperCase();
        if (status == 'EXEMPT') {
          return [
            _ExemptVotingCard(
              title: textOf(round, 'title', 'Đánh giá chéo Mốc 4'),
              onGoToFinal: onGoToFinal,
            ),
          ];
        }

        final members = summary['members'] is List
            ? recordsOf(summary['members'])
            : const <Json>[];
        final champIds = summary['championUserIds'] is List
            ? (summary['championUserIds'] as List)
                  .whereType<num>()
                  .map((e) => e.toInt())
                  .toSet()
            : <int>{};
        final championNames = members
            .where((m) => champIds.contains(idOf(m, 'userId')))
            .map((m) => textOf(m, 'fullName'))
            .toList();
        final submittedCount =
            (summary['submittedCount'] as num?)?.toInt() ?? 0;
        final activeCount =
            (summary['activeMemberCount'] as num?)?.toInt() ?? 0;
        final pendingNames = summary['pendingVoterNames'] is List
            ? (summary['pendingVoterNames'] as List)
                  .whereType<String>()
                  .toList()
            : const <String>[];

        if (isStudent) {
          return [
            NavyHeroCard(
              key: const Key('champion-celebration-card'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const StatusBadge(
                    '🏆 VINH DANH CHAMPION MỐC 4',
                    tone: StatusTone.warning,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    championNames.isNotEmpty
                        ? championNames.join(' · ')
                        : 'Đã hoàn tất tổng hợp phiếu kín',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.onNavy,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Phiếu bầu được tổng hợp ẩn danh ($submittedCount/$activeCount thành viên). Nhóm đã đủ điều kiện sang bước Bàn giao cuối kỳ.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppColors.onNavyMuted,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: onGoToFinal,
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: const Text('Sang Bàn giao cuối kỳ'),
                  ),
                ],
              ),
            ),
          ];
        }

        // Lecturer (GVHD Chính / Mentor MKT): 2-column comparison cards.
        return [
          NavyHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'ĐỐI CHIẾU CHAMPION BOX VOTING',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: AppColors.amber,
                      ),
                    ),
                    StatusBadge(
                      statusText(status),
                      tone: StatusBadge.toneForStatus(status),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Đã bỏ phiếu: $submittedCount/$activeCount thành viên',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onNavy,
                  ),
                ),
                if (pendingNames.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Chưa gửi phiếu: ${pendingNames.join(', ')}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.onNavyMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionHeader(
            'Đối chiếu Hệ thống vs Box Voting',
            icon: Icons.compare_arrows_outlined,
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < members.length; i++)
            StaggeredFadeSlide(
              index: i,
              child: _LecturerComparisonCard(
                member: members[i],
                isChampion: champIds.contains(idOf(members[i], 'userId')),
              ),
            ),
        ];
      },
    ),
  );
}

class _LecturerComparisonCard extends StatelessWidget {
  const _LecturerComparisonCard({
    required this.member,
    required this.isChampion,
  });

  final Json member;
  final bool isChampion;

  @override
  Widget build(BuildContext context) {
    final fullName = textOf(member, 'fullName');
    final majorCode = textOf(member, 'majorCode', '');
    final sys = member['systemMetrics'] is Json
        ? member['systemMetrics'] as Json
        : const <String, dynamic>{};
    final box = member['boxVoting'] is Json
        ? member['boxVoting'] as Json
        : const <String, dynamic>{};
    final flags = box['anomalyFlags'] is List
        ? (box['anomalyFlags'] as List).whereType<String>().toList()
        : const <String>[];
    final avgAlloc = box['avgAllocationPoints'] is num
        ? (box['avgAllocationPoints'] as num).toStringAsFixed(1)
        : '—';
    final champVotes = (box['championVotesReceived'] as num?)?.toInt() ?? 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Surface(
        key: Key('box-compare-${member['userId']}'),
        accentColor: flags.isNotEmpty
            ? AppColors.danger
            : isChampion
            ? AppColors.warning
            : AppColors.teal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(fullName, style: Theme.of(context).textTheme.titleMedium),
                if (majorCode.isNotEmpty) MajorTag(majorCode, code: majorCode),
                if (isChampion)
                  const StatusBadge('🏆 Champion', tone: StatusTone.warning),
                if (flags.isNotEmpty)
                  StatusBadge(
                    'Lệch pha (${flags.length})',
                    tone: StatusTone.danger,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final stacked =
                    constraints.maxWidth < 310 ||
                    MediaQuery.textScalerOf(context).scale(14) > 19;
                final left = Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Số liệu hệ thống',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Task: ${sys['tasksDone'] ?? 0}/${sys['tasksTotal'] ?? 0}\nMinh chứng: ${sys['evidenceCount'] ?? 0}\nChuyên cần họp: ${sys['meetingAttendancePercent'] ?? 0}%',
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: AppColors.text,
                        ),
                      ),
                    ],
                  ),
                );
                final right = Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Box Voting (Ẩn danh)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'TB phân bổ: $avgAllocđ\nPhiếu Champion: $champVotes\nHạn/CL/PH: ${box['avgScheduleScore'] ?? '—'} · ${box['avgQualityScore'] ?? '—'} · ${box['avgCollabScore'] ?? '—'}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: AppColors.text,
                        ),
                      ),
                    ],
                  ),
                );
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [left, const SizedBox(height: 8), right],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 8),
                    Expanded(child: right),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
