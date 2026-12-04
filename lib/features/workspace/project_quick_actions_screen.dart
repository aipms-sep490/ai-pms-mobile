import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../core/web_app_config.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/paged_records.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../campus_map/campus_map_screen.dart';
import '../results/student_result_screen.dart';
import 'workspace_models.dart';

/// 1-tap team Working Agreement view and member consent screen.
class WorkingAgreementScreen extends StatefulWidget {
  const WorkingAgreementScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback onChanged;

  @override
  State<WorkingAgreementScreen> createState() => _WorkingAgreementScreenState();
}

class _WorkingAgreementScreenState extends State<WorkingAgreementScreen> {
  int _revision = 0;
  bool _saving = false;
  String? _message;
  bool _failed = false;

  Future<void> _accept(Json agreement) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/working-agreement/acceptances',
        method: 'POST',
        body: {
          'agreementId': idOf(agreement),
          'concurrencyToken': textOf(agreement, 'concurrencyToken', ''),
        },
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Bạn đã xác nhận đồng thuận quy ước làm việc.';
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

  List<Json> _parseSections(Json agreement) {
    final raw = agreement['contentJson'];
    if (raw is! String || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return recordsOf(decoded);
      if (decoded is Json && decoded['sections'] is List) {
        return recordsOf(decoded['sections']);
      }
    } catch (_) {}
    return [
      {'title': 'Nội dung quy ước', 'body': raw},
    ];
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Quy ước làm việc'),
        automaticallyImplyLeading: !_saving,
      ),
      body: RemotePage<Json?>(
        title: 'Quy ước làm việc',
        showHeading: false,
        revision: _revision,
        load: () async {
          final result = await widget.auth.request(
            '/api/v1/projects/${widget.projectId}/working-agreement',
          );
          return result == null ? null : objectOf(result);
        },
        content: (context, agreement, refresh) {
          if (agreement == null) {
            return const [
              EmptyStateCard(
                icon: Icons.handshake_outlined,
                tone: StatusTone.info,
                title: 'Nhóm chưa phát hành quy ước làm việc. Trưởng nhóm có thể tạo trên web.',
              ),
            ];
          }
          final acceptedByMe = agreement['acceptedByMe'] == true;
          final acceptances = agreement['acceptances'] is List
              ? recordsOf(agreement['acceptances'])
              : const <Json>[];
          final memberCount = (agreement['memberCount'] as num?)?.toInt() ?? 0;
          final sections = _parseSections(agreement);
          final status = textOf(agreement, 'status').toUpperCase();
          final actions = agreement['actions'] is List
              ? recordsOf(agreement['actions'])
              : const <Json>[];
          Json? acceptAction;
          for (final action in actions) {
            if (textOf(action, 'code', '').toLowerCase() ==
                'accept_working_agreement') {
              acceptAction = action;
              break;
            }
          }
          final readiness = agreement['readiness'] is Map
              ? objectOf(agreement['readiness'])
              : null;
          final readinessReasons =
              readiness != null && readiness['reasons'] is List
              ? (readiness['reasons'] as List)
                    .map((r) => '$r'.trim())
                    .where((r) => r.isNotEmpty)
                    .toList()
              : const <String>[];
          final canAccept = acceptAction != null
              ? acceptAction['allowed'] == true && !acceptedByMe
              : !acceptedByMe &&
                    (status == 'ACTIVE' || status == 'PUBLISHED') &&
                    agreement['canAccept'] != false &&
                    (widget.auth.user?.isStudent ?? false);

          return [
            if (_message != null) ...[
              FeedbackBanner(_message!, failed: _failed),
              const SizedBox(height: 14),
            ],
            NavyHeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Text(
                          'Phiên bản v${agreement['version'] ?? 1}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.onNavy,
                          ),
                        ),
                        StatusBadge(
                          statusText(status),
                          tone: StatusBadge.toneForStatus(status),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  ProgressBarRow(
                    label:
                        'Đã đồng thuận: ${acceptances.length}/$memberCount thành viên',
                    valueLabel: memberCount > 0
                        ? '${((acceptances.length / memberCount) * 100).round()}%'
                        : '0%',
                    progress: memberCount > 0
                        ? acceptances.length / memberCount
                        : 0.0,
                    darkSurface: true,
                    color: AppColors.teal,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (canAccept) ...[
              FilledButton.icon(
                key: const Key('accept-agreement-button'),
                onPressed: _saving ? null : () => _accept(agreement),
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.onNavy,
                        ),
                      )
                    : const Icon(Icons.verified_outlined),
                label: Text(
                  _saving ? 'Đang xác nhận…' : 'Đồng ý quy ước làm việc',
                ),
              ),
              const SizedBox(height: 18),
            ] else if (acceptedByMe) ...[
              const AttentionBanner(
                title: 'Bạn đã xác nhận đồng thuận',
                message: 'Phiên bản hiện hành đã ghi nhận sự đồng ý của bạn.',
                icon: Icons.check_circle_outline,
              ),
              const SizedBox(height: 18),
            ] else if (readinessReasons.isNotEmpty) ...[
              AttentionBanner(
                title: 'Trạng thái quy ước nhóm',
                message: readinessReasons.map(statusText).join(' · '),
                icon: Icons.info_outline,
              ),
              const SizedBox(height: 18),
            ],
            for (final section in sections)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Surface(
                  child: ContentSection(
                    textOf(section, 'title', 'Điều khoản'),
                    textOf(section, 'body', ''),
                  ),
                ),
              ),
          ];
        },
      ),
    ),
  );
}

/// Private versioned peer evaluation screen enforcing >= 30 chars reason when rating < 50%.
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Đánh giá chéo nhóm')),
    body: PagedRecords(
      auth: widget.auth,
      title: 'Vòng đánh giá chéo',
      showHeading: false,
      revision: _revision,
      path: '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds',
      emptyText: 'Chưa có vòng đánh giá chéo nào trong đồ án này.',
      item: (context, round, refresh) {
        final canSubmit = round['canSubmit'] == true;
        return RecordTile(
          title: textOf(round, 'title'),
          icon: Icons.groups_outlined,
          badge: statusText(round['status']),
          badgeTone: StatusBadge.toneForStatus(round['status'] as String?),
          subtitle:
              'Mở: ${displayDate(round['opensAt'])}\nĐóng: ${displayDate(round['closesAt'])}${canSubmit ? '\nCó thể chấm điểm' : ''}',
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => _PeerRoundFormScreen(
                  auth: widget.auth,
                  projectId: widget.projectId,
                  round: round,
                  onChanged: widget.onChanged,
                ),
              ),
            );
            if (mounted) setState(() => _revision++);
          },
        );
      },
    ),
  );
}

class _PeerRoundFormScreen extends StatefulWidget {
  const _PeerRoundFormScreen({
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
  State<_PeerRoundFormScreen> createState() => _PeerRoundFormScreenState();
}

class _PeerRoundFormScreenState extends State<_PeerRoundFormScreen> {
  final _ratings = <int, int>{};
  final _comments = <int, TextEditingController>{};
  String? _concurrencyToken;
  String _submissionStatus = 'DRAFT';
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;
  bool _dirty = false;
  String? _error;
  String? _notice;

  int get _roundId => idOf(widget.round);
  bool get _readOnly =>
      widget.round['canSubmit'] != true ||
      _submissionStatus == 'SUBMITTED' ||
      _loadFailed ||
      _roster.isEmpty;

  /// BE forbids self-evaluation (`SELF_EVALUATION_FORBIDDEN`): exclude current actor.
  List<Json> get _roster {
    final all = widget.round['roster'] is List
        ? recordsOf(widget.round['roster'])
        : const <Json>[];
    final selfId = widget.auth.user?.id;
    if (selfId == null || selfId <= 0) return all;
    return all.where((m) => idOf(m, 'userId') != selfId).toList();
  }

  static int _normalizePeerRating(Object? raw) {
    if (raw is num) {
      final value = raw.round();
      if (value >= 1 && value <= 5) return value;
      // Gracefully map any legacy 0..100 values onto the canonical BE 1..5 scale.
      if (value > 5) return (value / 20).round().clamp(1, 5);
    }
    return 4;
  }

  static String _ratingLabel(int rating) => switch (rating) {
    1 => '1/5 · Rất thấp',
    2 => '2/5 · Chưa đạt',
    3 => '3/5 · Đạt yêu cầu',
    4 => '4/5 · Tốt',
    5 => '5/5 · Xuất sắc',
    _ => '$rating/5',
  };

  @override
  void initState() {
    super.initState();
    for (final member in _roster) {
      final uid = idOf(member, 'userId');
      _ratings[uid] = 4;
      _comments[uid] = TextEditingController();
    }
    _loadMine();
  }

  @override
  void dispose() {
    for (final ctrl in _comments.values) {
      ctrl.dispose();
    }
    super.dispose();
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
        _submissionStatus = textOf(data, 'status', 'DRAFT');
        _concurrencyToken = submission?['concurrencyToken'] as String?;
        if (submission != null && submission['items'] is List) {
          for (final row in recordsOf(submission['items'])) {
            final uid = idOf(row, 'targetUserId');
            _ratings[uid] = _normalizePeerRating(row['rating']);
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

  String? _validateLowRatings() {
    for (final member in _roster) {
      final uid = idOf(member, 'userId');
      final score = _ratings[uid] ?? 4;
      final note = _comments[uid]?.text.trim() ?? '';
      if (score <= 2 && note.length < 30) {
        return 'Đánh giá mức $score/5 (≤ 2/5) cho ${textOf(member, 'fullName')} cần giải trình khách quan tối thiểu 30 ký tự (hiện có ${note.length}/30).';
      }
    }
    return null;
  }

  Future<void> _save({required bool submit}) async {
    if (_saving || _readOnly) return;
    final validation = _validateLowRatings();
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    var draftSaved = false;
    try {
      final saved = objectOf(
        await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/peer-evaluations/rounds/$_roundId/mine',
          method: 'PUT',
          body: {
            'concurrencyToken': _concurrencyToken,
            'items': [
              for (final member in _roster)
                {
                  'targetUserId': idOf(member, 'userId'),
                  'rating': (_ratings[idOf(member, 'userId')] ?? 4).clamp(1, 5),
                  'comment':
                      (_comments[idOf(member, 'userId')]?.text.trim().isEmpty ??
                          true)
                      ? null
                      : _comments[idOf(member, 'userId')]!.text.trim(),
                },
            ],
          },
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
        _submissionStatus = textOf(submitted, 'status', 'SUBMITTED');
      }
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _dirty = false;
          _notice = submit
              ? 'Đã nộp đánh giá chéo thành công.'
              : 'Đã lưu bản nháp đánh giá chéo.';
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
          _error = draftSaved
              ? 'Bản nháp đã lưu nhưng chưa nộp được: ${errorText(error)}'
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
        content: const Text('Điểm đánh giá và nhận xét chưa lưu sẽ bị bỏ.'),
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

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving && !_dirty,
    onPopInvokedWithResult: (didPop, _) => _confirmDiscard(didPop),
    child: Scaffold(
      appBar: AppBar(
        title: Text(textOf(widget.round, 'title')),
        automaticallyImplyLeading: !_saving,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                    children: [
                      const AttentionBanner(
                        title: 'Quy tắc đánh giá chéo (Thang 1 – 5 sao)',
                        message: 'Đánh giá đồng đội từ 1 đến 5 sao (không tự chấm bản thân). Nếu chấm từ 2/5 trở xuống, bắt buộc nhập giải trình khách quan tối thiểu 30 ký tự.',
                        icon: Icons.rule_outlined,
                      ),
                      const SizedBox(height: 14),
                      if (_error != null) ...[
                        Notice(
                          _error!,
                          retry: _loadFailed && !_loading ? _loadMine : null,
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (_notice != null) ...[
                        FeedbackBanner(_notice!),
                        const SizedBox(height: 14),
                      ],
                      if (_loadFailed)
                        const EmptyStateCard(
                          icon: Icons.cloud_off_outlined,
                          tone: StatusTone.warning,
                          title: 'Chưa tải được bản đánh giá hiện tại từ máy chủ. Hãy bấm Thử lại để tránh ghi đè dữ liệu cũ.',
                        )
                      else if (_roster.isEmpty)
                        const EmptyStateCard(
                          icon: Icons.groups_outlined,
                          title: 'Chưa có thành viên nào cần đánh giá trong vòng này.',
                        )
                      else
                        for (final member in _roster) ...[
                          Builder(
                            builder: (context) {
                              final uid = idOf(member, 'userId');
                              final fullName = textOf(member, 'fullName');
                              final score = (_ratings[uid] ?? 4).clamp(1, 5);
                              final lowScore = score <= 2;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Surface(
                                  accentColor: lowScore
                                      ? AppColors.danger
                                      : AppColors.teal,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: double.infinity,
                                        child: Wrap(
                                          alignment: WrapAlignment.spaceBetween,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: [
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                InitialsAvatar(
                                                  name: fullName,
                                                  size: 36,
                                                ),
                                                const SizedBox(width: 10),
                                                Flexible(
                                                  child: Text(
                                                    fullName,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .titleMedium,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            StatusBadge(
                                              _ratingLabel(score),
                                              tone: lowScore
                                                  ? StatusTone.danger
                                                  : StatusTone.success,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          for (var star = 1; star <= 5; star++)
                                            ChoiceChip(
                                              key: Key(
                                                'peer-rating-$uid-$star',
                                              ),
                                              label: Text('$star ★'),
                                              selected: score == star,
                                              onSelected: _readOnly || _saving
                                                  ? null
                                                  : (_) => setState(() {
                                                      _ratings[uid] = star;
                                                      _dirty = true;
                                                    }),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      TextField(
                                        controller: _comments[uid],
                                        enabled: !_readOnly && !_saving,
                                        minLines: 2,
                                        maxLines: 4,
                                        maxLength: 2000,
                                        onChanged: (_) {
                                          if (!_dirty) {
                                            setState(() => _dirty = true);
                                          }
                                        },
                                        decoration: InputDecoration(
                                          labelText: lowScore
                                              ? 'Giải trình bắt buộc (≥ 30 ký tự)'
                                              : 'Nhận xét (không bắt buộc)',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                    ],
                  ),
                ),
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
                      onPressed: _saving ? null : () => _save(submit: false),
                      child: const Text('Lưu nháp'),
                    );
                    final submitBtn = FilledButton(
                      key: const Key('peer-eval-submit-btn'),
                      onPressed: _saving ? null : () => _save(submit: true),
                      child: Text(_saving ? 'Đang gửi…' : 'Nộp đánh giá'),
                    );
                    if (compact) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          saveDraftBtn,
                          const SizedBox(height: 8),
                          submitBtn,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: saveDraftBtn),
                        const SizedBox(width: 12),
                        Expanded(child: submitBtn),
                      ],
                    );
                  },
                ),
              ),
            ),
    ),
  );
}

/// Project Action Items list with valid V4 source selection and terminal-state protection.
class ActionItemsScreen extends StatefulWidget {
  const ActionItemsScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.onChanged,
    this.meetingId,
    this.progressReportId,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback onChanged;
  final int? meetingId;
  final int? progressReportId;

  @override
  State<ActionItemsScreen> createState() => _ActionItemsScreenState();
}

class _ActionItemsScreenState extends State<ActionItemsScreen>
    with SyncBusMixin<ActionItemsScreen> {
  int _revision = 0;
  bool _saving = false;
  bool _openingCreate = false;

  @override
  Set<SyncTopic> get syncTopics => const {
    SyncTopic.tasks,
    SyncTopic.meetings,
    SyncTopic.reports,
    SyncTopic.project,
  };

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted && !_saving) setState(() => _revision++);
  }

  /// Exact BE transition matrix from `UpdateProjectActionItemStatusCommandHandler`.
  static List<String> _allowedNextStatuses(String raw) =>
      switch (raw.toUpperCase()) {
        'TODO' || 'OPEN' => const ['IN_PROGRESS', 'BLOCKED', 'CANCELLED'],
        'IN_PROGRESS' => const ['DONE', 'BLOCKED', 'TODO', 'CANCELLED'],
        'BLOCKED' => const ['IN_PROGRESS', 'TODO', 'CANCELLED'],
        'DONE' => const ['IN_PROGRESS'],
        'CANCELLED' => const ['TODO'],
        _ => const ['IN_PROGRESS', 'BLOCKED', 'CANCELLED'],
      };

  static String _transitionSubtitle(String from, String to) {
    if (from == 'DONE' && to == 'IN_PROGRESS') {
      return 'Mở lại việc đã hoàn thành (Trưởng nhóm / GVHD / Bộ môn)';
    }
    if (from == 'CANCELLED' && to == 'TODO') {
      return 'Khôi phục việc đã hủy (Trưởng nhóm / GVHD / Bộ môn)';
    }
    return switch (to) {
      'IN_PROGRESS' => 'Chuyển sang đang thực hiện',
      'DONE' => 'Xác nhận đã hoàn thành',
      'BLOCKED' => 'Đánh dấu đang gặp vướng mắc',
      'TODO' => 'Đưa về danh sách cần thực hiện',
      'CANCELLED' => 'Hủy mục hành động này',
      _ => statusText(to),
    };
  }

  Future<void> _changeStatus(Json item) async {
    if (_saving) return;
    final current = textOf(item, 'status', 'TODO').toUpperCase();
    final options = _allowedNextStatuses(current);
    final nextStatus = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Cập nhật trạng thái',
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                textOf(item, 'title'),
                style: Theme.of(sheet).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              for (final target in options)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    target == 'DONE'
                        ? Icons.check_circle_outline
                        : target == 'CANCELLED'
                        ? Icons.cancel_outlined
                        : target == 'BLOCKED'
                        ? Icons.block_outlined
                        : target == 'IN_PROGRESS'
                        ? Icons.play_circle_outline
                        : Icons.radio_button_unchecked,
                    color: statusTonePalette(StatusBadge.toneForStatus(target))
                        .$1,
                  ),
                  title: Text(statusText(target)),
                  subtitle: Text(_transitionSubtitle(current, target)),
                  onTap: () => Navigator.pop(sheet, target),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || nextStatus == null) return;

    if (nextStatus == 'DONE' || nextStatus == 'CANCELLED') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(
            nextStatus == 'DONE'
                ? 'Đánh dấu hoàn thành?'
                : 'Hủy mục hành động?',
          ),
          content: Text(
            nextStatus == 'DONE'
                ? 'Mục hành động sẽ chuyển sang Đã hoàn thành. Chỉ Trưởng nhóm hoặc GVHD mới có thể mở lại.'
                : 'Mục hành động sẽ chuyển sang Đã hủy. Chỉ Trưởng nhóm hoặc GVHD mới có thể khôi phục.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(nextStatus == 'DONE' ? 'Hoàn thành' : 'Xác nhận hủy'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }

    setState(() => _saving = true);
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/action-items/${idOf(item)}/status',
        method: 'POST',
        body: {
          'status': nextStatus,
          'concurrencyToken': item['concurrencyToken'],
        },
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.meetings,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) setState(() => _revision++);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
        if (error is ApiException && error.requiresReload) {
          setState(() => _revision++);
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _create() async {
    if (_saving || _openingCreate) return;
    _openingCreate = true;
    List<Json> meetings = const [];
    List<Json> reports = const [];
    try {
      if (widget.meetingId == null && widget.progressReportId == null) {
        final sources = await Future.wait<Object?>([
          widget.auth
              .request(
                '/api/v1/projects/${widget.projectId}/meetings?page=1&pageSize=20',
              )
              .catchError((_) => null),
          widget.auth
              .request(
                '/api/v1/projects/${widget.projectId}/progress-reports?page=1&pageSize=20',
              )
              .catchError((_) => null),
        ]);
        if (!mounted) return;
        if (sources[0] is Json && (sources[0] as Json)['items'] is List) {
          meetings = recordsOf((sources[0] as Json)['items'])
              .where((m) => m['status'] != 'CANCELLED')
              .toList();
        }
        if (sources[1] is Json && (sources[1] as Json)['items'] is List) {
          reports = recordsOf((sources[1] as Json)['items']);
        }
        if (meetings.isEmpty && reports.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Cần có ít nhất một cuộc họp hoặc báo cáo tiến độ để gắn mục hành động.',
              ),
            ),
          );
          return;
        }
      }

      final payload = await showDialog<Json>(
        context: context,
        builder: (_) => _CreateActionItemDialog(
          fixedMeetingId: widget.meetingId,
          fixedReportId: widget.progressReportId,
          meetings: meetings,
          reports: reports,
        ),
      );
      if (!mounted || payload == null) return;
      setState(() => _saving = true);
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/action-items',
        method: 'POST',
        body: payload,
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.meetings,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) setState(() => _revision++);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
      }
    } finally {
      _openingCreate = false;
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final queryMap = <String, String>{
      if (widget.meetingId != null) 'meetingId': '${widget.meetingId}',
      if (widget.progressReportId != null)
        'progressReportId': '${widget.progressReportId}',
    };
    final query = queryMap.isEmpty
        ? ''
        : '?${Uri(queryParameters: queryMap).query}';
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Việc cần làm (Action Items)'),
          automaticallyImplyLeading: !_saving,
          actions: [
            IconButton(
              tooltip: 'Thêm việc cần làm',
              onPressed: _saving ? null : _create,
              icon: const Icon(Icons.add_task_outlined),
            ),
          ],
        ),
        body: PagedRecords(
          auth: widget.auth,
          title: 'Action Items',
          showHeading: false,
          revision: _revision,
          path: '/api/v1/projects/${widget.projectId}/action-items$query',
          emptyText: 'Chưa có action item nào.',
          item: (context, item, refresh) {
            final status = textOf(item, 'status', 'TODO').toUpperCase();
            final terminal = status == 'DONE' || status == 'CANCELLED';
            return RecordTile(
              title: textOf(item, 'title'),
              icon: status == 'DONE'
                  ? Icons.check_circle_outline
                  : status == 'CANCELLED'
                  ? Icons.cancel_outlined
                  : status == 'BLOCKED'
                  ? Icons.block_outlined
                  : status == 'IN_PROGRESS'
                  ? Icons.play_circle_outline
                  : Icons.radio_button_unchecked,
              badge: statusText(status),
              badgeTone: StatusBadge.toneForStatus(status),
              subtitle:
                  '${textOf(item, 'ownerName', 'Chưa phân công')}${item['dueAt'] != null ? ' · Hạn ${displayDate(item['dueAt'])}' : ''}${terminal ? ' · Chạm để mở lại nếu có quyền' : ' · Chạm để đổi trạng thái'}',
              onTap: _saving ? null : () => _changeStatus(item),
            );
          },
        ),
      ),
    );
  }
}

class _CreateActionItemDialog extends StatefulWidget {
  const _CreateActionItemDialog({
    this.fixedMeetingId,
    this.fixedReportId,
    required this.meetings,
    required this.reports,
  });

  final int? fixedMeetingId;
  final int? fixedReportId;
  final List<Json> meetings;
  final List<Json> reports;

  @override
  State<_CreateActionItemDialog> createState() =>
      _CreateActionItemDialogState();
}

class _CreateActionItemDialogState extends State<_CreateActionItemDialog> {
  final _titleCtrl = TextEditingController();
  late String _sourceType;
  int? _meetingId;
  int? _reportId;
  String? _error;

  bool get _hasFixedSource =>
      widget.fixedMeetingId != null || widget.fixedReportId != null;

  @override
  void initState() {
    super.initState();
    if (widget.fixedMeetingId != null) {
      _sourceType = 'MEETING';
      _meetingId = widget.fixedMeetingId;
    } else if (widget.fixedReportId != null) {
      _sourceType = 'PROGRESS_REPORT';
      _reportId = widget.fixedReportId;
    } else if (widget.meetings.isNotEmpty) {
      _sourceType = 'MEETING';
      _meetingId = idOf(widget.meetings.first);
    } else {
      _sourceType = 'PROGRESS_REPORT';
      _reportId = widget.reports.isNotEmpty ? idOf(widget.reports.first) : null;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Nhập nội dung việc cần làm.');
      return;
    }
    if (_sourceType == 'MEETING' && _meetingId == null) {
      setState(() => _error = 'Chọn cuộc họp liên quan.');
      return;
    }
    if (_sourceType == 'PROGRESS_REPORT' && _reportId == null) {
      setState(() => _error = 'Chọn báo cáo tiến độ liên quan.');
      return;
    }
    Navigator.pop<Json>(context, {
      'sourceType': _sourceType,
      if (_sourceType == 'MEETING') 'meetingId': _meetingId,
      if (_sourceType == 'PROGRESS_REPORT') 'progressReportId': _reportId,
      'title': title,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Thêm việc cần làm'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_hasFixedSource) ...[
          if (widget.meetings.isNotEmpty && widget.reports.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Từ cuộc họp'),
                  selected: _sourceType == 'MEETING',
                  onSelected: (_) => setState(() {
                    _sourceType = 'MEETING';
                    _meetingId ??= idOf(widget.meetings.first);
                    _error = null;
                  }),
                ),
                ChoiceChip(
                  label: const Text('Từ báo cáo'),
                  selected: _sourceType == 'PROGRESS_REPORT',
                  onSelected: (_) => setState(() {
                    _sourceType = 'PROGRESS_REPORT';
                    _reportId ??= idOf(widget.reports.first);
                    _error = null;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (_sourceType == 'MEETING' && widget.meetings.isNotEmpty)
            DropdownButtonFormField<int>(
              initialValue: _meetingId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Cuộc họp nguồn'),
              items: [
                for (final m in widget.meetings)
                  DropdownMenuItem(
                    value: idOf(m),
                    child: Text(
                      textOf(m, 'title', 'Cuộc họp #${idOf(m)}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _meetingId = v),
            ),
          if (_sourceType == 'PROGRESS_REPORT' && widget.reports.isNotEmpty)
            DropdownButtonFormField<int>(
              initialValue: _reportId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Báo cáo nguồn'),
              items: [
                for (final r in widget.reports)
                  DropdownMenuItem(
                    value: idOf(r),
                    child: Text(
                      '${statusText(r['reportType'])} · ${displayDate(r['periodStart'])}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _reportId = v),
            ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _titleCtrl,
          maxLength: 200,
          decoration: InputDecoration(
            labelText: 'Nội dung việc cần làm',
            errorText: _error,
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Tạo')),
    ],
  );
}

/// Read-only hub tracking: Health Pulse (lecturer), Pinned Resources, Deliverables/COLD, Result History.
class ProjectTrackingScreen extends StatefulWidget {
  const ProjectTrackingScreen({
    super.key,
    required this.auth,
    required this.projectId,
  });

  final AuthController auth;
  final int projectId;

  @override
  State<ProjectTrackingScreen> createState() => _ProjectTrackingScreenState();
}

class _ProjectTrackingScreenState extends State<ProjectTrackingScreen>
    with SyncBusMixin<ProjectTrackingScreen> {
  String _tab = 'hub';
  int _revision = 0;

  @override
  Set<SyncTopic> get syncTopics => const {
    SyncTopic.project,
    SyncTopic.gates,
    SyncTopic.results,
  };

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted) setState(() => _revision++);
  }

  bool get _canViewHealthPulse => widget.auth.user?.isLecturer ?? false;

  Future<Json> _load() async {
    final errors = <String, String>{};
    Future<Object?> safeGet(
      String key,
      String path, {
      bool silent = false,
    }) async {
      try {
        return await widget.auth.request(path);
      } catch (error) {
        if (silent ||
            (error is ApiException &&
                (error.statusCode == 404 || error.statusCode == 403))) {
          return null;
        }
        errors[key] = errorText(error);
        return null;
      }
    }

    final results = await Future.wait<Object?>([
      _canViewHealthPulse
          ? safeGet(
              'pulse',
              '/api/v1/projects/${widget.projectId}/hub/health-pulse',
            )
          : Future<Object?>.value(null),
      safeGet(
        'pins',
        '/api/v1/projects/${widget.projectId}/hub/pinned-resources',
      ),
      safeGet(
        'deliverables',
        '/api/v1/projects/${widget.projectId}/deliverables',
      ),
      safeGet('cold', '/api/v1/projects/${widget.projectId}/cold/progress'),
      safeGet(
        'resultHistory',
        '/api/v1/projects/${widget.projectId}/result/history',
      ),
      safeGet(
        'projectFiles',
        '/api/v1/projects/${widget.projectId}/files?page=1&pageSize=20',
        silent: true,
      ),
      safeGet(
        'defenseSessions',
        '/api/v1/projects/${widget.projectId}/defense-sessions',
        silent: true,
      ),
      safeGet(
        'projectDetail',
        '/api/v1/projects/${widget.projectId}',
        silent: true,
      ),
    ]);

    List<Json> deptDocs = const <Json>[];
    final projectDetail = results[7] is Json ? results[7] as Json : null;
    int? majorId;
    if (projectDetail != null) {
      if (projectDetail['majors'] is List) {
        final majors = recordsOf(projectDetail['majors']);
        if (majors.isNotEmpty) {
          final firstId = majors.first['majorId'] ?? majors.first['id'];
          if (firstId is int && firstId > 0) majorId = firstId;
        }
      }
      if (majorId == null && projectDetail['majorId'] is int) {
        final id = projectDetail['majorId'] as int;
        if (id > 0) majorId = id;
      }
    }
    if (majorId != null) {
      final rawDocs = await safeGet(
        'departmentDocuments',
        '/api/v1/academic/department-documents?majorId=$majorId',
        silent: true,
      );
      if (rawDocs is List) {
        deptDocs = recordsOf(rawDocs)
            .where(
              (d) =>
                  textOf(d, 'status', 'PUBLISHED').toUpperCase() == 'PUBLISHED',
            )
            .toList();
      }
    }

    return {
      'pulse': results[0],
      'pins': results[1],
      'deliverables': results[2],
      'cold': results[3],
      'resultHistory': results[4],
      'projectFiles': results[5],
      'defenseSessions': results[6],
      'departmentDocuments': deptDocs,
      'errors': errors,
    };
  }

  Future<void> _openUrl(String raw) async {
    final uri = externalUri(raw);
    if (uri == null) return;
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không thể mở liên kết này trên thiết bị.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không thể mở liên kết này trên thiết bị.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        _canViewHealthPulse
            ? 'Theo dõi hồ sơ & sức khỏe'
            : 'Theo dõi hồ sơ & tài nguyên',
      ),
    ),
    body: RemotePage<Json>(
      title: 'Theo dõi đồ án',
      showHeading: false,
      revision: _revision,
      load: _load,
      leading: [
        HorizontalChoices(
          children: [
            for (final entry in {
              'hub': _canViewHealthPulse
                  ? 'Sức khỏe & ghim'
                  : 'Tài nguyên ghim',
              'deliverables': 'Sản phẩm & hồ sơ',
              'results': 'Lịch sử kết quả',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _tab == entry.key,
                onSelected: (_) => setState(() => _tab = entry.key),
              ),
          ],
        ),
        const SizedBox(height: 16),
      ],
      content: (context, data, refresh) {
        final errors = data['errors'] is Map<String, String>
            ? data['errors'] as Map<String, String>
            : const <String, String>{};
        if (_tab == 'hub') {
          final pulse = data['pulse'] is Json ? data['pulse'] as Json : null;
          final pins = data['pins'] is List
              ? recordsOf(data['pins'])
              : const <Json>[];
          final tabError = errors['pulse'] ?? errors['pins'];
          return [
            if (tabError != null) ...[
              Notice(tabError, retry: refresh),
              const SizedBox(height: 14),
            ],
            if (pulse != null) ...[
              NavyHeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          const Text(
                            'Sức khỏe đồ án',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: AppColors.onNavy,
                            ),
                          ),
                          StatusBadge(
                            statusText(pulse['status']),
                            tone: StatusBadge.toneForStatus(
                              pulse['status'] as String?,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      textOf(pulse, 'summary', 'Chưa có tóm tắt sức khỏe.'),
                      style: const TextStyle(
                        color: AppColors.onNavyMuted,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
            const SectionHeader(
              'Tài nguyên đã ghim',
              icon: Icons.push_pin_outlined,
            ),
            const SizedBox(height: 10),
            if (pins.isEmpty)
              const EmptyStateCard(
                icon: Icons.push_pin_outlined,
                title: 'Nhóm chưa ghim tài nguyên nào.',
              )
            else
              for (final pin in pins)
                Builder(
                  builder: (context) {
                    final rawUrl = textOf(pin, 'url', '');
                    final validUrl = externalUri(rawUrl) != null;
                    return RecordTile(
                      title: textOf(pin, 'title'),
                      icon: Icons.push_pin_outlined,
                      badge: textOf(pin, 'resourceType', 'LINK'),
                      subtitle: rawUrl.isEmpty ? 'Chưa có liên kết' : rawUrl,
                      onTap: validUrl ? () => _openUrl(rawUrl) : null,
                    );
                  },
                ),
          ];
        }
        if (_tab == 'deliverables') {
          final rawDeliverables = data['deliverables'];
          final deliverables = rawDeliverables is List
              ? recordsOf(rawDeliverables)
              : rawDeliverables is Json && rawDeliverables['items'] is List
              ? recordsOf(rawDeliverables['items'])
              : const <Json>[];
          final cold = data['cold'] is Json ? data['cold'] as Json : null;
          final tabError = errors['deliverables'] ?? errors['cold'];
          final submittedReports =
              (cold?['submittedReports'] as num?)?.toInt() ??
              (cold?['submittedRequiredCount'] as num?)?.toInt() ??
              (cold?['completedCount'] as num?)?.toInt() ??
              0;
          final visibleReports =
              (cold?['visibleReports'] as num?)?.toInt() ??
              (cold?['totalRequiredCount'] as num?)?.toInt() ??
              (cold?['totalCount'] as num?)?.toInt() ??
              0;
          final lockedReports = (cold?['lockedReports'] as num?)?.toInt() ?? 0;
          final packageStatus = cold == null
              ? null
              : textOf(cold, 'packageStatus', '');
          final blockers = cold != null && cold['blockers'] is List
              ? (cold['blockers'] as List)
                    .map((e) => '$e'.trim())
                    .where((e) => e.isNotEmpty)
                    .toList()
              : const <String>[];
          return [
            if (tabError != null) ...[
              Notice(tabError, retry: refresh),
              const SizedBox(height: 14),
            ],
            if (cold != null) ...[
              Surface(
                accentColor: cold['ready'] == true
                    ? AppColors.success
                    : AppColors.info,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          const Text(
                            'Tiến độ hồ sơ chấm độc lập',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (packageStatus != null && packageStatus.isNotEmpty)
                            StatusBadge(
                              statusText(packageStatus),
                              tone: StatusBadge.toneForStatus(packageStatus),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    ProgressBarRow(
                      label:
                          'Đã nộp: $submittedReports/$visibleReports báo cáo · Đã khóa: $lockedReports',
                      valueLabel: visibleReports > 0
                          ? '${((submittedReports / visibleReports) * 100).round()}%'
                          : '0%',
                      progress: visibleReports > 0
                          ? submittedReports / visibleReports
                          : 0.0,
                      color: cold['ready'] == true
                          ? AppColors.success
                          : AppColors.info,
                    ),
                    if (blockers.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final b in blockers)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '• ${humanizeBlockerCode(b)}',
                            style: const TextStyle(
                              color: AppColors.danger,
                              fontSize: 13,
                              height: 1.4,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            const SectionHeader(
              'Danh mục sản phẩm (chế độ đọc)',
              icon: Icons.inventory_2_outlined,
            ),
            const SizedBox(height: 10),
            if (deliverables.isEmpty)
              const EmptyStateCard(
                icon: Icons.inventory_2_outlined,
                title: 'Chưa có sản phẩm nào. Tải lên gói hồ sơ dung lượng lớn được thực hiện trên web.',
              )
            else
              for (final item in deliverables)
                RecordTile(
                  title: textOf(item, 'title', textOf(item, 'name')),
                  icon: Icons.inventory_2_outlined,
                  badge: statusText(item['status']),
                  badgeTone: StatusBadge.toneForStatus(
                    item['status'] as String?,
                  ),
                  subtitle:
                      'Hạn: ${displayDate(item['dueAt'] ?? item['dueDate'])}',
                ),
            ...() {
              final rawFiles = data['projectFiles'];
              final files = rawFiles is Json && rawFiles['items'] is List
                  ? recordsOf(rawFiles['items'])
                  : rawFiles is List
                  ? recordsOf(rawFiles)
                  : const <Json>[];
              final deptDocs = data['departmentDocuments'] is List
                  ? recordsOf(data['departmentDocuments'])
                  : const <Json>[];
              return <Widget>[
                if (files.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  SectionHeader(
                    'Tệp hồ sơ & minh chứng (Xem trước an toàn)',
                    icon: Icons.description_outlined,
                    trailing: StatusBadge('${files.length} tệp'),
                  ),
                  const SizedBox(height: 10),
                  for (final file in files)
                    Builder(
                      builder: (context) {
                        final fId = idOf(file);
                        final fName = textOf(
                          file,
                          'fileName',
                          textOf(file, 'name', 'Tệp #$fId'),
                        );
                        final scanStatus = file['scanStatus'] as String?;
                        return RecordTile(
                          title: fName,
                          icon: Icons.visibility_outlined,
                          subtitle: [
                            if (textOf(file, 'contentType', '').isNotEmpty)
                              textOf(file, 'contentType'),
                            if (file['uploadedAt'] != null ||
                                file['createdAt'] != null)
                              'Tải lên: ${displayDate(file['uploadedAt'] ?? file['createdAt'])}',
                          ].join(' · '),
                          footer: scanStatus != null && scanStatus.isNotEmpty
                              ? ScanStatusBadge(scanStatus)
                              : null,
                          onTap: () => showSafeDocumentPreviewSheet(
                            context,
                            auth: widget.auth,
                            fileName: fName,
                            contentType: file['contentType'] as String?,
                            scanStatus: scanStatus,
                            safePreviewPath: '/api/v1/files/$fId/safe-preview',
                            binaryDownloadPath: '/api/v1/files/$fId/download',
                          ),
                        );
                      },
                    ),
                ],
                if (deptDocs.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  SectionHeader(
                    'Tài liệu mẫu & biểu mẫu Bộ môn',
                    icon: Icons.menu_book_outlined,
                    trailing: StatusBadge('${deptDocs.length}'),
                  ),
                  const SizedBox(height: 10),
                  for (final doc in deptDocs)
                    Builder(
                      builder: (context) {
                        final docId = idOf(doc);
                        final docTitle = textOf(
                          doc,
                          'title',
                          textOf(doc, 'fileName', 'Tài liệu #$docId'),
                        );
                        final fName = textOf(doc, 'fileName', docTitle);
                        return RecordTile(
                          title: docTitle,
                          icon: Icons.article_outlined,
                          badge: 'v${doc['version'] ?? 1}',
                          badgeTone: StatusTone.primary,
                          subtitle: [
                            if (textOf(doc, 'code', '').isNotEmpty)
                              textOf(doc, 'code'),
                            fName,
                          ].join(' · '),
                          onTap: () => showSafeDocumentPreviewSheet(
                            context,
                            auth: widget.auth,
                            fileName: fName,
                            contentType: doc['contentType'] as String?,
                            scanStatus: 'READY',
                            safePreviewPath:
                                '/api/v1/academic/department-documents/$docId/safe-preview',
                            binaryDownloadPath:
                                '/api/v1/academic/department-documents/$docId/download',
                          ),
                        );
                      },
                    ),
                ],
              ];
            }(),
          ];
        }
        final rawHistory = data['resultHistory'];
        final versions = rawHistory is List
            ? recordsOf(rawHistory)
            : rawHistory is Json && rawHistory['items'] is List
            ? recordsOf(rawHistory['items'])
            : const <Json>[];
        final rawDefense = data['defenseSessions'];
        final defenseSessions = rawDefense is List
            ? recordsOf(rawDefense)
            : rawDefense is Json && rawDefense['items'] is List
            ? recordsOf(rawDefense['items'])
            : const <Json>[];
        final tabError = errors['resultHistory'];
        return [
          if (tabError != null) ...[
            Notice(tabError, retry: refresh),
            const SizedBox(height: 14),
          ],
          if (defenseSessions.isNotEmpty) ...[
            const SectionHeader(
              'Lịch hội đồng bảo vệ (POL-06)',
              icon: Icons.meeting_room_outlined,
            ),
            const SizedBox(height: 10),
            for (final session in defenseSessions)
              Builder(
                builder: (context) {
                  final room = textOf(session, 'room', '');
                  return RecordTile(
                    title: textOf(
                      session,
                      'committeeName',
                      'Phòng ${room.isNotEmpty ? room : 'Chưa xếp phòng'}',
                    ),
                    icon: Icons.event_seat_outlined,
                    badge: statusText(session['status']),
                    badgeTone: StatusBadge.toneForStatus(
                      session['status'] as String?,
                    ),
                    subtitle: [
                      if (room.isNotEmpty)
                        enableCampusMap
                            ? 'Phòng: $room · Chạm để xem chỉ đường FPT'
                            : 'Phòng: $room',
                      'Thời gian: ${displayDate(session['startAt'])}',
                    ].join('\n'),
                    onTap: !enableCampusMap || room.isEmpty
                        ? null
                        : () => Navigator.push<void>(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => CampusMapScreen(
                                auth: widget.auth,
                                initialRoomCode: room,
                                autoNavigate: true,
                              ),
                            ),
                          ),
                  );
                },
              ),
            const SizedBox(height: 16),
          ],
          const SectionHeader(
            'Lịch sử phiên bản kết quả',
            icon: Icons.history_edu_outlined,
          ),
          const SizedBox(height: 10),
          if (versions.isEmpty)
            const EmptyStateCard(
              icon: Icons.history_edu_outlined,
              title: 'Chưa có lịch sử phiên bản kết quả công bố.',
            )
          else
            for (final v in versions)
              Builder(
                builder: (context) {
                  final rawOutcome =
                      v['outcome'] as String? ?? v['status'] as String?;
                  final score = v['totalScore'] is num
                      ? (v['totalScore'] as num).toStringAsFixed(2)
                      : null;
                  final publisher = textOf(v, 'publishedByName', '');
                  final parts = <String>[
                    if (score != null) 'Tổng điểm: $score',
                    'Cập nhật: ${displayDate(v['publishedAt'] ?? v['createdAt'])}',
                    if (publisher.isNotEmpty) 'Công bố bởi: $publisher',
                  ];
                  return RecordTile(
                    title:
                        'Phiên bản v${v['version'] ?? v['versionNumber'] ?? 1}',
                    icon: Icons.history_edu_outlined,
                    badge: rawOutcome == null ? null : statusText(rawOutcome),
                    badgeTone: StatusBadge.toneForStatus(rawOutcome),
                    subtitle: parts.join('\n'),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => StudentResultScreen(
                          auth: widget.auth,
                          projectId: widget.projectId,
                        ),
                      ),
                    ),
                  );
                },
              ),
        ];
      },
    ),
  );
}
