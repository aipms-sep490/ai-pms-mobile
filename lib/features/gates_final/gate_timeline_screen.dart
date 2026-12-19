import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'gate_detail_screen.dart';
import 'reference_rubric_sheet.dart';

typedef _StageTimelineData = ({
  List<Json> stages,
  Json? meta,
  List<Json> sessions,
  String? flmUrl,
});

/// V5.2 Stage Progress Timeline (`Tiến trình các Chặng 1–3 & Mốc 4`) with
/// color-coded vertical connector, FLM portal button (when BE provides
/// `/external-portals`), and 1-tap Online/Offline review session cards.
class GateTimelineScreen extends StatefulWidget {
  const GateTimelineScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback? onChanged;

  @override
  State<GateTimelineScreen> createState() => _GateTimelineScreenState();
}

class _GateTimelineScreenState extends State<GateTimelineScreen>
    with SyncBusMixin<GateTimelineScreen> {
  int _revision = 0;

  @override
  Set<SyncTopic> get syncTopics => const {SyncTopic.gates, SyncTopic.project};

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted) setState(() => _revision++);
  }

  Future<String?> _loadFlmUrl() async {
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/external-portals',
      );
      if (raw is Json) {
        final url = textOf(raw, 'flmUrl', '');
        if (externalUri(url) != null) return url;
      }
    } on ApiException catch (e) {
      if (e.statusCode == 403 || e.statusCode == 404 || e.isNetworkError) {
        return null;
      }
      return null;
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<List<Json>> _loadSessions() async {
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/stage-review-sessions',
      );
      if (raw is List) return recordsOf(raw);
      if (raw is Json && raw['items'] is List) return recordsOf(raw['items']);
    } catch (_) {
      // Fallback cleanly to empty session list so stage timeline never breaks.
    }
    return const <Json>[];
  }

  int? _extractStageSequence(String code, Object? rawSequence) {
    if (rawSequence is num && rawSequence.toInt() > 0) {
      return rawSequence.toInt();
    }
    final match = RegExp(
      r'^[GR](\d+)$',
      caseSensitive: false,
    ).firstMatch(code.trim());
    return match != null ? int.tryParse(match.group(1)!) : null;
  }

  int? _parsePositiveInt(Object? raw) {
    if (raw is int) return raw > 0 ? raw : null;
    if (raw is num) {
      final v = raw.toInt();
      return v > 0 ? v : null;
    }
    if (raw is String) {
      final v = int.tryParse(raw.trim());
      return (v != null && v > 0) ? v : null;
    }
    return null;
  }

  Json? _matchSessionForStage(Json stage, List<Json> sessions) {
    if (sessions.isEmpty) return null;
    final gateId = _parsePositiveInt(stage['gateInstanceId'] ?? stage['id']);
    final gateCode = textOf(
      stage,
      'gateCode',
      textOf(stage, 'code', ''),
    ).trim().toUpperCase();
    final sequence = _extractStageSequence(
      gateCode,
      stage['sequence'] ?? stage['stageSequence'],
    );
    Json? best;
    for (final s in sessions) {
      final sGateId = _parsePositiveInt(s['gateInstanceId']);
      final sCode = textOf(s, 'gateCode', '').trim().toUpperCase();
      final sSeq = _extractStageSequence(sCode, s['sequence']);
      final matches =
          (gateId != null && gateId > 0 && sGateId == gateId) ||
          (gateCode.isNotEmpty && sCode == gateCode) ||
          (sequence != null && sSeq == sequence);
      if (!matches) continue;
      if (best == null) {
        best = s;
      } else {
        final bestPublished = best['publishedAt'] != null;
        final curPublished = s['publishedAt'] != null;
        if (curPublished && !bestPublished) {
          best = s;
        }
      }
    }
    return best;
  }

  Future<({List<Json> stages, Json? meta})> _loadStages() async {
    final isStudent = widget.auth.user?.isStudent ?? false;
    Object? raw;
    if (isStudent) {
      try {
        raw = await widget.auth.request(
          '/api/v1/students/me/review-gates/timeline',
        );
      } catch (_) {
        raw = await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/review-gates',
        );
      }
    } else {
      raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/review-gates',
      );
    }

    if (raw is Json && raw['gates'] is List) {
      return (stages: recordsOf(raw['gates']), meta: raw);
    }
    if (raw is Json && raw['items'] is List) {
      return (stages: recordsOf(raw['items']), meta: raw);
    }
    if (raw is List) {
      return (stages: recordsOf(raw), meta: null);
    }
    return (stages: const <Json>[], meta: raw is Json ? raw : null);
  }

  Future<_StageTimelineData> _load() async {
    final results = await Future.wait<Object?>([
      _loadStages(),
      _loadSessions(),
      _loadFlmUrl(),
    ]);
    final stageRes = results[0]! as ({List<Json> stages, Json? meta});
    return (
      stages: stageRes.stages,
      meta: stageRes.meta,
      sessions: results[1] as List<Json>,
      flmUrl: results[2] as String?,
    );
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = externalUri(rawUrl);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể mở liên kết trên thiết bị.')),
        );
      }
    } catch (_) {
      if (mounted) {
        showAppFeedbackSnackBar(
          context,
          'Không thể mở liên kết trên thiết bị.',
          tone: NoticeTone.problem,
        );
      }
    }
  }

  String _stageDisplayCode(String code) {
    final normalized = code.trim().toUpperCase();
    final match = RegExp(r'^[GR](\d+)$').firstMatch(normalized);
    if (match != null) {
      return match.group(1) == '4' ? 'Mốc 4' : 'Chặng ${match.group(1)}';
    }
    return code;
  }

  Color _dotColorForStatus(String status) => switch (status.toUpperCase()) {
    'PASSED' || 'PASS' || 'APPROVED' || 'DONE' => AppColors.success,
    'UNDER_REVIEW' || 'IN_REVIEW' || 'SUBMITTED' => AppColors.warning,
    'REVISE_REQUIRED' || 'FAILED' || 'FAIL' => AppColors.danger,
    _ => AppColors.textMuted,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Tiến trình các Chặng'),
      actions: [
        IconButton(
          key: const Key('timeline-rubric-btn'),
          tooltip: 'Rubric tham khảo',
          onPressed: () => showReferenceRubricSheet(
            context,
            auth: widget.auth,
            projectId: widget.projectId,
          ),
          icon: const Icon(Icons.rule_folder_outlined),
        ),
        const SizedBox(width: 4),
      ],
    ),
    body: RemotePage<_StageTimelineData>(
      title: 'Tiến trình các Chặng',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, data, refresh) {
        final stages = data.stages;
        final meta = data.meta;
        final sessions = data.sessions;
        final flmUrl = data.flmUrl;
        final academicProgress = (meta?['academicProgress'] as num?)
            ?.toDouble();
        final isDefenseReady = meta?['isDefenseReady'] as bool?;
        final defenseReadinessStatus = textOf(
          meta ?? const {},
          'defenseReadinessStatus',
          '',
        );
        final disciplineProgress = meta?['disciplineProgress'] is List
            ? recordsOf(meta!['disciplineProgress'])
            : const <Json>[];
        final hasReadinessSummary =
            academicProgress != null ||
            isDefenseReady != null ||
            disciplineProgress.isNotEmpty;
        return [
          if (hasReadinessSummary) ...[
            Surface(
              key: const Key('gate-timeline-readiness-summary'),
              padding: const EdgeInsets.all(14),
              accentColor: isDefenseReady == true
                  ? AppColors.confirm
                  : AppColors.primary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Tổng quan tiến độ Chặng & Bảo vệ',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      if (isDefenseReady != null)
                        StatusBadge(
                          isDefenseReady
                              ? 'Đủ điều kiện bảo vệ'
                              : (defenseReadinessStatus.isNotEmpty
                                    ? statusText(defenseReadinessStatus)
                                    : 'Chưa đủ điều kiện bảo vệ'),
                          tone: isDefenseReady
                              ? StatusTone.success
                              : StatusTone.warning,
                        ),
                    ],
                  ),
                  if (academicProgress != null) ...[
                    const SizedBox(height: 10),
                    ProgressBarRow(
                      label: 'Tiến độ học vụ tổng thể',
                      valueLabel: '${academicProgress.round()}%',
                      progress: (academicProgress / 100).clamp(0.0, 1.0),
                      color: isDefenseReady == true
                          ? AppColors.confirm
                          : AppColors.primary,
                    ),
                  ],
                  if (disciplineProgress.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final branch in disciplineProgress)
                      Builder(
                        builder: (_) {
                          final pct =
                              (branch['progress'] as num?)?.toDouble() ?? 0.0;
                          final scope = textOf(
                            branch,
                            'scope',
                            '',
                          ).toUpperCase();
                          final label = textOf(
                            branch,
                            'name',
                            scope == 'MKT'
                                ? 'Chuyên ngành Marketing'
                                : scope == 'IT' || scope == 'SE'
                                ? 'Chuyên ngành CNTT'
                                : 'Hạng mục chung',
                          );
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ProgressBarRow(
                              label: label,
                              valueLabel: '${pct.round()}%',
                              progress: (pct / 100).clamp(0.0, 1.0),
                              color: scope.contains('MKT')
                                  ? AppColors.tagMkt
                                  : AppColors.primary,
                            ),
                          );
                        },
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (flmUrl != null) ...[
            OutlinedButton.icon(
              key: const Key('open-flm-portal-btn'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.info,
                backgroundColor: AppColors.infoBg,
                side: const BorderSide(color: AppColors.infoBorder),
              ),
              onPressed: () => _openExternalUrl(flmUrl),
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('Tải biểu mẫu FLM ↗'),
            ),
            const SizedBox(height: 14),
          ],
          if (stages.isEmpty)
            const EmptyStateCard(
              icon: Icons.flag_circle_outlined,
              tone: StatusTone.info,
              title: 'Chưa có lịch các Chặng trong học kỳ này.',
              subtitle: 'Danh sách Chặng 1–3 và Mốc 4 sẽ hiển thị tự động khi Bộ môn công bố.',
            )
          else ...[
            VisualFlowStepper(
              key: const Key('gate-timeline-visual-stepper'),
              steps: [
                for (final s in stages.take(4))
                  FlowStepNode(
                    label: () {
                      final raw = textOf(
                        s,
                        'gateCode',
                        textOf(s, 'code', ''),
                      ).trim().toUpperCase();
                      final m = RegExp(r'^[GR](\d+)$').firstMatch(raw);
                      if (m != null) {
                        return m.group(1) == '4' ? 'M4' : 'C${m.group(1)}';
                      }
                      return raw.isEmpty ? 'Mốc' : raw;
                    }(),
                    state: switch (textOf(s, 'status', '').toUpperCase()) {
                      'PASSED' ||
                      'PASS' ||
                      'APPROVED' ||
                      'DONE' => FlowStepState.completed,
                      'REVISE_REQUIRED' ||
                      'FAILED' ||
                      'FAIL' => FlowStepState.blocked,
                      'OPEN' ||
                      'IN_PROGRESS' ||
                      'UNDER_REVIEW' ||
                      'IN_REVIEW' ||
                      'SUBMITTED' => FlowStepState.active,
                      _ => FlowStepState.pending,
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            const SectionHeader(
              'Lộ trình các Chặng',
              icon: Icons.timeline_outlined,
            ),
            const SizedBox(height: 12),
            for (var i = 0; i < stages.length; i++)
              StaggeredFadeSlide(
                index: i,
                child: _buildStageNode(
                  context,
                  stage: stages[i],
                  matchedSession: _matchSessionForStage(stages[i], sessions),
                  isLast: i == stages.length - 1,
                  flmUrl: flmUrl,
                  refresh: refresh,
                ),
              ),
          ],
        ];
      },
    ),
  );

  Widget _buildStageNode(
    BuildContext context, {
    required Json stage,
    required Json? matchedSession,
    required bool isLast,
    required String? flmUrl,
    required Future<void> Function() refresh,
  }) {
    final code = textOf(stage, 'gateCode', textOf(stage, 'code', 'G1'));
    final stageLabel = _stageDisplayCode(code);
    final rawName = textOf(stage, 'gateName', textOf(stage, 'title', ''));
    final cleanName = humanizeStageTitle(rawName);
    final title =
        cleanName.isEmpty || cleanName.toUpperCase() == code.toUpperCase()
        ? stageLabel
        : cleanName.toLowerCase().startsWith(stageLabel.toLowerCase())
        ? cleanName
        : '$stageLabel · $cleanName';
    final status = textOf(stage, 'status', 'NOT_STARTED');
    final dotColor = _dotColorForStatus(status);
    final openAt = stage['windowStart'] ?? stage['submissionOpenAt'];
    final closeAt =
        stage['submissionDueAt'] ??
        stage['windowEnd'] ??
        stage['submissionCloseAt'];
    final revisionDueAt = stage['revisionDueAt'];
    final roundNumber = stage['latestRoundNumber'] ?? stage['roundNumber'];
    final unresolvedCritical =
        (stage['unresolvedCriticalCount'] as num?)?.toInt() ?? 0;

    final embeddedSession = stage['scheduledSession'] is Json
        ? stage['scheduledSession'] as Json
        : stage['reviewSession'] is Json
        ? stage['reviewSession'] as Json
        : null;
    final session = matchedSession != null && embeddedSession != null
        ? <String, dynamic>{...embeddedSession, ...matchedSession}
        : (matchedSession ?? embeddedSession);
    final meetingUrl = textOf(
      session ?? stage,
      'meetingUrl',
      textOf(stage, 'reviewMeetingUrl', ''),
    );
    final roomCode = textOf(
      session ?? stage,
      'roomCode',
      textOf(session ?? stage, 'roomName', ''),
    );
    final sessionStart =
        session?['scheduledStartAt'] ?? stage['reviewScheduledStartAt'];
    final sessionEnd = session?['scheduledEndAt'];
    final sessionMode = textOf(session ?? const {}, 'mode', '').toUpperCase();

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                const SizedBox(height: 18),
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.surface, width: 2.5),
                    boxShadow: [
                      BoxShadow(color: dotColor.withAlpha(90), blurRadius: 4),
                    ],
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        color: dotColor.withAlpha(80),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: RecordTile(
              title: title,
              icon: status.toUpperCase() == 'PASSED'
                  ? Icons.verified_outlined
                  : status.toUpperCase() == 'REVISE_REQUIRED' ||
                        status.toUpperCase() == 'FAILED'
                  ? Icons.warning_amber_rounded
                  : Icons.flag_circle_outlined,
              urgent:
                  status.toUpperCase() == 'REVISE_REQUIRED' ||
                  status.toUpperCase() == 'FAILED',
              badge: statusText(status),
              badgeTone: StatusBadge.toneForStatus(status),
              secondaryBadge: roundNumber != null ? 'Vòng $roundNumber' : null,
              subtitle: [
                if (openAt != null || closeAt != null)
                  'Hạn nộp: ${displayDate(closeAt ?? openAt)}',
                if (revisionDueAt != null)
                  'Hạn sửa: ${displayDate(revisionDueAt)}',
                if (unresolvedCritical > 0)
                  'Còn $unresolvedCritical nhận xét nghiêm trọng',
              ].join('\n'),
              footer:
                  meetingUrl.isNotEmpty ||
                      roomCode.isNotEmpty ||
                      sessionStart != null
                  ? _ReviewSessionStrip(
                      mode: sessionMode,
                      startAt: sessionStart,
                      endAt: sessionEnd,
                      meetingUrl: meetingUrl,
                      roomCode: roomCode,
                      onOpenMeeting: externalUri(meetingUrl) != null
                          ? () => _openExternalUrl(meetingUrl)
                          : null,
                    )
                  : null,
              onTap: () async {
                await Navigator.push(
                  context,
                  AppPageRoute<void>(
                    builder: (_) => GateDetailScreen(
                      auth: widget.auth,
                      projectId: widget.projectId,
                      gateCode: code,
                      gateTitle: title,
                      initialGate: stage,
                      initialSession: session,
                      flmUrl: flmUrl,
                      onChanged: widget.onChanged,
                    ),
                  ),
                );
                if (mounted) await refresh();
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewSessionStrip extends StatelessWidget {
  const _ReviewSessionStrip({
    required this.mode,
    required this.startAt,
    this.endAt,
    required this.meetingUrl,
    required this.roomCode,
    this.onOpenMeeting,
  });

  final String mode;
  final Object? startAt;
  final Object? endAt;
  final String meetingUrl;
  final String roomCode;
  final VoidCallback? onOpenMeeting;

  @override
  Widget build(BuildContext context) {
    final isOnline =
        mode == 'ONLINE' || (mode != 'OFFLINE' && onOpenMeeting != null);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isOnline ? AppColors.infoBg : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isOnline ? AppColors.infoBorder : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                isOnline
                    ? Icons.videocam_outlined
                    : Icons.meeting_room_outlined,
                size: 16,
                color: isOnline ? AppColors.info : AppColors.navy,
              ),
              StatusBadge(
                isOnline ? 'Trực tuyến' : 'Trực tiếp',
                tone: isOnline ? StatusTone.info : StatusTone.neutral,
              ),
              if (!isOnline && roomCode.isNotEmpty)
                StatusBadge('Phòng: $roomCode', tone: StatusTone.primary)
              else if (isOnline && roomCode.isNotEmpty)
                StatusBadge('Phòng $roomCode', tone: StatusTone.primary),
            ],
          ),
          if (startAt != null) ...[
            const SizedBox(height: 6),
            Text(
              endAt != null
                  ? 'Thời gian: ${displayDate(startAt)} → ${displayDate(endAt)}'
                  : 'Thời gian: ${displayDate(startAt)}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSoft),
            ),
          ],
          if (onOpenMeeting != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('stage-review-meeting-btn'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: AppColors.info,
                side: const BorderSide(color: AppColors.infoBorder),
              ),
              onPressed: onOpenMeeting,
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Tham gia phòng Review ↗'),
            ),
          ],
        ],
      ),
    );
  }
}
