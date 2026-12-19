import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../core/web_app_config.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

typedef _ExternalResultData = ({
  String provider,
  String connectionStatus,
  String portalUrl,
  Object? lastSyncedAt,
  String message,
  bool hasGatesData,
  bool hasLockData,
  bool stage3Passed,
  bool boxVotingCompleted,
  bool supervisorConfirmed,
  bool edunextSubmitted,
});

/// V5.2 FAP Waiting Screen (`Vùng chờ kết quả FAP`).
/// Reads `GET /api/v1/projects/$projectId/external-result` (`ExternalResultDto`)
/// directly from live Backend V5.2; real network/API errors surface via
/// [RemotePage] retry UI while keeping the official FAP portal link accessible.
class StudentResultScreen extends StatefulWidget {
  const StudentResultScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback? onChanged;

  @override
  State<StudentResultScreen> createState() => _StudentResultScreenState();
}

class _StudentResultScreenState extends State<StudentResultScreen>
    with SyncBusMixin<StudentResultScreen> {
  int _revision = 0;

  @override
  Set<SyncTopic> get syncTopics => const {
    SyncTopic.gates,
    SyncTopic.project,
    SyncTopic.results,
  };

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted) setState(() => _revision++);
  }

  Future<_ExternalResultData> _load() async {
    final results = await Future.wait<Object?>([
      widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/external-result',
      ),
      widget.auth
          .request(
            '/api/v1/projects/${widget.projectId}/final-submission/lock-status',
          )
          .catchError((_) => null),
      widget.auth
          .request('/api/v1/projects/${widget.projectId}/review-gates')
          .catchError((_) => null),
    ]);
    final raw = objectOf(results[0]);
    final lockStatus = results[1] is Json ? results[1] as Json : null;
    final gatesRaw = results[2];
    final hasGatesData = gatesRaw != null;
    final gates = gatesRaw is Json && gatesRaw['gates'] is List
        ? recordsOf(gatesRaw['gates'])
        : gatesRaw is Json && gatesRaw['items'] is List
        ? recordsOf(gatesRaw['items'])
        : gatesRaw is List
        ? recordsOf(gatesRaw)
        : const <Json>[];

    final stage3Passed = gates.any((g) {
      final code = textOf(g, 'gateCode', textOf(g, 'code', '')).toUpperCase();
      final st = textOf(g, 'status', '').toUpperCase();
      return (code == 'G3' || code == 'STAGE_3' || g['sequence'] == 3) &&
          const {'PASSED', 'PASS', 'APPROVED', 'DONE'}.contains(st);
    });
    final lockMap = lockStatus ?? const <String, dynamic>{};
    final lockWorkflow = textOf(
      lockMap,
      'lockWorkflowStatus',
      textOf(lockMap, 'status', textOf(lockMap, 'workflowStatus', '')),
    ).toUpperCase();
    final isLocked =
        lockStatus?['isLocked'] == true ||
        lockWorkflow == 'LOCKED' ||
        lockWorkflow == 'CONFIRMED';
    final edunextReceipt = lockStatus?['edunextReceipt'] is Json
        ? lockStatus!['edunextReceipt'] as Json
        : null;
    final edunextSubmitted =
        edunextReceipt?['submittedAt'] != null ||
        textOf(edunextReceipt ?? const {}, 'receiptCode', '').isNotEmpty ||
        lockStatus?['edunextReceiptSubmittedAt'] != null ||
        textOf(lockMap, 'edunextReceiptCode', '').isNotEmpty;
    final boxVotingStatus = textOf(
      lockMap,
      'boxVotingStatus',
      '',
    ).toUpperCase();
    final boxVotingCompleted =
        isLocked ||
        const {
          'CLOSED',
          'CLOSED_BY_OVERRIDE',
          'EXEMPT',
        }.contains(boxVotingStatus) ||
        const {
          'PENDING_MENTOR_CHECK',
          'PENDING_SUPERVISOR_LOCK',
          'PENDING_MENTOR_REVIEW',
          'PENDING_SUPERVISOR_CONFIRM',
          'SUBMITTED',
        }.contains(lockWorkflow) ||
        lockStatus?['peerEvaluationCompleted'] == true ||
        lockStatus?['boxVotingCompleted'] == true;

    final provider = textOf(raw, 'provider', 'FAP');
    final status = textOf(
      raw,
      'connectionStatus',
      'NOT_CONNECTED',
    ).toUpperCase();
    final portalUrl = textOf(raw, 'fapPortalUrl', defaultFapPortalUrl);
    final message = textOf(
      raw,
      'message',
      'Điểm học phần chính thức được công bố trực tiếp trên cổng FAP của Đại học FPT.',
    );
    return (
      provider: provider,
      connectionStatus: status,
      portalUrl: portalUrl,
      lastSyncedAt: raw['lastSyncedAt'],
      message: message,
      hasGatesData: hasGatesData,
      hasLockData: lockStatus != null,
      stage3Passed: stage3Passed,
      boxVotingCompleted: boxVotingCompleted,
      supervisorConfirmed: isLocked,
      edunextSubmitted: edunextSubmitted,
    );
  }

  Future<void> _openFap(BuildContext context, String rawUrl) async {
    final uri = externalUri(rawUrl) ?? externalUri(defaultFapPortalUrl);
    if (uri == null) return;
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        showAppFeedbackSnackBar(
          context,
          'Không thể mở cổng FAP trên thiết bị này.',
          tone: NoticeTone.problem,
        );
      }
    } catch (_) {
      if (context.mounted) {
        showAppFeedbackSnackBar(
          context,
          'Không thể mở cổng FAP trên thiết bị này.',
          tone: NoticeTone.problem,
        );
      }
    }
  }

  Widget _readinessRow({
    required String label,
    required bool done,
    required String detail,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          done ? Icons.check_circle : Icons.radio_button_unchecked,
          size: 19,
          color: done ? AppColors.confirm : AppColors.textMuted,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: done ? AppColors.text : AppColors.textSoft,
                ),
              ),
              Text(
                detail,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kết quả đồ án (FAP)')),
    body: RemotePage<_ExternalResultData>(
      title: 'Kết quả đồ án (FAP)',
      showHeading: false,
      revision: _revision,
      load: _load,
      errorActions: [
        const SizedBox(height: 12),
        AcademicAction(
          buttonKey: const Key('open-fap-portal-offline-btn'),
          label: 'Mở cổng FAP trực tiếp ↗',
          intent: ActionIntent.primary,
          glyph: const Icon(Icons.open_in_new, size: 18),
          onPressed: () => _openFap(context, defaultFapPortalUrl),
        ),
      ],
      content: (context, data, refresh) => [
        AcademicHeroCard(
          key: const Key('fap-waiting-card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.infoBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.infoBorder),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.school_outlined,
                      size: 24,
                      color: AppColors.info,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Cổng tra cứu điểm chính thức',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        StatusBadge(
                          data.connectionStatus == 'CONNECTED' ||
                                  data.connectionStatus == 'SYNCED'
                              ? 'Đã kết nối ${data.provider}'
                              : 'Tra cứu trên ${data.provider}',
                          tone:
                              data.connectionStatus == 'CONNECTED' ||
                                  data.connectionStatus == 'SYNCED'
                              ? StatusTone.success
                              : StatusTone.info,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                data.message,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: AppColors.textSoft,
                ),
              ),
              if (data.lastSyncedAt != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Đồng bộ gần nhất: ${displayDate(data.lastSyncedAt)}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              AcademicAction(
                buttonKey: const Key('open-fap-portal-btn'),
                label: 'Mở cổng FAP ↗',
                intent: ActionIntent.primary,
                glyph: const Icon(Icons.open_in_new, size: 18),
                onPressed: () => _openFap(context, data.portalUrl),
              ),
            ],
          ),
        ),
        if (data.hasGatesData || data.hasLockData) ...[
          const SizedBox(height: 14),
          Surface(
            key: const Key('fap-readiness-checklist'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader(
                  'Hồ sơ hoàn tất trước công bố điểm',
                  icon: Icons.checklist_outlined,
                ),
                const SizedBox(height: 6),
                if (data.hasGatesData)
                  _readinessRow(
                    label: 'Chặng 3 Đạt',
                    done: data.stage3Passed,
                    detail: data.stage3Passed
                        ? 'Nhóm đã hoàn tất đánh giá Chặng 3.'
                        : 'Chưa xác nhận đạt Chặng 3.',
                  ),
                if (data.hasLockData) ...[
                  _readinessRow(
                    label: 'Hoàn tất Box Voting',
                    done: data.boxVotingCompleted,
                    detail: data.boxVotingCompleted
                        ? 'Đánh giá chéo Mốc 4 đã hoàn thành.'
                        : 'Cần hoàn tất đánh giá chéo sau Mốc 4.',
                  ),
                  _readinessRow(
                    label: 'GVHD Xác nhận phiên bản cuối',
                    done: data.supervisorConfirmed,
                    detail: data.supervisorConfirmed
                        ? 'Phiên bản cuối đã khóa mã kiểm chứng toàn vẹn.'
                        : 'Chưa có xác nhận phiên bản cuối từ GVHD Chính.',
                  ),
                  _readinessRow(
                    label: 'Biên nhận nộp bài EduNext',
                    done: data.edunextSubmitted,
                    detail: data.edunextSubmitted
                        ? 'Đã lưu biên nhận nộp bài lên EduNext.'
                        : 'Dán mã biên nhận tại màn Bàn giao cuối kỳ sau khi nộp.',
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
