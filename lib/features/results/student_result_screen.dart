import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/network/v4_error_mapper.dart';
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

/// Unified POL-01 Official Published Result screen (N6 safe: zero draft/Cold scores on 403/404).
/// Reads authoritative `breakdown.components[]`, `breakdown.publishedFeedback[]`, `warnings[]`,
/// and `outcomeDetail` from BE `StudentResultDto`/`ProjectResultDto` with safe fallback.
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
      final isExplicitlyUnpublished =
          result['published'] == false || result['isPublished'] == false;
      if (isExplicitlyUnpublished) {
        return (
          published: false,
          unpublishedNotice: 'Đồ án chưa có kết quả được công bố chính thức. Điểm dự kiến hoặc điểm nháp không được hiển thị trước thời điểm ban hành.',
          result: null,
          history: const <Json>[],
        );
      }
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
      final unpublishedCode =
          e.errorCode == 'RESULT_NOT_PUBLISHED' ||
          e.errorCode == 'STUDENT_RESULT_NOT_PUBLISHED';
      if (e.statusCode == 404 || (e.statusCode == 403 && unpublishedCode)) {
        return (
          published: false,
          unpublishedNotice: 'Đồ án chưa có kết quả được công bố chính thức. Khi Hội đồng và Bộ môn hoàn tất phê duyệt, điểm và chi tiết thành phần sẽ hiển thị tại đây.',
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

  List<_ScoreComponentView> _extractComponents(Json r, bool isAbsent) {
    final breakdown = r['breakdown'] is Map
        ? objectOf(r['breakdown'])
        : const <String, dynamic>{};
    final rawComponents = breakdown['components'] is List
        ? recordsOf(breakdown['components'])
        : r['components'] is List
        ? recordsOf(r['components'])
        : const <Json>[];

    if (rawComponents.isNotEmpty) {
      return [
        for (final c in rawComponents)
          _ScoreComponentView(
            label: [
              textOf(c, 'name', textOf(c, 'stage', 'Thành phần điểm')),
              if (c['weightPercent'] is num)
                '(${(c['weightPercent'] as num).toStringAsFixed(0)}%)',
            ].join(' '),
            score: c['score'] is num ? c['score'] as num : null,
            subtitle: [
              if (textOf(c, 'stage', '').isNotEmpty)
                'Giai đoạn: ${textOf(c, 'stage')}',
              if (c['finalizedEvaluators'] is num &&
                  c['requiredEvaluators'] is num)
                'Giám khảo đã chốt: ${c['finalizedEvaluators']}/${c['requiredEvaluators']}',
            ].join(' · '),
          ),
      ];
    }

    // Legacy fallback if payload carries flat top-level scores (POL-01 weights: 20/30/50).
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
    return [
      _ScoreComponentView(
        label: 'Điểm quá trình (20%)',
        score: processScore,
        subtitle: 'Đánh giá tiến trình G1–G3 từ GVHD Chính',
      ),
      _ScoreComponentView(
        label: 'Điểm hồ sơ / Cold (30%)',
        score: coldScore,
        subtitle: 'Thẩm định gói bàn giao sau khóa Final',
      ),
      _ScoreComponentView(
        label: 'Điểm Hội đồng bảo vệ (50%)',
        score: defenseScore,
        subtitle: isAbsent
            ? 'Ghi nhận vắng mặt bảo vệ'
            : 'Kết quả bảo vệ trước hội đồng',
      ),
    ];
  }

  List<Json> _extractFeedback(Json r) {
    final breakdown = r['breakdown'] is Map
        ? objectOf(r['breakdown'])
        : const <String, dynamic>{};
    final raw = breakdown['publishedFeedback'] ?? r['publishedFeedback'];
    if (raw is List) {
      return raw
          .map((item) {
            if (item is Json) return item;
            if (item is String && item.trim().isNotEmpty) {
              return <String, dynamic>{'comment': item.trim()};
            }
            return null;
          })
          .whereType<Json>()
          .toList();
    }
    return const <Json>[];
  }

  List<String> _extractWarnings(Json r) {
    final raw = r['warnings'];
    if (raw is! List) return const [];
    return raw
        .map((w) {
          if (w is String) {
            return mapV4ErrorCode(w.trim().toUpperCase()) ?? w.trim();
          }
          if (w is Json) {
            final code = textOf(w, 'code', '').toUpperCase();
            return mapV4ErrorCode(code.isEmpty ? null : code) ??
                textOf(w, 'message', '');
          }
          return '';
        })
        .where((s) => s.isNotEmpty)
        .toList();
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
                    data.unpublishedNotice ?? 'Đồ án chưa có kết quả được công bố chính thức. Điểm dự kiến hoặc điểm nháp không được hiển thị trước thời điểm ban hành.',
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
        final breakdown = r['breakdown'] is Map
            ? objectOf(r['breakdown'])
            : const <String, dynamic>{};
        final outcome = textOf(r, 'outcome', 'PUBLISHED').toUpperCase();
        final outcomeDetail = textOf(r, 'outcomeDetail', '');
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
        final components = _extractComponents(r, isAbsent);
        final feedbacks = _extractFeedback(r);
        final warnings = _extractWarnings(r);
        final hasFloorFailure = components.any(
          (c) => c.score != null && c.score! < 4.0,
        );
        final qd05Warning =
            r['qd05Warning'] == true ||
            r['requiresRetake'] == true ||
            outcome == 'FAIL' ||
            outcome == 'FAILED' ||
            isAbsent ||
            hasFloorFailure;
        final schemeName = textOf(breakdown, 'schemeName', '');
        final commonScore = breakdown['commonScore'] is num
            ? breakdown['commonScore'] as num
            : null;
        final majorAggregate = breakdown['majorAggregate'] is num
            ? breakdown['majorAggregate'] as num
            : null;

        return [
          if (breakdown['isDemo'] == true) ...[
            const AttentionBanner(
              title: 'Biểu điểm thử nghiệm (DEMO)',
              message: 'Kết quả này sử dụng biểu điểm thử nghiệm (DEMO), không phải kết quả chính thức.',
              icon: Icons.science_outlined,
            ),
            const SizedBox(height: 14),
          ],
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
                    fontSize: 36,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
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
                if (schemeName.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    schemeName,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.onNavyMuted,
                    ),
                  ),
                ],
                if (commonScore != null || majorAggregate != null) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      if (commonScore != null)
                        HeroMetricPill(
                          label: 'Phần Chung (40%)',
                          value: commonScore.toStringAsFixed(2),
                        ),
                      if (majorAggregate != null)
                        HeroMetricPill(
                          label: 'Chuyên ngành (40%)',
                          value: majorAggregate.toStringAsFixed(2),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (isAbsent) ...[
            const SizedBox(height: 12),
            AttentionBanner(
              title: 'Vắng mặt bảo vệ (DEFENSE_ABSENT)',
              message: outcomeDetail.isNotEmpty ? outcomeDetail : 'Hồ sơ ghi nhận vắng mặt phiên bảo vệ chính thức. Vui lòng xem quy định học vụ và thời hạn phúc khảo của bộ môn.',
              icon: Icons.event_busy_outlined,
            ),
          ],
          if (qd05Warning && !isAbsent) ...[
            const SizedBox(height: 12),
            AttentionBanner(
              title: hasFloorFailure
                  ? 'Cảnh báo POL-01: Điểm thành phần dưới mức liệt (< 4.00)'
                  : 'Lưu ý quy chế học vụ (QD-05)',
              message: outcomeDetail.isNotEmpty
                  ? outcomeDetail
                  : hasFloorFailure
                  ? 'Theo quy định POL-01, điểm thành phần dưới 4.00 không đạt điều kiện qua học phần.'
                  : 'Kết quả chưa đạt ngưỡng qua môn. Bạn có thể kiểm tra cửa sổ phúc khảo bên dưới.',
              icon: Icons.warning_amber_rounded,
            ),
          ],
          for (final w in warnings) ...[
            const SizedBox(height: 10),
            AttentionBanner(
              title: 'Cảnh báo quy chế',
              message: w,
              icon: Icons.info_outline,
            ),
          ],
          const SizedBox(height: 18),
          const SectionHeader('Chi tiết điểm thành phần (POL-01)'),
          const SizedBox(height: 10),
          for (final c in components)
            _ComponentScoreCard(
              label: c.label,
              score: c.score,
              subtitle: c.subtitle,
            ),
          if (feedbacks.isNotEmpty) ...[
            const SizedBox(height: 18),
            SectionHeader(
              'Nhận xét đã công bố từ Hội đồng',
              trailing: StatusBadge('${feedbacks.length}'),
            ),
            const SizedBox(height: 10),
            for (final fb in feedbacks)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Surface(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            textOf(
                              fb,
                              'evaluatorName',
                              textOf(fb, 'stage', 'Nhận xét đánh giá'),
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          if (textOf(fb, 'stage', '').isNotEmpty)
                            StatusBadge(
                              statusText(fb['stage']),
                              tone: StatusTone.info,
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SelectableBody(
                        textOf(
                          fb,
                          'comment',
                          textOf(fb, 'overallComment', textOf(fb, 'feedback')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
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
                  if (textOf(v, 'publishedByName', '').isNotEmpty)
                    'Công bố bởi: ${textOf(v, 'publishedByName')}',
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

class _ScoreComponentView {
  const _ScoreComponentView({
    required this.label,
    required this.score,
    required this.subtitle,
  });

  final String label;
  final num? score;
  final String subtitle;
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
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
    final scoreWidget = Text(
      score != null ? score!.toStringAsFixed(2) : '—',
      style: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: floorFail ? AppColors.danger : AppColors.navy,
      ),
    );
    final infoColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
        ],
        if (floorFail) ...[
          const SizedBox(height: 6),
          const StatusBadge('Dưới điểm liệt 4.00', tone: StatusTone.danger),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        accentColor: floorFail ? AppColors.danger : AppColors.teal,
        borderColor: floorFail ? AppColors.dangerBorder : AppColors.border,
        padding: const EdgeInsets.all(14),
        child: largeText
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [infoColumn, const SizedBox(height: 8), scoreWidget],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: infoColumn),
                  const SizedBox(width: 12),
                  scoreWidget,
                ],
              ),
      ),
    );
  }
}
