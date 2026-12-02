import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'appeals_tracking_screen.dart';

typedef _ResultData = ({
  bool published,
  String? unpublishedNotice,
  Json? result,
  List<Json> history,
});

/// Personal & Project POL-01 Official Published Result screen (N6 safe: zero draft scores on 403/404).
class StudentResultScreen extends StatelessWidget {
  const StudentResultScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback? onChanged;

  Future<_ResultData> _load() async {
    final user = auth.user;
    final isStudent = user?.isStudent ?? false;
    final resultPath = isStudent && user != null
        ? '/api/v1/projects/$projectId/students/${user.id}/result'
        : '/api/v1/projects/$projectId/result';
    final historyPath = isStudent && user != null
        ? '/api/v1/projects/$projectId/students/${user.id}/result/history?page=1&pageSize=20'
        : '/api/v1/projects/$projectId/result/history?page=1&pageSize=20';

    try {
      final result = await auth.getJson(resultPath);
      final rawHistory = await auth
          .request(historyPath)
          .catchError((_) => null);
      final history = rawHistory is List
          ? recordsOf(rawHistory)
          : rawHistory is Json && rawHistory['items'] is List
          ? recordsOf(rawHistory['items'])
          : const <Json>[];
      return (
        published: true,
        unpublishedNotice: null,
        result: result,
        history: history,
      );
    } on ApiException catch (e) {
      if (e.statusCode == 404 ||
          (e.statusCode == 403 && e.errorCode == 'RESULT_NOT_PUBLISHED')) {
        return (
          published: false,
          unpublishedNotice: e.errorCode == 'RESULT_NOT_PUBLISHED'
              ? e.message
              : 'Kết quả học phần chưa được công bố chính thức.',
          result: null,
          history: const <Json>[],
        );
      }
      rethrow;
    }
  }

  num? _scoreOf(Json data, List<String> keys) {
    for (final key in keys) {
      final v = data[key];
      if (v is num) return v;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kết quả học phần (POL-01)')),
    body: RemotePage<_ResultData>(
      title: 'Kết quả học phần',
      showHeading: false,
      load: _load,
      content: (context, data, refresh) {
        if (!data.published || data.result == null) {
          return [
            Surface(
              accentColor: AppColors.info,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.lock_clock_outlined, color: AppColors.info),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Chưa công bố kết quả chính thức',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    data.unpublishedNotice ?? 'Kết quả học phần chưa được công bố chính thức. Điểm dự kiến hoặc điểm nháp không được hiển thị trước thời điểm ban hành.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const Key('open-appeals-btn'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => AppealsTrackingScreen(
                    auth: auth,
                    projectId: projectId,
                    onChanged: onChanged,
                  ),
                ),
              ),
              icon: const Icon(Icons.rate_review_outlined),
              label: const Text('Theo dõi cửa sổ & yêu cầu phúc khảo'),
            ),
          ];
        }

        final r = data.result!;
        final outcome = textOf(r, 'outcome', 'PUBLISHED').toUpperCase();
        final isPass = outcome == 'PASS' || outcome == 'PASSED';
        final isAbsent =
            r['defenseAbsent'] == true ||
            r['isDefenseAbsent'] == true ||
            outcome == 'DEFENSE_ABSENT';
        final totalScore = _scoreOf(r, const [
          'finalScore',
          'totalScore',
          'weightedTotalScore',
        ]);
        final threshold = _scoreOf(r, const ['passThreshold']) ?? 5.0;
        final processScore = _scoreOf(r, const [
          'processScore',
          'individualProcessScore',
          'processComponentScore',
        ]);
        final coldScore = _scoreOf(r, const [
          'coldScore',
          'coldEvaluationScore',
          'coldComponentScore',
        ]);
        final defenseScore = _scoreOf(r, const [
          'defenseScore',
          'councilDefenseScore',
          'defenseComponentScore',
        ]);
        final hasFloorFailure = [
          processScore,
          coldScore,
          defenseScore,
        ].any((s) => s != null && s < 4.0);
        final qd05Warning =
            r['qd05Warning'] == true ||
            r['requiresRetake'] == true ||
            outcome == 'FAIL' ||
            outcome == 'FAILED' ||
            isAbsent ||
            hasFloorFailure;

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
                      'KẾT QUẢ CHÍNH THỨC',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: AppColors.amber,
                      ),
                    ),
                    StatusBadge(
                      isPass
                          ? 'Đạt'
                          : isAbsent
                          ? 'Vắng bảo vệ'
                          : outcome == 'FAIL' || outcome == 'FAILED'
                          ? 'Chưa đạt'
                          : statusText(outcome),
                      tone: isPass ? StatusTone.success : StatusTone.danger,
                    ),
                    StatusBadge(
                      'v${r['version'] ?? r['versionNumber'] ?? 1}',
                      tone: StatusTone.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  totalScore != null ? totalScore.toStringAsFixed(2) : '—',
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: AppColors.onNavy,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Ngưỡng đạt: ${threshold.toStringAsFixed(2)} · Công bố: ${displayDate(r['publishedAt'])}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.onNavyMuted,
                  ),
                ),
              ],
            ),
          ),
          if (isAbsent) ...[
            const SizedBox(height: 12),
            const AttentionBanner(
              title: 'Vắng mặt bảo vệ (DEFENSE_ABSENT)',
              message: 'Hồ sơ ghi nhận vắng mặt phiên bảo vệ chính thức. Vui lòng xem quy định học vụ và thời hạn phúc khảo của bộ môn.',
              icon: Icons.event_busy_outlined,
            ),
          ],
          if (qd05Warning && !isAbsent) ...[
            const SizedBox(height: 12),
            AttentionBanner(
              title: hasFloorFailure
                  ? 'Có điểm thành phần dưới mức liệt 4.00 (POL-01)'
                  : 'Lưu ý quy chế học vụ (QD-05)',
              message: hasFloorFailure
                  ? 'Theo quy định POL-01, điểm thành phần dưới 4.00 không đạt điều kiện qua học phần.'
                  : 'Kết quả chưa đạt ngưỡng qua môn. Bạn có thể kiểm tra cửa sổ phúc khảo bên dưới.',
              icon: Icons.warning_amber_rounded,
            ),
          ],
          const SizedBox(height: 18),
          const SectionHeader('Chi tiết điểm thành phần (POL-01)'),
          const SizedBox(height: 10),
          _ComponentScoreCard(
            label: 'Điểm quá trình (20%)',
            score: processScore,
            subtitle: 'Đánh giá tiến trình G1–G3 từ GVHD Chính',
          ),
          _ComponentScoreCard(
            label: 'Điểm hồ sơ / Cold (25%)',
            score: coldScore,
            subtitle: 'Thẩm định gói bàn giao sau khóa Final',
          ),
          _ComponentScoreCard(
            label: 'Điểm Hội đồng bảo vệ (55%)',
            score: defenseScore,
            subtitle: isAbsent
                ? 'Ghi nhận vắng mặt bảo vệ'
                : 'Kết quả bảo vệ trước hội đồng',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('open-appeals-btn'),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => AppealsTrackingScreen(
                    auth: auth,
                    projectId: projectId,
                    onChanged: onChanged,
                  ),
                ),
              );
              await refresh();
            },
            icon: const Icon(Icons.rate_review_outlined),
            label: const Text('Phúc khảo & yêu cầu điều chỉnh điểm'),
          ),
          if (data.history.isNotEmpty) ...[
            const SizedBox(height: 22),
            SectionHeader(
              'Lịch sử phiên bản kết quả',
              trailing: StatusBadge('${data.history.length} bản'),
            ),
            const SizedBox(height: 10),
            for (final v in data.history)
              RecordTile(
                title: 'Phiên bản v${v['version'] ?? v['versionNumber'] ?? 1}',
                icon: Icons.history_edu_outlined,
                badge: statusText(v['outcome'] ?? v['status']),
                badgeTone: StatusBadge.toneForStatus(
                  (v['outcome'] ?? v['status']) as String?,
                ),
                subtitle: [
                  if (v['totalScore'] != null || v['finalScore'] != null)
                    'Điểm tổng: ${v['finalScore'] ?? v['totalScore']}',
                  'Công bố: ${displayDate(v['publishedAt'] ?? v['createdAt'])}',
                  if (textOf(v, 'reason', '').isNotEmpty)
                    'Lý do: ${textOf(v, 'reason')}',
                ].join('\n'),
              ),
          ],
        ];
      },
    ),
  );
}

class _ComponentScoreCard extends StatelessWidget {
  const _ComponentScoreCard({
    required this.label,
    required this.score,
    required this.subtitle,
  });

  final String label;
  final num? score;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final floorFail = score != null && score! < 4.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        accentColor: floorFail ? AppColors.danger : AppColors.teal,
        borderColor: floorFail ? AppColors.dangerBorder : AppColors.border,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                    ),
                  ),
                  if (floorFail) ...[
                    const SizedBox(height: 6),
                    const StatusBadge(
                      'Dưới điểm liệt 4.00',
                      tone: StatusTone.danger,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              score != null ? score!.toStringAsFixed(2) : '—',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: floorFail ? AppColors.danger : AppColors.navy,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
