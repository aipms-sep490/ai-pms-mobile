import 'package:material_ui/material_ui.dart';

import '../../core/realtime_hub_manager.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../chat/chat_screen.dart';
import '../dashboard/dashboard_model.dart';
import '../workspace/workspace_models.dart';

typedef _HealthHeatmapData = ({Json pulse, Json? heatmap});

/// Lecturer-only Project Health Pulse (4 deterministic states) & 4-week Contribution Heatmap
/// with `Silent Member > 10d` alerting and 1-tap direct chat.
class LecturerHealthHeatmapScreen extends StatefulWidget {
  const LecturerHealthHeatmapScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.projectTitle,
    this.realtime,
  });

  final AuthController auth;
  final int projectId;
  final String? projectTitle;
  final RealtimeHubManager? realtime;

  @override
  State<LecturerHealthHeatmapScreen> createState() =>
      _LecturerHealthHeatmapScreenState();
}

class _LecturerHealthHeatmapScreenState
    extends State<LecturerHealthHeatmapScreen> {
  int _weeks = 4;
  int _revision = 0;
  bool _openingChat = false;

  Future<_HealthHeatmapData> _load() async {
    final results = await Future.wait<Object?>([
      widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/hub/health-pulse',
      ),
      widget.auth
          .request(
            '/api/v1/projects/${widget.projectId}/hub/contribution-heatmap?weeks=$_weeks',
          )
          .catchError((_) => null),
    ]);
    return (
      pulse: objectOf(results[0]),
      heatmap: results[1] is Json ? results[1] as Json : null,
    );
  }

  Future<void> _openDirectChat(int recipientUserId) async {
    if (_openingChat || recipientUserId <= 0) return;
    setState(() => _openingChat = true);
    try {
      final conv = objectOf(
        await widget.auth.request(
          '/api/v1/chat/conversations/direct',
          method: 'POST',
          body: {'recipientUserId': '$recipientUserId'},
        ),
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ChatThreadScreen(
            auth: widget.auth,
            id: '${conv['id']}',
            realtime: widget.realtime,
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
      }
    } finally {
      if (mounted) setState(() => _openingChat = false);
    }
  }

  bool _isSilentMember(Json member) {
    if (member['isSilent'] == true || member['isSilentMember'] == true) {
      return true;
    }
    final days = member['daysSinceLastActivity'] ?? member['inactiveDays'];
    if (days is num && days > 10) return true;
    final lastAt = parseUtcTimestamp(
      textOf(member, 'lastActivityAt', textOf(member, 'lastActiveAt', '')),
    );
    if (lastAt != null &&
        widget.auth.api.serverNowUtc().difference(lastAt).inDays > 10) {
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sức khỏe & đóng góp nhóm')),
    body: RemotePage<_HealthHeatmapData>(
      title: 'Sức khỏe đồ án',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, data, refresh) {
        final pulse = data.pulse;
        final pulseStatus = textOf(
          pulse,
          'status',
          'INSUFFICIENT_DATA',
        ).toUpperCase();
        final isInsufficient = pulseStatus == 'INSUFFICIENT_DATA';
        final rawSignals = pulse['signals'];
        final signals = <Json>[];
        if (rawSignals is List) {
          signals.addAll(recordsOf(rawSignals));
        } else if (rawSignals is Map) {
          final map = objectOf(rawSignals);
          void addSignal(String key, String label, String unit) {
            final v = map[key];
            if (v == null) return;
            signals.add({
              'code': key,
              'label': label,
              'status': v is num && v == 0 ? 'WARNING' : 'INFO',
              'detail': '$v$unit',
            });
          }

          addSignal('activeTasksCount', 'Công việc đang thực hiện', ' việc');
          addSignal('overdueTasksCount', 'Công việc quá hạn', ' việc');
          addSignal('blockedTasksCount', 'Công việc bị chặn', ' việc');
          addSignal(
            'silentMembersCount',
            'Thành viên im lặng > 10 ngày',
            ' SV',
          );
          addSignal(
            'daysSinceLastMeeting',
            'Ngày từ buổi họp gần nhất',
            ' ngày',
          );
          addSignal('reportsSubmittedCount', 'Báo cáo đã nộp', ' báo cáo');
          if (signals.isEmpty) {
            for (final entry in map.entries) {
              if (entry.value != null) {
                signals.add({
                  'code': entry.key,
                  'label': entry.key,
                  'status': 'INFO',
                  'detail': '${entry.value}',
                });
              }
            }
          }
        }
        final heatmap = data.heatmap;
        final members = heatmap != null && heatmap['members'] is List
            ? recordsOf(heatmap['members'])
            : heatmap != null && heatmap['rows'] is List
            ? recordsOf(heatmap['rows'])
            : const <Json>[];

        return [
          AcademicHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'SỨC KHỎE ĐỒ ÁN',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: AppColors.primary,
                      ),
                    ),
                    StatusBadge(
                      statusText(pulseStatus),
                      tone: isInsufficient
                          ? StatusTone.neutral
                          : StatusBadge.toneForStatus(pulseStatus),
                    ),
                  ],
                ),
                if (widget.projectTitle != null &&
                    widget.projectTitle!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    widget.projectTitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  textOf(
                    pulse,
                    'summary',
                    isInsufficient
                        ? 'Chưa đủ dữ liệu hoạt động để đánh giá sức khỏe đồ án.'
                        : 'Đánh giá dựa trên tiến độ công việc, báo cáo và tương tác gần đây.',
                  ),
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: AppColors.textSoft,
                  ),
                ),
              ],
            ),
          ),
          if (signals.isNotEmpty) ...[
            const SizedBox(height: 16),
            const SectionHeader('4 tín hiệu sức khỏe'),
            const SizedBox(height: 10),
            for (final sig in signals)
              RecordTile(
                title: textOf(sig, 'label', textOf(sig, 'code', 'Tín hiệu')),
                icon: Icons.monitor_heart_outlined,
                badge: statusText(sig['status'] ?? sig['level'] ?? 'INFO'),
                badgeTone: StatusBadge.toneForStatus(
                  (sig['status'] ?? sig['level']) as String?,
                ),
                subtitle: textOf(
                  sig,
                  'detail',
                  textOf(sig, 'message', '${sig['value'] ?? '—'}'),
                ),
              ),
          ],
          const SizedBox(height: 20),
          SectionHeader(
            'Đóng góp theo thành viên',
            trailing: StatusBadge('$_weeks tuần'),
          ),
          const SizedBox(height: 8),
          HorizontalChoices(
            children: [
              for (final w in const [2, 4, 8])
                ChoiceChip(
                  label: Text('$w tuần gần nhất'),
                  selected: _weeks == w,
                  onSelected: (_) => setState(() {
                    _weeks = w;
                    _revision++;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (members.isEmpty)
            const Surface(
              child: Text('Chưa có dữ liệu biểu đồ đóng góp cho đồ án này.'),
            )
          else
            for (final m in members)
              Builder(
                builder: (context) {
                  final silent = _isSilentMember(m);
                  final userId = m['userId'] is int
                      ? m['userId'] as int
                      : m['studentId'] is int
                      ? m['studentId'] as int
                      : 0;
                  final totalActions =
                      m['totalActions'] ??
                      m['totalActivities'] ??
                      m['totalCount'] ??
                      m['activityCount'] ??
                      0;
                  final weekly = (m['weeklyCounts'] ?? m['weeks']) is List
                      ? ((m['weeklyCounts'] ?? m['weeks']) as List)
                      : const <dynamic>[];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Surface(
                      accentColor: silent ? AppColors.danger : AppColors.teal,
                      borderColor: silent
                          ? AppColors.dangerBorder
                          : AppColors.border,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                textOf(
                                  m,
                                  'fullName',
                                  textOf(m, 'studentName', 'Thành viên'),
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              if (silent)
                                const StatusBadge(
                                  'Ít hoạt động > 10 ngày',
                                  tone: StatusTone.danger,
                                  icon: Icons.warning_amber_rounded,
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Tổng hoạt động: $totalActions${m['lastActivityAt'] != null ? ' · Gần nhất: ${displayDate(m['lastActivityAt'])}' : ''}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textMuted,
                            ),
                          ),
                          if (weekly.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (var i = 0; i < weekly.length; i++)
                                  Builder(
                                    builder: (_) {
                                      final cell = weekly[i];
                                      final count = cell is num
                                          ? cell.toInt()
                                          : cell is Json
                                          ? ((cell['count'] ??
                                                        cell['activities'] ??
                                                        0)
                                                    as num)
                                                .toInt()
                                          : 0;
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: count == 0
                                              ? AppColors.surfaceMuted
                                              : count <= 2
                                              ? AppColors.tealSoft
                                              : AppColors.successBg,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: count == 0
                                                ? AppColors.border
                                                : AppColors.successBorder,
                                          ),
                                        ),
                                        child: Text(
                                          'T${i + 1}: $count',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: count == 0
                                                ? AppColors.textMuted
                                                : AppColors.success,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ],
                          if (silent && userId > 0) ...[
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              key: ValueKey('nudge-member-$userId'),
                              onPressed: _openingChat
                                  ? null
                                  : () => _openDirectChat(userId),
                              icon: const Icon(
                                Icons.chat_bubble_outline,
                                size: 17,
                              ),
                              label: const Text('Nhắn hỏi thăm ngay'),
                            ),
                          ],
                        ],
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
