import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../core/web_app_config.dart';
import '../../ui/app_motion.dart';
import '../../ui/app_theme.dart';
import '../../ui/impact_diff_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../peer_eval/champion_box_voting_screen.dart';
import '../workspace/workspace_models.dart';

typedef _FinalHandoverData = ({Json lockStatus, Json? checklist});

/// V5.2 Final Handover screen (`Bàn giao cuối kỳ: Box Voting → Mentor MKT → GVHD Xác nhận → EduNext`).
///
/// - **Student:** Checks Box Voting readiness, submits final draft (`POST .../request-lock`),
///   then once `LOCKED`, opens EduNext and records receipt (`PATCH .../edunext-receipt`).
/// - **Mentor MKT (`DISCIPLINE_MENTOR`):** On `PENDING_MENTOR_CHECK`, approves MKT portion
///   or returns to open (`POST .../mentor-review`).
/// - **Primary Supervisor:** Sees locked confirm button while `PENDING_MENTOR_CHECK`
///   (still allows returning to group); confirms final version (`POST .../supervisor-lock`)
///   once `PENDING_SUPERVISOR_LOCK`.
class FinalLockScreen extends StatefulWidget {
  const FinalLockScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback? onChanged;

  @override
  State<FinalLockScreen> createState() => _FinalLockScreenState();
}

class _FinalLockScreenState extends State<FinalLockScreen> {
  final _receiptCodeCtrl = TextEditingController();
  final _receiptUrlCtrl = TextEditingController();

  int _revision = 0;
  bool _saving = false;
  bool _savingReceipt = false;
  bool _receiptPrefilled = false;
  String? _notice;
  bool _failed = false;
  List<String> _serverBlockers = const [];

  bool get _isStudent => widget.auth.user?.isStudent ?? false;
  bool get _isLecturer => widget.auth.user?.isLecturer ?? false;

  @override
  void dispose() {
    _receiptCodeCtrl.dispose();
    _receiptUrlCtrl.dispose();
    super.dispose();
  }

  Future<_FinalHandoverData> _load() async {
    final results = await Future.wait<Object?>([
      widget.auth.getJson(
        '/api/v1/projects/${widget.projectId}/final-submission/lock-status',
      ),
      _isStudent
          ? widget.auth
                .request(
                  '/api/v1/projects/${widget.projectId}/final-submission/checklist',
                )
                .catchError((_) => null)
          : Future<Object?>.value(null),
    ]);
    final lockStatus = objectOf(results[0]);
    if (!_receiptPrefilled && lockStatus['edunextReceipt'] is Json) {
      final receipt = lockStatus['edunextReceipt'] as Json;
      _receiptCodeCtrl.text = textOf(receipt, 'receiptCode', '');
      _receiptUrlCtrl.text = textOf(receipt, 'submissionUrl', '');
      _receiptPrefilled = true;
    }
    return (
      lockStatus: lockStatus,
      checklist: results[1] is Json ? results[1] as Json : null,
    );
  }

  Future<void> _requestConfirmation(Json lockStatus) async {
    if (_saving) return;
    final decision = await showImpactDiffSheet(
      context,
      title: 'Gửi duyệt phiên bản cuối?',
      summary: 'Gói bàn giao cuối kỳ sẽ chuyển sang bước kiểm tra của Mentor MKT (nếu liên ngành) và GVHD Chính.',
      beforeLabel: 'Đang mở (OPEN)',
      afterLabel: 'Chờ xác nhận cuối kỳ',
      consequences: const [
        'Nhóm tạm ngừng chỉnh sửa gói bàn giao trong thời gian chờ xác nhận.',
        'Đồ án cần đạt Chặng 3 và hoàn tất Champion Box Voting (Mốc 4).',
      ],
      confirmLabel: 'Gửi duyệt phiên bản cuối',
    );
    if (!mounted || decision == null || !decision.confirmed) return;

    setState(() {
      _saving = true;
      _notice = null;
      _serverBlockers = const [];
    });
    try {
      final token =
          lockStatus['draftConcurrencyToken'] ?? lockStatus['concurrencyToken'];
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/final-submission/request-lock',
        method: 'POST',
        body: {
          if (token is String && token.isNotEmpty) 'concurrencyToken': token,
        },
      );
      HapticFeedback.mediumImpact();
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã gửi gói bàn giao cuối kỳ thành công.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          _serverBlockers = error is ApiException
              ? error.blockingRequirements
              : const [];
          _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _mentorReviewDecision(
    Json lockStatus, {
    required bool approve,
    String? reviewConcurrencyToken,
  }) async {
    if (_saving) return;
    final decision = await showImpactDiffSheet(
      context,
      title: approve ? 'Xác nhận phần MKT đạt?' : 'Trả gói bàn giao về nhóm?',
      summary: approve
          ? 'Xác nhận phần tài liệu Marketing đã đạt yêu cầu để chuyển sang GVHD Chính xác nhận phiên bản cuối.'
          : 'Mở lại gói bàn giao để nhóm chỉnh sửa phần MKT theo góp ý của bạn.',
      beforeLabel: 'Chờ Mentor MKT kiểm tra',
      afterLabel: approve ? 'Chờ GVHD Xác nhận' : 'Đang mở (OPEN)',
      consequences: approve
          ? const [
              'Trạng thái chuyển sang Chờ GVHD Chính xác nhận phiên bản cuối.',
              'GVHD Chính và nhóm sẽ nhận thông báo ngay lập tức.',
            ]
          : const [
              'Nhóm mở lại bản nháp để bổ sung phần MKT theo lý do bạn nhập.',
            ],
      confirmLabel: approve ? 'Xác nhận phần MKT đạt' : 'Trả về sửa',
      dangerous: !approve,
      requireReason: !approve,
      minReasonLength: 10,
      reasonLabel: approve ? 'Ghi chú kiểm tra MKT' : 'Lý do trả về sửa',
      reasonHint: approve
          ? 'Ghi chú ngắn (không bắt buộc)'
          : 'Nêu rõ mục MKT cần nhóm chỉnh sửa (tối thiểu 10 ký tự)',
    );
    if (!mounted || decision == null || !decision.confirmed) return;

    setState(() {
      _saving = true;
      _notice = null;
      _serverBlockers = const [];
    });
    try {
      final token =
          reviewConcurrencyToken ??
          lockStatus['draftConcurrencyToken'] ??
          lockStatus['concurrencyToken'];
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/final-submission/mentor-review',
        method: 'POST',
        body: {
          'decision': approve ? 'APPROVE_MENTOR_CHECK' : 'RETURN_TO_OPEN',
          if (decision.reason != null) 'notes': decision.reason,
          if (token is String && token.isNotEmpty) 'concurrencyToken': token,
        },
      );
      HapticFeedback.mediumImpact();
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = approve
              ? 'Đã xác nhận phần MKT đạt và chuyển sang GVHD Chính.'
              : 'Đã trả gói bàn giao về nhóm chỉnh sửa.';
          _revision++;
        });
      }
    } on ApiException catch (error) {
      if (mounted) {
        // TODO(BE-V5.2): `/mentor-review` returns 404/405/501 until Backend V5.2 Phase 7 is deployed.
        final pendingBe =
            error.statusCode == 404 ||
            error.statusCode == 405 ||
            error.statusCode == 501;
        setState(() {
          _failed = true;
          _notice = pendingBe
              ? 'Chức năng Mentor MKT Check đang chờ Backend V5.2 kích hoạt.'
              : errorText(error);
          _serverBlockers = error.blockingRequirements;
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _supervisorDecision(
    Json lockStatus, {
    required bool confirmFinal,
  }) async {
    if (_saving) return;
    final decision = await showImpactDiffSheet(
      context,
      title: confirmFinal
          ? 'Xác nhận phiên bản cuối?'
          : 'Trả hồ sơ về nhóm chỉnh sửa?',
      summary: confirmFinal
          ? 'Xác nhận bản cuối bất biến (tạo mã SHA-256) và gửi link EduNext để nhóm nộp bài chính thức.'
          : 'Mở lại gói hồ sơ để nhóm sinh viên bổ sung hoặc chỉnh sửa các mục còn thiếu.',
      beforeLabel: 'Chờ GVHD Xác nhận',
      afterLabel: confirmFinal ? 'Đã xác nhận (SHA-256)' : 'Đang mở (OPEN)',
      consequences: confirmFinal
          ? const [
              'Phiên bản cuối được cố định bằng mã kiểm chứng SHA-256.',
              'Hệ thống gửi thông báo kèm link EduNext cho nhóm sinh viên.',
            ]
          : const [
              'Gói hồ sơ trở về trạng thái OPEN và nhóm nhận lý do cần sửa.',
              'Trưởng nhóm gửi duyệt lại sau khi bổ sung xong.',
            ],
      confirmLabel: confirmFinal ? 'Xác nhận phiên bản cuối' : 'Trả về sửa',
      dangerous: confirmFinal,
      requireReason: !confirmFinal,
      minReasonLength: 10,
      reasonLabel: confirmFinal ? 'Ghi chú xác nhận' : 'Lý do trả về sửa',
      reasonHint: confirmFinal
          ? 'Ghi chú ngắn (không bắt buộc)'
          : 'Nêu rõ mục cần nhóm bổ sung (tối thiểu 10 ký tự)',
    );
    if (!mounted || decision == null || !decision.confirmed) return;

    setState(() {
      _saving = true;
      _notice = null;
      _serverBlockers = const [];
    });
    try {
      final token =
          lockStatus['draftConcurrencyToken'] ?? lockStatus['concurrencyToken'];
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/final-submission/supervisor-lock',
        method: 'POST',
        body: {
          'decision': confirmFinal ? 'LOCK' : 'RETURN_TO_OPEN',
          if (decision.reason != null) 'notes': decision.reason,
          if (token is String && token.isNotEmpty) 'concurrencyToken': token,
        },
      );
      HapticFeedback.mediumImpact();
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = confirmFinal
              ? 'Đã xác nhận phiên bản cuối thành công và gửi link EduNext cho nhóm.'
              : 'Đã trả hồ sơ về nhóm chỉnh sửa.';
          _revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
          _serverBlockers = error is ApiException
              ? error.blockingRequirements
              : const [];
          _revision++;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveEdunextReceipt() async {
    if (_savingReceipt) return;
    final code = _receiptCodeCtrl.text.trim();
    final url = _receiptUrlCtrl.text.trim();
    if (code.isEmpty && url.isEmpty) {
      setState(() {
        _failed = true;
        _notice = 'Nhập mã biên nhận hoặc đường dẫn bài nộp trên EduNext.';
      });
      return;
    }
    if (url.isNotEmpty && externalUri(url) == null) {
      setState(() {
        _failed = true;
        _notice = 'Đường dẫn EduNext phải bắt đầu bằng https:// hoặc http://.';
      });
      return;
    }
    setState(() {
      _savingReceipt = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/final-submission/edunext-receipt',
        method: 'PATCH',
        body: {
          if (code.isNotEmpty) 'receiptCode': code,
          if (url.isNotEmpty) 'submissionUrl': url,
        },
      );
      HapticFeedback.mediumImpact();
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã lưu biên nhận nộp bài EduNext.';
          _revision++;
        });
      }
    } on ApiException catch (error) {
      if (mounted) {
        // TODO(BE-V5.2): `/edunext-receipt` returns 404/405/501 until Backend V5.2 Phase 7 is deployed.
        final pendingBe =
            error.statusCode == 404 ||
            error.statusCode == 405 ||
            error.statusCode == 501;
        setState(() {
          _failed = true;
          _notice = pendingBe
              ? 'Tính năng lưu biên nhận EduNext đang chờ Backend V5.2 kích hoạt.'
              : errorText(error);
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _notice = errorText(error);
        });
      }
    } finally {
      if (mounted) setState(() => _savingReceipt = false);
    }
  }

  Future<void> _openEduNext(String rawUrl) async {
    final uri = externalUri(rawUrl) ?? externalUri(defaultEduNextPortalUrl);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể mở cổng EduNext.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể mở cổng EduNext.')),
        );
      }
    }
  }

  List<String> _extractBlockers(Json lockStatus, Json? checklist) {
    final out = <String>[..._serverBlockers];
    void addAll(Object? raw) {
      if (raw is! List) return;
      for (final item in raw) {
        final text = item is String
            ? item.trim()
            : item is Json
            ? textOf(item, 'message', textOf(item, 'code', '')).trim()
            : '';
        if (text.isNotEmpty && !out.contains(text)) out.add(text);
      }
    }

    addAll(lockStatus['blockers']);
    addAll(lockStatus['blockingRequirements']);
    addAll(checklist?['blockers']);
    addAll(checklist?['blockingRequirements']);
    return out;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bàn giao cuối kỳ')),
    body: RemotePage<_FinalHandoverData>(
      title: 'Bàn giao cuối kỳ',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, data, refresh) {
        final lockStatus = data.lockStatus;
        final status = textOf(
          lockStatus,
          'lockWorkflowStatus',
          textOf(
            lockStatus,
            'status',
            textOf(lockStatus, 'lockStatus', 'OPEN'),
          ),
        ).toUpperCase();
        final projectStatus = textOf(
          lockStatus,
          'projectStatus',
          'ACTIVE',
        ).toUpperCase();
        final projectActive = projectStatus == 'ACTIVE';
        final isPendingMentor = status == 'PENDING_MENTOR_CHECK';
        final isPendingSupervisor = status == 'PENDING_SUPERVISOR_LOCK';
        final isConfirmed = status == 'LOCKED';

        final boxVotingStatus = textOf(
          lockStatus,
          'boxVotingStatus',
          '',
        ).toUpperCase();
        final boxVotingIncomplete =
            boxVotingStatus.isNotEmpty &&
            !const {
              'CLOSED',
              'CLOSED_BY_OVERRIDE',
              'EXEMPT',
            }.contains(boxVotingStatus);

        final mentorReviews = lockStatus['mentorReviews'] is List
            ? recordsOf(lockStatus['mentorReviews'])
            : const <Json>[];
        final hasMentorStep = mentorReviews.isNotEmpty || isPendingMentor;

        final myId = widget.auth.user?.id;
        Json? myPendingMentorReview;
        for (final r in mentorReviews) {
          final dec = textOf(r, 'decision', '').toUpperCase();
          final reviewerId = r['reviewerUserId'];
          if (dec == 'PENDING' &&
              (reviewerId == myId || lockStatus['canMentorReview'] == true)) {
            myPendingMentorReview = r;
            break;
          }
        }
        final isMentorMktActor =
            _isLecturer &&
            isPendingMentor &&
            (lockStatus['canMentorReview'] == true ||
                lockStatus['isDisciplineMentor'] == true ||
                myPendingMentorReview != null);

        final isPrimarySupervisor =
            _isLecturer &&
            !isMentorMktActor &&
            lockStatus['isPrimarySupervisor'] != false;
        final canSupervisorConfirm =
            isPrimarySupervisor &&
            isPendingSupervisor &&
            lockStatus['canSupervisorLock'] != false;
        final supervisorBlockedByMentor =
            isPrimarySupervisor && isPendingMentor;

        final externalPortals = lockStatus['externalPortals'] is Json
            ? lockStatus['externalPortals'] as Json
            : const <String, dynamic>{};
        final edunextUrl = textOf(
          externalPortals,
          'eduNextUrl',
          defaultEduNextPortalUrl,
        );
        final edunextReceipt = lockStatus['edunextReceipt'] is Json
            ? lockStatus['edunextReceipt'] as Json
            : null;
        final receiptSubmittedAt = edunextReceipt?['submittedAt'];

        final sha256 = textOf(
          lockStatus,
          'manifestSha256',
          textOf(
            lockStatus,
            'finalManifestSha256',
            textOf(lockStatus, 'coldManifestSha256', ''),
          ),
        );

        final blockers = _extractBlockers(lockStatus, data.checklist);
        final lastReturnReason = textOf(lockStatus, 'lastReturnReason', '');
        final draftItems = lockStatus['draftItems'] is List
            ? recordsOf(lockStatus['draftItems'])
            : const <Json>[];
        final checklistItems = data.checklist?['items'] is List
            ? recordsOf(data.checklist!['items'])
            : const <Json>[];
        final checklistAllowsSubmit =
            data.checklist == null ||
            (data.checklist!['canSubmit'] != false &&
                data.checklist!['canRequestLock'] != false);
        final canStudentRequest =
            _isStudent &&
            projectActive &&
            status == 'OPEN' &&
            !boxVotingIncomplete &&
            lockStatus['canRequestLock'] != false &&
            checklistAllowsSubmit;

        return [
          AnimatedSwitcher(
            duration: AppMotion.duration(context, AppMotion.standard),
            switchInCurve: AppMotion.enter,
            switchOutCurve: AppMotion.exit,
            child: NavyHeroCard(
              key: ValueKey('handover-stepper-$status-$hasMentorStep'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'QUY TRÌNH BÀN GIAO CUỐI KỲ',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: AppColors.amber,
                        ),
                      ),
                      StatusBadge(
                        statusText(status),
                        tone: StatusBadge.toneForStatus(status),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _StepIndicator(
                    step: 'Bước 1',
                    label: 'Hoàn tất Box Voting Mốc 4 & Gửi gói bàn giao',
                    done: isPendingMentor || isPendingSupervisor || isConfirmed,
                    active: status == 'OPEN',
                  ),
                  if (hasMentorStep) ...[
                    const SizedBox(height: 8),
                    _StepIndicator(
                      step: 'Bước 2',
                      label: 'Mentor MKT kiểm tra & xác nhận phần MKT',
                      done: isPendingSupervisor || isConfirmed,
                      active: isPendingMentor,
                    ),
                  ],
                  const SizedBox(height: 8),
                  _StepIndicator(
                    step: hasMentorStep ? 'Bước 3' : 'Bước 2',
                    label: 'GVHD Chính Xác nhận phiên bản cuối → Nộp bài lên EduNext',
                    done: isConfirmed,
                    active: isPendingSupervisor,
                  ),
                  if (sha256.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Mã kiểm chứng SHA-256: $sha256',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.onNavyMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_notice != null) ...[
            FeedbackBanner(_notice!, failed: _failed),
            const SizedBox(height: 12),
          ],
          if (lastReturnReason.isNotEmpty) ...[
            AttentionBanner(
              title: 'Gói bàn giao vừa được trả về chỉnh sửa',
              message: lastReturnReason,
              icon: Icons.reply_outlined,
            ),
            const SizedBox(height: 12),
          ],
          if (_isStudent && boxVotingIncomplete && status == 'OPEN') ...[
            Surface(
              key: const Key('box-voting-gate-card'),
              color: AppColors.attentionBg,
              borderColor: AppColors.attentionBorder,
              accentColor: AppColors.primary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Chưa hoàn tất Champion Box Voting',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Cả nhóm cần hoàn tất đánh giá chéo Mốc 4 trước khi gửi gói cuối kỳ.',
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppColors.textSoft,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const Key('goto-box-voting-btn'),
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        AppPageRoute<void>(
                          builder: (_) => PeerEvaluationScreen(
                            auth: widget.auth,
                            projectId: widget.projectId,
                            onChanged: widget.onChanged ?? () {},
                          ),
                        ),
                      );
                      if (mounted) await refresh();
                    },
                    icon: const Icon(Icons.how_to_vote_outlined, size: 18),
                    label: const Text('Đi bỏ phiếu Box Voting'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (blockers.isNotEmpty) ...[
            ContextualBlockerBanner(
              title: 'Điều kiện đang chặn bàn giao cuối kỳ',
              blockers: blockers,
            ),
            const SizedBox(height: 12),
          ],
          if (mentorReviews.isNotEmpty) ...[
            const SectionHeader(
              'Trạng thái kiểm tra Mentor MKT',
              icon: Icons.fact_check_outlined,
            ),
            const SizedBox(height: 8),
            for (final rev in mentorReviews)
              RecordTile(
                title: textOf(rev, 'reviewerName', 'Mentor MKT'),
                icon: Icons.person_outline,
                badge: statusText(rev['decision'] ?? 'PENDING'),
                badgeTone: StatusBadge.toneForStatus(
                  rev['decision'] as String?,
                ),
                secondaryBadge: textOf(rev, 'majorCode', '').isNotEmpty
                    ? textOf(rev, 'majorCode')
                    : null,
                subtitle: [
                  if (textOf(rev, 'feedbackNotes', '').isNotEmpty)
                    textOf(rev, 'feedbackNotes'),
                  if (rev['reviewedAt'] != null)
                    'Cập nhật: ${displayDate(rev['reviewedAt'])}',
                ].join('\n'),
              ),
            const SizedBox(height: 8),
          ],
          if (canStudentRequest) ...[
            FilledButton.icon(
              key: const Key('student-request-lock-btn'),
              onPressed: _saving
                  ? null
                  : () => _requestConfirmation(lockStatus),
              icon: const Icon(Icons.send_outlined),
              label: Text(
                _saving ? 'Đang gửi duyệt…' : 'Gửi duyệt phiên bản cuối',
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (isMentorMktActor) ...[
            Surface(
              key: const Key('mentor-mkt-action-card'),
              accentColor: AppColors.primary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Kiểm tra phần MKT (Mentor MKT)',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Xem phần tài liệu Chung & MKT bên dưới rồi xác nhận đạt hoặc trả về nhóm sửa.',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    key: const Key('mentor-approve-mkt-btn'),
                    onPressed: _saving
                        ? null
                        : () => _mentorReviewDecision(
                            lockStatus,
                            approve: true,
                            reviewConcurrencyToken:
                                myPendingMentorReview?['concurrencyToken']
                                    as String?,
                          ),
                    icon: const Icon(Icons.verified_outlined),
                    label: Text(
                      _saving ? 'Đang xử lý…' : 'Xác nhận phần MKT đạt',
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const Key('mentor-return-open-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.dangerBorder),
                    ),
                    onPressed: _saving
                        ? null
                        : () => _mentorReviewDecision(
                            lockStatus,
                            approve: false,
                            reviewConcurrencyToken:
                                myPendingMentorReview?['concurrencyToken']
                                    as String?,
                          ),
                    icon: const Icon(Icons.undo_outlined),
                    label: const Text('Trả về sửa'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (supervisorBlockedByMentor || canSupervisorConfirm) ...[
            Surface(
              key: const Key('supervisor-confirm-card'),
              accentColor: supervisorBlockedByMentor
                  ? AppColors.warning
                  : AppColors.primary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Quyết định của GVHD Chính',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    supervisorBlockedByMentor
                        ? 'Đang chờ Mentor MKT xác nhận phần MKT trước khi GVHD Chính xác nhận phiên bản cuối.'
                        : 'Kiểm tra danh mục bàn giao bên dưới trước khi xác nhận phiên bản cuối hoặc trả về sửa.',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: supervisorBlockedByMentor
                          ? AppColors.warning
                          : AppColors.textMuted,
                      fontWeight: supervisorBlockedByMentor
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    key: const Key('supervisor-lock-final-btn'),
                    onPressed: _saving || supervisorBlockedByMentor
                        ? null
                        : () => _supervisorDecision(
                            lockStatus,
                            confirmFinal: true,
                          ),
                    icon: const Icon(Icons.verified_user_outlined),
                    label: Text(
                      _saving ? 'Đang xử lý…' : 'Xác nhận phiên bản cuối',
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const Key('supervisor-return-open-btn'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.dangerBorder),
                    ),
                    onPressed: _saving
                        ? null
                        : () => _supervisorDecision(
                            lockStatus,
                            confirmFinal: false,
                          ),
                    icon: const Icon(Icons.undo_outlined),
                    label: const Text('Trả về sửa'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (isConfirmed) ...[
            Surface(
              key: const Key('final-confirmed-edunext-card'),
              color: AppColors.successBg,
              borderColor: AppColors.successBorder,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: CheckmarkDrawBadge(
                      semanticLabel: 'Đã xác nhận phiên bản cuối',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Đã xác nhận phiên bản cuối',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.success,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Hãy nộp đúng phiên bản này lên cổng EduNext của Trường và dán biên nhận bên dưới.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppColors.textSoft,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    key: const Key('open-edunext-btn'),
                    onPressed: () => _openEduNext(edunextUrl),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Mở EduNext nộp bài chính thức ↗'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_isStudent) ...[
              FormSectionCard(
                title: 'Biên nhận nộp bài EduNext',
                subtitle: receiptSubmittedAt != null
                    ? 'Đã ghi nhận lúc ${displayDate(receiptSubmittedAt)}'
                    : 'Dán mã biên nhận hoặc đường dẫn xác nhận sau khi nộp',
                icon: Icons.receipt_long_outlined,
                trailing: receiptSubmittedAt != null
                    ? const StatusBadge(
                        'Đã nộp EduNext',
                        tone: StatusTone.success,
                      )
                    : const StatusBadge(
                        'Chờ dán biên nhận',
                        tone: StatusTone.warning,
                      ),
                children: [
                  TextField(
                    key: const Key('edunext-receipt-code-field'),
                    controller: _receiptCodeCtrl,
                    enabled: !_savingReceipt,
                    decoration: const InputDecoration(
                      labelText: 'Mã biên nhận EduNext',
                      hintText: 'Ví dụ: EDUNEXT-2026-SE28',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('edunext-receipt-url-field'),
                    controller: _receiptUrlCtrl,
                    enabled: !_savingReceipt,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Đường dẫn bài nộp (tùy chọn)',
                      hintText: 'https://fu-edunext.fpt.edu.vn/...',
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('save-edunext-receipt-btn'),
                    onPressed: _savingReceipt ? null : _saveEdunextReceipt,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: Text(
                      _savingReceipt
                          ? 'Đang lưu biên nhận…'
                          : 'Lưu biên nhận EduNext',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ],
          if (textOf(lockStatus, 'draftNotes', '').isNotEmpty)
            ContentSection(
              'Ghi chú gói bàn giao',
              textOf(lockStatus, 'draftNotes'),
            ),
          if (checklistItems.isNotEmpty) ...[
            SectionHeader(
              'Danh mục kiểm tra bàn giao',
              trailing: StatusBadge('${checklistItems.length} mục'),
            ),
            const SizedBox(height: 10),
            for (final item in checklistItems)
              Builder(
                builder: (_) {
                  final complete =
                      item['isComplete'] == true ||
                      item['isMet'] == true ||
                      item['passed'] == true;
                  final ver = item['selectedVersionNumber'];
                  final detail = [
                    if (ver != null) 'Phiên bản đã chọn: v$ver',
                    if (textOf(item, 'detail', '').isNotEmpty)
                      textOf(item, 'detail'),
                    if (textOf(item, 'message', '').isNotEmpty)
                      textOf(item, 'message'),
                  ].join(' · ');
                  return RecordTile(
                    title: textOf(
                      item,
                      'title',
                      textOf(item, 'code', 'Hạng mục'),
                    ),
                    icon: complete
                        ? Icons.check_circle_outline
                        : Icons.radio_button_unchecked,
                    badge: complete ? 'Đạt' : 'Chưa đạt',
                    badgeTone: complete
                        ? StatusTone.success
                        : StatusTone.warning,
                    subtitle: detail,
                  );
                },
              ),
            const SizedBox(height: 12),
          ],
          SectionHeader(
            'Hồ sơ trong gói bàn giao cuối',
            trailing: StatusBadge('${draftItems.length} mục'),
          ),
          const SizedBox(height: 10),
          if (draftItems.isEmpty)
            const EmptyStateCard(
              icon: Icons.inventory_2_outlined,
              title: 'Chưa có sản phẩm trong gói bàn giao cuối.',
            )
          else
            for (final item in draftItems)
              RecordTile(
                title: textOf(item, 'title', 'Sản phẩm bàn giao'),
                icon: Icons.inventory_2_outlined,
                badge:
                    'v${item['versionNumber'] ?? 1} · ${statusText(item['versionStatus'])}',
                badgeTone: StatusBadge.toneForStatus(
                  item['versionStatus'] as String?,
                ),
                subtitle: [
                  if (item['wasRequired'] == true) 'Bắt buộc',
                  if (textOf(item, 'scope', '').isNotEmpty)
                    textOf(item, 'scope'),
                  if (item['files'] is List)
                    '${(item['files'] as List).length} tệp đính kèm',
                ].join(' · '),
              ),
        ];
      },
    ),
  );
}

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({
    required this.step,
    required this.label,
    required this.done,
    required this.active,
  });

  final String step;
  final String label;
  final bool done;
  final bool active;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        done
            ? Icons.check_circle
            : active
            ? Icons.radio_button_checked
            : Icons.radio_button_unchecked,
        size: 18,
        color: done
            ? AppColors.teal
            : active
            ? AppColors.amber
            : AppColors.onNavyMuted,
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          '$step: $label',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            fontWeight: active || done ? FontWeight.w600 : FontWeight.w400,
            color: active || done ? AppColors.onNavy : AppColors.onNavyMuted,
          ),
        ),
      ),
    ],
  );
}
