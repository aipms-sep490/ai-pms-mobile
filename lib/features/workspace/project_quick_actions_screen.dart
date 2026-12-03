import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/paged_records.dart';
import '../../ui/remote_page.dart';
import '../ai/ai_screen.dart';
import '../auth/auth_controller.dart';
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
          final status = textOf(agreement, 'status');
          final canAccept =
              !acceptedByMe &&
              status == 'PUBLISHED' &&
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

  List<Json> get _roster => widget.round['roster'] is List
      ? recordsOf(widget.round['roster'])
      : const [];

  @override
  void initState() {
    super.initState();
    for (final member in _roster) {
      final uid = idOf(member, 'userId');
      _ratings[uid] = 80;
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
            _ratings[uid] = (row['rating'] as num?)?.round() ?? 80;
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

  String? _validateUnder50() {
    for (final member in _roster) {
      final uid = idOf(member, 'userId');
      final score = _ratings[uid] ?? 80;
      final note = _comments[uid]?.text.trim() ?? '';
      if (score < 50 && note.length < 30) {
        return 'Đánh giá dưới 50% cho ${textOf(member, 'fullName')} cần giải trình tối thiểu 30 ký tự (hiện có ${note.length}/30).';
      }
    }
    return null;
  }

  Future<void> _save({required bool submit}) async {
    if (_saving || _readOnly) return;
    final validation = _validateUnder50();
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
                  'rating': _ratings[idOf(member, 'userId')] ?? 80,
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
                        title: 'Quy tắc đánh giá chéo',
                        message: 'Mức đóng góp từ 0% đến 100%. Nếu đánh giá dưới 50%, bắt buộc nhập giải trình rõ ràng tối thiểu 30 ký tự.',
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
                              final score = _ratings[uid] ?? 80;
                              final lowScore = score < 50;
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
                                              '$score%',
                                              tone: lowScore
                                                  ? StatusTone.danger
                                                  : StatusTone.success,
                                            ),
                                          ],
                                        ),
                                      ),
                                      Slider(
                                        value: score.toDouble(),
                                        min: 0,
                                        max: 100,
                                        divisions: 20,
                                        label: '$score%',
                                        activeColor: lowScore
                                            ? AppColors.danger
                                            : AppColors.primary,
                                        onChanged: _readOnly || _saving
                                            ? null
                                            : (v) => setState(() {
                                                _ratings[uid] = v.round();
                                                _dirty = true;
                                              }),
                                      ),
                                      TextField(
                                        controller: _comments[uid],
                                        enabled: !_readOnly && !_saving,
                                        minLines: 2,
                                        maxLines: 4,
                                        maxLength: 500,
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

class _ActionItemsScreenState extends State<ActionItemsScreen> {
  int _revision = 0;
  bool _saving = false;
  bool _openingCreate = false;

  Future<void> _complete(Json item) async {
    if (_saving) return;
    final current = textOf(item, 'status', 'OPEN').toUpperCase();
    if (current == 'DONE' || current == 'CANCELLED') return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Đánh dấu hoàn thành?'),
        content: const Text(
          'Mục hành động đã hoàn thành sẽ được khóa theo quy định hệ thống và không thể mở lại.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Hoàn thành'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _saving = true);
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/action-items/${idOf(item)}/status',
        method: 'POST',
        body: {'status': 'DONE', 'concurrencyToken': item['concurrencyToken']},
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
    final query = widget.meetingId != null
        ? '?meetingId=${widget.meetingId}'
        : '';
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
            final status = textOf(item, 'status', 'OPEN').toUpperCase();
            final terminal = status == 'DONE' || status == 'CANCELLED';
            return RecordTile(
              title: textOf(item, 'title'),
              icon: status == 'DONE'
                  ? Icons.check_circle_outline
                  : status == 'CANCELLED'
                  ? Icons.lock_outline
                  : Icons.radio_button_unchecked,
              badge: terminal
                  ? '${statusText(status)} · Đã khóa'
                  : statusText(status),
              badgeTone: StatusBadge.toneForStatus(status),
              subtitle:
                  '${textOf(item, 'ownerName', 'Chưa phân công')}${item['dueAt'] != null ? ' · Hạn ${displayDate(item['dueAt'])}' : ''}${terminal ? ' · Trạng thái cuối, không thể thay đổi' : ' · Chạm để hoàn thành'}',
              onTap: _saving || terminal ? null : () => _complete(item),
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

class _ProjectTrackingScreenState extends State<ProjectTrackingScreen> {
  String _tab = 'hub';

  bool get _canViewHealthPulse => widget.auth.user?.isLecturer ?? false;

  Future<Json> _load() async {
    final errors = <String, String>{};
    Future<Object?> safeGet(String key, String path) async {
      try {
        return await widget.auth.request(path);
      } catch (error) {
        if (error is ApiException &&
            (error.statusCode == 404 || error.statusCode == 403)) {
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
    ]);
    return {
      'pulse': results[0],
      'pins': results[1],
      'deliverables': results[2],
      'cold': results[3],
      'resultHistory': results[4],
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
                            'Tiến độ hồ sơ kiểm tra (COLD)',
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
                        Text(
                          '• $b',
                          style: const TextStyle(
                            color: AppColors.danger,
                            fontSize: 13,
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
          ];
        }
        final rawHistory = data['resultHistory'];
        final versions = rawHistory is List
            ? recordsOf(rawHistory)
            : rawHistory is Json && rawHistory['items'] is List
            ? recordsOf(rawHistory['items'])
            : const <Json>[];
        final tabError = errors['resultHistory'];
        return [
          if (tabError != null) ...[
            Notice(tabError, retry: refresh),
            const SizedBox(height: 14),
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
                        builder: (_) => PublishedResultScreen(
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
