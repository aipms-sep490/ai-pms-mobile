import 'package:material_ui/material_ui.dart';

import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'gate_detail_screen.dart';

/// Review Gate Timeline (G1-G3) screen for both Students and Lecturers.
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

  Future<List<Json>> _load() async {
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Tiến trình cổng Gate (G1–G3)')),
    body: RemotePage<List<Json>>(
      title: 'Cổng kiểm duyệt',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, gates, refresh) {
        if (gates.isEmpty) {
          return const [
            Surface(
              child: Text(
                'Đồ án chưa có lịch cổng kiểm duyệt (Review Gates) trong học kỳ hiện tại.',
              ),
            ),
          ];
        }
        return [
          const SectionHeader('Lộ trình kiểm duyệt đồ án'),
          const SizedBox(height: 12),
          for (final gate in gates)
            Builder(
              builder: (context) {
                final code = textOf(
                  gate,
                  'gateCode',
                  textOf(gate, 'code', 'G1'),
                );
                final title = textOf(
                  gate,
                  'gateName',
                  textOf(gate, 'title', 'Cổng $code'),
                );
                final status = textOf(gate, 'status', 'NOT_STARTED');
                final requiredGate = gate['isRequired'] != false;
                final openAt = gate['windowStart'] ?? gate['submissionOpenAt'];
                final closeAt =
                    gate['submissionDueAt'] ??
                    gate['windowEnd'] ??
                    gate['submissionCloseAt'];
                final revisionDueAt = gate['revisionDueAt'];
                final roundNumber =
                    gate['latestRoundNumber'] ?? gate['roundNumber'];
                final passed = status.toUpperCase() == 'PASSED';
                final revise =
                    status.toUpperCase() == 'REVISE_REQUIRED' ||
                    status.toUpperCase() == 'FAILED';

                return RecordTile(
                  title: '$code · $title',
                  icon: passed
                      ? Icons.verified_outlined
                      : revise
                      ? Icons.warning_amber_rounded
                      : Icons.flag_circle_outlined,
                  urgent: revise,
                  badge:
                      '${statusText(status)}${requiredGate ? '' : ' · Không bắt buộc'}',
                  badgeTone: StatusBadge.toneForStatus(status),
                  subtitle: [
                    if (openAt != null || closeAt != null)
                      'Nộp hồ sơ: ${displayDate(openAt)} → ${displayDate(closeAt)}',
                    if (revisionDueAt != null)
                      'Hạn chỉnh sửa: ${displayDate(revisionDueAt)}',
                    if (roundNumber != null) 'Vòng thẩm định: $roundNumber',
                    if (gate['unresolvedCriticalCount'] is int &&
                        (gate['unresolvedCriticalCount'] as int) > 0)
                      'Còn ${gate['unresolvedCriticalCount']} nhận xét CRITICAL chưa xử lý',
                  ].join('\n'),
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => GateDetailScreen(
                          auth: widget.auth,
                          projectId: widget.projectId,
                          gateCode: code,
                          gateTitle: '$code · $title',
                          initialGate: gate,
                          onChanged: widget.onChanged,
                        ),
                      ),
                    );
                    if (mounted) await refresh();
                  },
                );
              },
            ),
          const SizedBox(height: 8),
          const Text(
            'Chạm vào từng cổng để xem danh mục minh chứng và nhận xét chi tiết.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
        ];
      },
    ),
  );
}
