import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

/// Formats connected duration in Vietnamese matching Web's `formatPresenceDuration`.
String formatVideoPresenceDuration(num? totalSeconds) {
  if (totalSeconds == null || !totalSeconds.isFinite || totalSeconds < 60) {
    return 'Dưới 1 phút';
  }
  final minutes = totalSeconds.floor() ~/ 60;
  if (minutes < 60) return '$minutes phút';
  final hours = minutes ~/ 60;
  final rem = minutes % 60;
  return rem > 0 ? '$hours giờ $rem phút' : '$hours giờ';
}

String _presenceErrorText(Object error) {
  if (error is! ApiException) {
    return 'Không thể tải bằng chứng kết nối. Hãy kiểm tra mạng rồi thử lại.';
  }
  return switch (error.statusCode) {
    403 => 'Tài khoản hiện tại không được phép xem bằng chứng kết nối.',
    404 =>
      'Bằng chứng kết nối chưa được hệ thống Video cung cấp cho cuộc họp này.',
    409 => 'Trạng thái cuộc họp đã thay đổi. Hãy tải lại bằng chứng kết nối.',
    503 => 'Dịch vụ bằng chứng kết nối đang tạm thời không khả dụng. Hãy thử lại sau.',
    _ => error.detailedMessage,
  };
}

/// Bottom sheet displaying `GET /api/v1/meetings/{meetingId}/video/presence`
/// attendance evidence, synced 1:1 with Web's `MeetingVideoPresencePanel`.
Future<void> showVideoPresenceSheet(
  BuildContext context, {
  required AuthController auth,
  required int meetingId,
  List<Json> knownParticipants = const <Json>[],
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _VideoPresenceSheet(
    auth: auth,
    meetingId: meetingId,
    knownParticipants: knownParticipants,
  ),
);

class _VideoPresenceSheet extends StatefulWidget {
  const _VideoPresenceSheet({
    required this.auth,
    required this.meetingId,
    required this.knownParticipants,
  });

  final AuthController auth;
  final int meetingId;
  final List<Json> knownParticipants;

  @override
  State<_VideoPresenceSheet> createState() => _VideoPresenceSheetState();
}

class _VideoPresenceSheetState extends State<_VideoPresenceSheet> {
  bool _loading = true;
  String? _error;
  List<Json> _records = const <Json>[];
  Map<int, Json> _participantByUserId = const <int, Json>{};
  bool _sessionEnded = false;

  @override
  void initState() {
    super.initState();
    _participantByUserId = _indexParticipants(widget.knownParticipants);
    _load();
  }

  Map<int, Json> _indexParticipants(List<Json> list) {
    final map = <int, Json>{};
    for (final p in list) {
      final uid = (p['userId'] as num?)?.toInt();
      if (uid != null && uid > 0) map[uid] = p;
    }
    return map;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object?>([
        widget.auth.getJson(
          '/api/v1/meetings/${widget.meetingId}/video/presence',
        ),
        if (_participantByUserId.isEmpty)
          widget.auth
              .getJson('/api/v1/meetings/${widget.meetingId}')
              .then<Json?>((v) => v)
              .catchError((_) => null),
      ]);
      if (!mounted) return;
      final presence = results[0] as Json;
      final sessionStatus = textOf(
        presence,
        'status',
        textOf(presence, 'sessionStatus', ''),
      ).toUpperCase();
      final sessionEnded =
          sessionStatus == 'ENDED' ||
          sessionStatus == 'COMPLETED' ||
          sessionStatus == 'CLOSED' ||
          presence['endedAt'] != null;
      final participants = presence['participants'] is List
          ? recordsOf(presence['participants'])
          : const <Json>[];
      var indexed = _participantByUserId;
      if (results.length > 1 && results[1] is Json) {
        final mtg = results[1] as Json;
        if (mtg['participants'] is List) {
          indexed = _indexParticipants(recordsOf(mtg['participants']));
        }
      }
      setState(() {
        _records = participants;
        _participantByUserId = indexed;
        _sessionEnded = sessionEnded;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _presenceErrorText(error);
        _loading = false;
      });
    }
  }

  bool _isParticipantConnected(Json rec) {
    if (_sessionEnded) return false;
    final hasJoined =
        rec['firstJoinedAt'] != null ||
        ((rec['connectionCount'] as num?)?.toInt() ?? 0) > 0;
    return hasJoined && rec['lastLeftAt'] == null;
  }

  @override
  Widget build(BuildContext context) {
    final onlineCount = _records.where(_isParticipantConnected).length;
    return KeyboardSafeSheet(
      key: const Key('video-presence-sheet'),
      title: 'Dữ liệu hiện diện phòng họp',
      subtitle: 'Bằng chứng kết nối hỗ trợ điểm danh cuộc họp trực tuyến',
      footer: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('video-presence-refresh-btn'),
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Làm mới'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Đóng'),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AcademicNotice(
            tone: NoticeTone.info,
            message: 'Dữ liệu kết nối là bằng chứng hỗ trợ điểm danh và không tự thay đổi trạng thái điểm danh chính thức.',
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Đang tải dữ liệu hiện diện',
                ),
              ),
            )
          else if (_error != null)
            Notice(_error!, retry: _load)
          else if (_records.isEmpty)
            const EmptyStateCard(
              icon: Icons.sensors_off_outlined,
              title: 'Chưa có dữ liệu kết nối nào.',
              subtitle: 'Bằng chứng hiện diện sẽ tự động ghi nhận khi thành viên tham gia phòng họp video.',
            )
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                StatusBadge(
                  '${_records.length} người đã tham gia',
                  tone: StatusTone.primary,
                  icon: Icons.groups_outlined,
                ),
                if (onlineCount > 0)
                  StatusBadge(
                    '$onlineCount đang kết nối',
                    tone: StatusTone.success,
                    icon: Icons.wifi_tethering,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            for (final rec in _records)
              Builder(
                builder: (_) {
                  final uid = (rec['userId'] as num?)?.toInt() ?? 0;
                  final info = _participantByUserId[uid];
                  final name = info != null
                      ? textOf(
                          info,
                          'fullName',
                          textOf(info, 'userFullName', 'Thành viên #$uid'),
                        )
                      : 'Thành viên #$uid';
                  final isConnected = _isParticipantConnected(rec);
                  final totalSec = rec['totalConnectedSeconds'] as num?;
                  final count = (rec['connectionCount'] as num?)?.toInt() ?? 0;
                  final attendance = info?['attendanceStatus'] as String?;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Surface(
                      key: ValueKey('video-presence-row-$uid'),
                      accentColor: isConnected
                          ? AppColors.confirm
                          : AppColors.primary,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              InitialsAvatar(
                                name: name,
                                size: 36,
                                highlighted: isConnected,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              StatusBadge(
                                isConnected ? 'Đang kết nối' : 'Đã rời phòng',
                                tone: isConnected
                                    ? StatusTone.success
                                    : StatusTone.neutral,
                                icon: isConnected
                                    ? Icons.circle
                                    : Icons.logout_outlined,
                              ),
                              StatusBadge(
                                formatVideoPresenceDuration(totalSec),
                                tone: StatusTone.info,
                                icon: Icons.timer_outlined,
                              ),
                              StatusBadge(
                                '$count lần vào',
                                tone: StatusTone.neutral,
                              ),
                              if (attendance != null && attendance.isNotEmpty)
                                StatusBadge(
                                  'Điểm danh: ${statusText(attendance)}',
                                  tone: StatusBadge.toneForStatus(attendance),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Vào lần đầu: ${rec['firstJoinedAt'] != null ? displayDate(rec['firstJoinedAt']) : 'Chưa có dữ liệu'}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Rời lần cuối: ${isConnected ? 'Đang kết nối' : displayDate(rec['lastLeftAt'])}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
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
    );
  }
}
