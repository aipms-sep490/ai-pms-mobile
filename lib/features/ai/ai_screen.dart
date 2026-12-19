import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/routing/deep_link_router.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../../ui/paged_records.dart';
import '../auth/auth_controller.dart';
import '../chat/composer_exit_guard.dart';
import '../dashboard/dashboard_model.dart';
import '../results/student_result_screen.dart';
import '../workspace/workspace_models.dart';
import '../workspace/task_editor_screen.dart';
import 'ai_suite_screens.dart';

const _aiTimeout = Duration(seconds: 90);

String _scopeLabel(String scope) => switch (scope) {
  'PROJECT' => 'Đồ án',
  'COMBINED' => 'Đồ án & học vụ',
  _ => 'Học vụ',
};
String _modeLabel(String mode) => switch (mode) {
  'PROGRESS' => 'Tiến độ',
  'TASK' => 'Nháp công việc',
  'REPORT_REVIEW' => 'Rà soát báo cáo',
  _ => 'Hỏi tự do',
};

const _assistantAllowedMime = <String, String>{
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'webp': 'image/webp',
  'pdf': 'application/pdf',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'odt': 'application/vnd.oasis.opendocument.text',
  'ods': 'application/vnd.oasis.opendocument.spreadsheet',
  'odp': 'application/vnd.oasis.opendocument.presentation',
  'txt': 'text/plain',
  'md': 'text/markdown',
  'csv': 'text/csv',
  'json': 'application/json',
};

Future<void> _exportAiConversation(
  BuildContext context,
  AuthController auth,
  int conversationId,
  String format,
) async {
  try {
    final raw = await auth.request(
      '/api/v1/academic/assistant/conversations/$conversationId/download?format=$format',
      binary: true,
    );
    final bytes = raw is Uint8List
        ? raw
        : Uint8List.fromList(utf8.encode('${raw ?? ''}'));
    final mime = switch (format) {
      'pdf' => 'application/pdf',
      'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      _ => 'text/markdown',
    };
    await FilePicker.saveFile(
      fileName: 'octo-ai-conversation-$conversationId.$format',
      bytes: bytes,
      mimeType: mime,
    );
    if (context.mounted) {
      showAppFeedbackSnackBar(
        context,
        'Đã xuất hội thoại định dạng ${format.toUpperCase()}.',
        tone: NoticeTone.info,
      );
    }
  } catch (e) {
    if (context.mounted) {
      showAppFeedbackSnackBar(context, errorText(e), tone: NoticeTone.problem);
    }
  }
}

class _AiQuestion extends StatelessWidget {
  const _AiQuestion(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width.clamp(0, 720) * .85,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          border: Border.all(color: AppColors.infoBorder),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(18),
            bottomRight: Radius.circular(6),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: SelectableBody(text),
        ),
      ),
    ),
  );
}

/// A small, inert reader: headings, lists, inline code, fenced code blocks and bold text; no HTML or URL actions.
class _AiReadingSection extends StatelessWidget {
  const _AiReadingSection(this.title, this.content);
  final String title;
  final String? content;

  static List<Widget> _buildBlocks(BuildContext context, String text) {
    final blocks = <Widget>[];
    final lines = text.split('\n');
    var i = 0;
    while (i < lines.length) {
      final raw = lines[i];
      if (raw.trimLeft().startsWith('```')) {
        final codeLines = <String>[];
        i++;
        while (i < lines.length && !lines[i].trimLeft().startsWith('```')) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        blocks.add(
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(
                codeLines.join('\n'),
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  height: 1.45,
                  color: AppColors.navy,
                ),
              ),
            ),
          ),
        );
        continue;
      }
      if (raw.trim().isEmpty) {
        blocks.add(const SizedBox(height: 8));
        i++;
        continue;
      }
      final heading = RegExp(r'^#{1,6}\s+').hasMatch(raw);
      final line = raw
          .replaceFirst(RegExp(r'^#{1,6}\s+'), '')
          .replaceFirst(RegExp(r'^\s*[-*]\s+'), '• ');
      final spans = <TextSpan>[];
      var end = 0;
      for (final match in RegExp(
        r'\*\*([^*]+)\*\*|`([^`]+)`',
      ).allMatches(line)) {
        if (match.start > end) {
          spans.add(TextSpan(text: line.substring(end, match.start)));
        }
        if (match.group(1) != null) {
          spans.add(
            TextSpan(
              text: match.group(1),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          );
        } else if (match.group(2) != null) {
          spans.add(
            TextSpan(
              text: match.group(2),
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                backgroundColor: AppColors.surfaceMuted,
                color: AppColors.navy,
              ),
            ),
          );
        }
        end = match.end;
      }
      if (end < line.length) {
        spans.add(TextSpan(text: line.substring(end)));
      }
      blocks.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Semantics(
            header: heading,
            child: Text.rich(
              TextSpan(children: spans),
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                fontWeight: heading ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      );
      i++;
    }
    return blocks;
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        if (content != null) ...[
          const SizedBox(height: 8),
          SelectionArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _buildBlocks(
                context,
                content!.trim().isEmpty ? 'Chưa có thông tin.' : content!,
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

EntityTarget? aiEvidenceTarget(Json source, {int? projectId}) {
  final rawType = textOf(source, 'sourceType', '').toUpperCase();
  final type = switch (rawType) {
    'MEETING_ACTION_ITEM' => 'ACTION_ITEM',
    'PROJECT_RESULT' => 'RESULT',
    _ => rawType,
  };
  final prefix = switch (type) {
    'TASK' => 'TASK-',
    'MILESTONE' => 'MS-',
    'MEETING' => 'MTG-',
    'PROGRESS_REPORT' => 'PR-',
    'ACTION_ITEM' => 'AI-',
    'WORKING_AGREEMENT' => 'WA-',
    'RESULT' => 'RES-',
    _ => null,
  };
  if (prefix == null) return null;
  final resolvedProjectId =
      source['projectId'] is int && (source['projectId'] as int) > 0
      ? source['projectId'] as int
      : projectId;
  final label = textOf(source, 'title', '');
  final rawValue = source['sourceId'];
  if (rawValue is int) {
    return rawValue > 0
        ? EntityTarget(
            type,
            rawValue,
            projectId: resolvedProjectId,
            label: label.isEmpty ? null : label,
          )
        : null;
  }
  var raw = textOf(source, 'sourceId', '');
  if (raw.startsWith(prefix)) raw = raw.substring(prefix.length);
  if (!RegExp(r'^[1-9][0-9]*$').hasMatch(raw)) return null;
  final id = int.tryParse(raw);
  if (id == null || '$id' != raw) return null;
  return EntityTarget(
    type,
    id,
    projectId: resolvedProjectId,
    label: label.isEmpty ? null : label,
  );
}

class AiHomeScreen extends StatefulWidget {
  const AiHomeScreen({super.key, required this.auth, this.projectId});
  final AuthController auth;
  final int? projectId;

  @override
  State<AiHomeScreen> createState() => _AiHomeScreenState();
}

class _AiHomeScreenState extends State<AiHomeScreen> {
  int? _selectedProjectId;

  @override
  void initState() {
    super.initState();
    _selectedProjectId = widget.projectId;
  }

  @override
  void didUpdateWidget(covariant AiHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) {
      _selectedProjectId = widget.projectId;
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = widget.auth;
    return Scaffold(
      appBar: AppBar(title: const Text('Trợ lý AI')),
      body: RemotePage<Json>(
        title: 'AI đồng hành',
        showHeading: false,
        load: () async {
          if (widget.projectId != null) {
            return {'projectId': widget.projectId, 'projects': const <Json>[]};
          }
          if (auth.user?.isStudent ?? false) {
            final dashboard = StudentDashboard.fromJson(
              await auth.getJson('/api/v1/dashboards/student'),
            );
            return {
              'projectId': dashboard.project?.id,
              'projects': const <Json>[],
              'studentRiskLevel': dashboard.project?.riskLevel,
              'studentRiskSummary': dashboard.project?.riskSummary,
              'overdueTasks': dashboard.assignedOverdueTasks,
            };
          }
          if (auth.user?.isLecturer ?? false) {
            try {
              final roster = await LecturerProjectRoster.load(
                auth,
                pageSize: 30,
              );
              final items = roster.supervisionProjects;
              final firstId = items.isNotEmpty ? idOf(items.first) : null;
              return {'projectId': firstId, 'projects': items};
            } catch (_) {
              return {'projectId': null, 'projects': const <Json>[]};
            }
          }
          return {'projectId': null, 'projects': const <Json>[]};
        },
        content: (context, data, refresh) {
          final lecturerProjects = data['projects'] is List
              ? recordsOf(data['projects'])
              : const <Json>[];
          final loadedId = data['projectId'] as int?;
          final id = _selectedProjectId ?? loadedId;
          final user = auth.user;
          final isStudent = user?.isStudent ?? false;
          final isLecturer = user?.isLecturer ?? false;
          final isDeptStaff = user?.isDepartmentStaff ?? false;
          final canViewRiskDigest = !isStudent && (isLecturer || isDeptStaff);
          final studentRisk = (data['studentRiskLevel'] as String?)
              ?.trim()
              .toUpperCase();
          final showStudentRiskBanner =
              isStudent &&
              id != null &&
              (studentRisk == 'HIGH' || studentRisk == 'CRITICAL');
          void open(Widget screen) => Navigator.push(
            context,
            AppPageRoute<void>(builder: (_) => screen),
          );
          return [
            if (showStudentRiskBanner) ...[
              Surface(
                key: const Key('ai-student-risk-banner'),
                color: AppColors.dangerSoft,
                borderColor: AppColors.dangerBorder,
                accentColor: AppColors.danger,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusBadge(
                          studentRisk == 'CRITICAL'
                              ? 'Cảnh báo rủi ro nghiêm trọng'
                              : 'Cảnh báo rủi ro tiến độ cao',
                          tone: StatusTone.danger,
                          icon: Icons.warning_amber_rounded,
                        ),
                        if ((data['overdueTasks'] as int? ?? 0) > 0)
                          StatusBadge(
                            '${data['overdueTasks']} việc quá hạn',
                            tone: StatusTone.warning,
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      (data['studentRiskSummary'] as String?) ?? 'Nhóm đang có rủi ro tiến độ cao. Mở ngay gợi ý gỡ nghẽn của Octo-AI để ưu tiên xử lý.',
                      style: const TextStyle(
                        fontSize: 13.5,
                        height: 1.45,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () => open(
                        _ProjectGuidanceScreen(auth: auth, projectId: id),
                      ),
                      icon: const Icon(Icons.assistant_outlined, size: 18),
                      label: const Text('Mở gợi ý gỡ nghẽn ngay'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (widget.projectId == null && lecturerProjects.length > 1) ...[
              FormSectionCard(
                title: 'Chọn đồ án áp dụng công cụ AI',
                icon: Icons.folder_outlined,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: lecturerProjects.any((p) => idOf(p) == id)
                        ? id
                        : idOf(lecturerProjects.first),
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Đồ án đang chọn',
                    ),
                    items: [
                      for (final p in lecturerProjects)
                        DropdownMenuItem(
                          value: idOf(p),
                          child: Text(
                            '${textOf(p, 'code', '#${idOf(p)}')} · ${textOf(p, 'title')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => _selectedProjectId = value),
                  ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            NavyHeroCard(
              accentColor: AppColors.assistantPrimary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const OctoAiMascot(
                        variant: OctoMascotVariant.header,
                        interactive: true,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text(
                                  'TRỢ LÝ OCTO-AI',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.9,
                                    color: AppColors.amber,
                                  ),
                                ),
                                StatusBadge(
                                  id != null ? 'Đồ án & học vụ' : 'Học vụ',
                                  tone: StatusTone.info,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Cùng đồng hành đồ án của bạn',
                              style: TextStyle(
                                fontSize: 19,
                                height: 1.25,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: AppColors.onNavy,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isStudent
                        ? 'Hỏi đáp theo ngữ cảnh đồ án, gõ lệnh nhanh /, đính kèm tối đa 4 tệp · 18 định dạng (≤ 10 MB) để nhờ soát bài và luyện trả lời bảo vệ.'
                        : isLecturer
                        ? 'Tra cứu quy chế, phân tích rủi ro tiến độ nhóm, soát hồ sơ trước xác nhận cuối và công bằng đóng góp.'
                        : 'Tra cứu nhanh quy chế, hướng dẫn vận hành và chính sách học vụ của hệ thống AI-PMS.',
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppColors.onNavyMuted,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.assistantPrimary,
                      foregroundColor: AppColors.onNavy,
                    ),
                    icon: const Icon(Icons.add_comment_outlined),
                    label: const Text('Trò chuyện với Octo-AI'),
                    onPressed: () =>
                        open(AssistantChatScreen(auth: auth, projectId: id)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const SectionHeader('Hội thoại & lưu trữ', icon: Icons.history),
            const SizedBox(height: 10),
            RecordTile(
              title: 'Lịch sử hội thoại',
              subtitle: 'Mở lại trao đổi trước đây cùng Octo-AI',
              icon: Icons.history,
              badgeTone: StatusTone.info,
              onTap: () =>
                  open(AssistantHistoryScreen(auth: auth, projectId: id)),
            ),
            if (id != null) ...[
              RecordTile(
                title: 'Lịch sử học vụ chung',
                subtitle: 'Các hội thoại không gắn với đồ án',
                icon: Icons.menu_book_outlined,
                badgeTone: StatusTone.neutral,
                onTap: () => open(AssistantHistoryScreen(auth: auth)),
              ),
              const SizedBox(height: 18),
              SectionHeader(
                isStudent
                    ? 'Công cụ AI thiết yếu cho đồ án'
                    : 'Công cụ AI hỗ trợ hướng dẫn',
                icon: Icons.auto_awesome_outlined,
              ),
              const SizedBox(height: 10),
              QuickActionGrid(
                items: [
                  if (canViewRiskDigest)
                    QuickActionItem(
                      key: const Key('ai-tool-risk-digest'),
                      label: 'Tiến độ & rủi ro AI',
                      subtitle: 'Cảnh báo sớm & ưu tiên',
                      icon: Icons.insights_outlined,
                      tone: StatusTone.primary,
                      onTap: () => open(
                        AiDocumentScreen(
                          auth: auth,
                          title: 'Tiến độ & rủi ro',
                          projectId: id,
                          load: () => auth.request(
                            '/api/v1/projects/$id/ai/digest',
                            requestTimeout: _aiTimeout,
                          ),
                        ),
                      ),
                    )
                  else
                    QuickActionItem(
                      key: const Key('ai-tool-guidance'),
                      label: 'Bước tiếp theo & Gỡ nghẽn',
                      subtitle: 'Việc cần làm & điểm chặn',
                      icon: Icons.assistant_outlined,
                      tone: StatusTone.success,
                      onTap: () => open(
                        _ProjectGuidanceScreen(auth: auth, projectId: id),
                      ),
                    ),
                  QuickActionItem(
                    key: const Key('ai-tool-preflight'),
                    label: isLecturer
                        ? 'Soát hồ sơ trước xác nhận'
                        : 'Kiểm tra trước khi nộp',
                    subtitle: 'Rà soát mục & điểm cần chú ý',
                    icon: Icons.fact_check_outlined,
                    tone: StatusTone.info,
                    onTap: () => open(
                      SubmissionPreflightScreen(auth: auth, projectId: id),
                    ),
                  ),
                  QuickActionItem(
                    key: const Key('ai-tool-defense'),
                    label: isLecturer
                        ? 'Luyện hỏi hội đồng'
                        : 'Luyện bảo vệ thử (AI)',
                    subtitle: 'Hỏi đáp & nhận góp ý luyện tập',
                    icon: Icons.record_voice_over_outlined,
                    tone: StatusTone.primary,
                    onTap: () =>
                        open(DefenseMockScreen(auth: auth, projectId: id)),
                  ),
                  QuickActionItem(
                    key: const Key('ai-tool-fairness'),
                    label: 'Công bằng đóng góp',
                    subtitle: 'Phân tích đóng góp & Heatmap',
                    icon: Icons.balance_outlined,
                    tone: StatusTone.success,
                    onTap: () => open(
                      ContributionFairnessScreen(auth: auth, projectId: id),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const SectionHeader(
                'Lưu trữ & kết quả',
                icon: Icons.analytics_outlined,
              ),
              const SizedBox(height: 10),
              RecordTile(
                title: 'Lịch sử phân tích AI',
                subtitle: 'Các kết quả đã được lưu trên hệ thống',
                icon: Icons.manage_search,
                badgeTone: StatusTone.info,
                onTap: () => open(AiRunsScreen(auth: auth, projectId: id)),
              ),
              RecordTile(
                key: const Key('ai-tool-sprint-retro'),
                title: 'Hồi cứu Sprint (AI)',
                subtitle:
                    'Tổng kết điểm tốt, nút thắt và hành động Sprint tiếp theo',
                icon: Icons.autorenew_outlined,
                badgeTone: StatusTone.primary,
                onTap: () =>
                    open(SprintRetrospectiveScreen(auth: auth, projectId: id)),
              ),
              RecordTile(
                key: const Key('ai-tool-deliverable-review'),
                title: 'Rà soát sản phẩm (AI)',
                subtitle: 'Đối chiếu sản phẩm bàn giao theo Rubric tham khảo (phi chấm điểm)',
                icon: Icons.rate_review_outlined,
                badgeTone: StatusTone.info,
                onTap: () =>
                    open(DeliverableAiReviewScreen(auth: auth, projectId: id)),
              ),
              if (canViewRiskDigest)
                RecordTile(
                  key: const Key('ai-tool-new-progress-analysis'),
                  title: 'Phân tích tiến độ mới',
                  subtitle: 'Tạo và lưu một lần phân tích rủi ro theo dữ liệu hiện tại',
                  icon: Icons.analytics_outlined,
                  badgeTone: StatusTone.primary,
                  onTap: () => open(
                    AiDocumentScreen(
                      auth: auth,
                      title: 'Phân tích tiến độ',
                      projectId: id,
                      isMutation: true,
                      load: () => auth.request(
                        '/api/v1/projects/$id/ai/progress-analysis',
                        method: 'POST',
                        requestTimeout: _aiTimeout,
                      ),
                    ),
                  ),
                ),
            ],
          ];
        },
      ),
    );
  }
}

/// Unified 2-tab project guidance screen for Students combining NEXT_STEPS and
/// BLOCKERS into one clean view without exposing forbidden risk-analysis APIs.
class _ProjectGuidanceScreen extends StatefulWidget {
  const _ProjectGuidanceScreen({required this.auth, required this.projectId});

  final AuthController auth;
  final int projectId;

  @override
  State<_ProjectGuidanceScreen> createState() => _ProjectGuidanceScreenState();
}

class _ProjectGuidanceScreenState extends State<_ProjectGuidanceScreen> {
  String _mode = 'NEXT_STEPS';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bước tiếp theo & Gỡ nghẽn')),
    body: RemotePage<Json>(
      title: 'Gợi ý đồ án',
      showHeading: false,
      scopeKey: '${widget.projectId}/$_mode',
      leading: [
        HorizontalChoices(
          children: [
            ChoiceChip(
              label: const Text('Cần làm ngay'),
              selected: _mode == 'NEXT_STEPS',
              onSelected: (_) => setState(() => _mode = 'NEXT_STEPS'),
            ),
            ChoiceChip(
              label: const Text('Điểm đang bị chặn'),
              selected: _mode == 'BLOCKERS',
              onSelected: (_) => setState(() => _mode = 'BLOCKERS'),
            ),
          ],
        ),
        const SizedBox(height: 14),
      ],
      load: () async => objectOf(
        await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/ai/workflow-assistance?mode=$_mode',
          requestTimeout: _aiTimeout,
        ),
      ),
      content: (context, data, _) =>
          aiContent(context, widget.auth, data, projectId: widget.projectId),
    ),
  );
}

class AiDocumentScreen extends StatefulWidget {
  const AiDocumentScreen({
    super.key,
    required this.auth,
    required this.title,
    required this.load,
    this.projectId,
    this.isMutation = false,
  });
  final AuthController auth;
  final String title;
  final Future<Object?> Function() load;
  final int? projectId;
  final bool isMutation;

  @override
  State<AiDocumentScreen> createState() => _AiDocumentScreenState();
}

class _AiDocumentScreenState extends State<AiDocumentScreen> {
  Json? _cached;
  int _revision = 0;

  Future<Json> _loadDocument() async {
    if (widget.isMutation && _cached != null) return _cached!;
    final result = objectOf(await widget.load());
    if (widget.isMutation) _cached = result;
    return result;
  }

  Future<void> _confirmRegenerate() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Tạo phân tích AI mới?'),
        content: const Text(
          'Thao tác này sẽ chạy lại phân tích AI theo dữ liệu mới nhất và lưu thêm một bản ghi vào lịch sử AI.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Tạo mới'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      _cached = null;
      _revision++;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        if (widget.isMutation)
          IconButton(
            tooltip: 'Tạo phân tích mới',
            onPressed: _confirmRegenerate,
            icon: const Icon(Icons.refresh),
          ),
      ],
    ),
    body: RemotePage<Json>(
      title: widget.title,
      showHeading: false,
      revision: _revision,
      load: _loadDocument,
      content: (context, data, refresh) =>
          aiContent(context, widget.auth, data, projectId: widget.projectId),
    ),
  );
}

List<Widget> aiContent(
  BuildContext context,
  AuthController auth,
  Json data, {
  int? projectId,
  bool includeFooter = true,
}) {
  final draftProjectId =
      projectId ?? (data['projectId'] is int ? data['projectId'] as int : null);
  Json mergeEnvelope(Json inner) => {
    if (data['runId'] != null && inner['runId'] == null) 'runId': data['runId'],
    if (draftProjectId != null && inner['projectId'] == null)
      'projectId': draftProjectId,
    ...inner,
  };
  if (data['errorCode'] == 'AI_HISTORY_SCOPE_CHANGED') {
    return const [
      Notice(
        'Phạm vi dữ liệu đã thay đổi. Kết quả cũ hiện không thể hiển thị.',
      ),
    ];
  }
  if (data['answer'] is Json) {
    return aiContent(
      context,
      auth,
      mergeEnvelope(data['answer'] as Json),
      projectId: draftProjectId,
      includeFooter: includeFooter,
    );
  }
  if (data['reportSummary'] is Json) {
    return aiContent(
      context,
      auth,
      mergeEnvelope(data['reportSummary'] as Json),
      projectId: draftProjectId,
      includeFooter: includeFooter,
    );
  }
  if (data['progressAnalysis'] is Json) {
    return aiContent(
      context,
      auth,
      mergeEnvelope(data['progressAnalysis'] as Json),
      projectId: draftProjectId,
      includeFooter: includeFooter,
    );
  }
  if (data['deliverableReview'] is Json) {
    return _buildDeliverableReviewContent(
      mergeEnvelope(data['deliverableReview'] as Json),
      includeFooter: includeFooter,
    );
  }
  final widgets = <Widget>[];
  if (data['generationStatus'] == 'FAILED') {
    widgets.add(
      const Notice('AI chưa thể tạo kết quả. Bạn có thể thử lại sau.'),
    );
  }
  if (data['insufficientEvidence'] == true ||
      data['dataStatus'] == 'INSUFFICIENT_DATA') {
    widgets.add(
      const _AiReadingSection(
        'Chưa đủ dữ liệu',
        'Một số kết luận chưa thể xác định từ dữ liệu trong phạm vi của bạn.',
      ),
    );
  }
  if (data['riskLevel'] is String) {
    final riskScore = (data['riskScore'] as num?)?.toDouble();
    final confidence = (data['confidence'] as num?)?.toDouble();
    final trendStatus = textOf(data, 'trendStatus', textOf(data, 'trend', ''));
    final inferenceMode = textOf(data, 'inferenceMode', '');
    final contextScope = textOf(data, 'contextScope', '').toUpperCase();
    final riskLevelLabel = switch (data['riskLevel']) {
      'LOW' => 'Thấp',
      'MEDIUM' => 'Trung bình',
      'HIGH' => 'Cao',
      'CRITICAL' => 'Rất cao',
      _ => 'Chưa xác định',
    };
    final riskDetails = [
      riskLevelLabel,
      if (riskScore != null) 'Điểm rủi ro: ${riskScore.round()}/100',
      if (confidence != null)
        'Độ tin cậy: ${(confidence <= 1.0 ? confidence * 100 : confidence).round()}%',
      if (trendStatus.isNotEmpty) 'Xu hướng: ${statusText(trendStatus)}',
      if (inferenceMode.isNotEmpty)
        'Mô hình: ${inferenceMode == 'ONNX_ML' || inferenceMode.contains('ML') ? 'Học máy dự báo' : 'Quy tắc'}',
    ].join(' · ');
    widgets.add(_AiReadingSection('Mức rủi ro', riskDetails));
    if (contextScope.isNotEmpty && contextScope != 'PROJECT') {
      final scopeLabel = switch (contextScope) {
        'MAJOR_ONLY' => 'chỉ trong chuyên ngành phụ trách',
        'MAJOR_SPECIFIC' => 'theo chuyên ngành',
        'DISCIPLINE' || 'DISCIPLINE_SCOPED' => 'theo chuyên môn phụ trách',
        'MENTOR' || 'MENTOR_SCOPED' => 'theo phạm vi Mentor',
        'INDIVIDUAL' => 'theo cá nhân',
        _ => statusText(contextScope).toLowerCase(),
      };
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AcademicNotice(
            tone: NoticeTone.waiting,
            message:
                'Phạm vi dữ liệu hiện tại ($scopeLabel): một số chỉ số ngoài chuyên ngành phụ trách không được tính vào phân tích này.',
          ),
        ),
      );
    }
    if (data['classProbabilities'] is Map) {
      final probs = Map<String, dynamic>.from(
        data['classProbabilities'] as Map,
      );
      if (probs.isNotEmpty) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Surface(
              key: const Key('ai-ml-class-probabilities'),
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Phân bổ xác suất mức rủi ro',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final entry in probs.entries)
                    if (entry.value is num)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: ProgressBarRow(
                          label: switch (entry.key.toUpperCase()) {
                            'LOW' => 'Thấp',
                            'MEDIUM' => 'Trung bình',
                            'HIGH' => 'Cao',
                            'CRITICAL' => 'Rất cao',
                            _ => entry.key,
                          },
                          valueLabel:
                              '${((entry.value as num).toDouble() <= 1.0 ? (entry.value as num).toDouble() * 100 : (entry.value as num).toDouble()).round()}%',
                          progress:
                              ((entry.value as num).toDouble() <= 1.0
                                      ? (entry.value as num).toDouble()
                                      : (entry.value as num).toDouble() / 100)
                                  .clamp(0.0, 1.0),
                          color: switch (entry.key.toUpperCase()) {
                            'LOW' => AppColors.confirm,
                            'MEDIUM' => AppColors.warning,
                            _ => AppColors.danger,
                          },
                        ),
                      ),
                ],
              ),
            ),
          ),
        );
      }
    }
    final contribs = data['mlFeatureContributions'] is List
        ? recordsOf(data['mlFeatureContributions'])
        : const <Json>[];
    if (contribs.isNotEmpty) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Surface(
            key: const Key('ai-ml-feature-contributions'),
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Yếu tố ảnh hưởng mạnh nhất',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 6),
                for (final c in contribs.take(6))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '• ${textOf(c, 'labelVi', humanizeDisplayText(textOf(c, 'feature', 'Chỉ số tiến độ').replaceAll('_', ' ')))}: tác động ${((c['impactScore'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}${textOf(c, 'direction', '').isNotEmpty ? ' (${textOf(c, 'direction').toUpperCase() == 'INCREASES_RISK' ? 'tăng rủi ro' : 'giảm rủi ro'})' : ''}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSoft,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
  }
  if (data['answer'] is String) {
    widgets.add(_AiReadingSection('Trả lời', data['answer'] as String));
  }
  if (data['summary'] is String) {
    widgets.add(_AiReadingSection('Tóm tắt', data['summary'] as String));
  }
  if (data['summary'] is Json) {
    final summary = data['summary'] as Json;
    for (final entry in const {
      'completed': 'Đã hoàn thành',
      'inProgress': 'Đang thực hiện',
      'blockers': 'Vướng mắc',
      'risks': 'Rủi ro',
      'nextActions': 'Bước tiếp theo',
    }.entries) {
      widgets.add(
        _AiReadingSection(entry.value, textOf(summary, entry.key, '')),
      );
    }
  }
  if (data['progressSummary'] is Json && data['dataStatus'] == 'SUFFICIENT') {
    final progress = data['progressSummary'] as Json;
    final pct = progress['progressPercentage'];
    final done = progress['doneTasks'];
    final total = progress['totalTasks'];
    final overdue = progress['overdueTasks'];
    final blocked = progress['blockedTasks'];
    if (pct != null || total != null) {
      final line1 = [
        if (pct != null) '$pct%',
        if (done != null && total != null) '$done/$total việc hoàn tất',
      ].join(' · ');
      final line2 = [
        if (overdue != null) '$overdue quá hạn',
        if (blocked != null) '$blocked bị chặn',
      ].join(' · ');
      widgets.add(
        _AiReadingSection(
          'Tiến độ công việc',
          [if (line1.isNotEmpty) line1, if (line2.isNotEmpty) line2].join('\n'),
        ),
      );
    }
  }
  for (final key in ['signals', 'factors', 'items']) {
    for (final item in recordsOf(data[key] ?? [])) {
      widgets.add(
        _AiReadingSection(
          textOf(
            item,
            'title',
            textOf(item, 'description', textOf(item, 'code', 'Dấu hiệu')),
          ),
          item['detail'] is String
              ? item['detail'] as String
              : item['explanation'] is String
              ? item['explanation'] as String
              : null,
        ),
      );
    }
  }
  for (final entry in const {
    'nextActions': 'Việc nên ưu tiên',
    'recommendations': 'Khuyến nghị',
    'decisions': 'Quyết định',
    'openQuestions': 'Câu hỏi còn mở',
    'limitations': 'Giới hạn dữ liệu',
  }.entries) {
    final value = data[entry.key];
    if (value is List && value.isNotEmpty) {
      widgets.add(
        _AiReadingSection(
          entry.value,
          value.whereType<String>().map((s) => '• $s').join('\n'),
        ),
      );
    }
    if (value is String && value.isNotEmpty) {
      widgets.add(_AiReadingSection(entry.value, value));
    }
  }
  for (final item in recordsOf(data['actionItems'] ?? [])) {
    widgets.add(
      _AiReadingSection(
        textOf(item, 'title'),
        '${textOf(item, 'ownerName', 'Chưa xác định người phụ trách')}\n${item['dueAt'] == null ? 'Chưa có hạn' : displayDate(item['dueAt'])}',
      ),
    );
  }
  if (data['limitationNote'] is String) {
    widgets.add(
      _AiReadingSection('Lưu ý về kết quả', data['limitationNote'] as String),
    );
  }
  if (data['draft'] is Json) {
    final draft = data['draft'] as Json;
    final text =
        '${textOf(draft, 'title', '')}\n${textOf(draft, 'description', '')}';
    widgets.add(_AiReadingSection('Bản gợi ý', text));
    widgets.add(
      const Text('Gợi ý chưa được lưu thành công việc, lịch hoặc báo cáo.'),
    );
    widgets.add(
      TextButton.icon(
        icon: const Icon(Icons.copy),
        label: const Text('Sao chép gợi ý'),
        onPressed: () {
          Clipboard.setData(ClipboardData(text: text));
          ScaffoldMessenger.maybeOf(
            context,
          )?.showSnackBar(const SnackBar(content: Text('Đã sao chép gợi ý.')));
        },
      ),
    );
    if (draft['kind'] == 'TASK' &&
        draftProjectId != null &&
        draftProjectId > 0) {
      widgets.add(
        OutlinedButton.icon(
          icon: const Icon(Icons.add_task),
          label: const Text('Kiểm tra & tạo công việc'),
          onPressed: () async {
            final created = await Navigator.push<Json>(
              context,
              MaterialPageRoute<Json>(
                builder: (_) => TaskEditorScreen(
                  auth: auth,
                  projectId: draftProjectId,
                  initialDraft: draft,
                ),
              ),
            );
            if (created != null) {
              WorkspaceSyncBus.instance.emit(const {
                SyncTopic.tasks,
                SyncTopic.milestones,
                SyncTopic.dashboard,
                SyncTopic.project,
              }, projectId: draftProjectId);
            }
          },
        ),
      );
    }
  }
  final evidence = recordsOf(data['evidence'] ?? data['projectEvidence'] ?? []);
  if (evidence.isNotEmpty) {
    widgets.add(const _AiReadingSection('Nguồn tham chiếu', null));
  }
  for (final source in evidence) {
    final target = aiEvidenceTarget(source, projectId: draftProjectId);
    widgets.add(
      RecordTile(
        title: textOf(source, 'title'),
        subtitle: textOf(source, 'excerpt', textOf(source, 'periodOrDate', '')),
        icon: Icons.source_outlined,
        onTap: target == null
            ? null
            : () => DeepLinkRouter.openTarget(
                context,
                auth: auth,
                target: target,
                onChanged: () {},
              ),
      ),
    );
  }
  final citations = recordsOf(data['citations'] ?? []);
  for (var index = 0; index < citations.length; index++) {
    final citation = citations[index];
    final runId = data['runId'];
    final citationIndex = index;
    final meta = [
      textOf(citation, 'version', ''),
      textOf(citation, 'section', ''),
    ].where((part) => part.isNotEmpty).join(' · ');
    final excerpt = textOf(citation, 'excerpt', '');
    final subtitle = [
      if (meta.isNotEmpty) meta,
      if (excerpt.isNotEmpty) excerpt,
    ].join('\n');
    widgets.add(
      RecordTile(
        title: textOf(citation, 'title'),
        subtitle: subtitle,
        icon: Icons.menu_book_outlined,
        onTap: runId is int && runId > 0
            ? () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => AiDocumentScreen(
                    auth: auth,
                    title: 'Nguồn học vụ',
                    projectId: draftProjectId,
                    load: () => auth.request(
                      '/api/v1/academic/assistant/runs/$runId/citations/$citationIndex',
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }
  if (data['excerpt'] is String) {
    widgets.add(
      _AiReadingSection(
        textOf(data, 'title', 'Nguồn học vụ'),
        data['excerpt'] as String,
      ),
    );
  }
  if (widgets.isEmpty) widgets.add(const Text('Chưa có nội dung để hiển thị.'));
  if (includeFooter) {
    widgets.add(
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: const Text(
          'AI hỗ trợ tham khảo; quyền thao tác và kết quả chính thức do hệ thống quyết định.',
        ),
      ),
    );
  }
  return widgets;
}

class AssistantHistoryScreen extends StatefulWidget {
  const AssistantHistoryScreen({super.key, required this.auth, this.projectId});
  final AuthController auth;
  final int? projectId;
  @override
  State<AssistantHistoryScreen> createState() => _AssistantHistoryScreenState();
}

class _RenameConversationDialog extends StatefulWidget {
  const _RenameConversationDialog({required this.initialTitle});
  final String initialTitle;

  @override
  State<_RenameConversationDialog> createState() =>
      _RenameConversationDialogState();
}

class _RenameConversationDialogState extends State<_RenameConversationDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initialTitle,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Đổi tên hội thoại'),
    content: TextField(
      controller: _ctrl,
      maxLength: 120,
      decoration: const InputDecoration(labelText: 'Tên mới'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
        child: const Text('Lưu'),
      ),
    ],
  );
}

class _AssistantHistoryScreenState extends State<AssistantHistoryScreen> {
  int? _before;
  int? _nextBefore;
  bool _hasMore = false;
  int _revision = 0;
  int _loadVersion = 0;
  bool _mutating = false;
  bool _showSearch = false;
  String _searchQuery = '';
  final _searchCtrl = TextEditingController();
  final _rows = <Json>[];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _rename(Json row) async {
    final updated = await showDialog<String>(
      context: context,
      builder: (_) =>
          _RenameConversationDialog(initialTitle: textOf(row, 'title', '')),
    );
    if (!mounted || updated == null || updated.isEmpty) return;
    setState(() => _mutating = true);
    try {
      await widget.auth.request(
        '/api/v1/academic/assistant/conversations/${idOf(row)}',
        method: 'PATCH',
        body: {'title': updated},
      );
      if (mounted) {
        setState(() {
          _before = null;
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _togglePin(Json row) async {
    setState(() => _mutating = true);
    try {
      await widget.auth.request(
        '/api/v1/academic/assistant/conversations/${idOf(row)}',
        method: 'PATCH',
        body: {'isPinned': row['isPinned'] != true},
      );
      if (mounted) {
        setState(() {
          _before = null;
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _delete(Json row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Xóa hội thoại AI?'),
        content: const Text('Hội thoại này sẽ bị xóa khỏi danh sách lịch sử.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _mutating = true);
    try {
      await widget.auth.request(
        '/api/v1/academic/assistant/conversations/${idOf(row)}',
        method: 'DELETE',
      );
      if (mounted) {
        setState(() {
          _before = null;
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: _showSearch
          ? TextField(
              key: const Key('ai-history-search-field'),
              controller: _searchCtrl,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Tìm hội thoại AI…',
                border: InputBorder.none,
              ),
              onSubmitted: (v) => setState(() {
                _searchQuery = v.trim();
                _before = null;
                _revision++;
              }),
            )
          : const Text('Hội thoại AI'),
      actions: [
        IconButton(
          key: const Key('ai-history-search-btn'),
          tooltip: _showSearch ? 'Đóng tìm kiếm' : 'Tìm hội thoại',
          onPressed: () => setState(() {
            if (_showSearch) {
              _showSearch = false;
              _searchCtrl.clear();
              if (_searchQuery.isNotEmpty) {
                _searchQuery = '';
                _before = null;
                _revision++;
              }
            } else {
              _showSearch = true;
            }
          }),
          icon: Icon(_showSearch ? Icons.close : Icons.search),
        ),
      ],
    ),
    body: RemotePage<List<Json>>(
      title: 'Lịch sử trợ lý',
      showHeading: false,
      revision: _revision,
      load: () async {
        final version = ++_loadVersion;
        final beforeCursor = _before;
        _before = null;
        final query = Uri(
          queryParameters: {
            if (widget.projectId != null) 'projectId': '${widget.projectId}',
            if (beforeCursor != null) 'beforeId': '$beforeCursor',
            if (_searchQuery.isNotEmpty) 'search': _searchQuery,
          },
        ).query;
        final path = query.isEmpty
            ? '/api/v1/academic/assistant/conversations'
            : '/api/v1/academic/assistant/conversations?$query';
        final raw = await widget.auth.request(path);
        final rows = recordsOf(raw);
        if (version != _loadVersion) return List.of(_rows);
        if (beforeCursor == null) _rows.clear();
        final merged = {
          for (final row in _rows) idOf(row): row,
          for (final row in rows) idOf(row): row,
        };
        _rows
          ..clear()
          ..addAll(merged.values);
        final explicitHasMore = raw is Map ? raw['hasMore'] : null;
        _hasMore = explicitHasMore is bool
            ? explicitHasMore
            : rows.length >= 20;
        _nextBefore = rows.isEmpty ? null : idOf(rows.last);
        return List.of(_rows);
      },
      content: (context, rows, refresh) => [
        if (rows.isEmpty)
          const EmptyStateCard(
            icon: Icons.history,
            tone: StatusTone.primary,
            title: 'Bạn chưa có hội thoại AI được lưu.',
            subtitle: 'Đặt câu hỏi cho trợ lý AI để lưu lại lịch sử trao đổi và nguồn tham chiếu.',
          ),
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Surface(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              accentColor: row['isPinned'] == true ? AppColors.primary : null,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: row['isPinned'] == true
                        ? AppColors.primarySoft
                        : AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    row['isPinned'] == true
                        ? Icons.push_pin
                        : Icons.chat_outlined,
                    size: 20,
                    color: row['isPinned'] == true
                        ? AppColors.primary
                        : AppColors.textSoft,
                  ),
                ),
                title: Text(
                  textOf(row, 'title'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                subtitle: Text(
                  '${_scopeLabel(textOf(row, 'scope', 'ACADEMIC'))} · ${displayDate(row['updatedAt'])}',
                ),
                onTap: _mutating
                    ? null
                    : () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => AssistantChatScreen(
                              auth: widget.auth,
                              projectId: row['projectId'] as int?,
                              conversationId: idOf(row),
                              scope: textOf(row, 'scope', 'ACADEMIC'),
                            ),
                          ),
                        );
                        if (mounted) await refresh();
                      },
                trailing: PopupMenuButton<String>(
                  tooltip: 'Quản lý hội thoại',
                  enabled: !_mutating,
                  onSelected: (action) {
                    if (action == 'rename') _rename(row);
                    if (action == 'pin') _togglePin(row);
                    if (action == 'export_md') {
                      _exportAiConversation(
                        context,
                        widget.auth,
                        idOf(row),
                        'md',
                      );
                    }
                    if (action == 'export_docx') {
                      _exportAiConversation(
                        context,
                        widget.auth,
                        idOf(row),
                        'docx',
                      );
                    }
                    if (action == 'export_pdf') {
                      _exportAiConversation(
                        context,
                        widget.auth,
                        idOf(row),
                        'pdf',
                      );
                    }
                    if (action == 'delete') _delete(row);
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'rename',
                      child: Text('Đổi tên'),
                    ),
                    PopupMenuItem(
                      value: 'pin',
                      child: Text(row['isPinned'] == true ? 'Bỏ ghim' : 'Ghim'),
                    ),
                    const PopupMenuItem(
                      value: 'export_md',
                      child: Text('Xuất Markdown (.md)'),
                    ),
                    const PopupMenuItem(
                      value: 'export_docx',
                      child: Text('Xuất Word (.docx)'),
                    ),
                    const PopupMenuItem(
                      value: 'export_pdf',
                      child: Text('Xuất PDF (.pdf)'),
                    ),
                    const PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        'Xóa hội thoại',
                        style: TextStyle(color: AppColors.danger),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_hasMore)
          OutlinedButton(
            onPressed: () => setState(() {
              _before = _nextBefore;
              _revision++;
            }),
            child: const Text('Tải hội thoại cũ hơn'),
          ),
      ],
    ),
  );
}

class AssistantChatScreen extends StatefulWidget {
  const AssistantChatScreen({
    super.key,
    required this.auth,
    this.projectId,
    this.conversationId,
    this.scope,
  });
  final AuthController auth;
  final int? projectId;
  final int? conversationId;
  final String? scope;
  @override
  State<AssistantChatScreen> createState() => _AssistantChatScreenState();
}

class _AssistantChatScreenState extends State<AssistantChatScreen> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <Json>[];
  late int? _id = widget.conversationId;
  late String _scope =
      widget.scope ?? (widget.projectId == null ? 'ACADEMIC' : 'COMBINED');
  int? _revision;
  bool _loading = false;
  bool _busy = false;
  bool _more = false;
  String? _error;
  final List<ApiUpload> _files = <ApiUpload>[];
  List<Json> _reviewRubrics = const [];
  int? _selectedRubricId;
  Json? _unsyncedResponse;
  String? _unsyncedQuery;
  String? _streamPreview;
  String? _streamingQuery;
  StreamSubscription<String>? _streamSub;
  Completer<void>? _streamDone;
  bool _streamCancelled = false;
  final _feedbackSent = <int, int>{};
  final _sendingFeedback = <int>{};
  String _mode = 'CHAT';
  String _octoQuip = OctoAiMascot.welcomeQuips.first;
  bool _showSlashCommands = false;

  List<(String, String, String)> _slashCommandsForUser() {
    final isStudent = widget.auth.user?.isStudent ?? false;
    return [
      (
        '/tiendo',
        'Tiến độ & việc quá hạn',
        'Tóm tắt tiến độ hiện tại và các công việc sắp đến hạn.',
      ),
      (
        '/soatbaocao',
        'Rà soát báo cáo',
        'Rà soát báo cáo tiến độ của nhóm theo tiêu chí học vụ.',
      ),
      if (isStudent)
        (
          '/baocao',
          'Dàn ý báo cáo tuần',
          'Gợi ý dàn ý báo cáo tiến độ tuần này dựa trên công việc của nhóm.',
        ),
      (
        '/bienban',
        'Soạn biên bản họp',
        'Tóm tắt nội dung chính và các việc cần chốt sau buổi họp.',
      ),
      (
        '/task',
        'Chia nhỏ công việc',
        'Gợi ý cách chia nhỏ hạng mục công việc và phân công hợp lý.',
      ),
      (
        '/lichhop',
        'Chuẩn bị buổi họp',
        'Cần chuẩn bị gì trước buổi họp tiếp theo với GVHD?',
      ),
    ];
  }

  Future<void> _loadReviewRubrics() async {
    if (widget.projectId == null || _reviewRubrics.isNotEmpty) return;
    try {
      final raw = await widget.auth.request(
        '/api/v1/academic/assistant/review-rubrics?projectId=${widget.projectId}',
      );
      final list = recordsOf(raw);
      if (mounted && list.isNotEmpty) {
        setState(() {
          _reviewRubrics = list;
          _selectedRubricId ??= idOf(list.first);
        });
        return;
      }
    } catch (_) {}
    try {
      final raw = await widget.auth.request(
        '/api/v1/rubrics/reference?projectId=${widget.projectId}',
      );
      final list = recordsOf(raw);
      if (mounted && list.isNotEmpty) {
        setState(() {
          _reviewRubrics = list;
          _selectedRubricId ??= idOf(list.first);
        });
      }
    } catch (_) {}
  }

  void _applySlashCommand(String prompt) {
    if (prompt.contains('tiêu chí học vụ') && widget.projectId != null) {
      setState(() {
        _mode = 'REPORT_REVIEW';
        if (_scope == 'ACADEMIC') _scope = 'COMBINED';
      });
      unawaited(_loadReviewRubrics());
    }
    _query.text = prompt;
    _query.selection = TextSelection.fromPosition(
      TextPosition(offset: _query.text.length),
    );
    setState(() => _showSlashCommands = false);
  }

  @override
  void initState() {
    super.initState();
    if (_id != null) _load();
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _stopStreaming() {
    if (_streamSub == null) return;
    _streamCancelled = true;
    _streamSub?.cancel();
    _streamSub = null;
    if (_streamDone != null && !_streamDone!.isCompleted) {
      _streamDone!.complete();
    }
  }

  void _revealLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(
          end,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _load({bool older = false}) async {
    if (_id == null || _loading) return;
    setState(() => _loading = true);
    try {
      final before = older && _turns.isNotEmpty
          ? '?beforeTurnId=${idOf(_turns.first)}'
          : '';
      final data = await widget.auth.getJson(
        '/api/v1/academic/assistant/conversations/$_id$before',
      );
      if (!mounted) return;
      final conversation = objectOf(data['conversation']);
      final rows = recordsOf(data['turns']);
      setState(() {
        if (conversation['revision'] is num) {
          _revision = (conversation['revision'] as num).toInt();
        }
        _scope = textOf(conversation, 'scope', _scope);
        if (!older) {
          // Preserve older already-loaded turns when syncing latest turns after a new question.
          if (_turns.isEmpty) {
            _more = data['hasMore'] == true;
            _turns.addAll(rows);
          } else {
            final merged = <int, Json>{};
            for (final row in _turns) {
              merged[idOf(row)] = row;
            }
            for (final row in rows) {
              merged[idOf(row)] = row;
            }
            final sorted = merged.values.toList()
              ..sort((a, b) => idOf(a).compareTo(idOf(b)));
            _turns
              ..clear()
              ..addAll(sorted);
          }
        } else {
          _more = data['hasMore'] == true;
          final merged = <int, Json>{};
          for (final row in rows) {
            merged[idOf(row)] = row;
          }
          for (final row in _turns) {
            merged.putIfAbsent(idOf(row), () => row);
          }
          _turns
            ..clear()
            ..addAll(merged.values);
        }
        _error = null;
        _unsyncedResponse = null;
        _unsyncedQuery = null;
      });
      if (!older) _revealLatest();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = errorText(error);
          if (error is ApiException &&
              [401, 403, 404].contains(error.statusCode)) {
            _turns.clear();
            _more = false;
            _unsyncedResponse = null;
            _unsyncedQuery = null;
          }
        });
        _revealLatest();
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _ask() async {
    final query = _query.text.trim().isEmpty && _mode == 'PROGRESS'
        ? 'Tóm tắt tiến độ, công việc quá hạn và các mốc cần theo dõi.'
        : _query.text.trim().isEmpty && _mode == 'REPORT_REVIEW'
        ? 'Nhận xét báo cáo đính kèm theo bộ tiêu chí đã chọn: điểm tốt, minh chứng còn thiếu và cách cải thiện.'
        : _query.text.trim();
    if (_busy || _loading || query.isEmpty) return;
    if (_mode == 'REPORT_REVIEW' && _files.isEmpty) {
      setState(
        () => _error =
            'Đính kèm tài liệu báo cáo trước khi chạy chế độ Rà soát báo cáo.',
      );
      _revealLatest();
      return;
    }
    if (query.length < 2 || query.length > 2000) {
      setState(() => _error = 'Câu hỏi cần từ 2 đến 2000 ký tự.');
      _revealLatest();
      return;
    }
    final effectiveProjectId = _scope == 'ACADEMIC' ? null : widget.projectId;
    setState(() {
      _busy = true;
      _error = null;
      _streamPreview = null;
      _streamingQuery = query;
    });
    _revealLatest();
    try {
      if (_id == null) {
        final c = objectOf(
          await widget.auth.request(
            '/api/v1/academic/assistant/conversations',
            method: 'POST',
            body: {'projectId': effectiveProjectId, 'scope': _scope},
          ),
        );
        _id = idOf(c);
        _revision = c['revision'] is int ? c['revision'] as int : 0;
        if (!mounted) return;
      }
      final body = <String, dynamic>{
        'query': query,
        'scope': _scope,
        'projectId': effectiveProjectId,
        'conversationId': _id,
        'expectedRevision': _revision,
        'pageContext': 'Mobile',
        if (_mode == 'PROGRESS') 'toolMode': 'PROGRESS',
        if (_mode == 'REPORT_REVIEW') 'toolMode': 'REPORT_REVIEW',
        if (_mode == 'REPORT_REVIEW' && _selectedRubricId != null)
          'rubricId': _selectedRubricId,
        if (_mode == 'TASK') 'draftKind': 'TASK',
      };
      final fields = <String, String>{
        for (final e in body.entries)
          if (e.value != null) e.key: '${e.value}',
      };
      Json? response;
      var fallback = false;
      var streamSawEvent = false;
      _streamCancelled = false;
      Object? streamError;
      final done = Completer<void>();
      _streamDone = done;
      _streamSub = widget.auth
          .requestNdjsonStream(
            '/api/v1/academic/assistant/stream',
            fields: fields,
            uploads: List<ApiUpload>.of(_files),
            requestTimeout: _aiTimeout,
          )
          .listen(
            (line) {
              if (!mounted || _streamCancelled) return;
              Object? decoded;
              try {
                decoded = jsonDecode(line);
              } on FormatException {
                return;
              }
              if (decoded is! Map<String, dynamic>) return;
              final event = decoded;
              streamSawEvent = true;
              final type = event['type'];
              if (type == 'preview' && event['text'] is String) {
                final preview = event['text'] as String;
                setState(() => _streamPreview = preview);
                _revealLatest();
              } else if (type == 'completed' && event['response'] is Json) {
                response = objectOf(event['response']);
              } else if (type == 'error' && event['text'] is String) {
                streamError = ApiException(event['text'] as String);
                _streamSub?.cancel();
                if (!done.isCompleted) done.complete();
              }
            },
            onError: (Object error) {
              streamError = error;
              if (!done.isCompleted) done.complete();
            },
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
            cancelOnError: true,
          );
      await done.future;
      _streamSub = null;
      _streamDone = null;
      if (_streamCancelled) {
        if (!mounted) return;
        setState(() {
          _streamPreview = null;
          _streamingQuery = null;
        });
        await _load();
        return;
      }
      if (streamError != null) {
        if (streamError is ApiException &&
            ((streamError as ApiException).statusCode == 404 ||
                (streamError as ApiException).statusCode == 405)) {
          fallback = true;
        } else {
          throw streamError!;
        }
      }
      if (fallback || (response == null && !streamSawEvent)) {
        response = objectOf(
          await widget.auth.request(
            _files.isEmpty
                ? '/api/v1/academic/assistant/ask'
                : '/api/v1/academic/assistant/ask-with-files',
            method: 'POST',
            body: _files.isEmpty ? body : fields,
            uploads: List<ApiUpload>.of(_files),
            requestTimeout: _aiTimeout,
          ),
        );
      } else if (response == null && streamSawEvent) {
        if (!mounted) return;
        setState(() {
          _streamPreview = null;
          _streamingQuery = null;
        });
        await _load();
        if (mounted && _error == null) {
          setState(
            () => _error = 'Luồng phản hồi bị gián đoạn trước khi hoàn tất. Hội thoại đã được đồng bộ lại.',
          );
        }
        return;
      }
      if (!mounted) return;
      final nextRev =
          response?['revision'] ?? response?['conversationRevision'];
      if (nextRev is int) _revision = nextRev;
      _query.clear();
      setState(() {
        _files.clear();
        _streamPreview = null;
        _streamingQuery = null;
        _unsyncedResponse = response;
        _unsyncedQuery = query;
      });
      await _load();
    } catch (error) {
      if (error is ApiException && error.statusCode == 409) await _load();
      if (mounted) {
        setState(() {
          _streamPreview = null;
          _streamingQuery = null;
          _error = errorText(error);
        });
        _revealLatest();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendFeedback(int runId, int rating) async {
    if (_sendingFeedback.contains(runId)) return;
    String? note;
    if (rating < 0) {
      note = await showDialog<String>(
        context: context,
        builder: (dCtx) => TextControllerScope(
          initialValues: const [''],
          builder: (dCtx, ctrls) => AlertDialog(
            scrollable: true,
            title: const Text('Góp ý cải thiện phản hồi AI'),
            content: TextField(
              key: const Key('ai-feedback-note-field'),
              controller: ctrls[0],
              maxLength: 500,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Điểm chưa chính xác hoặc cần bổ sung (tùy chọn)',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dCtx, ''),
                child: const Text('Bỏ qua ghi chú'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dCtx, ctrls[0].text.trim()),
                child: const Text('Gửi góp ý'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || note == null) return;
    }
    setState(() => _sendingFeedback.add(runId));
    try {
      await widget.auth.request(
        '/api/v1/academic/assistant/runs/$runId/feedback',
        method: 'POST',
        body: {
          'rating': rating,
          if (note != null && note.isNotEmpty) 'note': note,
        },
      );
      if (mounted) {
        setState(() => _feedbackSent[runId] = rating);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
      }
    } finally {
      if (mounted) setState(() => _sendingFeedback.remove(runId));
    }
  }

  Widget _turnExtras(Json response) {
    final runId = response['runId'];
    final existingRating =
        (runId is int ? _feedbackSent[runId] : null) ??
        (response['feedbackRating'] is int
            ? response['feedbackRating'] as int
            : null);
    final feedbackBusy = runId is int && _sendingFeedback.contains(runId);
    final followUps = response['followUpSuggestions'] is List
        ? (response['followUpSuggestions'] as List)
              .whereType<String>()
              .where((s) => s.trim().isNotEmpty)
              .toList()
        : const <String>[];
    if (runId is! int && followUps.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (runId is int && runId > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Đánh giá:',
                style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              ),
              IconButton(
                tooltip: 'Hữu ích',
                onPressed: _busy || feedbackBusy
                    ? null
                    : () => _sendFeedback(runId, 1),
                icon: Icon(
                  existingRating == 1
                      ? Icons.thumb_up
                      : Icons.thumb_up_outlined,
                  size: 18,
                  color: existingRating == 1
                      ? AppColors.success
                      : AppColors.textMuted,
                ),
              ),
              IconButton(
                tooltip: 'Chưa hữu ích',
                onPressed: _busy || feedbackBusy
                    ? null
                    : () => _sendFeedback(runId, -1),
                icon: Icon(
                  existingRating == -1
                      ? Icons.thumb_down
                      : Icons.thumb_down_outlined,
                  size: 18,
                  color: existingRating == -1
                      ? AppColors.danger
                      : AppColors.textMuted,
                ),
              ),
            ],
          ),
        ],
        if (followUps.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final suggestion in followUps.take(3))
                ActionChip(
                  label: Text(
                    suggestion,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: _busy
                      ? null
                      : () {
                          _query.text = suggestion;
                          _ask();
                        },
                ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _attach() async {
    if (_busy) return;
    if (_files.length >= 4) {
      setState(() => _error = 'Tối đa 4 tệp đính kèm trong một câu hỏi.');
      _revealLatest();
      return;
    }
    try {
      final file = await FilePicker.pickFile();
      if (file == null) return;
      final dot = file.name.lastIndexOf('.');
      final extension = dot > 0 && dot < file.name.length - 1
          ? file.name.substring(dot + 1).toLowerCase()
          : '';
      final mime = _assistantAllowedMime[extension];
      if (mime == null) {
        throw const ApiException(
          'Hỗ trợ 18 định dạng: PDF, DOC/DOCX, XLS/XLSX, PPT/PPTX, ODT/ODS/ODP, TXT, MD, CSV, JSON, PNG/JPG/WEBP.',
        );
      }
      final size = await file.length();
      if (size == null || size <= 0 || size > 10 * 1024 * 1024) {
        throw const ApiException('Mỗi tệp đính kèm cho trợ lý tối đa 10 MB.');
      }
      final existingTotal = _files.fold<int>(
        0,
        (sum, item) => sum + item.bytes.length,
      );
      if (existingTotal + size > 20 * 1024 * 1024) {
        throw const ApiException('Tổng dung lượng tối đa 4 tệp là 20 MB.');
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _error = null;
        _files.add(
          ApiUpload(file.name, bytes, field: 'Files', contentType: mime),
        );
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = errorText(error));
        _revealLatest();
      }
    }
  }

  Future<void> _options() async {
    FocusManager.instance.primaryFocus?.unfocus();
    var scope = _scope;
    var mode = _mode;
    var rubricId = _selectedRubricId;
    if (widget.projectId != null && _reviewRubrics.isEmpty) {
      await _loadReviewRubrics();
      rubricId = _selectedRubricId;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Tùy chọn trợ lý',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                Text(
                  _id == null
                      ? 'Phạm vi dữ liệu'
                      : 'Phạm vi của hội thoại: ${_scopeLabel(scope)}',
                ),
                if (_id == null)
                  HorizontalChoices(
                    children: [
                      for (final value in [
                        'ACADEMIC',
                        if (widget.projectId != null) ...[
                          'PROJECT',
                          'COMBINED',
                        ],
                      ])
                        ChoiceChip(
                          label: Text(_scopeLabel(value)),
                          selected: scope == value,
                          onSelected: (_) => update(() {
                            scope = value;
                            if (scope == 'ACADEMIC') mode = 'CHAT';
                          }),
                        ),
                    ],
                  ),
                if (widget.projectId != null &&
                    (scope != 'ACADEMIC' || _id == null)) ...[
                  const SizedBox(height: 16),
                  const Text('Cách trợ lý hỗ trợ'),
                  for (final value in [
                    'CHAT',
                    'PROGRESS',
                    'TASK',
                    'REPORT_REVIEW',
                  ])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_modeLabel(value)),
                      subtitle: value == 'PROGRESS'
                          ? const Text('Dùng dữ liệu hệ thống, không cần tệp.')
                          : value == 'REPORT_REVIEW'
                          ? const Text(
                              'Đính kèm tài liệu để AI rà soát theo bộ tiêu chí tham khảo.',
                            )
                          : null,
                      trailing: mode == value
                          ? const Icon(Icons.check, color: AppColors.primary)
                          : null,
                      onTap: () => update(() {
                        mode = value;
                        if (mode != 'CHAT' && scope == 'ACADEMIC') {
                          scope = 'COMBINED';
                        }
                      }),
                    ),
                  if (mode == 'REPORT_REVIEW' && _reviewRubrics.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      initialValue:
                          _reviewRubrics.any((r) => idOf(r) == rubricId)
                          ? rubricId
                          : idOf(_reviewRubrics.first),
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Bộ tiêu chí tham khảo (Rubric)',
                      ),
                      items: [
                        for (final r in _reviewRubrics)
                          DropdownMenuItem<int>(
                            value: idOf(r),
                            child: Text(
                              textOf(
                                r,
                                'name',
                                textOf(r, 'title', 'Rubric #${idOf(r)}'),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => update(() => rubricId = v),
                    ),
                  ],
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () {
                    setState(() {
                      _scope = scope;
                      _mode = mode;
                      _selectedRubricId = rubricId;
                      if (mode == 'PROGRESS') _files.clear();
                    });
                    Navigator.pop(sheet);
                  },
                  child: const Text('Áp dụng'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ComposerExitGuard(
    controller: _query,
    sending: _busy,
    hasContext: _files.isNotEmpty,
    child: Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            OctoAiMascot(
              variant: OctoMascotVariant.header,
              mood: _busy
                  ? OctoMascotMood.thinking
                  : _error != null
                  ? OctoMascotMood.oops
                  : OctoMascotMood.idle,
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Octo-AI · Trợ lý học vụ',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Lệnh nhanh /',
            onPressed: _busy
                ? null
                : () =>
                      setState(() => _showSlashCommands = !_showSlashCommands),
            icon: Icon(
              Icons.bolt_outlined,
              color: _showSlashCommands ? AppColors.assistantPrimary : null,
            ),
          ),
          IconButton(
            tooltip: 'Tùy chọn',
            onPressed: _busy || _loading ? null : _options,
            icon: const Icon(Icons.tune),
          ),
          if (_id != null)
            PopupMenuButton<String>(
              key: const Key('ai-chat-export-btn'),
              tooltip: 'Xuất hội thoại',
              icon: const Icon(Icons.file_download_outlined),
              onSelected: (fmt) =>
                  _exportAiConversation(context, widget.auth, _id!, fmt),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'md', child: Text('Xuất Markdown (.md)')),
                PopupMenuItem(value: 'docx', child: Text('Xuất Word (.docx)')),
                PopupMenuItem(value: 'pdf', child: Text('Xuất PDF (.pdf)')),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => Column(
            children: [
              Expanded(
                child: ListView(
                  controller: _scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(20),
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        StatusBadge(
                          _scopeLabel(_scope),
                          tone: StatusTone.info,
                          icon: Icons.public_outlined,
                        ),
                        StatusBadge(
                          _modeLabel(_mode),
                          tone: StatusTone.primary,
                          icon: Icons.auto_awesome_outlined,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_loading || _busy)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Trợ lý đang xử lý',
                      ),

                    if (_more)
                      OutlinedButton(
                        onPressed: _loading ? null : () => _load(older: true),
                        child: const Text('Tin cũ hơn'),
                      ),
                    if (_turns.isEmpty &&
                        !_loading &&
                        !_busy &&
                        _streamingQuery == null &&
                        _unsyncedResponse == null)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Surface(
                            color: AppColors.assistantSubtle,
                            borderColor: AppColors.assistantBorder,
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              children: [
                                OctoAiMascot(
                                  variant: OctoMascotVariant.welcome,
                                  mood: OctoMascotMood.happy,
                                  interactive: true,
                                  onQuipChanged: (q) =>
                                      setState(() => _octoQuip = q),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Xin chào ${widget.auth.user?.fullName ?? 'bạn'}!',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.assistantDeep,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _octoQuip,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.assistantPrimary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                const Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    StatusBadge(
                                      '4 tệp · 18 định dạng ≤ 20 MB',
                                      tone: StatusTone.info,
                                    ),
                                    StatusBadge(
                                      'Gõ / lệnh nhanh',
                                      tone: StatusTone.primary,
                                    ),
                                    StatusBadge(
                                      'Dẫn chứng nguồn',
                                      tone: StatusTone.success,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          for (final prompt in [
                            if (widget.projectId != null)
                              'Việc nào đang chặn tiến độ đồ án?',
                            if (widget.auth.user?.isStudent == true)
                              'Gợi ý dàn ý báo cáo tuần này cho nhóm'
                            else
                              'Soạn biên bản và đầu việc cần chốt sau buổi họp',
                            'Tiêu chí đánh giá và quy định nộp hồ sơ là gì?',
                          ])
                            RecordTile(
                              title: prompt,
                              subtitle: 'Chạm để điền nhanh vào ô hỏi',
                              icon: Icons.north_west,
                              badgeTone: StatusTone.info,
                              onTap: _busy ? null : () => _query.text = prompt,
                            ),
                        ],
                      ),
                    for (final turn in _turns) ...[
                      _AiQuestion(textOf(turn, 'query')),
                      const SizedBox(height: 10),
                      Surface(
                        color: AppColors.surface,
                        borderColor: AppColors.assistantBorder,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Padding(
                              padding: EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  OctoAiMascot(
                                    variant: OctoMascotVariant.badge,
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'Octo-AI',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.assistantPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ...aiContent(
                              context,
                              widget.auth,
                              objectOf(turn['response']),
                              projectId: widget.projectId,
                              includeFooter: false,
                            ),
                            _turnExtras(objectOf(turn['response'])),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_streamingQuery != null) ...[
                      _AiQuestion(_streamingQuery!),
                      const SizedBox(height: 12),
                      Surface(
                        color: AppColors.assistantSubtle,
                        borderColor: AppColors.assistantBorder,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                OctoAiMascot(
                                  variant: OctoMascotVariant.typing,
                                  mood: OctoMascotMood.thinking,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Octo-AI đang tổng hợp dữ liệu…',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.assistantDeep,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (_streamPreview != null &&
                                _streamPreview!.trim().isNotEmpty) ...[
                              const SizedBox(height: 10),
                              SelectableBody(_streamPreview!),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (_unsyncedResponse != null) ...[
                      _AiQuestion(_unsyncedQuery!),
                      const SizedBox(height: 12),
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            OctoAiMascot(variant: OctoMascotVariant.badge),
                            SizedBox(width: 6),
                            Text(
                              'Octo-AI',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.assistantPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ...aiContent(
                        context,
                        widget.auth,
                        _unsyncedResponse!,
                        projectId: widget.projectId,
                        includeFooter: false,
                      ),
                      _turnExtras(_unsyncedResponse!),
                    ],
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Notice(
                          _error!,
                          retry: _busy || _id == null ? null : _load,
                        ),
                      ),
                  ],
                ),
              ),
              DecoratedBox(
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.border)),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: viewport.maxHeight * .5,
                  ),
                  child: SingleChildScrollView(
                    reverse: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_showSlashCommands)
                          Builder(
                            builder: (_) {
                              final raw = _query.text.trim().toLowerCase();
                              final filter = raw.startsWith('/') ? raw : '';
                              final all = _slashCommandsForUser();
                              final matched = filter.length <= 1
                                  ? all
                                  : all
                                        .where(
                                          (cmd) =>
                                              cmd.$1.toLowerCase().contains(
                                                filter,
                                              ) ||
                                              cmd.$2.toLowerCase().contains(
                                                filter.substring(1),
                                              ),
                                        )
                                        .toList();
                              final list = matched.isEmpty ? all : matched;
                              return Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  10,
                                  12,
                                  0,
                                ),
                                child: HorizontalChoices(
                                  children: [
                                    for (final cmd in list)
                                      ActionChip(
                                        avatar: const Icon(
                                          Icons.bolt_outlined,
                                          size: 15,
                                          color: AppColors.assistantPrimary,
                                        ),
                                        label: Text('${cmd.$1} · ${cmd.$2}'),
                                        onPressed: _busy
                                            ? null
                                            : () => _applySlashCommand(cmd.$3),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        if (_files.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (var i = 0; i < _files.length; i++)
                                  InputChip(
                                    label: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth:
                                            (MediaQuery.sizeOf(context).width -
                                                    120)
                                                .clamp(120.0, 260.0),
                                      ),
                                      child: Text(
                                        _files[i].name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    onDeleted: _busy
                                        ? null
                                        : () => setState(
                                            () => _files.removeAt(i),
                                          ),
                                  ),
                              ],
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              IconButton(
                                tooltip: 'Đính kèm tài liệu cho AI',
                                onPressed: _busy || _mode == 'PROGRESS'
                                    ? null
                                    : _attach,
                                icon: const Icon(Icons.attach_file),
                              ),
                              Expanded(
                                child: TextField(
                                  controller: _query,
                                  enabled: !_busy,
                                  minLines: 1,
                                  maxLines: 4,
                                  maxLength: 2000,
                                  onChanged: (value) {
                                    final wantsSlash =
                                        value.trim() == '/' ||
                                        value.startsWith('/');
                                    if (wantsSlash ||
                                        wantsSlash != _showSlashCommands) {
                                      setState(
                                        () => _showSlashCommands = wantsSlash,
                                      );
                                    }
                                  },
                                  decoration: const InputDecoration(
                                    hintText:
                                        'Hỏi Octo-AI hoặc gõ / lệnh nhanh…',
                                    counterText: '',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              if (_busy && _streamSub != null)
                                IconButton.filledTonal(
                                  key: const Key('ai-stop-stream-btn'),
                                  tooltip: 'Dừng phản hồi AI',
                                  onPressed: _stopStreaming,
                                  icon: const Icon(Icons.stop_rounded),
                                )
                              else
                                IconButton.filled(
                                  tooltip: _mode == 'PROGRESS'
                                      ? 'Xem tiến độ'
                                      : 'Gửi câu hỏi',
                                  onPressed: _busy || _loading ? null : _ask,
                                  icon: _busy
                                      ? const SizedBox.square(
                                          dimension: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.arrow_upward),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

List<Widget> _buildDeliverableReviewContent(
  Json review, {
  required bool includeFooter,
}) {
  final widgets = <Widget>[];
  String nonGradingStatus(Object? raw) {
    final code = '${raw ?? ''}'.trim().toUpperCase();
    return switch (code) {
      'READY' ||
      'PASS' ||
      'PASSED' ||
      'COMPLETE' ||
      'COMPLETE_SECTION' => 'Đầy đủ mục',
      'WARNING' ||
      'WARN' ||
      'NEEDS_WORK' ||
      'NEEDS_REVIEW' => 'Cần rà soát thêm',
      'FAIL' ||
      'FAILED' ||
      'BLOCKING_ISSUES' ||
      'MISSING' ||
      'NOT_FOUND' => 'Chưa thấy',
      '' => 'Tham khảo',
      _ => statusText(code),
    };
  }

  final overall = nonGradingStatus(
    review['overallStatus'] ?? review['readinessStatus'] ?? review['status'],
  );
  final summary = textOf(
    review,
    'summary',
    textOf(review, 'executiveSummary', ''),
  );
  if (summary.isNotEmpty) {
    widgets.add(_AiReadingSection('Tổng quan rà soát ($overall)', summary));
  } else {
    widgets.add(
      _AiReadingSection(
        'Trạng thái rà soát',
        '$overall (Gợi ý tham khảo phi chấm điểm).',
      ),
    );
  }
  final findings = review['criteria'] is List
      ? recordsOf(review['criteria'])
      : review['findings'] is List
      ? recordsOf(review['findings'])
      : review['items'] is List
      ? recordsOf(review['items'])
      : review['checklist'] is List
      ? recordsOf(review['checklist'])
      : const <Json>[];
  if (findings.isNotEmpty) {
    widgets.add(
      Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Các đầu mục cần rà soát',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 8),
            for (final f in findings)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          textOf(
                            f,
                            'criterionName',
                            textOf(
                              f,
                              'title',
                              textOf(
                                f,
                                'section',
                                textOf(f, 'criterion', 'Mục'),
                              ),
                            ),
                          ),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.text,
                          ),
                        ),
                        StatusBadge(
                          nonGradingStatus(f['status'] ?? f['verdict']),
                          tone: StatusBadge.toneForStatus(
                            '${f['status'] ?? f['verdict'] ?? ''}',
                          ),
                        ),
                      ],
                    ),
                    ...() {
                      final lines = <String>[];
                      final note = textOf(
                        f,
                        'note',
                        textOf(f, 'detail', textOf(f, 'suggestion', '')),
                      );
                      if (note.isNotEmpty) lines.add(note);
                      if (f['findings'] is List) {
                        for (final s
                            in (f['findings'] as List).whereType<String>()) {
                          if (s.trim().isNotEmpty) lines.add('• ${s.trim()}');
                        }
                      }
                      if (f['missingEvidence'] is List) {
                        for (final s
                            in (f['missingEvidence'] as List)
                                .whereType<String>()) {
                          if (s.trim().isNotEmpty) {
                            lines.add('• Minh chứng thiếu: ${s.trim()}');
                          }
                        }
                      }
                      if (f['suggestions'] is List) {
                        for (final s
                            in (f['suggestions'] as List).whereType<String>()) {
                          if (s.trim().isNotEmpty) {
                            lines.add('• Gợi ý: ${s.trim()}');
                          }
                        }
                      }
                      if (lines.isEmpty) return const <Widget>[];
                      return [
                        const SizedBox(height: 2),
                        Text(
                          lines.join('\n'),
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: AppColors.textSoft,
                          ),
                        ),
                      ];
                    }(),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
  final suggestions = review['suggestions'] is List
      ? (review['suggestions'] as List).whereType<String>().toList()
      : review['recommendations'] is List
      ? (review['recommendations'] as List).whereType<String>().toList()
      : const <String>[];
  if (suggestions.isNotEmpty) {
    widgets.add(
      _AiReadingSection(
        'Gợi ý cải thiện',
        suggestions.map((s) => '• $s').join('\n'),
      ),
    );
  }
  if (includeFooter) {
    widgets.add(
      const AcademicNotice(
        tone: NoticeTone.info,
        message: 'Kết quả AI chỉ phục vụ rà soát hồ sơ tham khảo, không thay thế nhận xét hay quyết định học vụ.',
      ),
    );
  }
  return widgets;
}

class AiRunsScreen extends StatelessWidget {
  const AiRunsScreen({super.key, required this.auth, required this.projectId});
  final AuthController auth;
  final int projectId;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Lịch sử AI')),
    body: PagedRecords(
      auth: auth,
      showHeading: false,
      path: '/api/v1/projects/$projectId/ai/runs',
      title: 'Phân tích đã lưu',
      emptyText: 'Chưa có phân tích AI được lưu.',
      item: (context, row, refresh) {
        final kind = row['kind'] as String?;
        final runStatus = textOf(row, 'status', '').toUpperCase();
        final scopeChanged =
            textOf(row, 'errorCode', '').toUpperCase() ==
            'AI_HISTORY_SCOPE_CHANGED';
        return RecordTile(
          title: switch (kind) {
            'PROJECT_ASK' => 'Hỏi đáp đồ án',
            'REPORT_SUMMARY' => 'Tóm tắt báo cáo',
            'PROGRESS_ANALYSIS' => 'Phân tích tiến độ',
            'DELIVERABLE_REVIEW' => 'Rà soát sản phẩm',
            _ => 'Kết quả AI',
          },
          subtitle: [
            displayDate(row['startedAt']),
            if (scopeChanged) 'Phạm vi dữ liệu đã thay đổi',
          ].join(' · '),
          badge: switch (kind) {
            'PROJECT_ASK' => 'Hỏi đáp',
            'REPORT_SUMMARY' => 'Báo cáo',
            'PROGRESS_ANALYSIS' => 'Tiến độ',
            'DELIVERABLE_REVIEW' => 'Sản phẩm',
            _ => 'AI',
          },
          badgeTone: switch (kind) {
            'PROGRESS_ANALYSIS' => StatusTone.primary,
            'REPORT_SUMMARY' => StatusTone.info,
            'DELIVERABLE_REVIEW' => StatusTone.warning,
            _ => StatusTone.success,
          },
          secondaryBadge: scopeChanged
              ? 'Đổi phạm vi'
              : (runStatus.isNotEmpty ? statusText(runStatus) : null),
          secondaryBadgeTone: scopeChanged
              ? StatusTone.warning
              : StatusBadge.toneForStatus(runStatus),
          icon: switch (kind) {
            'PROJECT_ASK' => Icons.question_answer_outlined,
            'REPORT_SUMMARY' => Icons.summarize_outlined,
            'PROGRESS_ANALYSIS' => Icons.analytics_outlined,
            'DELIVERABLE_REVIEW' => Icons.fact_check_outlined,
            _ => Icons.auto_awesome_outlined,
          },
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => AiDocumentScreen(
                auth: auth,
                title: 'Kết quả AI',
                projectId: projectId,
                load: () => auth.request(
                  '/api/v1/projects/$projectId/ai/runs/${idOf(row)}',
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Thin compatibility wrapper delegating to the unified [StudentResultScreen].
class PublishedResultScreen extends StatelessWidget {
  const PublishedResultScreen({
    super.key,
    required this.auth,
    required this.projectId,
  });
  final AuthController auth;
  final int projectId;

  @override
  Widget build(BuildContext context) =>
      StudentResultScreen(auth: auth, projectId: projectId);
}
