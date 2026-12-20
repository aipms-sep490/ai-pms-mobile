import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/auth/project_role_context.dart';
import '../../core/sync/sync_bus_mixin.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/paged_records.dart';
import '../../ui/remote_page.dart';
import '../../ui/safe_document_preview_sheet.dart';
import '../auth/auth_controller.dart';
import '../gates_final/document_annotations_sheet.dart';
import 'pinned_resources_screen.dart';
import 'workspace_models.dart';

export '../peer_eval/champion_box_voting_screen.dart' show PeerEvaluationScreen;

/// 1-tap team Working Agreement view and member consent screen.
class WorkingAgreementScreen extends StatefulWidget {
  const WorkingAgreementScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback onChanged;

  @override
  State<WorkingAgreementScreen> createState() => _WorkingAgreementScreenState();
}

class _WorkingAgreementScreenState extends State<WorkingAgreementScreen> {
  int _revision = 0;
  bool _saving = false;
  String? _message;
  bool _failed = false;

  Future<void> _accept(Json agreement) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/working-agreement/acceptances',
        method: 'POST',
        body: {
          'agreementId': idOf(agreement),
          'concurrencyToken': textOf(agreement, 'concurrencyToken', ''),
        },
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Bạn đã xác nhận đồng thuận quy ước làm việc.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
          if (error is ApiException && error.requiresReload) {
            _revision++;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<Json> _parseSections(Json agreement) {
    final raw = agreement['contentJson'];
    if (raw is! String || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return recordsOf(decoded);
      if (decoded is Json && decoded['sections'] is List) {
        return recordsOf(decoded['sections']);
      }
    } catch (_) {}
    return [
      {'title': 'Nội dung quy ước', 'body': raw},
    ];
  }

  String _humanizeAgreementReason(String raw) => switch (raw.toUpperCase()) {
    'WORKING_AGREEMENT_REQUIRED' =>
      'Cần ban hành và đạt đồng thuận Quy ước làm việc để kích hoạt đồ án.',
    'WORKING_AGREEMENT_PENDING_ACCEPTANCES' =>
      'Vẫn còn thành viên chưa ký đồng thuận quy ước làm việc.',
    'WORKING_AGREEMENT_DRAFT_NOT_PUBLISHED' =>
      'Bản nháp quy ước chưa được Trưởng nhóm ban hành.',
    'WORKING_AGREEMENT_ALREADY_ACCEPTED' =>
      'Bạn đã ký đồng thuận phiên bản quy ước này.',
    'WORKING_AGREEMENT_LOCKED' => 'Quy ước làm việc đã được khóa hiệu lực.',
    _ => statusText(raw),
  };

  Future<void> _openDraftEditor(Json? existing) async {
    if (_saving) return;
    final sections = existing != null
        ? _parseSections(existing)
        : const <Json>[];
    final initialBody = sections.isNotEmpty
        ? sections
              .map(
                (s) =>
                    '## ${textOf(s, 'title', 'Điều khoản')}\n${textOf(s, 'body', '')}',
              )
              .join('\n\n')
        : '## Thời gian họp & phản hồi\nHọp định kỳ hàng tuần, phản hồi tin nhắn trong 24 giờ.\n\n## Phân công & chất lượng\nĐính kèm minh chứng rõ ràng trước khi chuyển Chờ duyệt.';
    final bodyCtrl = TextEditingController(text: initialBody);
    bool draftingAi = false;
    final result = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setSheet) => KeyboardSafeSheet(
          title: existing == null
              ? 'Soạn Quy ước làm việc'
              : 'Chỉnh sửa bản nháp Quy ước',
          subtitle: 'Mỗi mục bắt đầu bằng "## Tiêu đề" (hoặc dùng Gợi ý AI).',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('agreement-ai-draft-btn'),
                  onPressed: draftingAi
                      ? null
                      : () async {
                          setSheet(() => draftingAi = true);
                          try {
                            final raw = await widget.auth.request(
                              '/api/v1/ai-suite/projects/${widget.projectId}/working-agreement/draft',
                              method: 'POST',
                              body: const {},
                            );
                            if (!sheetCtx.mounted) return;
                            if (raw is Map) {
                              final m = objectOf(raw);
                              final rawText = textOf(
                                m,
                                'content',
                                textOf(m, 'draftMarkdown', ''),
                              );
                              if (rawText.isNotEmpty) {
                                bodyCtrl.text = rawText;
                              } else if (m['sections'] is List) {
                                final secs = recordsOf(m['sections']);
                                bodyCtrl.text = secs
                                    .map(
                                      (s) =>
                                          '## ${textOf(s, 'title', 'Điều khoản')}\n${textOf(s, 'body', '')}',
                                    )
                                    .join('\n\n');
                              }
                            }
                          } catch (e) {
                            if (sheetCtx.mounted) {
                              ScaffoldMessenger.of(sheetCtx).showSnackBar(
                                SnackBar(content: Text(errorText(e))),
                              );
                            }
                          } finally {
                            if (sheetCtx.mounted) {
                              setSheet(() => draftingAi = false);
                            }
                          }
                        },
                  icon: draftingAi
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome_outlined, size: 17),
                  label: Text(
                    draftingAi ? 'AI đang soạn…' : 'Gợi ý điều khoản bằng AI',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('agreement-draft-content-field'),
                controller: bodyCtrl,
                minLines: 6,
                maxLines: 12,
                maxLength: 8000,
                decoration: const InputDecoration(
                  labelText: 'Nội dung các điều khoản',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(sheetCtx),
                    child: const Text('Hủy'),
                  ),
                  FilledButton(
                    key: const Key('agreement-draft-save-btn'),
                    onPressed: () =>
                        Navigator.pop(sheetCtx, bodyCtrl.text.trim()),
                    child: const Text('Lưu bản nháp'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    bodyCtrl.dispose();
    if (!mounted || result == null || result.isEmpty) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      // Parse "## Heading" blocks into structured sections JSON
      final parsedSections = <Json>[];
      final blocks = result.split(RegExp(r'\n(?=#{1,3}\s+)'));
      for (final block in blocks) {
        final lines = block.trim().split('\n');
        if (lines.isEmpty) continue;
        final first = lines.first.trim();
        if (first.startsWith('#')) {
          final title = first.replaceFirst(RegExp(r'^#+\s*'), '').trim();
          final body = lines.skip(1).join('\n').trim();
          parsedSections.add({
            'title': title.isEmpty ? 'Điều khoản' : title,
            'body': body,
          });
        } else {
          parsedSections.add({
            'title': 'Nội dung quy ước',
            'body': block.trim(),
          });
        }
      }
      final expectedLatestVersion =
          (existing?['version'] as num?)?.toInt() ??
          (existing?['latestVersion'] as num?)?.toInt() ??
          0;
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/working-agreement/draft',
        method: 'PUT',
        body: {
          'expectedLatestVersion': expectedLatestVersion,
          if (existing != null &&
              textOf(existing, 'concurrencyToken', '').isNotEmpty)
            'concurrencyToken': textOf(existing, 'concurrencyToken', ''),
          'sections': parsedSections,
        },
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã lưu bản nháp Quy ước làm việc.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _publishDraft(Json agreement) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/working-agreement/publish',
        method: 'POST',
        body: {
          'agreementId': idOf(agreement),
          'concurrencyToken': textOf(agreement, 'concurrencyToken', ''),
        },
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message =
              'Đã ban hành Quy ước làm việc để các thành viên ký xác nhận.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _forceActivate() async {
    if (_saving) return;
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Kích hoạt đồ án cưỡng chế?'),
        content: TextField(
          controller: reasonCtrl,
          minLines: 2,
          maxLines: 4,
          maxLength: 500,
          decoration: const InputDecoration(
            labelText: 'Lý do Bộ môn chủ trì kích hoạt (bắt buộc)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              final text = reasonCtrl.text.trim();
              if (text.length >= 10) Navigator.pop(dialog, text);
            },
            child: const Text('Xác nhận kích hoạt'),
          ),
        ],
      ),
    );
    reasonCtrl.dispose();
    if (!mounted || reason == null) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/working-agreement/force-activate',
        method: 'POST',
        body: {'reason': reason},
      );
      widget.onChanged();
      if (mounted) {
        setState(() {
          _failed = false;
          _message = 'Đã kích hoạt đồ án theo quyền Bộ môn chủ trì.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _message = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openHistorySheet() async {
    List<Json> items = const [];
    try {
      final raw = await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/working-agreement/history?page=1&pageSize=20',
      );
      items = raw is Map && raw['items'] is List
          ? recordsOf(raw['items'])
          : raw is List
          ? recordsOf(raw)
          : const <Json>[];
    } catch (_) {}
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => KeyboardSafeSheet(
        title: 'Lịch sử phiên bản Quy ước',
        child: items.isEmpty
            ? const Text('Chưa có lịch sử phiên bản trước đó.')
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in items)
                    RecordTile(
                      title: 'Phiên bản v${item['version'] ?? 1}',
                      icon: Icons.history_outlined,
                      badge: statusText(item['status']),
                      badgeTone: StatusBadge.toneForStatus(
                        item['status'] as String?,
                      ),
                      subtitle: [
                        if (item['publishedAt'] != null)
                          'Ban hành: ${displayDate(item['publishedAt'])}',
                        if (item['updatedAt'] != null)
                          'Cập nhật: ${displayDate(item['updatedAt'])}',
                      ].join(' · '),
                    ),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Quy ước làm việc'),
        automaticallyImplyLeading: !_saving,
        actions: [
          IconButton(
            key: const Key('agreement-history-btn'),
            tooltip: 'Lịch sử phiên bản',
            onPressed: _saving ? null : _openHistorySheet,
            icon: const Icon(Icons.history_outlined),
          ),
        ],
      ),
      body: RemotePage<({Json? agreement, Json? activeFallback, ProjectRoleContext roleCtx})>(
        title: 'Quy ước làm việc',
        showHeading: false,
        revision: _revision,
        load: () async {
          final results = await Future.wait<Object?>([
            widget.auth.request(
              '/api/v1/projects/${widget.projectId}/working-agreement',
            ),
            ProjectRoleContext.resolve(
              widget.auth,
              widget.projectId,
            ).catchError(
              (_) => ProjectRoleContext(projectId: widget.projectId),
            ),
          ]);
          final agreement = results[0] == null ? null : objectOf(results[0]);
          final roleCtx = results[1] as ProjectRoleContext;
          Json? activeFallback;
          // Preserve displaying active agreement when a newer DRAFT exists
          if (agreement != null &&
              textOf(agreement, 'status', '').toUpperCase() == 'DRAFT') {
            try {
              final hist = await widget.auth.request(
                '/api/v1/projects/${widget.projectId}/working-agreement/history?page=1&pageSize=10',
              );
              final list = hist is Map && hist['items'] is List
                  ? recordsOf(hist['items'])
                  : hist is List
                  ? recordsOf(hist)
                  : const <Json>[];
              for (final h in list) {
                final st = textOf(h, 'status', '').toUpperCase();
                if (st == 'ACTIVE' || st == 'PUBLISHED') {
                  activeFallback = h;
                  break;
                }
              }
            } catch (_) {}
          }
          return (
            agreement: agreement,
            activeFallback: activeFallback,
            roleCtx: roleCtx,
          );
        },
        content: (context, bundle, refresh) {
          final agreement = bundle.agreement;
          final roleCtx = bundle.roleCtx;
          final memberNameById = <int, String>{
            for (final m in roleCtx.teamMembers)
              if (((m['userId'] ?? m['studentUserId']) as num?) != null)
                ((m['userId'] ?? m['studentUserId']) as num).toInt(): textOf(
                  m,
                  'fullName',
                  'Thành viên',
                ),
          };
          if (agreement == null) {
            return [
              if (_message != null) ...[
                FeedbackBanner(_message!, failed: _failed),
                const SizedBox(height: 14),
              ],
              EmptyStateCard(
                icon: Icons.handshake_outlined,
                tone: StatusTone.info,
                title: 'Nhóm chưa phát hành quy ước làm việc.',
                subtitle: roleCtx.isTeamLeader
                    ? 'Trưởng nhóm có thể soạn ngay quy ước hoặc dùng AI gợi ý.'
                    : 'Trưởng nhóm có thể soạn và phát hành quy ước ngay trên ứng dụng hoặc web.',
                action: roleCtx.isTeamLeader
                    ? FilledButton.icon(
                        key: const Key('agreement-create-draft-btn'),
                        onPressed: _saving
                            ? null
                            : () => _openDraftEditor(null),
                        icon: const Icon(Icons.edit_note_outlined, size: 18),
                        label: const Text('Soạn Quy ước làm việc'),
                      )
                    : null,
              ),
              if (roleCtx.isLeadDepartmentStaff) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const Key('agreement-force-activate-btn'),
                  onPressed: _saving ? null : _forceActivate,
                  icon: const Icon(Icons.bolt_outlined, size: 18),
                  label: const Text('Kích hoạt đồ án cưỡng chế (Bộ môn)'),
                ),
              ],
            ];
          }
          final acceptedByMe = agreement['acceptedByMe'] == true;
          final acceptances = agreement['acceptances'] is List
              ? recordsOf(agreement['acceptances'])
              : const <Json>[];
          final signedUserIds = acceptances
              .map((a) => (a['userId'] as num?)?.toInt() ?? 0)
              .where((id) => id > 0)
              .toSet();
          final pendingMembers = roleCtx.teamMembers.where((m) {
            final uid =
                (m['userId'] as num?)?.toInt() ??
                (m['studentUserId'] as num?)?.toInt() ??
                0;
            return uid > 0 && !signedUserIds.contains(uid);
          }).toList();
          final memberCount =
              (agreement['memberCount'] as num?)?.toInt() ??
              (roleCtx.teamMembers.isNotEmpty ? roleCtx.teamMembers.length : 0);
          final sections = _parseSections(agreement);
          final status = textOf(agreement, 'status').toUpperCase();
          final actions = agreement['actions'] is List
              ? recordsOf(agreement['actions'])
              : const <Json>[];
          Json? acceptAction;
          for (final action in actions) {
            if (textOf(action, 'code', '').toLowerCase() ==
                'accept_working_agreement') {
              acceptAction = action;
              break;
            }
          }
          final readiness = agreement['readiness'] is Map
              ? objectOf(agreement['readiness'])
              : null;
          final readinessReasons =
              readiness != null && readiness['reasons'] is List
              ? (readiness['reasons'] as List)
                    .map((r) => '$r'.trim())
                    .where((r) => r.isNotEmpty)
                    .toList()
              : const <String>[];
          final canAccept = acceptAction != null
              ? acceptAction['allowed'] == true && !acceptedByMe
              : !acceptedByMe &&
                    (status == 'ACTIVE' || status == 'PUBLISHED') &&
                    agreement['canAccept'] != false &&
                    (widget.auth.user?.isStudent ?? false);

          return [
            if (_message != null) ...[
              FeedbackBanner(_message!, failed: _failed),
              const SizedBox(height: 14),
            ],
            if (bundle.activeFallback != null) ...[
              AcademicNotice(
                tone: NoticeTone.info,
                title:
                    'Bản hiệu lực hiện hành: v${bundle.activeFallback!['version'] ?? 1}',
                message:
                    'Nhóm đang soạn bản nháp mới v${agreement['version'] ?? 2}. Bản hiệu lực cũ vẫn áp dụng cho đến khi bản mới được ban hành.',
              ),
              const SizedBox(height: 12),
            ],
            AcademicHeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Text(
                          'Phiên bản v${agreement['version'] ?? 1}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                        StatusBadge(
                          statusText(status),
                          tone: StatusBadge.toneForStatus(status),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  ProgressBarRow(
                    label:
                        'Đã đồng thuận: ${acceptances.length}/$memberCount thành viên',
                    valueLabel: memberCount > 0
                        ? '${((acceptances.length / memberCount) * 100).round()}%'
                        : '0%',
                    progress: memberCount > 0
                        ? acceptances.length / memberCount
                        : 0.0,
                    color: AppColors.confirm,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (roleCtx.isTeamLeader || roleCtx.isLeadDepartmentStaff) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (roleCtx.isTeamLeader)
                    OutlinedButton.icon(
                      key: const Key('agreement-edit-draft-btn'),
                      onPressed: _saving
                          ? null
                          : () => _openDraftEditor(agreement),
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      label: Text(
                        status == 'DRAFT' ? 'Sửa bản nháp' : 'Soạn bản mới',
                      ),
                    ),
                  if (roleCtx.isTeamLeader && status == 'DRAFT')
                    FilledButton.icon(
                      key: const Key('agreement-publish-btn'),
                      onPressed: _saving
                          ? null
                          : () => _publishDraft(agreement),
                      icon: const Icon(Icons.publish_outlined, size: 17),
                      label: const Text('Ban hành quy ước'),
                    ),
                  if (roleCtx.isLeadDepartmentStaff)
                    OutlinedButton.icon(
                      key: const Key('agreement-force-activate-btn'),
                      onPressed: _saving ? null : _forceActivate,
                      icon: const Icon(Icons.bolt_outlined, size: 17),
                      label: const Text('Kích hoạt cưỡng chế'),
                    ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            if (canAccept) ...[
              AcademicAction(
                buttonKey: const Key('accept-agreement-button'),
                label: _saving ? 'Đang xác nhận…' : 'Đồng ý quy ước làm việc',
                intent: ActionIntent.confirm,
                loading: _saving,
                onPressed: () => _accept(agreement),
              ),
              const SizedBox(height: 18),
            ] else if (acceptedByMe) ...[
              const AcademicNotice(
                tone: NoticeTone.success,
                title: 'Bạn đã xác nhận đồng thuận',
                message: 'Phiên bản hiện hành đã ghi nhận sự đồng ý của bạn.',
              ),
              const SizedBox(height: 18),
            ] else if (readinessReasons.isNotEmpty) ...[
              AcademicNotice(
                tone: NoticeTone.info,
                title: 'Trạng thái quy ước nhóm',
                message: readinessReasons
                    .map(_humanizeAgreementReason)
                    .join(' · '),
              ),
              const SizedBox(height: 18),
            ],
            if (acceptances.isNotEmpty) ...[
              SectionHeader(
                'Thành viên đã xác nhận',
                icon: Icons.how_to_reg_outlined,
                trailing: StatusBadge(
                  '${acceptances.length}/$memberCount',
                  tone: acceptances.length >= memberCount && memberCount > 0
                      ? StatusTone.success
                      : StatusTone.info,
                ),
              ),
              const SizedBox(height: 8),
              for (final acc in acceptances)
                Builder(
                  builder: (_) {
                    final uid = (acc['userId'] as num?)?.toInt() ?? 0;
                    final displayName = textOf(
                      acc,
                      'fullName',
                      textOf(
                        acc,
                        'userName',
                        memberNameById[uid] ?? 'Thành viên nhóm',
                      ),
                    );
                    return RecordTile(
                      title: displayName,
                      leadingWidget: InitialsAvatar(
                        name: displayName,
                        size: 36,
                      ),
                      badge: 'Đã đồng thuận',
                      badgeTone: StatusTone.success,
                      subtitle: acc['acceptedAt'] != null
                          ? 'Xác nhận lúc ${displayDate(acc['acceptedAt'])}'
                          : 'Đã ký quy ước nhóm',
                    );
                  },
                ),
              const SizedBox(height: 12),
            ],
            if (pendingMembers.isNotEmpty) ...[
              SectionHeader(
                'Đang chờ ký xác nhận',
                icon: Icons.hourglass_bottom_outlined,
                trailing: StatusBadge(
                  '${pendingMembers.length} người',
                  tone: StatusTone.warning,
                ),
              ),
              const SizedBox(height: 8),
              for (final m in pendingMembers)
                RecordTile(
                  title: textOf(m, 'fullName', 'Thành viên'),
                  leadingWidget: InitialsAvatar(
                    name: textOf(m, 'fullName', 'TV'),
                    size: 36,
                  ),
                  badge: 'Chờ ký',
                  badgeTone: StatusTone.warning,
                  subtitle: m['isLeader'] == true
                      ? 'Trưởng nhóm'
                      : 'Thành viên',
                ),
              const SizedBox(height: 14),
            ],
            for (final section in sections)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Surface(
                  child: ContentSection(
                    textOf(section, 'title', 'Điều khoản'),
                    textOf(section, 'body', ''),
                  ),
                ),
              ),
          ];
        },
      ),
    ),
  );
}

/// Project Action Items list with valid V4 source selection and terminal-state protection.
class ActionItemsScreen extends StatefulWidget {
  const ActionItemsScreen({
    super.key,
    required this.auth,
    required this.projectId,
    required this.onChanged,
    this.meetingId,
    this.progressReportId,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback onChanged;
  final int? meetingId;
  final int? progressReportId;

  @override
  State<ActionItemsScreen> createState() => _ActionItemsScreenState();
}

class _ActionItemsScreenState extends State<ActionItemsScreen>
    with SyncBusMixin<ActionItemsScreen> {
  final _searchCtrl = TextEditingController();
  String _statusFilter = '';
  String _sourceFilter = '';
  String _search = '';
  int _revision = 0;
  bool _saving = false;
  bool _openingCreate = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Set<SyncTopic> get syncTopics => const {
    SyncTopic.tasks,
    SyncTopic.meetings,
    SyncTopic.reports,
    SyncTopic.project,
  };

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted && !_saving) setState(() => _revision++);
  }

  /// Exact BE transition matrix from `UpdateProjectActionItemStatusCommandHandler`.
  static List<String> _allowedNextStatuses(String raw) =>
      switch (raw.toUpperCase()) {
        'TODO' || 'OPEN' => const ['IN_PROGRESS', 'BLOCKED', 'CANCELLED'],
        'IN_PROGRESS' => const ['DONE', 'BLOCKED', 'TODO', 'CANCELLED'],
        'BLOCKED' => const ['IN_PROGRESS', 'TODO', 'CANCELLED'],
        'DONE' => const ['IN_PROGRESS'],
        'CANCELLED' => const ['TODO'],
        _ => const ['IN_PROGRESS', 'BLOCKED', 'CANCELLED'],
      };

  static String _transitionSubtitle(String from, String to) {
    if (from == 'DONE' && to == 'IN_PROGRESS') {
      return 'Mở lại việc đã hoàn thành (Trưởng nhóm / GVHD / Bộ môn)';
    }
    if (from == 'CANCELLED' && to == 'TODO') {
      return 'Khôi phục việc đã hủy (Trưởng nhóm / GVHD / Bộ môn)';
    }
    return switch (to) {
      'IN_PROGRESS' => 'Chuyển sang đang thực hiện',
      'DONE' => 'Xác nhận đã hoàn thành',
      'BLOCKED' => 'Đánh dấu đang gặp vướng mắc',
      'TODO' => 'Đưa về danh sách cần thực hiện',
      'CANCELLED' => 'Hủy mục hành động này',
      _ => statusText(to),
    };
  }

  Future<void> _changeStatus(Json item) async {
    if (_saving) return;
    final current = textOf(item, 'status', 'TODO').toUpperCase();
    final terminal = current == 'DONE' || current == 'CANCELLED';
    final options = _allowedNextStatuses(current);
    final nextStatus = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => KeyboardSafeSheet(
        title: 'Cập nhật trạng thái',
        subtitle: textOf(item, 'title'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!terminal) ...[
              ListTile(
                key: ValueKey('edit-action-item-${idOf(item)}'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.edit_outlined,
                  color: AppColors.primary,
                ),
                title: const Text('Chỉnh sửa nội dung & hạn'),
                subtitle: const Text(
                  'Cập nhật tiêu đề, mô tả, người phụ trách, hạn hoặc liên kết',
                ),
                onTap: () => Navigator.pop(sheet, '__EDIT__'),
              ),
              const Divider(height: 8),
            ],
            for (final target in options)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  target == 'DONE'
                      ? Icons.check_circle_outline
                      : target == 'CANCELLED'
                      ? Icons.cancel_outlined
                      : target == 'BLOCKED'
                      ? Icons.block_outlined
                      : target == 'IN_PROGRESS'
                      ? Icons.play_circle_outline
                      : Icons.radio_button_unchecked,
                  color: statusTonePalette(StatusBadge.toneForStatus(target))
                      .$1,
                ),
                title: Text(statusText(target)),
                subtitle: Text(_transitionSubtitle(current, target)),
                onTap: () => Navigator.pop(sheet, target),
              ),
          ],
        ),
      ),
    );
    if (!mounted || nextStatus == null) return;
    if (nextStatus == '__EDIT__') {
      await _create(editingItem: item);
      return;
    }

    if (nextStatus == 'DONE' || nextStatus == 'CANCELLED') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(
            nextStatus == 'DONE'
                ? 'Đánh dấu hoàn thành?'
                : 'Hủy mục hành động?',
          ),
          content: Text(
            nextStatus == 'DONE'
                ? 'Mục hành động sẽ chuyển sang Đã hoàn thành. Chỉ Trưởng nhóm hoặc GVHD mới có thể mở lại.'
                : 'Mục hành động sẽ chuyển sang Đã hủy. Chỉ Trưởng nhóm hoặc GVHD mới có thể khôi phục.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(nextStatus == 'DONE' ? 'Hoàn thành' : 'Xác nhận hủy'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }

    setState(() => _saving = true);
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/action-items/${idOf(item)}/status',
        method: 'POST',
        body: {
          'status': nextStatus,
          'concurrencyToken': item['concurrencyToken'],
        },
      );
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.meetings,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) setState(() => _revision++);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorText(error))));
        if (error is ApiException && error.requiresReload) {
          setState(() => _revision++);
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<
    ({
      List<Json> meetings,
      List<Json> reports,
      List<Json> members,
      List<Json> tasks,
      List<Json> milestones,
    })
  >
  _fetchFormCatalogs({required bool needSources}) async {
    final results = await Future.wait<Object?>([
      if (needSources)
        widget.auth
            .request(
              '/api/v1/projects/${widget.projectId}/meetings?page=1&pageSize=20',
            )
            .catchError((_) => null)
      else
        Future<Object?>.value(null),
      if (needSources)
        widget.auth
            .request(
              '/api/v1/projects/${widget.projectId}/progress-reports?page=1&pageSize=20',
            )
            .catchError((_) => null)
      else
        Future<Object?>.value(null),
      ProjectRoleContext.resolve(
        widget.auth,
        widget.projectId,
      ).catchError((_) => ProjectRoleContext(projectId: widget.projectId)),
      widget.auth
          .request(
            '/api/v1/tasks/project/${widget.projectId}?page=1&pageSize=40',
          )
          .catchError((_) => null),
      widget.auth
          .request('/api/v1/milestones/project/${widget.projectId}')
          .catchError((_) => null),
    ]);
    final meetings = results[0] is Json && (results[0] as Json)['items'] is List
        ? recordsOf((results[0] as Json)['items'])
              .where((m) => m['status'] != 'CANCELLED')
              .toList()
        : const <Json>[];
    final reports = results[1] is Json && (results[1] as Json)['items'] is List
        ? recordsOf((results[1] as Json)['items'])
        : const <Json>[];
    final roleCtx = results[2] as ProjectRoleContext;
    final tasks = results[3] is Json && (results[3] as Json)['items'] is List
        ? recordsOf((results[3] as Json)['items'])
        : const <Json>[];
    final milestones = results[4] is List
        ? recordsOf(results[4])
        : const <Json>[];
    return (
      meetings: meetings,
      reports: reports,
      members: roleCtx.teamMembers,
      tasks: tasks,
      milestones: milestones,
    );
  }

  Future<void> _create({Json? editingItem}) async {
    if (_saving || _openingCreate) return;
    _openingCreate = true;
    try {
      final isEdit = editingItem != null;
      final needSources =
          !isEdit &&
          widget.meetingId == null &&
          widget.progressReportId == null;
      final catalogs = await _fetchFormCatalogs(needSources: needSources);
      if (!mounted) return;
      if (needSources &&
          catalogs.meetings.isEmpty &&
          catalogs.reports.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cần có ít nhất một cuộc họp hoặc báo cáo tiến độ để gắn mục hành động.',
            ),
          ),
        );
        return;
      }

      final payload = await showDialog<Json>(
        context: context,
        builder: (_) => _CreateActionItemDialog(
          fixedMeetingId: widget.meetingId,
          fixedReportId: widget.progressReportId,
          meetings: catalogs.meetings,
          reports: catalogs.reports,
          members: catalogs.members,
          tasks: catalogs.tasks,
          milestones: catalogs.milestones,
          editingItem: editingItem,
        ),
      );
      if (!mounted || payload == null) return;
      setState(() => _saving = true);
      if (isEdit) {
        await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/action-items/${idOf(editingItem)}',
          method: 'PUT',
          body: {
            ...payload,
            if (editingItem['concurrencyToken'] != null)
              'concurrencyToken': editingItem['concurrencyToken'],
          },
        );
      } else {
        await widget.auth.request(
          '/api/v1/projects/${widget.projectId}/action-items',
          method: 'POST',
          body: payload,
        );
      }
      widget.onChanged();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.meetings,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) setState(() => _revision++);
    } catch (error) {
      if (mounted) {
        showAppFeedbackSnackBar(
          context,
          errorText(error),
          tone: NoticeTone.problem,
        );
      }
    } finally {
      _openingCreate = false;
      if (mounted) setState(() => _saving = false);
    }
  }

  int get _extraFilterCount =>
      (_search.isNotEmpty ? 1 : 0) + (_sourceFilter.isNotEmpty ? 1 : 0);

  Future<void> _openFilterSheet() async {
    var draftSearch = _search;
    var draftSource = _sourceFilter;
    final ctrl = TextEditingController(text: _search);
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
          title: 'Tìm kiếm & lọc việc cần làm',
          footer: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    setState(() {
                      _search = '';
                      _sourceFilter = '';
                      _searchCtrl.clear();
                    });
                    Navigator.pop(sheetCtx);
                  },
                  child: const Text('Đặt lại'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    setState(() {
                      _search = draftSearch.trim();
                      _sourceFilter = draftSource;
                      _searchCtrl.text = _search;
                    });
                    Navigator.pop(sheetCtx);
                  },
                  child: const Text('Áp dụng'),
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('action-items-search-input'),
                controller: ctrl,
                decoration: const InputDecoration(
                  labelText: 'Tìm theo tiêu đề, mô tả hoặc người phụ trách',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) => draftSearch = v,
              ),
              const SizedBox(height: 12),
              const Text(
                'Nguồn phát sinh',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final entry in const {
                    '': 'Mọi nguồn',
                    'MEETING': 'Cuộc họp',
                    'PROGRESS_REPORT': 'Báo cáo tuần',
                    'DOCUMENT_ANNOTATION': 'Nhận xét tài liệu',
                    'SUPERVISOR_BROADCAST': 'Mốc kiểm tra chung',
                  }.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: draftSource == entry.key,
                      onSelected: (_) =>
                          setSheet(() => draftSource = entry.key),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final queryMap = <String, String>{
      if (widget.meetingId != null) 'meetingId': '${widget.meetingId}',
      if (widget.progressReportId != null)
        'progressReportId': '${widget.progressReportId}',
      if (_statusFilter.isNotEmpty) 'status': _statusFilter,
    };
    final query = queryMap.isEmpty
        ? ''
        : '?${Uri(queryParameters: queryMap).query}';
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Việc cần làm sau họp'),
          automaticallyImplyLeading: !_saving,
          actions: [
            Badge(
              isLabelVisible: _extraFilterCount > 0,
              label: Text('$_extraFilterCount'),
              backgroundColor: AppColors.primary,
              child: IconButton(
                key: const Key('action-items-filter-btn'),
                tooltip: 'Tìm & lọc theo nguồn',
                onPressed: _saving ? null : _openFilterSheet,
                icon: const Icon(Icons.filter_list),
              ),
            ),
            IconButton(
              tooltip: 'Thêm việc cần làm',
              onPressed: _saving ? null : _create,
              icon: const Icon(Icons.add_task_outlined),
            ),
          ],
        ),
        body: PagedRecords(
          auth: widget.auth,
          title: 'Việc cần làm',
          showHeading: false,
          revision: _revision,
          path: '/api/v1/projects/${widget.projectId}/action-items$query',
          emptyText: _statusFilter.isEmpty
              ? 'Chưa có việc cần làm nào.'
              : 'Không có việc cần làm ở trạng thái "${statusText(_statusFilter)}".',
          leading: [
            HorizontalChoices(
              children: [
                for (final entry in const {
                  '': 'Tất cả',
                  'TODO': 'Cần làm',
                  'IN_PROGRESS': 'Đang làm',
                  'BLOCKED': 'Bị chặn',
                  'DONE': 'Đã xong',
                  'CANCELLED': 'Đã hủy',
                }.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _statusFilter == entry.key,
                    onSelected: (_) => setState(() {
                      _statusFilter = entry.key;
                      _revision++;
                    }),
                  ),
              ],
            ),
            if (_extraFilterCount > 0) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (_search.isNotEmpty)
                    InputChip(
                      label: Text('Tìm: $_search'),
                      onDeleted: () => setState(() {
                        _search = '';
                        _searchCtrl.clear();
                      }),
                    ),
                  if (_sourceFilter.isNotEmpty)
                    InputChip(
                      label: Text('Nguồn: ${statusText(_sourceFilter)}'),
                      onDeleted: () => setState(() => _sourceFilter = ''),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
          ],
          item: (context, item, refresh) {
            final status = textOf(item, 'status', 'TODO').toUpperCase();
            if (_statusFilter.isNotEmpty && status != _statusFilter) {
              return const SizedBox.shrink();
            }
            final sourceType = textOf(item, 'sourceType', '').toUpperCase();
            if (_sourceFilter.isNotEmpty && sourceType != _sourceFilter) {
              return const SizedBox.shrink();
            }
            if (_search.isNotEmpty) {
              final q = _search.toLowerCase();
              final hay =
                  '${textOf(item, 'title', '')} ${textOf(item, 'description', '')} ${textOf(item, 'ownerName', '')}'
                      .toLowerCase();
              if (!hay.contains(q)) return const SizedBox.shrink();
            }
            final terminal = status == 'DONE' || status == 'CANCELLED';
            final desc = textOf(item, 'description', '').trim();
            final linkedTaskId = (item['taskId'] as num?)?.toInt();
            final linkedMilestoneId = (item['milestoneId'] as num?)?.toInt();
            final sourceBadge = switch (sourceType) {
              'DOCUMENT_ANNOTATION' => (
                'Từ Nhận xét tài liệu',
                StatusTone.danger,
              ),
              'SUPERVISOR_BROADCAST' => (
                'Từ Mốc kiểm tra chung',
                StatusTone.warning,
              ),
              'MEETING' => ('Từ Cuộc họp', StatusTone.info),
              'PROGRESS_REPORT' => ('Từ Báo cáo tuần', StatusTone.primary),
              _ => null,
            };
            return RecordTile(
              title: textOf(item, 'title'),
              icon: status == 'DONE'
                  ? Icons.check_circle_outline
                  : status == 'CANCELLED'
                  ? Icons.cancel_outlined
                  : status == 'BLOCKED'
                  ? Icons.block_outlined
                  : status == 'IN_PROGRESS'
                  ? Icons.play_circle_outline
                  : Icons.radio_button_unchecked,
              badge: statusText(status),
              badgeTone: StatusBadge.toneForStatus(status),
              secondaryBadge: sourceBadge?.$1,
              secondaryBadgeTone: sourceBadge?.$2 ?? StatusTone.neutral,
              subtitle: [
                '${textOf(item, 'ownerName', 'Chưa phân công')}${item['dueAt'] != null ? ' · Hạn ${displayDate(item['dueAt'])}' : ''}',
                if (desc.isNotEmpty) desc,
                if (linkedTaskId != null && linkedTaskId > 0)
                  textOf(item, 'taskTitle', '').isNotEmpty
                      ? 'Công việc: ${textOf(item, 'taskTitle')}'
                      : 'Có công việc liên kết',
                if (linkedMilestoneId != null && linkedMilestoneId > 0)
                  textOf(item, 'milestoneTitle', '').isNotEmpty
                      ? 'Mốc tiến độ: ${textOf(item, 'milestoneTitle')}'
                      : 'Có mốc tiến độ liên kết',
                terminal
                    ? 'Chạm để mở lại nếu có quyền'
                    : 'Chạm để đổi trạng thái',
              ].join('\n'),
              onTap: _saving ? null : () => _changeStatus(item),
            );
          },
        ),
      ),
    );
  }
}

class _CreateActionItemDialog extends StatefulWidget {
  const _CreateActionItemDialog({
    this.fixedMeetingId,
    this.fixedReportId,
    required this.meetings,
    required this.reports,
    this.members = const [],
    this.tasks = const [],
    this.milestones = const [],
    this.editingItem,
  });

  final int? fixedMeetingId;
  final int? fixedReportId;
  final List<Json> meetings;
  final List<Json> reports;
  final List<Json> members;
  final List<Json> tasks;
  final List<Json> milestones;
  final Json? editingItem;

  @override
  State<_CreateActionItemDialog> createState() =>
      _CreateActionItemDialogState();
}

class _CreateActionItemDialogState extends State<_CreateActionItemDialog> {
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  late String _sourceType;
  int? _meetingId;
  int? _reportId;
  int? _ownerId;
  int? _taskId;
  int? _milestoneId;
  DateTime? _dueAt;
  String? _error;
  bool _showAdvanced = false;

  bool get _isEditing => widget.editingItem != null;
  bool get _hasFixedSource =>
      _isEditing ||
      widget.fixedMeetingId != null ||
      widget.fixedReportId != null;

  @override
  void initState() {
    super.initState();
    final edit = widget.editingItem;
    if (edit != null) {
      _showAdvanced = true;
      _titleCtrl.text = textOf(edit, 'title', '');
      _descCtrl.text = textOf(edit, 'description', '');
      _sourceType = textOf(edit, 'sourceType', 'MEETING');
      _meetingId = (edit['meetingId'] as num?)?.toInt();
      _reportId = (edit['progressReportId'] as num?)?.toInt();
      _ownerId = (edit['ownerId'] as num?)?.toInt();
      _taskId = (edit['taskId'] as num?)?.toInt();
      _milestoneId = (edit['milestoneId'] as num?)?.toInt();
      _dueAt = parseApiUtcTimestamp(edit['dueAt'])?.toLocal();
    } else if (widget.fixedMeetingId != null) {
      _sourceType = 'MEETING';
      _meetingId = widget.fixedMeetingId;
    } else if (widget.fixedReportId != null) {
      _sourceType = 'PROGRESS_REPORT';
      _reportId = widget.fixedReportId;
    } else if (widget.meetings.isNotEmpty) {
      _sourceType = 'MEETING';
      _meetingId = idOf(widget.meetings.first);
    } else {
      _sourceType = 'PROGRESS_REPORT';
      _reportId = widget.reports.isNotEmpty ? idOf(widget.reports.first) : null;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final initial = _dueAt != null && _dueAt!.isAfter(now)
        ? _dueAt!
        : now.add(const Duration(days: 2));
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_dueAt ?? initial),
    );
    if (time == null || !mounted) return;
    final chosen = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (!chosen.isAfter(DateTime.now())) {
      setState(
        () => _error = 'Hạn hoàn thành phải ở thời điểm trong tương lai.',
      );
      return;
    }
    setState(() {
      _dueAt = chosen;
      _error = null;
    });
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Nhập nội dung việc cần làm.');
      return;
    }
    if (!_isEditing) {
      if (_sourceType == 'MEETING' && _meetingId == null) {
        setState(() => _error = 'Chọn cuộc họp liên quan.');
        return;
      }
      if (_sourceType == 'PROGRESS_REPORT' && _reportId == null) {
        setState(() => _error = 'Chọn báo cáo tiến độ liên quan.');
        return;
      }
    }
    if (_dueAt != null && !_dueAt!.isAfter(DateTime.now())) {
      setState(
        () => _error = 'Hạn hoàn thành phải ở thời điểm trong tương lai.',
      );
      return;
    }
    final desc = _descCtrl.text.trim();
    Navigator.pop<Json>(context, {
      if (!_isEditing) 'sourceType': _sourceType,
      if (!_isEditing && _sourceType == 'MEETING') 'meetingId': _meetingId,
      if (!_isEditing && _sourceType == 'PROGRESS_REPORT')
        'progressReportId': _reportId,
      'title': title,
      'description': desc.isEmpty ? null : desc,
      'ownerId': _ownerId,
      'dueAt': _dueAt?.toUtc().toIso8601String(),
      'taskId': _taskId,
      'milestoneId': _milestoneId,
    });
  }

  @override
  Widget build(BuildContext context) {
    final validMemberIds = widget.members
        .map((m) => (m['userId'] as num?)?.toInt() ?? 0)
        .toSet();
    final validTaskIds = widget.tasks.map(idOf).toSet();
    final validMilestoneIds = widget.milestones.map(idOf).toSet();
    return AlertDialog(
      scrollable: true,
      title: Text(_isEditing ? 'Chỉnh sửa việc cần làm' : 'Thêm việc cần làm'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_hasFixedSource) ...[
            if (widget.meetings.isNotEmpty && widget.reports.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('Từ cuộc họp'),
                    selected: _sourceType == 'MEETING',
                    onSelected: (_) => setState(() {
                      _sourceType = 'MEETING';
                      _meetingId ??= idOf(widget.meetings.first);
                      _error = null;
                    }),
                  ),
                  ChoiceChip(
                    label: const Text('Từ báo cáo'),
                    selected: _sourceType == 'PROGRESS_REPORT',
                    onSelected: (_) => setState(() {
                      _sourceType = 'PROGRESS_REPORT';
                      _reportId ??= idOf(widget.reports.first);
                      _error = null;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (_sourceType == 'MEETING' && widget.meetings.isNotEmpty)
              DropdownButtonFormField<int>(
                initialValue: _meetingId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Cuộc họp nguồn'),
                items: [
                  for (final m in widget.meetings)
                    DropdownMenuItem(
                      value: idOf(m),
                      child: Text(
                        textOf(m, 'title', 'Cuộc họp #${idOf(m)}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _meetingId = v),
              ),
            if (_sourceType == 'PROGRESS_REPORT' && widget.reports.isNotEmpty)
              DropdownButtonFormField<int>(
                initialValue: _reportId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Báo cáo nguồn'),
                items: [
                  for (final r in widget.reports)
                    DropdownMenuItem(
                      value: idOf(r),
                      child: Text(
                        '${statusText(r['reportType'])} · ${displayDate(r['periodStart'])}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _reportId = v),
              ),
            const SizedBox(height: 12),
          ],
          TextField(
            key: const Key('action-item-title-field'),
            controller: _titleCtrl,
            maxLength: 300,
            decoration: InputDecoration(
              labelText: 'Nội dung việc cần làm *',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('action-item-toggle-advanced'),
              onPressed: () => setState(() => _showAdvanced = !_showAdvanced),
              icon: Icon(
                _showAdvanced ? Icons.expand_less : Icons.tune_outlined,
                size: 18,
              ),
              label: Text(
                _showAdvanced
                    ? 'Thu gọn tùy chọn nâng cao'
                    : 'Mô tả, người phụ trách, hạn & liên kết',
              ),
            ),
          ),
          if (_showAdvanced) ...[
            const SizedBox(height: 8),
            TextField(
              key: const Key('action-item-desc-field'),
              controller: _descCtrl,
              minLines: 2,
              maxLines: 4,
              maxLength: 2000,
              decoration: const InputDecoration(
                labelText: 'Mô tả chi tiết (không bắt buộc)',
              ),
            ),
            if (widget.members.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<int?>(
                initialValue:
                    _ownerId != null && validMemberIds.contains(_ownerId)
                    ? _ownerId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Người phụ trách'),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Chưa phân công'),
                  ),
                  for (final m in widget.members)
                    DropdownMenuItem<int?>(
                      value: (m['userId'] as num?)?.toInt(),
                      child: Text(
                        textOf(m, 'fullName', 'Thành viên'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _ownerId = v),
              ),
            ],
            const SizedBox(height: 10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: const Text('Hạn hoàn thành'),
              subtitle: Text(
                _dueAt == null
                    ? 'Chưa đặt hạn'
                    : displayDate(_dueAt!.toUtc().toIso8601String()),
              ),
              onTap: _pickDue,
              trailing: _dueAt != null
                  ? IconButton(
                      tooltip: 'Xóa hạn',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _dueAt = null),
                    )
                  : const Icon(Icons.chevron_right),
            ),
            if (widget.tasks.isNotEmpty) ...[
              const SizedBox(height: 6),
              DropdownButtonFormField<int?>(
                initialValue: _taskId != null && validTaskIds.contains(_taskId)
                    ? _taskId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Liên kết Công việc (tùy chọn)',
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Không liên kết'),
                  ),
                  for (final t in widget.tasks)
                    DropdownMenuItem<int?>(
                      value: idOf(t),
                      child: Text(
                        textOf(t, 'title', 'Việc #${idOf(t)}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _taskId = v),
              ),
            ],
            if (widget.milestones.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<int?>(
                initialValue:
                    _milestoneId != null &&
                        validMilestoneIds.contains(_milestoneId)
                    ? _milestoneId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Liên kết Mốc tiến độ (tùy chọn)',
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Không liên kết'),
                  ),
                  for (final ms in widget.milestones)
                    DropdownMenuItem<int?>(
                      value: idOf(ms),
                      child: Text(
                        textOf(ms, 'title', 'Mốc #${idOf(ms)}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _milestoneId = v),
              ),
            ],
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(_isEditing ? 'Lưu' : 'Tạo'),
        ),
      ],
    );
  }
}

/// Read-only hub tracking: Health Pulse (lecturer), Pinned Resources, Deliverables & Reference Documents.
class ProjectTrackingScreen extends StatefulWidget {
  const ProjectTrackingScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.initialTab = 'hub',
  });

  final AuthController auth;
  final int projectId;
  final String initialTab;

  @override
  State<ProjectTrackingScreen> createState() => _ProjectTrackingScreenState();
}

class _ProjectTrackingScreenState extends State<ProjectTrackingScreen>
    with SyncBusMixin<ProjectTrackingScreen> {
  late String _tab = widget.initialTab;
  String _deliverableStatusFilter = '';
  int _revision = 0;

  @override
  Set<SyncTopic> get syncTopics => const {
    SyncTopic.project,
    SyncTopic.gates,
    SyncTopic.results,
  };

  @override
  int? get syncProjectId => widget.projectId;

  @override
  void onSyncBusEvent(SyncEvent event) {
    if (mounted) setState(() => _revision++);
  }

  bool get _canViewHealthPulse =>
      (widget.auth.user?.isLecturer ?? false) ||
      (widget.auth.user?.isDepartmentStaff ?? false);

  Future<Json> _load() async {
    final errors = <String, String>{};
    Future<Object?> safeGet(
      String key,
      String path, {
      bool silent = false,
    }) async {
      try {
        return await widget.auth.request(path);
      } catch (error) {
        if (silent ||
            (error is ApiException &&
                (error.statusCode == 404 ||
                    error.statusCode == 403 ||
                    error.statusCode == 410))) {
          return null;
        }
        errors[key] = errorText(error);
        return null;
      }
    }

    final results = await Future.wait<Object?>([
      _canViewHealthPulse
          ? safeGet(
              'pulse',
              '/api/v1/projects/${widget.projectId}/hub/health-pulse',
            )
          : Future<Object?>.value(null),
      safeGet(
        'pins',
        '/api/v1/projects/${widget.projectId}/hub/pinned-resources',
      ),
      safeGet(
        'deliverables',
        '/api/v1/projects/${widget.projectId}/deliverables',
      ),
      safeGet(
        'projectFiles',
        '/api/v1/projects/${widget.projectId}/files?page=1&pageSize=20',
        silent: true,
      ),
      safeGet(
        'projectDetail',
        '/api/v1/projects/${widget.projectId}',
        silent: true,
      ),
      safeGet(
        'portals',
        '/api/v1/projects/${widget.projectId}/external-portals',
        silent: true,
      ),
    ]);

    List<Json> deptDocs = const <Json>[];
    final projectDetail = results[4] is Json ? results[4] as Json : null;
    final majorIds = <int>[];
    if (projectDetail != null) {
      if (projectDetail['majors'] is List) {
        for (final m in recordsOf(projectDetail['majors'])) {
          final mid = (m['majorId'] ?? m['id']) as num?;
          if (mid != null &&
              mid.toInt() > 0 &&
              !majorIds.contains(mid.toInt())) {
            majorIds.add(mid.toInt());
          }
        }
      }
      if (majorIds.isEmpty && projectDetail['majorId'] is num) {
        final id = (projectDetail['majorId'] as num).toInt();
        if (id > 0) majorIds.add(id);
      }
    }
    if (majorIds.isNotEmpty) {
      final rawDocsList = await Future.wait<Object?>(
        majorIds
            .take(4)
            .map(
              (mid) => safeGet(
                'departmentDocuments_$mid',
                '/api/v1/academic/department-documents?majorId=$mid',
                silent: true,
              ),
            ),
      );
      final seenDocIds = <int>{};
      final mergedDocs = <Json>[];
      for (final rawDocs in rawDocsList) {
        if (rawDocs is List) {
          for (final d in recordsOf(rawDocs)) {
            if (textOf(d, 'status', 'PUBLISHED').toUpperCase() != 'PUBLISHED') {
              continue;
            }
            final did = idOf(d);
            if (did > 0 && !seenDocIds.add(did)) continue;
            mergedDocs.add(d);
          }
        }
      }
      deptDocs = mergedDocs;
    }

    final portals = results[5] is Json ? results[5] as Json : null;
    final flmRaw = portals == null ? '' : textOf(portals, 'flmUrl', '');

    final rawFiles = results[3];
    final loadedFiles = rawFiles is Json && rawFiles['items'] is List
        ? recordsOf(rawFiles['items'])
        : rawFiles is List
        ? recordsOf(rawFiles)
        : const <Json>[];
    final fileAnnotationSummaries = loadedFiles.isNotEmpty
        ? await fetchDocumentAnnotationSummary(
            widget.auth,
            widget.projectId,
            targetType: 'PROJECT_FILE',
            targetIds: loadedFiles.map(idOf).where((id) => id > 0).toList(),
          )
        : const <int, Json>{};

    return {
      'pulse': results[0],
      'pins': results[1],
      'deliverables': results[2],
      'projectFiles': results[3],
      'projectStatus': projectDetail != null
          ? textOf(projectDetail, 'status', 'ACTIVE').toUpperCase()
          : 'ACTIVE',
      'fileAnnotationSummaries': fileAnnotationSummaries,
      'departmentDocuments': deptDocs,
      'flmUrl': externalUri(flmRaw) != null ? flmRaw : null,
      'errors': errors,
    };
  }

  Future<void> _openDeliverableDetail(
    Json item,
    String projectStatus,
    Future<void> Function() refresh,
  ) async {
    final deliverableId = idOf(item);
    if (deliverableId <= 0) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _DeliverableDetailSheet(
        auth: widget.auth,
        projectId: widget.projectId,
        deliverable: item,
        projectActive: projectStatus == 'ACTIVE',
      ),
    );
    if (mounted) await refresh();
  }

  Future<void> _openUrl(String raw) async {
    final uri = externalUri(raw);
    if (uri == null) return;
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không thể mở liên kết này trên thiết bị.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không thể mở liên kết này trên thiết bị.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        _canViewHealthPulse
            ? 'Theo dõi hồ sơ & sức khỏe'
            : 'Theo dõi hồ sơ & tài nguyên',
      ),
    ),
    body: RemotePage<Json>(
      title: 'Theo dõi đồ án',
      showHeading: false,
      revision: _revision,
      load: _load,
      leading: [
        HorizontalChoices(
          children: [
            for (final entry in {
              'hub': _canViewHealthPulse
                  ? 'Sức khỏe & ghim'
                  : 'Tài nguyên ghim',
              'deliverables': 'Sản phẩm & Tài liệu',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _tab == entry.key,
                onSelected: (_) => setState(() => _tab = entry.key),
              ),
          ],
        ),
        const SizedBox(height: 16),
      ],
      content: (context, data, refresh) {
        final errors = data['errors'] is Map<String, String>
            ? data['errors'] as Map<String, String>
            : const <String, String>{};
        if (_tab == 'hub') {
          final pulse = data['pulse'] is Json ? data['pulse'] as Json : null;
          final pins = data['pins'] is List
              ? recordsOf(data['pins'])
              : const <Json>[];
          final tabError = errors['pulse'] ?? errors['pins'];
          return [
            if (tabError != null) ...[
              Notice(tabError, retry: refresh),
              const SizedBox(height: 14),
            ],
            if (pulse != null) ...[
              AcademicHeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          const Text(
                            'Sức khỏe đồ án',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text,
                            ),
                          ),
                          StatusBadge(
                            statusText(pulse['status']),
                            tone: StatusBadge.toneForStatus(
                              pulse['status'] as String?,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      textOf(pulse, 'summary', 'Chưa có tóm tắt sức khỏe.'),
                      style: const TextStyle(
                        color: AppColors.textSoft,
                        height: 1.5,
                      ),
                    ),
                    if (pulse['evaluatedAtUtc'] != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Đánh giá lúc: ${displayDate(pulse['evaluatedAtUtc'])}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                    if (pulse['signals'] is Map) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: () {
                          final sig = objectOf(pulse['signals']);
                          final chips = <Widget>[];
                          if (sig['evidenceReadyPercent'] is num) {
                            final p = (sig['evidenceReadyPercent'] as num)
                                .round();
                            final req =
                                (sig['totalMandatoryGateRequirements'] as num?)
                                    ?.toInt();
                            chips.add(
                              StatusBadge(
                                req == 0
                                    ? 'Minh chứng: 0 mục bắt buộc'
                                    : 'Minh chứng: $p%${req != null ? ' ($req mục)' : ''}',
                                tone: req == 0
                                    ? StatusTone.neutral
                                    : p >= 80
                                    ? StatusTone.success
                                    : p >= 50
                                    ? StatusTone.warning
                                    : StatusTone.danger,
                              ),
                            );
                          }
                          if (sig['blockedOver48hCount'] is num) {
                            final b = (sig['blockedOver48hCount'] as num)
                                .toInt();
                            chips.add(
                              StatusBadge(
                                'Bị chặn >48 giờ: $b',
                                tone: b == 0
                                    ? StatusTone.success
                                    : b == 1
                                    ? StatusTone.warning
                                    : StatusTone.danger,
                              ),
                            );
                          }
                          if (sig['weeklyReportsLast14Days'] is num) {
                            final r = (sig['weeklyReportsLast14Days'] as num)
                                .toInt();
                            chips.add(
                              StatusBadge(
                                'Báo cáo 14 ngày: $r',
                                tone: r >= 1
                                    ? StatusTone.success
                                    : StatusTone.warning,
                              ),
                            );
                          }
                          if (sig['interdisciplinaryBalanceRatio'] is num) {
                            final ratio =
                                (sig['interdisciplinaryBalanceRatio'] as num)
                                    .toDouble();
                            chips.add(
                              StatusBadge(
                                'Liên ngành: ${(ratio * 100).round()}%',
                                tone: ratio >= 0.50
                                    ? StatusTone.success
                                    : ratio >= 0.25
                                    ? StatusTone.warning
                                    : StatusTone.danger,
                              ),
                            );
                          }
                          return chips;
                        }(),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
            SectionHeader(
              'Tài nguyên đã ghim',
              icon: Icons.push_pin_outlined,
              trailing: TextButton.icon(
                key: const Key('tracking-manage-pins-btn'),
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => PinnedResourcesScreen(
                        auth: widget.auth,
                        projectId: widget.projectId,
                        readOnly:
                            textOf(data, 'projectStatus', 'ACTIVE') != 'ACTIVE',
                      ),
                    ),
                  );
                  if (mounted) setState(() => _revision++);
                },
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Quản lý'),
              ),
            ),
            const SizedBox(height: 10),
            if (pins.isEmpty)
              const EmptyStateCard(
                icon: Icons.push_pin_outlined,
                title: 'Nhóm chưa ghim tài nguyên nào.',
              )
            else
              for (final pin in pins)
                Builder(
                  builder: (context) {
                    final rawUrl = textOf(pin, 'url', '');
                    final validUrl = externalUri(rawUrl) != null;
                    final rawType = textOf(
                      pin,
                      'resourceType',
                      'LINK',
                    ).toUpperCase();
                    final typeLabel = switch (rawType) {
                      'FIGMA' => 'Figma',
                      'DRIVE' => 'Drive',
                      'DOC' => 'Tài liệu',
                      'REPO_LINK' => 'Kho mã nguồn',
                      'OTHER' => 'Liên kết khác',
                      _ => 'Liên kết',
                    };
                    return RecordTile(
                      title: textOf(pin, 'title'),
                      icon: Icons.push_pin_outlined,
                      badge: typeLabel,
                      subtitle: rawUrl.isEmpty ? 'Chưa có liên kết' : rawUrl,
                      onTap: validUrl ? () => _openUrl(rawUrl) : null,
                    );
                  },
                ),
          ];
        }
        final rawDeliverables = data['deliverables'];
        final deliverables = rawDeliverables is List
            ? recordsOf(rawDeliverables)
            : rawDeliverables is Json && rawDeliverables['items'] is List
            ? recordsOf(rawDeliverables['items'])
            : const <Json>[];
        final flmUrl = data['flmUrl'] as String?;
        final tabError = errors['deliverables'];
        return [
          if (tabError != null) ...[
            Notice(tabError, retry: refresh),
            const SizedBox(height: 14),
          ],
          if (flmUrl != null) ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.info,
                backgroundColor: AppColors.infoBg,
                side: const BorderSide(color: AppColors.infoBorder),
              ),
              onPressed: () => _openUrl(flmUrl),
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('Tải biểu mẫu FLM chuẩn ↗'),
            ),
            const SizedBox(height: 14),
          ],
          const SectionHeader(
            'Danh mục sản phẩm bàn giao',
            icon: Icons.inventory_2_outlined,
          ),
          if (deliverables.isNotEmpty) ...[
            const SizedBox(height: 8),
            HorizontalChoices(
              children: [
                for (final entry in const {
                  '': 'Tất cả',
                  'DRAFT': 'Nháp',
                  'SUBMITTED': 'Đã nộp',
                  'ACCEPTED': 'Đã chấp nhận',
                  'REJECTED': 'Cần sửa',
                }.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _deliverableStatusFilter == entry.key,
                    onSelected: (_) =>
                        setState(() => _deliverableStatusFilter = entry.key),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          if (deliverables.isEmpty)
            const EmptyStateCard(
              icon: Icons.inventory_2_outlined,
              title: 'Chưa có sản phẩm nào.',
              subtitle: 'Các sản phẩm bàn giao & lịch sử phiên bản sẽ hiển thị tại đây.',
            )
          else
            for (final item in deliverables.where((d) {
              if (_deliverableStatusFilter.isEmpty) return true;
              final st = textOf(d, 'status', '').toUpperCase();
              if (_deliverableStatusFilter == 'ACCEPTED') {
                return st == 'ACCEPTED' || st == 'APPROVED';
              }
              if (_deliverableStatusFilter == 'REJECTED') {
                return st == 'REJECTED' || st == 'REVISION_REQUIRED';
              }
              return st == _deliverableStatusFilter;
            }))
              Builder(
                builder: (_) {
                  final latestVerMap = item['latestVersion'] is Map
                      ? objectOf(item['latestVersion'])
                      : null;
                  final latestVerNum = latestVerMap != null
                      ? ((latestVerMap['versionNumber'] ??
                                latestVerMap['version'])
                            as num?)
                      : (item['latestVersion'] as num?) ??
                            (item['latestVersionNumber'] as num?);
                  final dType = textOf(item, 'deliverableType', '');
                  final eScope = textOf(item, 'evidenceScope', '');
                  final isSupCreated = item['isSupervisorCreated'] == true;
                  final subParts = <String>[
                    'Hạn: ${displayDate(item['dueAt'] ?? item['dueDate'])}',
                    if (latestVerNum != null && latestVerNum.toInt() > 0)
                      'Phiên bản ${latestVerNum.toInt()}',
                    if (dType.isNotEmpty) statusText(dType),
                    if (eScope.isNotEmpty) statusText(eScope),
                    if (isSupCreated) 'GVHD tạo',
                  ];
                  return RecordTile(
                    key: ValueKey('deliverable-tile-${idOf(item)}'),
                    title: textOf(item, 'title', textOf(item, 'name')),
                    icon: Icons.inventory_2_outlined,
                    badge: statusText(item['status']),
                    badgeTone: StatusBadge.toneForStatus(
                      item['status'] as String?,
                    ),
                    subtitle: subParts.join(' · '),
                    onTap: () => _openDeliverableDetail(
                      item,
                      textOf(data, 'projectStatus', 'ACTIVE'),
                      refresh,
                    ),
                  );
                },
              ),
          ...() {
            final rawFiles = data['projectFiles'];
            final files = rawFiles is Json && rawFiles['items'] is List
                ? recordsOf(rawFiles['items'])
                : rawFiles is List
                ? recordsOf(rawFiles)
                : const <Json>[];
            final deptDocs = data['departmentDocuments'] is List
                ? recordsOf(data['departmentDocuments'])
                : const <Json>[];
            return <Widget>[
              if (files.isNotEmpty) ...[
                const SizedBox(height: 18),
                SectionHeader(
                  'Tệp hồ sơ & minh chứng (Xem trước an toàn)',
                  icon: Icons.description_outlined,
                  trailing: StatusBadge('${files.length} tệp'),
                ),
                const SizedBox(height: 10),
                for (final file in files)
                  Builder(
                    builder: (context) {
                      final fId = idOf(file);
                      final fName = textOf(
                        file,
                        'fileName',
                        textOf(file, 'name', 'Tệp #$fId'),
                      );
                      final scanStatus = file['scanStatus'] as String?;
                      final annSummaries =
                          data['fileAnnotationSummaries'] is Map<int, Json>
                          ? data['fileAnnotationSummaries'] as Map<int, Json>
                          : const <int, Json>{};
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AcademicFileRow(
                          fileName: fName,
                          contentType: file['contentType'] as String?,
                          sizeBytes:
                              (file['sizeBytes'] ?? file['fileSizeBytes'])
                                  as num?,
                          scanStatus: scanStatus,
                          annotationBadge: buildAnnotationSummaryBadge(
                            annSummaries[fId],
                          ),
                          subtitle:
                              file['uploadedAt'] != null ||
                                  file['createdAt'] != null
                              ? 'Tải lên: ${displayDate(file['uploadedAt'] ?? file['createdAt'])}'
                              : null,
                          onTap: () => showSafeDocumentPreviewSheet(
                            context,
                            auth: widget.auth,
                            fileName: fName,
                            contentType: file['contentType'] as String?,
                            scanStatus: scanStatus,
                            safePreviewPath: '/api/v1/files/$fId/safe-preview',
                            binaryDownloadPath: '/api/v1/files/$fId/download',
                            streamPdfFileId: fId,
                            onOpenDocumentAnnotations: (jump) async {
                              final changed =
                                  await showDocumentAnnotationsSheet(
                                    context,
                                    onJump: jump,
                                    auth: widget.auth,
                                    projectId: widget.projectId,
                                    targetType: 'PROJECT_FILE',
                                    targetId: fId,
                                    documentTitle: fName,
                                  );
                              if (changed && mounted) await refresh();
                            },
                          ),
                        ),
                      );
                    },
                  ),
              ],
              if (deptDocs.isNotEmpty) ...[
                const SizedBox(height: 18),
                SectionHeader(
                  'Tài liệu gợi ý tham khảo',
                  icon: Icons.menu_book_outlined,
                  trailing: StatusBadge('${deptDocs.length}'),
                ),
                const SizedBox(height: 10),
                for (final doc in deptDocs)
                  Builder(
                    builder: (context) {
                      final docId = idOf(doc);
                      final docTitle = textOf(
                        doc,
                        'title',
                        textOf(doc, 'fileName', 'Tài liệu #$docId'),
                      );
                      final fName = textOf(doc, 'fileName', docTitle);
                      return RecordTile(
                        title: docTitle,
                        icon: Icons.article_outlined,
                        badge: 'v${doc['version'] ?? 1}',
                        badgeTone: StatusTone.primary,
                        subtitle: [
                          if (textOf(doc, 'code', '').isNotEmpty)
                            textOf(doc, 'code'),
                          fName,
                        ].join(' · '),
                        onTap: () => showSafeDocumentPreviewSheet(
                          context,
                          auth: widget.auth,
                          fileName: fName,
                          contentType: doc['contentType'] as String?,
                          scanStatus: 'READY',
                          safePreviewPath:
                              '/api/v1/academic/department-documents/$docId/safe-preview',
                          binaryDownloadPath:
                              '/api/v1/academic/department-documents/$docId/download',
                        ),
                      );
                    },
                  ),
              ],
            ];
          }(),
        ];
      },
    ),
  );
}

class _DeliverableDetailSheet extends StatefulWidget {
  const _DeliverableDetailSheet({
    required this.auth,
    required this.projectId,
    required this.deliverable,
    required this.projectActive,
  });

  final AuthController auth;
  final int projectId;
  final Json deliverable;
  final bool projectActive;

  @override
  State<_DeliverableDetailSheet> createState() =>
      _DeliverableDetailSheetState();
}

class _DeliverableDetailSheetState extends State<_DeliverableDetailSheet> {
  bool _loading = true;
  bool _saving = false;
  bool _canReviewVersions = false;
  List<Json> _versions = const [];
  final Map<int, List<Json>> _feedbackByVersion = <int, List<Json>>{};
  String? _error;
  String? _notice;

  int get _deliverableId => idOf(widget.deliverable);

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
      final results = await Future.wait<Object?>([
        widget.auth.request('/api/v1/deliverables/$_deliverableId/versions'),
        ProjectRoleContext.resolve(widget.auth, widget.projectId),
      ]);
      final raw = results[0];
      final roleCtx = results[1] as ProjectRoleContext;
      final list = raw is Map && raw['items'] is List
          ? recordsOf(raw['items'])
          : raw is List
          ? recordsOf(raw)
          : const <Json>[];
      final fbMap = <int, List<Json>>{};
      if (list.isNotEmpty) {
        final fbRaw = await Future.wait<Object?>(
          list
              .take(5)
              .map(
                (v) => widget.auth
                    .request('/api/v1/deliverable-versions/${idOf(v)}/feedback')
                    .catchError((_) => null),
              ),
        );
        for (var i = 0; i < fbRaw.length; i++) {
          final vid = idOf(list[i]);
          final r = fbRaw[i];
          if (r is List) {
            fbMap[vid] = recordsOf(r);
          } else if (r is Map && r['items'] is List) {
            fbMap[vid] = recordsOf(r['items']);
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _versions = list;
        _canReviewVersions = roleCtx.isAssignedSupervisor;
        _feedbackByVersion
          ..clear()
          ..addAll(fbMap);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _submitVersion() async {
    if (_saving) return;
    final noteCtrl = TextEditingController();
    PlatformFile? pickedFile;
    String? formError;
    final confirmed =
        await showModalBottomSheet<({PlatformFile file, String note})>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (sheetCtx) => StatefulBuilder(
            builder: (sheetCtx, setSheet) => KeyboardSafeSheet(
              title: 'Nộp phiên bản sản phẩm mới',
              footer: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetCtx),
                      child: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        if (pickedFile == null) {
                          setSheet(
                            () => formError =
                                'Vui lòng chọn tệp sản phẩm để nộp.',
                          );
                          return;
                        }
                        Navigator.pop(sheetCtx, (
                          file: pickedFile!,
                          note: noteCtrl.text.trim(),
                        ));
                      },
                      child: const Text('Nộp phiên bản'),
                    ),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (formError != null) ...[
                    AcademicNotice(
                      message: formError!,
                      tone: NoticeTone.problem,
                    ),
                    const SizedBox(height: 10),
                  ],
                  OutlinedButton.icon(
                    onPressed: () async {
                      final f = await FilePicker.pickFile();
                      if (f != null && sheetCtx.mounted) {
                        setSheet(() {
                          pickedFile = f;
                          formError = null;
                        });
                      }
                    },
                    icon: const Icon(Icons.upload_file_outlined, size: 18),
                    label: Text(
                      pickedFile == null
                          ? 'Chọn tệp sản phẩm bàn giao *'
                          : pickedFile!.name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('deliverable-version-summary'),
                    controller: noteCtrl,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú phiên bản (tùy chọn)',
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    noteCtrl.dispose();
    if (!mounted || confirmed == null) return;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final expectedVer = _versions.isNotEmpty
          ? _versions
                .map((v) => (v['versionNumber'] as num?)?.toInt() ?? 0)
                .fold<int>(0, (a, b) => a > b ? a : b)
          : ((widget.deliverable['latestVersion'] as num?)?.toInt() ?? 0);
      final bytes = await confirmed.file.readAsBytes();
      await widget.auth.request(
        '/api/v1/deliverables/$_deliverableId/versions',
        method: 'POST',
        body: <String, String>{
          'ExpectedLatestVersion': '$expectedVer',
          if (confirmed.note.isNotEmpty) 'Note': confirmed.note,
        },
        upload: ApiUpload(confirmed.file.name, bytes, field: 'File'),
      );
      if (mounted) {
        setState(() => _notice = 'Đã nộp phiên bản sản phẩm mới.');
        await _load();
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reviewVersion(int versionId) async {
    if (_saving) return;
    var decision = 'ACCEPTED';
    final commentCtrl = TextEditingController();
    String? formError;
    final payload = await showDialog<Json>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, setDlg) => AlertDialog(
          scrollable: true,
          title: const Text('Nhận xét phiên bản sản phẩm'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: decision,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Quyết định duyệt',
                ),
                items: const [
                  DropdownMenuItem(value: 'ACCEPTED', child: Text('Chấp nhận')),
                  DropdownMenuItem(
                    value: 'REJECTED',
                    child: Text('Yêu cầu chỉnh sửa'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => decision = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: commentCtrl,
                minLines: 2,
                maxLines: 5,
                maxLength: 2000,
                decoration: InputDecoration(
                  labelText: 'Nhận xét chi tiết cho nhóm *',
                  errorText: formError,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final fb = commentCtrl.text.trim();
                if (fb.isEmpty) {
                  setDlg(() => formError = 'Vui lòng nhập nhận xét cho nhóm.');
                  return;
                }
                Navigator.pop<Json>(dialog, {
                  'decision': decision,
                  'feedback': fb,
                });
              },
              child: const Text('Gửi nhận xét'),
            ),
          ],
        ),
      ),
    );
    commentCtrl.dispose();
    if (!mounted || payload == null) return;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/deliverable-versions/$versionId/review',
        method: 'POST',
        body: payload,
      );
      if (mounted) {
        setState(() => _notice = 'Đã gửi nhận xét cho phiên bản sản phẩm.');
        await _load();
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isStudent = widget.auth.user?.isStudent == true;
    final isLecturer = widget.auth.user?.isLecturer == true;
    return KeyboardSafeSheet(
      title: textOf(
        widget.deliverable,
        'title',
        textOf(widget.deliverable, 'name', 'Chi tiết sản phẩm'),
      ),
      subtitle:
          'Trạng thái: ${statusText(widget.deliverable['status'])} · Hạn: ${displayDate(widget.deliverable['dueAt'] ?? widget.deliverable['dueDate'])}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_notice != null) ...[
            FeedbackBanner(_notice!),
            const SizedBox(height: 10),
          ],
          if (_error != null) ...[
            FeedbackBanner(_error!, failed: true),
            const SizedBox(height: 10),
          ],
          if (textOf(widget.deliverable, 'description', '').isNotEmpty) ...[
            ContentSection(
              'Mô tả yêu cầu',
              textOf(widget.deliverable, 'description'),
            ),
            const SizedBox(height: 10),
          ],
          if (isStudent && widget.projectActive) ...[
            FilledButton.icon(
              key: const Key('deliverable-submit-version-btn'),
              onPressed: _saving ? null : _submitVersion,
              icon: const Icon(Icons.upload_outlined, size: 18),
              label: const Text('Nộp phiên bản mới'),
            ),
            const SizedBox(height: 12),
          ],
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_versions.isEmpty)
            const Text(
              'Chưa có phiên bản nào được nộp cho sản phẩm này.',
              style: TextStyle(color: AppColors.textMuted),
            )
          else
            for (final v in _versions)
              Builder(
                builder: (_) {
                  final vid = idOf(v);
                  final files = v['files'] is List
                      ? recordsOf(v['files'])
                      : const <Json>[];
                  final feedbacks = _feedbackByVersion[vid] ?? const <Json>[];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Surface(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Phiên bản v${v['versionNumber'] ?? v['version'] ?? 1}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                              StatusBadge(
                                statusText(v['status'] ?? 'SUBMITTED'),
                                tone: StatusBadge.toneForStatus(
                                  v['status'] as String?,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (textOf(v, 'submittedByName', '').isNotEmpty)
                                'Nộp bởi ${textOf(v, 'submittedByName')}',
                              if (v['submittedAt'] != null ||
                                  v['createdAt'] != null)
                                displayDate(v['submittedAt'] ?? v['createdAt']),
                            ].join(' · '),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                          if (textOf(
                            v,
                            'note',
                            textOf(v, 'summary', ''),
                          ).isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              textOf(v, 'note', textOf(v, 'summary', '')),
                              style: const TextStyle(
                                fontSize: 13.5,
                                color: AppColors.textSoft,
                              ),
                            ),
                          ],
                          for (final f in files)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: AcademicFileRow(
                                fileName: textOf(f, 'fileName', 'Tệp đính kèm'),
                                contentType: f['contentType'] as String?,
                                sizeBytes: f['sizeBytes'] as num?,
                                scanStatus: f['scanStatus'] as String?,
                                onTap: idOf(f) > 0
                                    ? () => showSafeDocumentPreviewSheet(
                                        context,
                                        auth: widget.auth,
                                        fileName: textOf(
                                          f,
                                          'fileName',
                                          'Tệp đính kèm',
                                        ),
                                        contentType:
                                            f['contentType'] as String?,
                                        scanStatus: f['scanStatus'] as String?,
                                        safePreviewPath:
                                            '/api/v1/files/${idOf(f)}/safe-preview',
                                        binaryDownloadPath:
                                            '/api/v1/files/${idOf(f)}/download',
                                        streamPdfFileId: idOf(f),
                                      )
                                    : null,
                              ),
                            ),
                          if (feedbacks.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            for (final fb in feedbacks)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  '• ${textOf(fb, 'reviewerName', textOf(fb, 'authorName', 'GVHD'))}: ${textOf(fb, 'feedback', textOf(fb, 'comment', textOf(fb, 'content', '')))}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textSoft,
                                  ),
                                ),
                              ),
                          ],
                          if (isLecturer && _canReviewVersions && vid > 0) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              key: ValueKey('deliverable-review-btn-$vid'),
                              onPressed: _saving
                                  ? null
                                  : () => _reviewVersion(vid),
                              icon: const Icon(
                                Icons.rate_review_outlined,
                                size: 17,
                              ),
                              label: const Text('Nhận xét / Duyệt bản này'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }
}
