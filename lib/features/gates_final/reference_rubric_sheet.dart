import 'package:material_ui/material_ui.dart';

import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

/// Opens the V5.2 read-only Reference Rubric sheet (`GET /api/v1/rubrics/reference?projectId=`).
/// Strictly displays reference criteria without any score inputs or grading controls.
Future<void> showReferenceRubricSheet(
  BuildContext context, {
  required AuthController auth,
  required int projectId,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => _ReferenceRubricSheet(auth: auth, projectId: projectId),
);

class _ReferenceRubricSheet extends StatefulWidget {
  const _ReferenceRubricSheet({required this.auth, required this.projectId});

  final AuthController auth;
  final int projectId;

  @override
  State<_ReferenceRubricSheet> createState() => _ReferenceRubricSheetState();
}

class _ReferenceRubricSheetState extends State<_ReferenceRubricSheet> {
  bool _loading = true;
  String? _error;
  List<Json> _rubrics = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.auth.request(
        '/api/v1/rubrics/reference?projectId=${widget.projectId}',
      );
      final items = raw is List
          ? recordsOf(raw)
          : raw is Json && raw['items'] is List
          ? recordsOf(raw['items'])
          : const <Json>[];
      if (!mounted) return;
      setState(() {
        _rubrics = items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = errorText(error);
        _loading = false;
      });
    }
  }

  String _formatNumber(Object? value) {
    if (value is int) return '$value';
    if (value is num) {
      final d = value.toDouble();
      return d == d.roundToDouble() ? '${d.round()}' : d.toStringAsFixed(1);
    }
    return '—';
  }

  @override
  Widget build(BuildContext context) => KeyboardSafeSheet(
    title: 'Rubric tham khảo',
    maxHeightFraction: 0.88,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FeedbackBanner(
          'Chỉ dùng tham khảo tiêu chí đánh giá của Khoa.',
          tone: StatusTone.info,
        ),
        const SizedBox(height: 12),
        if (_loading)
          const ShimmerSkeleton(itemCount: 3, includeHero: false)
        else if (_error != null)
          Notice(_error!, retry: _load)
        else if (_rubrics.isEmpty)
          const EmptyStateCard(
            key: Key('reference-rubric-empty'),
            icon: Icons.rule_folder_outlined,
            tone: StatusTone.info,
            title: 'Chưa có Rubric tham khảo được công bố cho đồ án này.',
            subtitle: 'Bộ môn sẽ công bố bảng tiêu chí tham khảo tương ứng với chuyên ngành đồ án.',
          )
        else
          for (final rubric in _rubrics)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _RubricCard(rubric: rubric, formatNumber: _formatNumber),
            ),
      ],
    ),
  );
}

class _RubricCard extends StatelessWidget {
  const _RubricCard({required this.rubric, required this.formatNumber});

  final Json rubric;
  final String Function(Object?) formatNumber;

  @override
  Widget build(BuildContext context) {
    final name = textOf(rubric, 'name', 'Bảng tiêu chí tham khảo');
    final description = textOf(rubric, 'description', '');
    final status = textOf(rubric, 'status', '');
    final rawCriteria = rubric['criteria'] is List
        ? recordsOf(rubric['criteria'])
        : const <Json>[];
    final criteria = [...rawCriteria]
      ..sort(
        (a, b) => ((a['sortOrder'] as num?)?.toInt() ?? 0).compareTo(
          (b['sortOrder'] as num?)?.toInt() ?? 0,
        ),
      );

    return Surface(
      key: Key('reference-rubric-${rubric['id'] ?? name}'),
      accentColor: AppColors.info,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(name, style: Theme.of(context).textTheme.titleMedium),
              if (status.isNotEmpty)
                StatusBadge(
                  statusText(status),
                  tone: StatusBadge.toneForStatus(status),
                ),
            ],
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              description,
              style: const TextStyle(
                fontSize: 13,
                height: 1.45,
                color: AppColors.textSoft,
              ),
            ),
          ],
          if (criteria.isEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'Chưa có tiêu chí chi tiết trong bảng rubric này.',
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
          ] else ...[
            const SizedBox(height: 10),
            for (var i = 0; i < criteria.length; i++)
              Container(
                width: double.infinity,
                margin: EdgeInsets.only(
                  bottom: i == criteria.length - 1 ? 0 : 8,
                ),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${i + 1}. ${textOf(criteria[i], 'name', 'Tiêu chí')}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    if (textOf(criteria[i], 'description', '').isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        textOf(criteria[i], 'description', ''),
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: AppColors.textSoft,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (criteria[i]['weightPercent'] != null)
                          StatusBadge(
                            'Trọng số ${formatNumber(criteria[i]['weightPercent'])}%',
                            tone: StatusTone.primary,
                          ),
                        if (criteria[i]['maxScore'] != null)
                          StatusBadge(
                            'Mức tối đa ${formatNumber(criteria[i]['maxScore'])}',
                            tone: StatusTone.neutral,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
