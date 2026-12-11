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

typedef _StageTimelineData = ({List<Json> stages, String? flmUrl});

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
      // TODO(BE-V5.2): `/external-portals` returns 404 until Backend V5.2 Phase 2 is deployed.
      if (e.statusCode == 404 || e.statusCode == 403 || e.statusCode == 410) {
        return null;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<List<Json>> _loadStages() async {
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
      return recordsOf(raw['gates']);
    }
    if (raw is Json && raw['items'] is List) {
      return recordsOf(raw['items']);
    }
    if (raw is List) {
      return recordsOf(raw);
    }
    return const <Json>[];
  }

  Future<_StageTimelineData> _load() async {
    final results = await Future.wait<Object?>([_loadStages(), _loadFlmUrl()]);
    return (stages: results[0] as List<Json>, flmUrl: results[1] as String?);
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể mở liên kết trên thiết bị.')),
        );
      }
    }
  }

  String _stageDisplayCode(String code) {
    final normalized = code.trim().toUpperCase();
    final match = RegExp(r'^G(\d+)$').firstMatch(normalized);
    if (match != null) return 'Chặng ${match.group(1)}';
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
    appBar: AppBar(title: const Text('Tiến trình các Chặng')),
    body: RemotePage<_StageTimelineData>(
      title: 'Tiến trình các Chặng',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, data, refresh) {
        final stages = data.stages;
        final flmUrl = data.flmUrl;
        return [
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
                  isLast: i == stages.length - 1,
                  flmUrl: flmUrl,
                  refresh: refresh,
                ),
              ),
            const SizedBox(height: 6),
            const Text(
              'Chạm vào từng Chặng để xem minh chứng và nhận xét.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
          ],
        ];
      },
    ),
  );

  Widget _buildStageNode(
    BuildContext context, {
    required Json stage,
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

    final session = stage['reviewSession'] is Json
        ? stage['reviewSession'] as Json
        : null;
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
    required this.meetingUrl,
    required this.roomCode,
    this.onOpenMeeting,
  });

  final String mode;
  final Object? startAt;
  final String meetingUrl;
  final String roomCode;
  final VoidCallback? onOpenMeeting;

  @override
  Widget build(BuildContext context) {
    final isOnline = mode == 'ONLINE' || onOpenMeeting != null;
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
              Text(
                isOnline ? 'Lịch báo cáo trực tuyến' : 'Lịch báo cáo trực tiếp',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: isOnline ? AppColors.info : AppColors.navy,
                ),
              ),
              if (roomCode.isNotEmpty)
                StatusBadge('Phòng $roomCode', tone: StatusTone.primary),
            ],
          ),
          if (startAt != null) ...[
            const SizedBox(height: 4),
            Text(
              'Thời gian: ${displayDate(startAt)}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSoft),
            ),
          ],
          if (onOpenMeeting != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('stage-review-meeting-btn'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 44),
                foregroundColor: AppColors.info,
                side: const BorderSide(color: AppColors.infoBorder),
              ),
              onPressed: onOpenMeeting,
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Mở phòng họp Online ↗'),
            ),
          ],
        ],
      ),
    );
  }
}
