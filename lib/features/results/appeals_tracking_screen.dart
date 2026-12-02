import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/web_app_config.dart';
import '../../ui/app_theme.dart';
import '../../ui/impact_diff_sheet.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

typedef _AppealsData = ({List<Json> windows, List<Json> requests});

/// Tracks Result Appeal Windows & Correction Requests with safe Withdraw workflow.
class AppealsTrackingScreen extends StatefulWidget {
  const AppealsTrackingScreen({
    super.key,
    required this.auth,
    required this.projectId,
    this.onChanged,
  });

  final AuthController auth;
  final int projectId;
  final VoidCallback? onChanged;

  @override
  State<AppealsTrackingScreen> createState() => _AppealsTrackingScreenState();
}

class _AppealsTrackingScreenState extends State<AppealsTrackingScreen> {
  int _revision = 0;
  bool _busy = false;
  String? _notice;
  bool _failed = false;

  Future<_AppealsData> _load() async {
    final results = await Future.wait<Object?>([
      widget.auth
          .request(
            '/api/v1/projects/${widget.projectId}/result/appeal-windows?page=1&pageSize=20',
          )
          .catchError((_) => null),
      widget.auth
          .request(
            '/api/v1/projects/${widget.projectId}/result/correction-requests?page=1&pageSize=20',
          )
          .catchError((_) => null),
    ]);
    List<Json> extract(Object? raw) {
      if (raw is Json && raw['items'] is List) return recordsOf(raw['items']);
      if (raw is List) return recordsOf(raw);
      return const <Json>[];
    }

    return (windows: extract(results[0]), requests: extract(results[1]));
  }

  Future<void> _withdraw(Json req) async {
    if (_busy) return;
    final decision = await showImpactDiffSheet(
      context,
      title: 'Rút yêu cầu phúc khảo?',
      summary: 'Yêu cầu điều chỉnh / phúc khảo sẽ chuyển sang trạng thái Đã rút và dừng xử lý.',
      beforeLabel: statusText(req['status']),
      afterLabel: 'Đã rút (WITHDRAWN)',
      consequences: const [
        'Bộ môn sẽ không tiếp tục xét duyệt yêu cầu phúc khảo này.',
        'Bạn chỉ có thể gửi lại trên web nếu cửa sổ phúc khảo vẫn đang mở.',
      ],
      confirmLabel: 'Xác nhận rút yêu cầu',
      dangerous: true,
      requireReason: false,
      reasonLabel: 'Lý do rút yêu cầu',
      reasonHint: 'Ghi chú ngắn (không bắt buộc)',
    );
    if (!mounted || decision == null || !decision.confirmed) return;

    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await widget.auth.request(
        '/api/v1/projects/${widget.projectId}/result/correction-requests/${idOf(req)}/withdraw',
        method: 'POST',
        body: {
          'concurrencyToken': textOf(req, 'concurrencyToken', ''),
          if (decision.reason != null) 'reason': decision.reason,
        },
      );
      widget.onChanged?.call();
      if (mounted) {
        setState(() {
          _failed = false;
          _notice = 'Đã rút yêu cầu phúc khảo thành công.';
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
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openWebAppeals() async {
    final uri = resolveWebAppUri('/project/results');
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Phúc khảo & điều chỉnh điểm')),
    body: RemotePage<_AppealsData>(
      title: 'Phúc khảo',
      showHeading: false,
      revision: _revision,
      load: _load,
      content: (context, data, refresh) {
        final hasOpenWindow = data.windows.any(
          (w) => textOf(w, 'status', '').toUpperCase() == 'OPEN',
        );
        return [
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
            const SizedBox(height: 14),
          ],
          const SectionHeader('Cửa sổ phúc khảo'),
          const SizedBox(height: 10),
          if (data.windows.isEmpty)
            const Surface(
              child: Text(
                'Chưa có cửa sổ phúc khảo nào được mở cho đồ án này.',
              ),
            )
          else
            for (final w in data.windows)
              RecordTile(
                title: textOf(w, 'title', 'Đợt phúc khảo #${w['id']}'),
                icon: Icons.schedule_outlined,
                badge: statusText(w['status']),
                badgeTone: StatusBadge.toneForStatus(w['status'] as String?),
                subtitle:
                    'Mở: ${displayDate(w['openAt'] ?? w['opensAt'])}\nĐóng: ${displayDate(w['closeAt'] ?? w['closesAt'])}',
              ),
          if (hasOpenWindow) ...[
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _openWebAppeals,
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('Nộp đơn phúc khảo mới trên Web'),
            ),
          ],
          const SizedBox(height: 20),
          SectionHeader(
            'Yêu cầu đã gửi',
            trailing: StatusBadge('${data.requests.length} mục'),
          ),
          const SizedBox(height: 10),
          if (data.requests.isEmpty)
            const Surface(child: Text('Chưa có yêu cầu phúc khảo nào.')),
          for (final req in data.requests)
            Builder(
              builder: (context) {
                final status = textOf(req, 'status', 'PENDING').toUpperCase();
                final canWithdraw =
                    (widget.auth.user?.isStudent ?? false) &&
                    status == 'PENDING';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Surface(
                    accentColor: status == 'APPROVED'
                        ? AppColors.success
                        : status == 'REJECTED'
                        ? AppColors.danger
                        : AppColors.attentionBorder,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                textOf(
                                  req,
                                  'category',
                                  'Yêu cầu điều chỉnh #${req['id']}',
                                ),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusBadge(
                              statusText(status),
                              tone: StatusBadge.toneForStatus(status),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (textOf(req, 'reason', '').isNotEmpty)
                          SelectableBody(textOf(req, 'reason')),
                        const SizedBox(height: 6),
                        Text(
                          'Gửi lúc: ${displayDate(req['createdAt'])}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                        if (textOf(req, 'resolutionNote', '').isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Phản hồi bộ môn: ${textOf(req, 'resolutionNote')}',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (canWithdraw) ...[
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: OutlinedButton.icon(
                              key: ValueKey('withdraw-appeal-${req['id']}'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.danger,
                                side: const BorderSide(
                                  color: AppColors.dangerBorder,
                                ),
                              ),
                              onPressed: _busy ? null : () => _withdraw(req),
                              icon: const Icon(Icons.undo_outlined, size: 18),
                              label: const Text('Rút yêu cầu'),
                            ),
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
