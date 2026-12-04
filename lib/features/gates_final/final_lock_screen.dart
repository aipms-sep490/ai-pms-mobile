import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/sync/workspace_sync_bus.dart';
import '../../ui/app_theme.dart';
import '../../ui/impact_diff_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

typedef _FinalLockData = ({
  Json lockStatus,
  Json? checklist,
  Json? processScores,
});

/// Pre-Defense Final Lock 2-Step screen:
/// - M-10 (Student / Leader): Checklist + Request Supervisor Lock (`POST .../request-lock`).
/// - M-13 (Primary Supervisor): Review draft items & 20% score progress, LOCK or RETURN_TO_OPEN
///   via `POST .../supervisor-lock` (never calls staff-only `/reopen`).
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
  int _revision = 0;
  bool _saving = false;
  String? _notice;
  bool _failed = false;
  List<String> _serverBlockers = const [];

  bool get _isStudent => widget.auth.user?.isStudent ?? false;
  bool get _isLecturer => widget.auth.user?.isLecturer ?? false;

  Future<_FinalLockData> _load() async {
    // BE contract: `/final-submission/checklist` is Student Team Member ONLY (returns 403 for Supervisors).
    // Supervisors read `draftItems` & `draftNotes` directly from `/final-submission/lock-status`.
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
      _isLecturer
          ? widget.auth
                .request(
                  '/api/v1/projects/${widget.projectId}/individual-process-scores',
                )
                .catchError((_) => null)
          : Future<Object?>.value(null),
    ]);
    return (
      lockStatus: objectOf(results[0]),
      checklist: results[1] is Json ? results[1] as Json : null,
      processScores: results[2] is Json ? results[2] as Json : null,
    );
  }

  Future<void> _requestLock(Json lockStatus) async {
    if (_saving) return;
    final decision = await showImpactDiffSheet(
      context,
      title: 'Gửi duyệt khóa hồ sơ Final?',
      summary: 'Hồ sơ bàn giao Final và gói minh chứng Cold sẽ được chuyển sang trạng thái chờ Giảng viên hướng dẫn chính ký khóa.',
      beforeLabel: 'Đang mở (OPEN)',
      afterLabel: 'Chờ GVHD ký khóa',
      consequences: const [
        'Nhóm tạm ngừng chỉnh sửa gói bàn giao trong khi chờ GVHD Chính xác nhận.',
        'Đồ án cần đạt cổng Gate 3 và hoàn tất đầy đủ danh mục minh chứng bắt buộc.',
      ],
      confirmLabel: 'Gửi duyệt khóa Final',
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
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã gửi yêu cầu khóa hồ sơ Final tới GVHD Chính.';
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

  Future<void> _supervisorDecision(
    Json lockStatus, {
    required bool lock,
  }) async {
    if (_saving) return;
    final decision = await showImpactDiffSheet(
      context,
      title: lock
          ? 'Ký khóa hồ sơ Final & Cold?'
          : 'Trả hồ sơ về nhóm chỉnh sửa?',
      summary: lock
          ? 'Xác nhận ký khóa cố định hồ sơ bàn giao Final và niêm phong gói minh chứng Cold trước hội đồng.'
          : 'Mở lại gói hồ sơ để nhóm sinh viên bổ sung hoặc chỉnh sửa các minh chứng còn thiếu.',
      beforeLabel: 'Chờ GVHD ký khóa',
      afterLabel: lock ? 'Đã khóa cố định (LOCKED)' : 'Đang mở (OPEN)',
      consequences: lock
          ? const [
              'Hồ sơ bàn giao Final và Cold Manifest SHA-256 sẽ bị khóa cố định.',
              'Hội đồng và phản biện sẽ sử dụng đúng phiên bản hồ sơ này để chấm điểm.',
            ]
          : const [
              'Gói hồ sơ trở về trạng thái OPEN và nhóm nhận được lý do cần sửa.',
              'Trưởng nhóm cần gửi lại yêu cầu khóa sau khi hoàn tất bổ sung.',
            ],
      confirmLabel: lock ? 'Ký khóa Final & Cold' : 'Trả về nhóm chỉnh sửa',
      dangerous: lock,
      requireReason: !lock,
      minReasonLength: 10,
      reasonLabel: lock ? 'Ghi chú ký khóa' : 'Lý do trả về nhóm',
      reasonHint: lock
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
          'decision': lock ? 'LOCK' : 'RETURN_TO_OPEN',
          if (decision.reason != null) 'notes': decision.reason,
          if (token is String && token.isNotEmpty) 'concurrencyToken': token,
        },
      );
      widget.onChanged?.call();
      WorkspaceSyncBus.instance.emit(const {
        SyncTopic.gates,
        SyncTopic.project,
        SyncTopic.dashboard,
      }, projectId: widget.projectId);
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = lock
              ? 'Đã ký khóa hồ sơ Final & Cold thành công.'
              : 'Đã trả hồ sơ về trạng thái OPEN cho nhóm chỉnh sửa.';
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
    appBar: AppBar(title: const Text('Khóa bàn giao Final (2 bước)')),
    body: RemotePage<_FinalLockData>(
      title: 'Khóa bàn giao Final',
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
        final isPendingLock = status == 'PENDING_SUPERVISOR_LOCK';
        final isLocked = status == 'LOCKED';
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
            lockStatus['canRequestLock'] != false &&
            checklistAllowsSubmit;
        final canSupervisorAct =
            _isLecturer &&
            isPendingLock &&
            lockStatus['isPrimarySupervisor'] != false &&
            lockStatus['canSupervisorLock'] != false;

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
                      'QUY TRÌNH KHÓA 2 BƯỚC',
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
                  label: 'Trưởng nhóm kiểm tra danh mục & gửi duyệt khóa',
                  done: isPendingLock || isLocked,
                  active: status == 'OPEN',
                ),
                const SizedBox(height: 8),
                _StepIndicator(
                  step: 'Bước 2',
                  label: 'GVHD Chính ký khóa Final & niêm phong gói Cold',
                  done: isLocked,
                  active: isPendingLock,
                ),
                if (textOf(
                  lockStatus,
                  'coldManifestSha256',
                  '',
                ).isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Cold Manifest SHA-256: ${textOf(lockStatus, 'coldManifestSha256')}',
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
          const SizedBox(height: 14),
          if (_notice != null) ...[
            Semantics(
              liveRegion: true,
              child: Surface(
                color: _failed ? AppColors.dangerSoft : AppColors.successBg,
                borderColor: _failed
                    ? AppColors.dangerBorder
                    : AppColors.successBorder,
                padding: const EdgeInsets.all(14),
                child: Text(
                  _notice!,
                  style: TextStyle(
                    color: _failed ? AppColors.danger : AppColors.success,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (lastReturnReason.isNotEmpty) ...[
            AttentionBanner(
              title: 'Hồ sơ vừa được GVHD Chính trả về chỉnh sửa',
              message: lastReturnReason,
              icon: Icons.reply_outlined,
            ),
            const SizedBox(height: 12),
          ],
          if (blockers.isNotEmpty) ...[
            ContextualBlockerBanner(
              title: 'Điều kiện đang chặn khóa Final',
              blockers: blockers,
            ),
            const SizedBox(height: 12),
          ],
          if (_isLecturer && data.processScores != null) ...[
            _ProcessScoreSummaryCard(data: data.processScores!),
            const SizedBox(height: 12),
          ],
          if (canStudentRequest) ...[
            FilledButton.icon(
              key: const Key('student-request-lock-btn'),
              onPressed: _saving ? null : () => _requestLock(lockStatus),
              icon: const Icon(Icons.lock_outline),
              label: Text(
                _saving ? 'Đang gửi yêu cầu…' : 'Gửi duyệt khóa Final',
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (canSupervisorAct) ...[
            Surface(
              accentColor: AppColors.primary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Quyết định của GVHD Chính',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Kiểm tra danh mục bàn giao bên dưới trước khi ký khóa cố định hoặc trả về nhóm bổ sung.',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    key: const Key('supervisor-lock-final-btn'),
                    onPressed: _saving
                        ? null
                        : () => _supervisorDecision(lockStatus, lock: true),
                    icon: const Icon(Icons.verified_user_outlined),
                    label: Text(
                      _saving ? 'Đang xử lý…' : 'Ký khóa Final & Cold',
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
                        : () => _supervisorDecision(lockStatus, lock: false),
                    icon: const Icon(Icons.undo_outlined),
                    label: const Text('Trả về nhóm chỉnh sửa'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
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
            'Hồ sơ trong gói bàn giao Final',
            trailing: StatusBadge('${draftItems.length} mục'),
          ),
          const SizedBox(height: 10),
          if (draftItems.isEmpty)
            const Surface(
              child: Text('Chưa có tệp hoặc sản phẩm nào trong gói bàn giao.'),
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

class _ProcessScoreSummaryCard extends StatelessWidget {
  const _ProcessScoreSummaryCard({required this.data});
  final Json data;

  @override
  Widget build(BuildContext context) {
    int totalGates = 0;
    int finalizedGates = 0;
    if (data['gateStatuses'] is List &&
        (data['gateStatuses'] as List).isNotEmpty) {
      final statuses = recordsOf(data['gateStatuses']);
      totalGates = statuses.length;
      finalizedGates = statuses
          .where(
            (g) =>
                g['isFinalized'] == true ||
                textOf(g, 'status', '').toUpperCase() == 'FINALIZED',
          )
          .length;
    } else if (data['students'] is List &&
        (data['students'] as List).isNotEmpty) {
      final students = recordsOf(data['students']);
      final gateNumbers = <int>{};
      final finalizedGateNumbers = <int>{};
      for (final st in students) {
        final rows = st['gateScores'] is List
            ? recordsOf(st['gateScores'])
            : const <Json>[];
        for (final row in rows) {
          final gn = (row['gateNumber'] as num?)?.toInt();
          if (gn != null) {
            gateNumbers.add(gn);
            if (textOf(row, 'status', '').toUpperCase() == 'FINALIZED') {
              finalizedGateNumbers.add(gn);
            }
          }
        }
      }
      totalGates = gateNumbers.length;
      finalizedGates = finalizedGateNumbers.length;
    } else {
      final gates = data['gates'] is List
          ? recordsOf(data['gates'])
          : data['items'] is List
          ? recordsOf(data['items'])
          : const <Json>[];
      totalGates = gates.length;
      finalizedGates = gates
          .where(
            (g) =>
                g['isFinalized'] == true ||
                textOf(g, 'status', '').toUpperCase() == 'FINALIZED',
          )
          .length;
    }
    return Surface(
      accentColor: AppColors.info,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Tiến độ chấm quá trình 20% (chỉ xem)',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
          ),
          const SizedBox(height: 6),
          Text(
            totalGates == 0
                ? 'Kiểm tra và hoàn tất bảng điểm quá trình 20% trên AI-PMS web trước khi ký khóa Final.'
                : 'Đã chốt điểm quá trình: $finalizedGates/$totalGates cổng kiểm duyệt.',
            style: const TextStyle(fontSize: 13.5, color: AppColors.textSoft),
          ),
        ],
      ),
    );
  }
}
