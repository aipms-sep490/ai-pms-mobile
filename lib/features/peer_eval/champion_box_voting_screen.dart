import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_motion.dart';
import '../../ui/app_theme.dart';
import '../../ui/impact_diff_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../gates_final/final_lock_screen.dart';
import '../workspace/workspace_models.dart';

/// V5.2 Champion Box Voting screen (`Đánh giá chéo — Champion Box Voting`).
///
/// Supports all 5 V5.2 states: `NO_OPEN_ROUND`, `EXEMPT`, `OPEN`, `SUBMITTED`,
/// and `CLOSED / CLOSED_BY_OVERRIDE` (with privacy-safe confirmation for
/// students — 0 calls to `/summary` — and 2-column System vs Box Voting
/// comparison + Milestone 4 management for GVHD / Mentor MKT / Department Staff).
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
  int _page = 1;
  int _revision = 0;
  bool _mutating = false;
  bool _failed = false;
  String? _notice;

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

  Future<({PageData page, ProjectRoleContext? roleContext})>
  _loadRounds() async {
    final results = await Future.wait<Object?>([
      widget.auth.request(
        '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds?page=$_page&pageSize=20',
      ),
      ProjectRoleContext.resolve(
        widget.auth,
        widget.projectId,
      ).catchError((_) => ProjectRoleContext(projectId: widget.projectId)),
    ]);
    return (
      page: PageData.fromJson(results[0]),
      roleContext: results[1] as ProjectRoleContext?,
    );
  }

  Future<void> _openMilestone4() async {
    if (_mutating) return;
    final decision = await showImpactDiffSheet(
      context,
      title: 'Mở đợt Box Voting Mốc 4?',
      summary: 'Khởi tạo đợt Đánh giá chéo quỹ 100 điểm và bầu 1 Champion sau khi đồ án đạt Chặng 3.',
      beforeLabel: 'Chưa mở Mốc 4',
      afterLabel: 'Đang mở',
      consequences: const [
        'Các thành viên đang hoạt động có 14 ngày để gửi phiếu kín 100 điểm.',
        'Nhóm dưới 2 thành viên hoạt động sẽ tự động chuyển Miễn đánh giá chéo.',
      ],
      confirmLabel: 'Mở đợt Mốc 4',
    );
    if (!mounted || decision == null || !decision.confirmed) return;

    setState(() {
      _mutating = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds/open-milestone4',
        method: 'POST',
      );
      HapticFeedback.mediumImpact();
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã mở đợt Đánh giá chéo Mốc 4.';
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

  Future<void> _overrideCloseRound(Json round) async {
    if (_mutating) return;
    final roundId = idOf(round);
    final status = textOf(round, 'status', 'OPEN').toUpperCase();
    final decision = await showImpactDiffSheet(
      context,
      title: 'Đóng đợt Box Voting ngoại lệ?',
      summary: 'Chốt sớm đợt đánh giá chéo đang mở để nhóm đủ điều kiện chuyển sang Bàn giao cuối kỳ.',
      beforeLabel: statusText(status),
      afterLabel: 'Đã đóng (Ngoại lệ)',
      consequences: const [
        'Thành viên chưa gửi phiếu sẽ không thể nộp bổ sung sau khi đóng.',
        'Lý do đóng ngoại lệ được lưu bất biến trong nhật ký hệ thống.',
      ],
      confirmLabel: 'Đóng đợt ngoại lệ',
      dangerous: true,
      requireReason: true,
      minReasonLength: 10,
      reasonLabel: 'Lý do đóng ngoại lệ',
      reasonHint: 'Nhập tối thiểu 10 ký tự nêu rõ lý do quá hạn/ngoại lệ',
    );
    if (!mounted || decision == null || !decision.confirmed) return;

    setState(() {
      _mutating = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds/$roundId/override-close',
        method: 'POST',
        body: {
          'concurrencyToken': textOf(round, 'concurrencyToken', ''),
          'reason': decision.reason!.trim(),
        },
      );
      HapticFeedback.mediumImpact();
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã đóng đợt Box Voting theo diện ngoại lệ.';
          _revision++;
        });
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          if (error.requiresReload) {
            _revision++;
          }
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Champion Box Voting')),
    body: RemotePage<({PageData page, ProjectRoleContext? roleContext})>(
      title: 'Đánh giá chéo',
      showHeading: false,
      revision: _revision,
      load: _loadRounds,
      content: (context, bundle, refresh) {
        final data = bundle.page;
        final roleCtx = bundle.roleContext;
        final rounds = data.items;
        final hasMilestone4Round = rounds.any((r) {
          final st = textOf(r, 'status', '').toUpperCase();
          return const {
            'OPEN',
            'EXPIRED',
            'CLOSED',
            'CLOSED_BY_OVERRIDE',
            'EXEMPT',
          }.contains(st);
        });
        final hasResolvedAuthority =
            roleCtx != null &&
            (roleCtx.isPrimarySupervisor ||
                roleCtx.isDisciplineMentor ||
                roleCtx.isStageReviewer ||
                roleCtx.teamMembers.isNotEmpty ||
                roleCtx.isTeamLeader ||
                roleCtx.isDepartmentStaff ||
                roleCtx.isAdmin);
        final canOpenMilestone4 =
            !hasMilestone4Round &&
            (hasResolvedAuthority
                ? roleCtx.canOpenMilestone4Voting
                : !_isStudent && !(widget.auth.user?.isAdmin ?? false));

        return [
          if (_notice != null) ...[
            FeedbackBanner(
              _notice!,
              tone: _failed ? StatusTone.danger : StatusTone.success,
            ),
            const SizedBox(height: 12),
          ],
          if (canOpenMilestone4 && rounds.isNotEmpty) ...[
            FilledButton.icon(
              key: const Key('box-open-m4-btn'),
              onPressed: _mutating ? null : _openMilestone4,
              icon: const Icon(Icons.play_circle_outline, size: 18),
              label: const Text('Mở đợt Box Voting Mốc 4'),
            ),
            const SizedBox(height: 12),
          ],
          if (rounds.isEmpty)
            EmptyStateCard(
              icon: Icons.how_to_vote_outlined,
              tone: StatusTone.info,
              title: 'Chưa mở đợt Đánh giá chéo (Champion Box Voting). Đợt bỏ phiếu mở sau Chặng 3 & Mốc 4.',
              action: canOpenMilestone4
                  ? FilledButton.icon(
                      key: const Key('box-open-m4-btn'),
                      onPressed: _mutating ? null : _openMilestone4,
                      icon: const Icon(Icons.play_circle_outline, size: 18),
                      label: const Text('Mở đợt Box Voting Mốc 4'),
                    )
                  : null,
            ),
          for (final round in rounds)
            Builder(
              builder: (context) {
                final status = textOf(round, 'status', 'OPEN').toUpperCase();
                final isExempt = status == 'EXEMPT';
                final isClosed =
                    status == 'CLOSED' || status == 'CLOSED_BY_OVERRIDE';
                final canSubmit =
                    round['canSubmit'] == true && !isExempt && !isClosed;
                final canOverrideClose =
                    !_isStudent &&
                    round['canManage'] == true &&
                    (status == 'OPEN' || status == 'EXPIRED');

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
                    if (round['memberCount'] is num)
                      'Thành viên tham gia: ${(round['memberCount'] as num).toInt()}',
                    if (round['opensAt'] != null)
                      'Mở: ${displayDate(round['opensAt'])}',
                    if (round['closesAt'] != null)
                      'Đóng: ${displayDate(round['closesAt'])}',
                    if (round['closedAt'] != null)
                      'Đã chốt lúc: ${displayDate(round['closedAt'])}',
                    if (textOf(round, 'overrideCloseReason', '').isNotEmpty)
                      'Lý do đóng ngoại lệ: ${textOf(round, 'overrideCloseReason')}',
                    if (round['reasons'] is List &&
                        (round['reasons'] as List).isNotEmpty &&
                        !canSubmit &&
                        !isClosed)
                      'Lý do chưa mở phiếu: ${(round['reasons'] as List).whereType<String>().map(humanizeDisplayText).join(' · ')}',
                    if (isClosed)
                      _isStudent
                          ? 'Phiếu kín đã đóng · Chạm để xem xác nhận & sang Bàn giao cuối'
                          : 'Chạm để xem bảng đối chiếu 2 cột',
                  ].join('\n'),
                  footer: canOverrideClose
                      ? OutlinedButton.icon(
                          key: Key('box-override-close-btn-${round['id']}'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.danger,
                            side: const BorderSide(
                              color: AppColors.dangerBorder,
                            ),
                          ),
                          onPressed: _mutating
                              ? null
                              : () => _overrideCloseRound(round),
                          icon: const Icon(Icons.gavel_outlined, size: 17),
                          label: const Text('Đóng đợt ngoại lệ'),
                        )
                      : null,
                  onTap: () async {
                    if (_isStudent && isClosed) {
                      await Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => _StudentClosedVotingScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            round: round,
                            onGoToFinal: () => _openFinalHandover(context),
                          ),
                        ),
                      );
                    } else if (!_isStudent) {
                      await Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => _BoxVotingSummaryScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            round: round,
                            onGoToFinal: () => _openFinalHandover(context),
                            onChanged: widget.onChanged,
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
          if (data.totalCount > 0) ...[
            const SizedBox(height: 8),
            Pagination(
              data: data,
              change: (nextPage) => setState(() {
                _page = nextPage;
                _revision++;
              }),
            ),
          ],
        ];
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

  /// Exact BE integer comparison (`pts * N < 70`), avoiding `(70 / N).floor()`
  /// off-by-one when 70 is not divisible by N (e.g. N=3: 23*3=69 < 70).
  bool _isLowPoints(int pts) =>
      _roster.isNotEmpty && (pts * _roster.length) < 70;

  int get _lowThreshold => _roster.isEmpty ? 0 : (70 / _roster.length).ceil();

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
    for (final ctrl in _comments.values) {
      ctrl.dispose();
    }
    _comments.clear();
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
      if (_isLowPoints(pts) && note.length < 30) {
        return 'Phân bổ $ptsđ (< $_lowThresholdđ) cho ${textOf(member, 'fullName')} cần giải trình tối thiểu 30 ký tự (${note.length}/30).';
      }
    }
    return null;
  }

  Future<void> _save({required bool submit}) async {
    if (_saving || _readOnly) return;
    // Backend PeerEvaluationService.Save validates 100-point budget and 1 Champion
    // on both draft PUT and final submit POST.
    final validation = _validateForSubmit();
    if (validation != null) {
      setState(() {
        _error = validation;
        _shakeTrigger++;
      });
      return;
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
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSoft,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$value/5',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var star = 1; star <= 5; star++) ...[
              if (star > 1) const SizedBox(width: 6),
              Expanded(
                child: Semantics(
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
                        minHeight: AcademicTokens.minTouch,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: value == star
                            ? AppColors.primary
                            : AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: value == star
                              ? AppColors.primary
                              : AppColors.border,
                        ),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$star',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: value == star
                                ? AppColors.surface
                                : AppColors.textSoft,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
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
                                    const SizedBox(height: 14),
                                    AcademicAction(
                                      buttonKey: const Key(
                                        'box-submitted-goto-final-btn',
                                      ),
                                      label: 'Sang Bàn giao cuối kỳ',
                                      intent: ActionIntent.primary,
                                      glyph: const Icon(
                                        Icons.verified_user_outlined,
                                        size: 18,
                                      ),
                                      onPressed: () =>
                                          Navigator.pushReplacement(
                                            context,
                                            AppPageRoute<void>(
                                              builder: (_) => FinalLockScreen(
                                                auth: widget.auth,
                                                projectId: widget.projectId,
                                                onChanged: widget.onChanged,
                                              ),
                                            ),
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
    final lowPoints = _isLowPoints(pts);
    final commentCtrl = _comments[uid];
    final noteLength = commentCtrl?.text.trim().length ?? 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Surface(
        accentColor: lowPoints
            ? AppColors.warning
            : isChampion
            ? AppColors.primary
            : AppColors.teal,
        borderColor: lowPoints
            ? AppColors.warningBorder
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
                                ? AppColors.warning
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
            Builder(
              builder: (ctx) {
                final reasonField = lowPoints
                    ? Container(
                        key: Key('box-low-reason-wrap-$uid'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.warningBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.warningBorder),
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
                      );
                final animDuration = AppMotion.duration(
                  ctx,
                  AppMotion.standard,
                );
                if (animDuration == Duration.zero) return reasonField;
                return AnimatedSize(
                  duration: animDuration,
                  curve: AppMotion.standardCurve,
                  alignment: Alignment.topCenter,
                  child: reasonField,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Privacy-safe confirmation view for Students when a Box Voting round is
/// `CLOSED` or `CLOSED_BY_OVERRIDE`.
///
/// Strictly makes ZERO requests to `/summary` (which returns `403 Forbidden`
/// for `STUDENT` on live Backend V5.2). Optionally reads only the student's
/// own submission status via `/mine?roundId=...`.
class _StudentClosedVotingScreen extends StatelessWidget {
  const _StudentClosedVotingScreen({
    required this.auth,
    required this.projectId,
    required this.round,
    required this.onGoToFinal,
  });

  final AuthController auth;
  final int projectId;
  final Json round;
  final VoidCallback onGoToFinal;

  Future<Json?> _loadMine() async {
    final roundId = idOf(round);
    try {
      final raw = await auth.request(
        '/api/v1/projects/$projectId/peer-evaluations/mine?roundId=$roundId',
      );
      return raw is Json ? raw : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = textOf(round, 'title', 'Đánh giá chéo Mốc 4');
    final status = textOf(round, 'status', 'CLOSED').toUpperCase();
    final closedAt = round['closedAt'];
    final overrideReason = textOf(round, 'overrideCloseReason', '');

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: RemotePage<Json?>(
        title: title,
        showHeading: false,
        load: _loadMine,
        content: (context, mine, refresh) {
          final submission = mine?['submission'] is Json
              ? mine!['submission'] as Json
              : null;
          final myStatus = textOf(
            submission ?? mine ?? const {},
            'status',
            '',
          ).toUpperCase();
          final submittedAt = submission?['submittedAt'];
          final hasSubmitted = myStatus == 'SUBMITTED' || submittedAt != null;

          return [
            NavyHeroCard(
              key: const Key('student-closed-voting-card'),
              accentColor: AppColors.teal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const CheckmarkDrawBadge(size: 56),
                  const SizedBox(height: 12),
                  StatusBadge(
                    statusText(status),
                    tone: StatusBadge.toneForStatus(status),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Đã hoàn tất Đánh giá chéo Mốc 4',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.onNavy,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hasSubmitted
                        ? 'Phiếu kín của bạn đã được ghi nhận ẩn danh${submittedAt != null ? ' lúc ${displayDate(submittedAt)}' : ''}. Điểm phân bổ giữa các thành viên được bảo mật tuyệt đối; nhóm đã sẵn sàng sang Bàn giao cuối kỳ.'
                        : 'Đợt đánh giá chéo Mốc 4 đã đóng. Kết quả phiếu kín được bảo mật ẩn danh; nhóm có thể tiếp tục sang bước Bàn giao cuối kỳ.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      color: AppColors.onNavyMuted,
                    ),
                  ),
                  if (closedAt != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Thời điểm đóng: ${displayDate(closedAt)}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.onNavyMuted,
                      ),
                    ),
                  ],
                  if (overrideReason.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.navyRaised,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Ghi chú đóng ngoại lệ: $overrideReason',
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: AppColors.onNavy,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const Key('student-closed-goto-final-btn'),
                    onPressed: onGoToFinal,
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: const Text('Sang Bàn giao cuối kỳ'),
                  ),
                ],
              ),
            ),
          ];
        },
      ),
    );
  }
}

typedef _BoxSummaryLoadResult = ({Json? summary, bool forbidden});

class _BoxVotingSummaryScreen extends StatefulWidget {
  const _BoxVotingSummaryScreen({
    required this.auth,
    required this.projectId,
    required this.round,
    required this.onGoToFinal,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final Json round;
  final VoidCallback onGoToFinal;
  final VoidCallback? onChanged;

  @override
  State<_BoxVotingSummaryScreen> createState() =>
      _BoxVotingSummaryScreenState();
}

class _BoxVotingSummaryScreenState extends State<_BoxVotingSummaryScreen> {
  int _revision = 0;
  bool _closing = false;
  bool _failed = false;
  String? _notice;
  late Json _round;

  @override
  void initState() {
    super.initState();
    _round = Map<String, dynamic>.of(widget.round);
  }

  Future<_BoxSummaryLoadResult> _load() async {
    final roundId = idOf(_round);
    try {
      final raw = await widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds/$roundId/summary',
      );
      return (summary: raw, forbidden: false);
    } on ApiException catch (e) {
      if (e.statusCode == 403) {
        return const (summary: null, forbidden: true);
      }
      rethrow;
    }
  }

  Future<void> _refreshRoundToken() async {
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds?page=1&pageSize=20',
      );
      final page = PageData.fromJson(raw);
      final roundId = idOf(_round);
      for (final item in page.items) {
        if (idOf(item) == roundId) {
          _round = Map<String, dynamic>.of(item);
          break;
        }
      }
    } catch (_) {}
  }

  Future<void> _overrideClose() async {
    if (_closing) return;
    final roundId = idOf(_round);
    final status = textOf(_round, 'status', 'OPEN').toUpperCase();
    final decision = await showImpactDiffSheet(
      context,
      title: 'Đóng đợt Box Voting ngoại lệ?',
      summary: 'Chốt sớm đợt đánh giá chéo đang mở để nhóm đủ điều kiện chuyển sang Bàn giao cuối kỳ.',
      beforeLabel: statusText(status),
      afterLabel: 'Đã đóng (Ngoại lệ)',
      consequences: const [
        'Thành viên chưa gửi phiếu sẽ không thể nộp bổ sung sau khi đóng.',
        'Lý do đóng ngoại lệ được lưu bất biến trong nhật ký hệ thống.',
      ],
      confirmLabel: 'Đóng đợt ngoại lệ',
      dangerous: true,
      requireReason: true,
      minReasonLength: 10,
      reasonLabel: 'Lý do đóng ngoại lệ',
      reasonHint: 'Nhập tối thiểu 10 ký tự nêu rõ lý do quá hạn/ngoại lệ',
    );
    if (!mounted || decision == null || !decision.confirmed) return;

    setState(() {
      _closing = true;
      _notice = null;
    });
    try {
      final updated = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds/$roundId/override-close',
        method: 'POST',
        body: {
          'concurrencyToken': textOf(_round, 'concurrencyToken', ''),
          'reason': decision.reason!.trim(),
        },
      );
      if (updated is Json) {
        _round = Map<String, dynamic>.of(updated);
      }
      HapticFeedback.mediumImpact();
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã đóng đợt Box Voting theo diện ngoại lệ.';
          _revision++;
        });
      }
    } on ApiException catch (error) {
      if (error.statusCode == 409 || error.requiresReload) {
        await _refreshRoundToken();
      }
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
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
      if (mounted) setState(() => _closing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(textOf(_round, 'title', 'Tổng hợp Box Voting'))),
    body: RemotePage<_BoxSummaryLoadResult>(
      title: 'Tổng hợp Box Voting',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, result, refresh) {
        if (result.forbidden || result.summary == null) {
          return const [
            EmptyStateCard(
              key: Key('box-summary-forbidden-card'),
              icon: Icons.lock_outline,
              tone: StatusTone.warning,
              title: 'Không có quyền xem tổng hợp Box Voting.',
              subtitle: 'Bảng đối chiếu 2 cột chỉ dành cho Giảng viên hướng dẫn hoặc Cán bộ bộ môn phụ trách đồ án này.',
            ),
          ];
        }

        final summary = result.summary!;
        final status = textOf(summary, 'status', 'CLOSED').toUpperCase();
        if (status == 'EXEMPT') {
          return [
            _ExemptVotingCard(
              title: textOf(_round, 'title', 'Đánh giá chéo Mốc 4'),
              onGoToFinal: widget.onGoToFinal,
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
        final submittedCount =
            (summary['submittedCount'] as num?)?.toInt() ?? 0;
        final activeCount =
            (summary['activeMemberCount'] as num?)?.toInt() ?? 0;
        final pendingNames = summary['pendingVoterNames'] is List
            ? (summary['pendingVoterNames'] as List)
                  .whereType<String>()
                  .toList()
            : const <String>[];
        final canOverrideClose =
            _round['canManage'] == true &&
            (status == 'OPEN' || status == 'EXPIRED');

        return [
          if (_notice != null) ...[
            FeedbackBanner(
              _notice!,
              tone: _failed ? StatusTone.danger : StatusTone.success,
            ),
            const SizedBox(height: 12),
          ],
          PmsV1Section(
            title: 'Đối chiếu Champion Box Voting',
            action: StatusBadge(
              statusText(status),
              tone: StatusBadge.toneForStatus(status),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PmsV1CountProgress(
                  done: submittedCount,
                  total: activeCount,
                  caption: 'thành viên đã gửi phiếu',
                  unavailable: 'Chưa ghi nhận lượt gửi phiếu.',
                ),
                if (pendingNames.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Chưa gửi phiếu: ${pendingNames.join(', ')}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
                if (summary['closedAt'] != null ||
                    _round['closedAt'] != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Đã chốt lúc: ${displayDate(summary['closedAt'] ?? _round['closedAt'])}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
                if (textOf(
                  summary,
                  'overrideCloseReason',
                  textOf(_round, 'overrideCloseReason', ''),
                ).isNotEmpty) ...[
                  const SizedBox(height: 6),
                  AcademicNotice(
                    tone: NoticeTone.waiting,
                    message:
                        'Lý do đóng đợt ngoại lệ: ${textOf(summary, 'overrideCloseReason', textOf(_round, 'overrideCloseReason', ''))}',
                  ),
                ],
                if (canOverrideClose) ...[
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    key: const Key('box-summary-override-close-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.dangerBorder),
                      backgroundColor: AppColors.dangerSoft,
                    ),
                    onPressed: _closing ? null : _overrideClose,
                    icon: const Icon(Icons.gavel_outlined, size: 17),
                    label: const Text('Đóng đợt ngoại lệ'),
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
    final isWaived = member['isWaived'] == true;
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
                if (isWaived)
                  const StatusBadge('Đã rút', tone: StatusTone.neutral),
                if (isChampion)
                  const StatusBadge('🏆 Champion', tone: StatusTone.warning),
                if (flags.isNotEmpty)
                  StatusBadge(
                    'Lệch pha (${flags.length})',
                    tone: StatusTone.danger,
                  ),
              ],
            ),
            if (flags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final flag in flags)
                    StatusBadge(
                      humanizeBoxVotingAnomaly(flag),
                      tone: StatusTone.warning,
                    ),
                ],
              ),
            ],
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
                        'Công việc: ${sys['tasksDone'] ?? 0}/${sys['tasksTotal'] ?? 0}\nBáo cáo tuần: ${sys['weeklyReportsSubmitted'] ?? 0}\nMinh chứng: ${sys['evidenceCount'] ?? 0}\nChuyên cần họp: ${sys['meetingAttendancePercent'] ?? 0}%',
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
                        'TB phân bổ: $avgAllocđ\nPhiếu Champion: $champVotes\nTiến độ / Chất lượng / Phối hợp: ${box['avgScheduleScore'] ?? '—'} · ${box['avgQualityScore'] ?? '—'} · ${box['avgCollabScore'] ?? '—'}',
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
