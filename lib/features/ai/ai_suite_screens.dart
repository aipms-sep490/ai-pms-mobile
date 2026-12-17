import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

const _suiteTimeout = Duration(seconds: 90);

/// Interactive AI Defense Mock Q&A & Answer Evaluator backed by
/// `/api/v1/ai-suite/projects/{id}/defense/mock-questions` and `/evaluate-answer`.
class DefenseMockScreen extends StatefulWidget {
  const DefenseMockScreen({
    super.key,
    required this.auth,
    required this.projectId,
  });

  final AuthController auth;
  final int projectId;

  @override
  State<DefenseMockScreen> createState() => _DefenseMockScreenState();
}

class _DefenseMockScreenState extends State<DefenseMockScreen> {
  final _topicCtrl = TextEditingController();
  final _answerCtrls = <String, TextEditingController>{};
  final _evaluations = <String, Json>{};
  final _revealedOutlines = <String>{};

  String _roleFocus = 'ALL';
  int _questionCount = 6;
  int _activeQuestionIndex = 0;
  bool _showAllQuestions = false;
  bool _loading = true;
  bool _generating = false;
  String? _evaluatingId;
  Json? _mock;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadLatest();
  }

  @override
  void dispose() {
    _topicCtrl.dispose();
    for (final c in _answerCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(String id) =>
      _answerCtrls.putIfAbsent(id, TextEditingController.new);

  Future<void> _loadLatest() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.auth.request(
        '/api/v1/ai-suite/projects/${widget.projectId}/defense/mock-questions/latest',
      );
      if (!mounted) return;
      setState(() {
        _mock = raw is Map ? objectOf(raw) : null;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        if (error is ApiException && error.statusCode == 404) {
          setState(() {
            _mock = null;
            _loading = false;
          });
          return;
        }
        setState(() {
          _error = errorText(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _generate() async {
    if (_generating || _evaluatingId != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final result = objectOf(
        await widget.auth.request(
          '/api/v1/ai-suite/projects/${widget.projectId}/defense/mock-questions',
          method: 'POST',
          body: {
            'roleFocus': _roleFocus,
            'questionCount': _questionCount,
            if (_topicCtrl.text.trim().isNotEmpty)
              'focusTopic': _topicCtrl.text.trim(),
          },
          requestTimeout: _suiteTimeout,
        ),
      );
      if (!mounted) return;
      for (final ctrl in _answerCtrls.values) {
        ctrl.dispose();
      }
      _answerCtrls.clear();
      setState(() {
        _mock = result;
        _activeQuestionIndex = 0;
        _evaluations.clear();
        _revealedOutlines.clear();
      });
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _evaluate(Json question) async {
    final qId = textOf(question, 'id', textOf(question, 'question'));
    final answer = _controllerFor(qId).text.trim();
    if (_generating || _evaluatingId != null) return;
    if (answer.isEmpty) {
      setState(() {
        _error =
            'Hãy nhập câu trả lời thử của bạn trước khi nhận góp ý luyện tập.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _evaluatingId = qId;
      _error = null;
    });
    try {
      final eval = objectOf(
        await widget.auth.request(
          '/api/v1/ai-suite/projects/${widget.projectId}/defense/evaluate-answer',
          method: 'POST',
          body: {
            'question': textOf(question, 'question'),
            'studentAnswer': answer,
            'committeeRole': question['committeeRole'],
            'suggestedOutline': question['suggestedAnswerOutline'],
          },
          requestTimeout: _suiteTimeout,
        ),
      );
      if (!mounted) return;
      setState(() => _evaluations[qId] = eval);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _evaluatingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final questions = _mock != null && _mock!['questions'] is List
        ? recordsOf(_mock!['questions'])
        : const <Json>[];
    final weakSpots = _mock != null && _mock!['weakSpots'] is List
        ? (_mock!['weakSpots'] as List).whereType<String>().toList()
        : const <String>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Luyện bảo vệ thử (AI)')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              children: [
                if (_error != null) ...[
                  Notice(_error!, retry: _generating ? null : _loadLatest),
                  const SizedBox(height: 14),
                ],
                NavyHeroCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'MÔ PHỎNG HỘI ĐỒNG BẢO VỆ',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.9,
                          color: AppColors.amber,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Luyện phản biện & nhận góp ý',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: AppColors.onNavy,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'AI sinh bộ câu hỏi sát đồ án theo vai trò hội đồng và gợi ý cải thiện lập luận (chỉ mang tính luyện tập, không phải điểm chính thức).',
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: AppColors.onNavyMuted,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        key: const Key('defense-mock-generate-btn'),
                        onPressed: _generating ? null : _generate,
                        icon: _generating
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.onNavy,
                                ),
                              )
                            : const Icon(Icons.auto_awesome_outlined, size: 18),
                        label: Text(
                          _generating
                              ? 'Đang tạo bộ câu hỏi…'
                              : _mock == null
                              ? 'Tạo bộ câu hỏi phản biện'
                              : 'Tạo bộ câu hỏi mới',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                FormSectionCard(
                  title: 'Tùy chỉnh góc hỏi hội đồng',
                  icon: Icons.tune,
                  children: [
                    HorizontalChoices(
                      children: [
                        for (final entry in const {
                          'ALL': 'Tất cả vai trò',
                          'CHAIR': 'Chủ tịch',
                          'REVIEWER': 'Phản biện',
                          'SECRETARY': 'Thư ký',
                          'INDUSTRY': 'Doanh nghiệp',
                        }.entries)
                          ChoiceChip(
                            label: Text(entry.value),
                            selected: _roleFocus == entry.key,
                            onSelected: _generating
                                ? null
                                : (_) => setState(() => _roleFocus = entry.key),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    HorizontalChoices(
                      children: [
                        for (final count in const [3, 6, 10])
                          ChoiceChip(
                            label: Text('$count câu hỏi'),
                            selected: _questionCount == count,
                            onSelected: _generating
                                ? null
                                : (_) => setState(() => _questionCount = count),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _topicCtrl,
                      enabled: !_generating,
                      decoration: const InputDecoration(
                        labelText: 'Chủ đề trọng tâm (không bắt buộc)',
                        hintText: 'Ví dụ: Kiến trúc DB, bảo mật JWT, AI RAG…',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_loading)
                  const Center(
                    child: AipmsFoxLoader(
                      variant: FoxLoaderVariant.inline,
                      title: 'Đợi AI-PMS một xíu nhé!',
                      subtitle: 'Đang chuẩn bị bộ câu hỏi luyện bảo vệ…',
                    ),
                  )
                else if (_mock == null)
                  const EmptyStateCard(
                    icon: Icons.record_voice_over_outlined,
                    tone: StatusTone.primary,
                    title: 'Chưa có bộ câu hỏi luyện bảo vệ.',
                    subtitle: 'Nhấn "Tạo bộ câu hỏi phản biện" phía trên để AI tạo bộ câu hỏi thực tế cho đồ án của bạn.',
                  )
                else ...[
                  Surface(
                    accentColor: AppColors.info,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          humanizeDisplayText(
                            textOf(_mock!, 'headline', 'Đánh giá sẵn sàng'),
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        SelectableBody(
                          humanizeDisplayText(
                            textOf(_mock!, 'readinessAssessment', ''),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (weakSpots.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _NumberedAlertListCard(
                      title: 'Điểm yếu hội đồng có thể xoáy sâu',
                      icon: Icons.warning_amber_rounded,
                      items: weakSpots.map(humanizeDisplayText).toList(),
                    ),
                  ],
                  const SizedBox(height: 14),
                  const AcademicNotice(
                    tone: NoticeTone.info,
                    message: 'Đây là công cụ luyện tập phản biện cùng AI, không phải kết quả chấm điểm chính thức của hội đồng.',
                  ),
                  const SizedBox(height: 16),
                  SectionHeader(
                    'Bộ câu hỏi phản biện',
                    icon: Icons.quiz_outlined,
                    trailing: questions.length > 1
                        ? TextButton(
                            onPressed: () => setState(
                              () => _showAllQuestions = !_showAllQuestions,
                            ),
                            child: Text(
                              _showAllQuestions ? 'Xem từng câu' : 'Xem tất cả',
                            ),
                          )
                        : StatusBadge('${questions.length}'),
                  ),
                  const SizedBox(height: 10),
                  if (questions.isNotEmpty && !_showAllQuestions) ...[
                    Builder(
                      builder: (_) {
                        final safeIdx = _activeQuestionIndex.clamp(
                          0,
                          questions.length - 1,
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                StatusBadge(
                                  'Câu ${safeIdx + 1}/${questions.length}',
                                  tone: StatusTone.primary,
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OutlinedButton(
                                      onPressed: safeIdx > 0
                                          ? () => setState(
                                              () => _activeQuestionIndex =
                                                  safeIdx - 1,
                                            )
                                          : null,
                                      child: const Text('Trước'),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton(
                                      onPressed: safeIdx < questions.length - 1
                                          ? () => setState(
                                              () => _activeQuestionIndex =
                                                  safeIdx + 1,
                                            )
                                          : null,
                                      child: const Text('Câu tiếp'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            _buildQuestionCard(questions[safeIdx], safeIdx),
                          ],
                        );
                      },
                    ),
                  ] else
                    for (var i = 0; i < questions.length; i++)
                      _buildQuestionCard(questions[i], i),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuestionCard(Json q, int index) {
    final qId = textOf(q, 'id', textOf(q, 'question'));
    final difficulty = textOf(q, 'difficulty', 'MEDIUM').toUpperCase();
    final role = textOf(q, 'committeeRole', '');
    final category = textOf(q, 'category', '');
    final revealed = _revealedOutlines.contains(qId);
    final eval = _evaluations[qId];
    final keyPoints = q['keyPointsToMention'] is List
        ? (q['keyPointsToMention'] as List).whereType<String>().toList()
        : const <String>[];

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Surface(
        accentColor: difficulty == 'HARD'
            ? AppColors.danger
            : difficulty == 'EASY'
            ? AppColors.success
            : AppColors.primary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusBadge('Câu ${index + 1}', tone: StatusTone.primary),
                if (role.isNotEmpty)
                  StatusBadge(_committeeRoleLabel(role), tone: StatusTone.info),
                StatusBadge(
                  _difficultyLabel(difficulty),
                  tone: difficulty == 'HARD'
                      ? StatusTone.danger
                      : difficulty == 'EASY'
                      ? StatusTone.success
                      : StatusTone.warning,
                ),
                if (category.isNotEmpty)
                  StatusBadge(humanizeDefenseCategory(category)),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              textOf(q, 'question'),
              style: const TextStyle(
                fontSize: 15.5,
                height: 1.4,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            if (textOf(q, 'targetStudentName', '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Gợi ý hỏi: ${q['targetStudentName']}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: Key('defense-answer-input-$index'),
              controller: _controllerFor(qId),
              enabled: _evaluatingId != qId,
              minLines: 2,
              maxLines: 5,
              maxLength: 2000,
              decoration: const InputDecoration(
                labelText: 'Câu trả lời thử của bạn',
                hintText: 'Trình bày ngắn gọn lập luận và dẫn chứng…',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: Key('defense-eval-btn-$index'),
                  onPressed: _evaluatingId != null ? null : () => _evaluate(q),
                  icon: const Icon(Icons.fact_check_outlined, size: 18),
                  label: Text(
                    _evaluatingId == qId
                        ? 'Đang phân tích góp ý…'
                        : 'Nhận góp ý luyện tập',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => setState(() {
                    if (revealed) {
                      _revealedOutlines.remove(qId);
                    } else {
                      _revealedOutlines.add(qId);
                    }
                  }),
                  icon: Icon(
                    revealed
                        ? Icons.visibility_off_outlined
                        : Icons.lightbulb_outline,
                    size: 18,
                  ),
                  label: Text(revealed ? 'Ẩn gợi ý' : 'Xem dàn ý gợi ý'),
                ),
              ],
            ),
            if (revealed) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (textOf(q, 'whyAsked', '').isNotEmpty) ...[
                      const Text(
                        'Vì sao hội đồng hỏi:',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        q['whyAsked'] as String,
                        style: const TextStyle(fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                    ],
                    const Text(
                      'Dàn ý trả lời chuẩn:',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 2),
                    SelectableBody(textOf(q, 'suggestedAnswerOutline', '')),
                    if (keyPoints.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        keyPoints.map((k) => '• $k').join('\n'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSoft,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (eval != null) ...[
              const SizedBox(height: 12),
              _buildEvaluationBox(eval),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEvaluationBox(Json eval) {
    final rawScore = eval['score'] as num?;
    final score = rawScore?.toDouble();
    final verdict = textOf(eval, 'verdict', '').toUpperCase();
    final tone = verdict == 'STRONG'
        ? StatusTone.success
        : verdict == 'ADEQUATE'
        ? StatusTone.info
        : StatusTone.warning;
    final (fg, bg, border) = statusTonePalette(tone);
    final strengths = eval['strengths'] is List
        ? (eval['strengths'] as List).whereType<String>().toList()
        : const <String>[];
    final missing = eval['missingPoints'] is List
        ? (eval['missingPoints'] as List).whereType<String>().toList()
        : const <String>[];
    final improved = textOf(eval, 'improvedAnswerSample', '');
    final probe = textOf(eval, 'followUpProbe', '');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Góp ý luyện tập (tham khảo)',
                style: TextStyle(fontWeight: FontWeight.w700, color: fg),
              ),
              StatusBadge(
                score == null
                    ? _verdictLabel(verdict)
                    : '${score.round()}/100 · ${_verdictLabel(verdict)}',
                tone: tone,
              ),
            ],
          ),
          if (score != null) ...[
            const SizedBox(height: 8),
            ProgressBarRow(
              label: 'Mức thuyết phục',
              valueLabel: '${score.round()}%',
              progress: (score / 100).clamp(0.0, 1.0),
              color: fg,
            ),
          ],
          const SizedBox(height: 10),
          SelectableBody(textOf(eval, 'feedback')),
          if (strengths.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Điểm tốt:\n${strengths.map((s) => '• $s').join('\n')}',
              style: const TextStyle(fontSize: 13, color: AppColors.success),
            ),
          ],
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Cần bổ sung:\n${missing.map((m) => '• $m').join('\n')}',
              style: const TextStyle(fontSize: 13, color: AppColors.danger),
            ),
          ],
          if (improved.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'Câu trả lời mẫu nâng cao:',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 2),
            SelectableBody(improved),
          ],
          if (probe.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Câu hỏi xoáy tiếp theo: $probe',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.navy,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// AI Pre-flight Submission Checker backed by
/// `POST /api/v1/ai-suite/projects/{id}/submissions/preflight`.
class SubmissionPreflightScreen extends StatefulWidget {
  const SubmissionPreflightScreen({
    super.key,
    required this.auth,
    required this.projectId,
  });

  final AuthController auth;
  final int projectId;

  @override
  State<SubmissionPreflightScreen> createState() =>
      _SubmissionPreflightScreenState();
}

class _SubmissionPreflightScreenState extends State<SubmissionPreflightScreen> {
  String _target = 'FINAL_SUBMISSION';
  bool _running = false;
  Json? _result;
  String? _error;

  Future<void> _runCheck() async {
    if (_running) return;
    final activeTarget = _target;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final res = objectOf(
        await widget.auth.request(
          '/api/v1/ai-suite/projects/${widget.projectId}/submissions/preflight',
          method: 'POST',
          body: {'target': activeTarget},
          requestTimeout: _suiteTimeout,
        ),
      );
      if (mounted && _target == activeTarget) {
        setState(() => _result = res);
      }
    } catch (error) {
      if (mounted && _target == activeTarget) {
        setState(() => _error = errorText(error));
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final checks = _result != null && _result!['checks'] is List
        ? recordsOf(_result!['checks'])
        : const <Json>[];
    final fixes = _result != null && _result!['priorityFixes'] is List
        ? (_result!['priorityFixes'] as List).whereType<String>().toList()
        : const <String>[];
    final rawScore = _result?['readinessScore'] as num?;
    final score = rawScore?.toDouble();
    final verdict = textOf(_result ?? const {}, 'verdict', '').toUpperCase();
    final verdictTone = verdict == 'COMPLETE_SECTION' || verdict == 'READY'
        ? StatusTone.success
        : verdict == 'NOT_FOUND' || verdict == 'BLOCKING_ISSUES'
        ? StatusTone.danger
        : StatusTone.warning;

    return Scaffold(
      appBar: AppBar(title: const Text('Kiểm tra trước khi nộp (AI)')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              children: [
                HorizontalChoices(
                  children: [
                    for (final entry in const {
                      'FINAL_SUBMISSION': 'Nộp cuối kỳ',
                      'REVIEW_GATE': 'Chặng',
                    }.entries)
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: _target == entry.key,
                        onSelected: _running
                            ? null
                            : (_) {
                                if (_target == entry.key) return;
                                setState(() {
                                  _target = entry.key;
                                  _result = null;
                                  _error = null;
                                });
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_error != null) ...[
                  Notice(_error!, retry: _running ? null : _runCheck),
                  const SizedBox(height: 14),
                ],
                if (_running && _result == null)
                  const Center(
                    child: AipmsFoxLoader(
                      variant: FoxLoaderVariant.inline,
                      title: 'Đang rà soát hồ sơ trước khi nộp…',
                      subtitle: 'Octo-AI đang kiểm tra điều kiện Chặng, minh chứng và xác nhận bản cuối…',
                    ),
                  )
                else if (_result == null) ...[
                  NavyHeroCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Row(
                          children: [
                            OctoAiMascot(variant: OctoMascotVariant.badge),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'KIỂM TRA TIỀN NỘP · OCTO-AI',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.7,
                                  color: AppColors.amber,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Kiểm tra độ sẵn sàng trước khi nộp',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: AppColors.onNavy,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'AI rà soát sản phẩm bàn giao, biên bản họp, Chặng và điều kiện xác nhận để phát hiện lỗi chặn trước hạn.',
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            color: AppColors.onNavyMuted,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          key: const Key('preflight-run-btn'),
                          onPressed: _running ? null : _runCheck,
                          icon: const Icon(Icons.fact_check_outlined, size: 18),
                          label: const Text('Bắt đầu kiểm tra AI'),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  Builder(
                    builder: (context) {
                      final completeCount = checks.where((c) {
                        final s = textOf(c, 'status', '').toUpperCase();
                        return s == 'COMPLETE_SECTION' || s == 'PASS';
                      }).length;
                      final reviewCount = checks.where((c) {
                        final s = textOf(c, 'status', '').toUpperCase();
                        return s == 'NEEDS_REVIEW' || s == 'WARN';
                      }).length;
                      final missingCount = checks.where((c) {
                        final s = textOf(c, 'status', '').toUpperCase();
                        return s == 'NOT_FOUND' || s == 'FAIL';
                      }).length;
                      return NavyHeroCard(
                        accentColor: verdictTone == StatusTone.danger
                            ? AppColors.danger
                            : verdictTone == StatusTone.success
                            ? AppColors.teal
                            : AppColors.warning,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const OctoAiMascot(
                                  variant: OctoMascotVariant.badge,
                                ),
                                const Text(
                                  'KIỂM TRA TIỀN NỘP',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.7,
                                    color: AppColors.amber,
                                  ),
                                ),
                                StatusBadge(
                                  _preflightVerdictLabel(verdict),
                                  tone: verdictTone,
                                ),
                              ],
                            ),
                            if (score != null) ...[
                              const SizedBox(height: 12),
                              ProgressBarRow(
                                label: 'Mức độ đầy đủ hồ sơ',
                                valueLabel: '${score.round()}/100',
                                progress: (score / 100).clamp(0.0, 1.0),
                                color: verdictTone == StatusTone.danger
                                    ? AppColors.danger
                                    : AppColors.teal,
                                darkSurface: true,
                              ),
                            ],
                            if (checks.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  HeroMetricPill(
                                    label: 'Đầy đủ mục',
                                    value: '$completeCount',
                                    icon: Icons.check_circle_outline,
                                  ),
                                  HeroMetricPill(
                                    label: 'Cần rà soát',
                                    value: '$reviewCount',
                                    icon: Icons.warning_amber_rounded,
                                    highlight: reviewCount > 0,
                                  ),
                                  HeroMetricPill(
                                    label: 'Chưa thấy',
                                    value: '$missingCount',
                                    icon: Icons.block_outlined,
                                    highlight: missingCount > 0,
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 12),
                            Text(
                              humanizeDisplayText(textOf(_result!, 'summary')),
                              style: const TextStyle(
                                fontSize: 13.5,
                                height: 1.5,
                                color: AppColors.onNavyMuted,
                              ),
                            ),
                            const SizedBox(height: 14),
                            OutlinedButton.icon(
                              key: const Key('preflight-rerun-btn'),
                              style: navyHeroOutlinedButtonStyle(
                                fullWidth: true,
                              ),
                              onPressed: _running ? null : _runCheck,
                              icon: const Icon(Icons.refresh, size: 18),
                              label: Text(
                                _running
                                    ? 'Đang rà soát lại…'
                                    : 'Chạy lại kiểm tra',
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  if (fixes.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _NumberedAlertListCard(
                      title: 'Việc cần xử lý ưu tiên trước khi nộp',
                      icon: Icons.priority_high_rounded,
                      items: fixes.map(humanizeDisplayText).toList(),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SectionHeader(
                    'Danh sách hạng mục kiểm tra',
                    icon: Icons.fact_check_outlined,
                    trailing: StatusBadge('${checks.length}'),
                  ),
                  const SizedBox(height: 10),
                  for (final check in checks)
                    Builder(
                      builder: (context) {
                        final st = textOf(
                          check,
                          'status',
                          'NEEDS_REVIEW',
                        ).toUpperCase();
                        final isComplete =
                            st == 'COMPLETE_SECTION' || st == 'PASS';
                        final isMissing = st == 'NOT_FOUND' || st == 'FAIL';
                        final tone = isComplete
                            ? StatusTone.success
                            : isMissing
                            ? StatusTone.danger
                            : StatusTone.warning;
                        final fix = humanizeDisplayText(
                          textOf(check, 'fixSuggestion', ''),
                        );
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Surface(
                            padding: const EdgeInsets.all(14),
                            accentColor: statusTonePalette(tone).$1,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      humanizeDisplayText(
                                        textOf(check, 'item'),
                                      ),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.navy,
                                      ),
                                    ),
                                    StatusBadge(
                                      isComplete
                                          ? statusText('COMPLETE_SECTION')
                                          : isMissing
                                          ? statusText('NOT_FOUND')
                                          : statusText('NEEDS_REVIEW'),
                                      tone: tone,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  humanizeDisplayText(textOf(check, 'detail')),
                                  style: const TextStyle(
                                    color: AppColors.textSoft,
                                    height: 1.45,
                                  ),
                                ),
                                if (fix.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.primarySoft,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      'Gợi ý xử lý: $fix',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        height: 1.4,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                ],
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
    );
  }
}

/// Multi-dimensional Contribution Fairness + 4-week Activity Heatmap backed by
/// `/api/v1/ai-suite/projects/{id}/contributions/fairness` and
/// `/api/v1/projects/{id}/hub/contribution-heatmap`.
class ContributionFairnessScreen extends StatefulWidget {
  const ContributionFairnessScreen({
    super.key,
    required this.auth,
    required this.projectId,
  });

  final AuthController auth;
  final int projectId;

  @override
  State<ContributionFairnessScreen> createState() =>
      _ContributionFairnessScreenState();
}

class _ContributionFairnessScreenState
    extends State<ContributionFairnessScreen> {
  bool _loading = true;
  bool _analyzing = false;
  Json? _fairness;
  Json? _heatmap;
  String? _error;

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
    String? loadError;
    Future<Object?> optionalGet(String path) async {
      try {
        return await widget.auth.request(path);
      } catch (error) {
        if (error is ApiException &&
            (error.statusCode == 404 || error.statusCode == 403)) {
          return null;
        }
        loadError ??= errorText(error);
        return null;
      }
    }

    try {
      final results = await Future.wait<Object?>([
        optionalGet(
          '/api/v1/ai-suite/projects/${widget.projectId}/contributions/fairness/latest',
        ),
        optionalGet(
          '/api/v1/projects/${widget.projectId}/hub/contribution-heatmap?weeks=4',
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _fairness = results[0] is Map ? objectOf(results[0]) : null;
        _heatmap = results[1] is Map ? objectOf(results[1]) : null;
        _error = loadError;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = errorText(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _analyze() async {
    if (_analyzing) return;
    setState(() {
      _analyzing = true;
      _error = null;
    });
    try {
      final res = objectOf(
        await widget.auth.request(
          '/api/v1/ai-suite/projects/${widget.projectId}/contributions/fairness',
          method: 'POST',
          body: const {},
          requestTimeout: _suiteTimeout,
        ),
      );
      if (mounted) setState(() => _fairness = res);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = _fairness != null && _fairness!['members'] is List
        ? recordsOf(_fairness!['members'])
        : const <Json>[];
    final recs =
        _fairness != null && _fairness!['rebalanceRecommendations'] is List
        ? (_fairness!['rebalanceRecommendations'] as List)
              .whereType<String>()
              .toList()
        : const <String>[];
    final supQuestions =
        _fairness != null &&
            _fairness!['supervisorVerificationQuestions'] is List
        ? (_fairness!['supervisorVerificationQuestions'] as List)
              .whereType<String>()
              .toList()
        : const <String>[];
    final heatMembers = _heatmap != null && _heatmap!['members'] is List
        ? recordsOf(_heatmap!['members'])
        : const <Json>[];
    final rawBalance = _fairness?['balanceScore'] as num?;
    final balance = rawBalance?.toDouble();

    return Scaffold(
      appBar: AppBar(title: const Text('Công bằng đóng góp & Heatmap')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                children: [
                  if (_error != null) ...[
                    Notice(_error!, retry: _analyzing ? null : _load),
                    const SizedBox(height: 14),
                  ],
                  NavyHeroCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'PHÂN TÍCH ĐÓNG GÓP ĐA CHIỀU',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                            color: AppColors.amber,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _fairness == null
                              ? 'Đánh giá cân bằng công việc nhóm'
                              : textOf(_fairness!, 'headline'),
                          style: const TextStyle(
                            fontSize: 18.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.onNavy,
                          ),
                        ),
                        if (_fairness != null) ...[
                          if (balance != null) ...[
                            const SizedBox(height: 12),
                            ProgressBarRow(
                              label: 'Chỉ số cân bằng đóng góp',
                              valueLabel: '${balance.round()}/100',
                              progress: (balance / 100).clamp(0.0, 1.0),
                              color: balance >= 70
                                  ? AppColors.teal
                                  : balance >= 45
                                  ? AppColors.amber
                                  : AppColors.danger,
                              darkSurface: true,
                            ),
                          ],
                          const SizedBox(height: 8),
                          Text(
                            textOf(_fairness!, 'executiveSummary'),
                            style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.45,
                              color: AppColors.onNavyMuted,
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          key: const Key('fairness-analyze-btn'),
                          onPressed: _analyzing ? null : _analyze,
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _analyzing
                                ? 'Đang phân tích…'
                                : _fairness == null
                                ? 'Chạy phân tích đóng góp AI'
                                : 'Cập nhật phân tích mới',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_loading)
                    const SkeletonList(itemCount: 3)
                  else ...[
                    if (heatMembers.isNotEmpty) ...[
                      SectionHeader(
                        'Heatmap hoạt động ${_heatmap?['weeks'] ?? 4} tuần gần nhất',
                        icon: Icons.local_fire_department_outlined,
                        trailing: StatusBadge('${heatMembers.length} TV'),
                      ),
                      const SizedBox(height: 10),
                      for (final m in heatMembers) _buildHeatmapCard(m),
                      const SizedBox(height: 14),
                    ],
                    if (members.isNotEmpty) ...[
                      SectionHeader(
                        'Đánh giá AI theo thành viên',
                        icon: Icons.groups_outlined,
                        trailing: StatusBadge('${members.length}'),
                      ),
                      const SizedBox(height: 10),
                      for (final m in members) _buildFairnessMemberCard(m),
                    ] else if (heatMembers.isEmpty)
                      const EmptyStateCard(
                        icon: Icons.balance_outlined,
                        tone: StatusTone.primary,
                        title: 'Chưa có phân tích công bằng đóng góp.',
                        subtitle: 'Nhấn "Chạy phân tích đóng góp AI" để tổng hợp tín hiệu task, họp và đóng góp theo từng thành viên.',
                      ),
                    if (recs.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Surface(
                        accentColor: AppColors.primary,
                        child: ContentSection(
                          'Khuyến nghị cân bằng lại công việc',
                          recs.map((r) => '• $r').join('\n'),
                        ),
                      ),
                    ],
                    if (supQuestions.isNotEmpty &&
                        !(widget.auth.user?.isStudent ?? false)) ...[
                      const SizedBox(height: 14),
                      Surface(
                        accentColor: AppColors.info,
                        child: ContentSection(
                          'Câu hỏi xác minh cho giảng viên',
                          supQuestions.map((q) => '• $q').join('\n'),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeatmapCard(Json m) {
    final silent = m['isSilentMember'] == true;
    final counts = m['weeklyCounts'] is List
        ? (m['weeklyCounts'] as List)
              .whereType<num>()
              .map((n) => n.toInt())
              .toList()
        : const <int>[];
    final maxCount = counts.fold<int>(1, (acc, v) => v > acc ? v : acc);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        padding: const EdgeInsets.all(14),
        accentColor: silent ? AppColors.danger : AppColors.teal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InitialsAvatar(
                  name: textOf(m, 'fullName'),
                  size: 36,
                  highlighted: silent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        textOf(m, 'fullName'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      Text(
                        '${m['totalActions'] ?? 0} hoạt động${m['daysSinceLastActivity'] != null ? ' · Cách đây ${m['daysSinceLastActivity']} ngày' : ''}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                      if (silent) ...[
                        const SizedBox(height: 6),
                        const StatusBadge(
                          'Ít tương tác',
                          tone: StatusTone.danger,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (counts.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < counts.length; i++)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: counts[i] == 0
                            ? AppColors.surfaceMuted
                            : AppColors.teal.withAlpha(
                                (60 + (counts[i] / maxCount) * 160).round(),
                              ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        'T${i + 1}: ${counts[i]}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFairnessMemberCard(Json m) {
    final signal = textOf(m, 'signal', 'BALANCED').toUpperCase();
    final tone = switch (signal) {
      'BALANCED' => StatusTone.success,
      'OVERLOADED_BURNOUT' => StatusTone.warning,
      _ => StatusTone.danger,
    };
    final bullets = m['evidenceBullets'] is List
        ? (m['evidenceBullets'] as List).whereType<String>().toList()
        : const <String>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        padding: const EdgeInsets.all(14),
        accentColor: statusTonePalette(tone).$1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                InitialsAvatar(name: textOf(m, 'fullName'), size: 38),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        textOf(m, 'fullName'),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 4),
                      StatusBadge(_fairnessSignalLabel(signal), tone: tone),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Công việc: ${m['tasksCompleted'] ?? 0}/${m['tasksAssigned'] ?? 0} xong · ${m['tasksOverdue'] ?? 0} quá hạn · Họp: ${m['meetingsAttended'] ?? 0}',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textMuted,
              ),
            ),
            if (textOf(m, 'assessment', '').isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                m['assessment'] as String,
                style: const TextStyle(color: AppColors.textSoft),
              ),
            ],
            if (bullets.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                bullets.map((b) => '• $b').join('\n'),
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Reusable modal sheet displaying `POST /api/v1/ai-suite/projects/{id}/tasks/breakdown`
/// and returning selected criteria + priority back to `TaskEditorScreen`.
Future<Json?> showTaskBreakdownAiSheet(
  BuildContext context, {
  required AuthController auth,
  required int projectId,
  int? taskId,
  required String title,
  required String description,
  int? milestoneId,
}) async {
  try {
    final result = objectOf(
      await auth.request(
        '/api/v1/ai-suite/projects/$projectId/tasks/breakdown',
        method: 'POST',
        body: {
          'taskId': ?taskId,
          'title': title,
          if (description.isNotEmpty) 'description': description,
          'milestoneId': ?milestoneId,
        },
        requestTimeout: _suiteTimeout,
      ),
    );
    if (!context.mounted) return null;
    final criteria = result['criteria'] is List
        ? recordsOf(result['criteria'])
        : const <Json>[];
    final risks = result['potentialRisks'] is List
        ? (result['potentialRisks'] as List).whereType<String>().toList()
        : const <String>[];
    final assignees = result['recommendedAssignees'] is List
        ? recordsOf(result['recommendedAssignees'])
        : const <Json>[];

    final selectedIndices = <int>{for (var i = 0; i < criteria.length; i++) i};
    return await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheetContext, update) => KeyboardSafeSheet(
          title: 'Gợi ý chia nhỏ công việc (AI)',
          maxHeightFraction: 0.85,
          footer: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AcademicAction(
                key: const Key('task-breakdown-apply-btn'),
                label: 'Áp dụng tiêu chí & ưu tiên',
                intent: ActionIntent.confirm,
                onPressed: () {
                  final chosen = [
                    for (var i = 0; i < criteria.length; i++)
                      if (selectedIndices.contains(i)) criteria[i],
                  ];
                  Navigator.pop<Json>(sheetContext, {
                    ...result,
                    'criteria': chosen,
                  });
                },
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Đóng'),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (textOf(result, 'suggestedPriority', '').isNotEmpty)
                    StatusBadge(
                      'Ưu tiên: ${statusText(result['suggestedPriority'])}',
                      tone: StatusBadge.toneForStatus(
                        result['suggestedPriority'] as String?,
                      ),
                    ),
                  if (result['suggestedStoryPoints'] != null)
                    StatusBadge(
                      '${result['suggestedStoryPoints']} điểm',
                      tone: StatusTone.info,
                    ),
                ],
              ),
              if (textOf(result, 'implementationSummary', '').isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  result['implementationSummary'] as String,
                  style: const TextStyle(color: AppColors.textSoft),
                ),
              ],
              if (criteria.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Tiêu chí hoàn thành đề xuất (${selectedIndices.length}/${criteria.length}):',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 6),
                for (var i = 0; i < criteria.length; i++)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: selectedIndices.contains(i),
                    onChanged: (checked) => update(() {
                      if (checked == true) {
                        selectedIndices.add(i);
                      } else {
                        selectedIndices.remove(i);
                      }
                    }),
                    title: Text(
                      textOf(criteria[i], 'title'),
                      style: const TextStyle(color: AppColors.text),
                    ),
                  ),
              ],
              if (assignees.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Gợi ý người phụ trách:',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 6),
                for (final a in assignees)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '• ${textOf(a, 'fullName')} (${a['openTaskCount'] ?? 0} việc mở) — ${textOf(a, 'reason')}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSoft,
                      ),
                    ),
                  ),
              ],
              if (risks.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Rủi ro cần lưu ý:\n${risks.map((r) => '• $r').join('\n')}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.warning,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorText(error))));
    }
    return null;
  }
}

String _committeeRoleLabel(String raw) => switch (raw.toUpperCase()) {
  'CHAIR' => 'Chủ tịch',
  'REVIEWER' => 'Phản biện',
  'SECRETARY' => 'Thư ký',
  'INDUSTRY' => 'Doanh nghiệp',
  _ => raw,
};

String _difficultyLabel(String raw) => switch (raw.toUpperCase()) {
  'EASY' => 'Cơ bản',
  'HARD' => 'Khó',
  _ => 'Trung bình',
};

String _verdictLabel(String raw) => switch (raw.toUpperCase()) {
  'STRONG' => 'Thuyết phục',
  'ADEQUATE' => 'Đạt yêu cầu',
  _ => 'Cần cải thiện',
};

String _preflightVerdictLabel(String raw) => switch (raw.toUpperCase()) {
  'COMPLETE_SECTION' || 'READY' => statusText('COMPLETE_SECTION'),
  'NOT_FOUND' || 'BLOCKING_ISSUES' => statusText('NOT_FOUND'),
  _ => statusText('NEEDS_REVIEW'),
};

String _fairnessSignalLabel(String raw) => switch (raw.toUpperCase()) {
  'BALANCED' => 'Cân bằng',
  'OVERLOADED_BURNOUT' => 'Nguy cơ quá tải',
  'LOW_ENGAGEMENT_RISK' => 'Ít tham gia',
  'PEER_MISMATCH' => 'Lệch đánh giá chéo',
  _ => humanizeDisplayText(raw),
};

/// Clean numbered alert list replacing dense wall-of-text bullet blocks for
/// defense weaknesses and pre-flight priority fixes.
class _NumberedAlertListCard extends StatelessWidget {
  const _NumberedAlertListCard({
    required this.title,
    required this.icon,
    required this.items,
  });

  final String title;
  final IconData icon;
  final List<String> items;

  @override
  Widget build(BuildContext context) => Surface(
    color: AppColors.warningBg,
    borderColor: AppColors.warningBorder,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 19, color: AppColors.warning),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
            ),
            StatusBadge('${items.length}', tone: StatusTone.warning),
          ],
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Divider(
                height: 1,
                color: AppColors.warningBorder.withAlpha(150),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                margin: const EdgeInsets.only(top: 1),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.warningBorder),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${i + 1}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.warning,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  items[i],
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.48,
                    color: AppColors.text,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}
