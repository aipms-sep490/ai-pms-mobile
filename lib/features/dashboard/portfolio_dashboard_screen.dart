import 'package:material_ui/material_ui.dart';

import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/realtime_hub_manager.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../workspace/project_screen.dart';
import '../workspace/workspace_models.dart';

const _briefTimeout = Duration(seconds: 90);

/// AI Weekly Executive Brief for Department Staff / Head of Department / Admin
/// backed by `/api/v1/ai-suite/department/executive-brief`.
class DepartmentExecutiveBriefScreen extends StatefulWidget {
  const DepartmentExecutiveBriefScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<DepartmentExecutiveBriefScreen> createState() =>
      _DepartmentExecutiveBriefScreenState();
}

class _DepartmentExecutiveBriefScreenState
    extends State<DepartmentExecutiveBriefScreen> {
  bool _loading = true;
  bool _generating = false;
  int _loadVersion = 0;
  Json? _brief;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadLatest();
  }

  Future<void> _loadLatest() async {
    final version = ++_loadVersion;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.auth.request(
        '/api/v1/ai-suite/department/executive-brief/latest',
      );
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _brief = raw is Map ? objectOf(raw) : null;
        _loading = false;
      });
    } catch (error) {
      if (mounted && version == _loadVersion) {
        setState(() {
          _error = errorText(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _generate() async {
    if (_generating) return;
    final version = ++_loadVersion;
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final result = objectOf(
        await widget.auth.request(
          '/api/v1/ai-suite/department/executive-brief',
          method: 'POST',
          body: const {},
          requestTimeout: _briefTimeout,
        ),
      );
      if (mounted && version == _loadVersion) {
        setState(() => _brief = result);
      }
    } catch (error) {
      if (mounted && version == _loadVersion) {
        setState(() => _error = errorText(error));
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brief = _brief;
    final riskProjects = brief != null && brief['topRiskProjects'] is List
        ? recordsOf(brief['topRiskProjects'])
        : const <Json>[];
    final supAlerts = brief != null && brief['supervisorAlerts'] is List
        ? recordsOf(brief['supervisorAlerts'])
        : const <Json>[];
    final actions = brief != null && brief['weeklyPriorityActions'] is List
        ? (brief['weeklyPriorityActions'] as List).whereType<String>().toList()
        : const <String>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Bản tin điều hành AI')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _loadLatest,
              child: ListView(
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
                        Text(
                          brief == null
                              ? 'BẢN TIN ĐIỀU HÀNH BỘ MÔN'
                              : textOf(
                                  brief,
                                  'scopeName',
                                  'BỘ MÔN',
                                ).toUpperCase(),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                            color: AppColors.amber,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          brief == null
                              ? 'Tổng hợp rủi ro & hành động tuần'
                              : textOf(brief, 'headline'),
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: AppColors.onNavy,
                          ),
                        ),
                        if (brief != null) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              HeroMetricPill(
                                icon: Icons.folder_outlined,
                                label: 'Đồ án hoạt động',
                                value: '${brief['totalActiveProjects'] ?? 0}',
                              ),
                              HeroMetricPill(
                                icon: Icons.warning_amber_rounded,
                                label: 'Nguy cơ cao',
                                value: '${brief['atRiskProjectCount'] ?? 0}',
                                highlight:
                                    (brief['atRiskProjectCount'] as num? ?? 0) >
                                    0,
                              ),
                              HeroMetricPill(
                                icon: Icons.volume_off_outlined,
                                label: 'Nhóm ít họp',
                                value: '${brief['silentTeamCount'] ?? 0}',
                              ),
                              HeroMetricPill(
                                icon: Icons.gavel_outlined,
                                label: 'Phúc khảo chờ',
                                value: '${brief['pendingAppealsCount'] ?? 0}',
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          key: const Key('dept-brief-generate-btn'),
                          onPressed: _generating ? null : _generate,
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _generating
                                ? 'AI đang tổng hợp bản tin…'
                                : brief == null
                                ? 'Tạo bản tin điều hành tuần'
                                : 'Cập nhật bản tin mới',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_loading)
                    const SkeletonList(itemCount: 3)
                  else if (brief == null)
                    const EmptyStateCard(
                      icon: Icons.summarize_outlined,
                      tone: StatusTone.primary,
                      title: 'Chưa có bản tin điều hành nào được tạo.',
                      subtitle: 'Nhấn "Tạo bản tin điều hành tuần" để AI quét các đồ án rủi ro, tải giảng viên và ưu tiên xử lý.',
                    )
                  else ...[
                    Surface(
                      accentColor: AppColors.primary,
                      child: ContentSection(
                        'Tóm tắt điều hành',
                        textOf(brief, 'executiveSummary'),
                      ),
                    ),
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Surface(
                        accentColor: AppColors.info,
                        child: ContentSection(
                          'Ưu tiên xử lý trong tuần',
                          actions.map((a) => '• $a').join('\n'),
                        ),
                      ),
                    ],
                    if (riskProjects.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      SectionHeader(
                        'Đồ án rủi ro nổi bật',
                        icon: Icons.warning_amber_rounded,
                        trailing: StatusBadge(
                          '${riskProjects.length}',
                          tone: StatusTone.danger,
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (final p in riskProjects)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Surface(
                            padding: const EdgeInsets.all(14),
                            accentColor: statusTonePalette(
                              StatusBadge.toneForStatus(
                                p['riskLevel'] as String?,
                              ),
                            ).$1,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      '${textOf(p, 'projectCode')} · ${textOf(p, 'projectTitle')}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.navy,
                                      ),
                                    ),
                                    StatusBadge(
                                      statusText(p['riskLevel']),
                                      tone: StatusBadge.toneForStatus(
                                        p['riskLevel'] as String?,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '${p['overdueTaskCount'] ?? 0} quá hạn · ${p['blockedTaskCount'] ?? 0} bị chặn · ${p['daysSinceLastMeeting'] ?? 0} ngày chưa họp',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  textOf(p, 'reason'),
                                  style: const TextStyle(
                                    color: AppColors.textSoft,
                                  ),
                                ),
                                if (textOf(
                                  p,
                                  'recommendedAction',
                                  '',
                                ).isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Đề xuất: ${p['recommendedAction']}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                    if (supAlerts.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      SectionHeader(
                        'Cảnh báo tải giảng viên',
                        icon: Icons.school_outlined,
                        trailing: StatusBadge('${supAlerts.length}'),
                      ),
                      const SizedBox(height: 10),
                      for (final s in supAlerts)
                        RecordTile(
                          title: textOf(s, 'fullName'),
                          subtitle: textOf(s, 'note'),
                          leadingWidget: InitialsAvatar(
                            name: textOf(s, 'fullName'),
                            size: 40,
                          ),
                          badge: '${s['activeProjectCount'] ?? 0} đồ án',
                          badgeTone: StatusTone.warning,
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
}

/// Read-only live portfolio overview card embedded in `DashboardScreen` for
/// `ADMIN`, `DEPARTMENT_STAFF`, and `HEAD_OF_DEPARTMENT`.
class PortfolioOverviewSection extends StatefulWidget {
  const PortfolioOverviewSection({
    super.key,
    required this.auth,
    required this.isAdmin,
    this.revision = 0,
    this.realtime,
    this.onChanged,
  });

  final AuthController auth;
  final bool isAdmin;
  final int revision;
  final RealtimeHubManager? realtime;
  final VoidCallback? onChanged;

  @override
  State<PortfolioOverviewSection> createState() =>
      _PortfolioOverviewSectionState();
}

class _PortfolioOverviewSectionState extends State<PortfolioOverviewSection> {
  bool _loading = true;
  int _loadVersion = 0;
  Json? _portfolio;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PortfolioOverviewSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision ||
        oldWidget.isAdmin != widget.isAdmin) {
      _load();
    }
  }

  Future<void> _load() async {
    final version = ++_loadVersion;
    setState(() {
      _loading = true;
      _error = null;
    });
    final path = widget.isAdmin
        ? '/api/v1/dashboards/admin?page=1&pageSize=6'
        : '/api/v1/dashboards/department?page=1&pageSize=6';
    try {
      final raw = await widget.auth.request(path);
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _portfolio = raw is Map ? objectOf(raw) : null;
        _loading = false;
      });
    } catch (error) {
      if (mounted && version == _loadVersion) {
        setState(() {
          _error = errorText(error);
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.only(top: 16),
        child: SkeletonList(itemCount: 2),
      );
    }
    if (_error != null || _portfolio == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Notice(
          _error ?? 'Chưa tải được tổng quan danh mục đồ án.',
          retry: _load,
        ),
      );
    }
    final summary = _portfolio!['summary'] is Map
        ? objectOf(_portfolio!['summary'])
        : const <String, dynamic>{};
    final totalProjects = summary['totalProjects'] ?? 0;
    final states = summary['projectStates'] is List
        ? recordsOf(summary['projectStates'])
        : const <Json>[];
    final risks = summary['riskLevels'] is List
        ? recordsOf(summary['riskLevels'])
        : const <Json>[];
    final projectsPage = _portfolio!['projects'] is Map
        ? objectOf(_portfolio!['projects'])
        : const <String, dynamic>{};
    final projects = projectsPage['items'] is List
        ? recordsOf(projectsPage['items'])
        : const <Json>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        SectionHeader(
          widget.isAdmin ? 'Tổng quan toàn hệ thống' : 'Tổng quan Bộ môn',
          icon: Icons.bar_chart_outlined,
          trailing: StatusBadge(
            '$totalProjects đồ án',
            tone: StatusTone.primary,
          ),
        ),
        const SizedBox(height: 10),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (states.isNotEmpty) ...[
                const Text(
                  'Theo trạng thái',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final s in states)
                      StatusBadge(
                        '${statusText(s['status'])}: ${s['count'] ?? 0}',
                        tone: StatusBadge.toneForStatus(s['status'] as String?),
                      ),
                  ],
                ),
              ],
              if (risks.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Mức độ rủi ro',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final r in risks)
                      StatusBadge(
                        '${statusText(r['status'])}: ${r['count'] ?? 0}',
                        tone: StatusBadge.toneForStatus(r['status'] as String?),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (projects.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionHeader(
            'Đồ án cần chú ý',
            icon: Icons.folder_outlined,
            trailing: StatusBadge('${projects.length}'),
          ),
          const SizedBox(height: 10),
          for (final p in projects)
            Builder(
              builder: (context) {
                final analysis = p['analysis'] is Map
                    ? objectOf(p['analysis'])
                    : const <String, dynamic>{};
                final progressSummary = analysis['progressSummary'] is Map
                    ? objectOf(analysis['progressSummary'])
                    : null;
                final rawPct =
                    progressSummary?['progressPercentage'] ??
                    analysis['progressPercentage'];
                final pct = rawPct is num ? rawPct.toDouble() : 0.0;
                final risk = textOf(analysis, 'riskLevel', '');
                final sup = p['supervisor'] is Map
                    ? textOf(objectOf(p['supervisor']), 'name', '')
                    : '';
                final projectId = p['id'] is int ? p['id'] as int : 0;
                return RecordTile(
                  title: '${textOf(p, 'code')} · ${textOf(p, 'title')}',
                  subtitle: [
                    if (sup.isNotEmpty) 'GVHD: $sup',
                    if ((p['pendingProgressReviews'] as num? ?? 0) > 0)
                      '${p['pendingProgressReviews']} báo cáo chờ duyệt',
                  ].join(' · '),
                  icon: Icons.folder_outlined,
                  badge: statusText(p['status']),
                  badgeTone: StatusBadge.toneForStatus(p['status'] as String?),
                  secondaryBadge: risk.isEmpty ? null : statusText(risk),
                  secondaryBadgeTone: StatusBadge.toneForStatus(risk),
                  progress: (pct / 100).clamp(0.0, 1.0),
                  progressLabel: 'Tiến độ',
                  onTap: projectId > 0
                      ? () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => Scaffold(
                              appBar: AppBar(title: Text(textOf(p, 'code'))),
                              body: ProjectScreen(
                                auth: widget.auth,
                                id: projectId,
                                showHeading: false,
                                onChanged: () {
                                  widget.onChanged?.call();
                                  _load();
                                },
                                realtime: widget.realtime,
                              ),
                            ),
                          ),
                        )
                      : null,
                );
              },
            ),
        ],
      ],
    );
  }
}

/// Platform-only overview for pure `ADMIN` users backed strictly by authorized
/// platform endpoints (never calls academic `/dashboards/admin` which returns 403).
class AdminPlatformOverviewSection extends StatefulWidget {
  const AdminPlatformOverviewSection({
    super.key,
    required this.auth,
    this.revision = 0,
  });

  final AuthController auth;
  final int revision;

  @override
  State<AdminPlatformOverviewSection> createState() =>
      _AdminPlatformOverviewSectionState();
}

class _AdminPlatformOverviewSectionState
    extends State<AdminPlatformOverviewSection> {
  bool _loading = true;
  String? _error;
  Json? _system;
  Json? _meSummary;
  Json? _emailSummary;
  int? _rolesCount;
  List<Json> _auditLogs = const [];
  int _loadVersion = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminPlatformOverviewSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) {
      _load();
    }
  }

  Future<Object?> _safeGet(String path) async {
    try {
      return await widget.auth.request(path);
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    final version = ++_loadVersion;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object?>([
        _safeGet('/api/v1/system'),
        _safeGet('/api/v1/dashboards/me'),
        _safeGet('/api/v1/notifications/email-deliveries/summary'),
        _safeGet('/api/v1/security/roles?page=1&pageSize=100'),
        _safeGet('/api/v1/security/audit-logs?page=1&pageSize=5'),
      ]);
      if (!mounted || version != _loadVersion) return;

      final system = results[0] is Map ? objectOf(results[0]) : null;
      final me = results[1] is Map ? objectOf(results[1]) : null;
      final email = results[2] is Map ? objectOf(results[2]) : null;
      int? rolesCount;
      if (results[3] is Map) {
        final map = objectOf(results[3]);
        final items = map['items'] is List ? recordsOf(map['items']) : null;
        rolesCount = (map['totalCount'] as num?)?.toInt() ?? items?.length;
      } else if (results[3] is List) {
        rolesCount = (results[3] as List).length;
      }

      List<Json> audits = const [];
      if (results[4] is Map) {
        final map = objectOf(results[4]);
        if (map['items'] is List) {
          audits = recordsOf(map['items']);
        }
      } else if (results[4] is List) {
        audits = recordsOf(results[4]);
      }

      final hasAnyData =
          system != null ||
          me != null ||
          email != null ||
          rolesCount != null ||
          audits.isNotEmpty;

      setState(() {
        _system = system;
        _meSummary = me;
        _emailSummary = email;
        _rolesCount = rolesCount;
        _auditLogs = audits;
        _error = hasAnyData
            ? null
            : 'Chưa kết nối được dịch vụ giám sát nền tảng.';
        _loading = false;
      });
    } catch (error) {
      if (mounted && version == _loadVersion) {
        setState(() {
          _error = errorText(error);
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.only(top: 16),
        child: Center(
          child: AipmsFoxLoader(
            variant: FoxLoaderVariant.inline,
            title: 'Đang kiểm tra trạng thái hệ thống…',
            subtitle: 'Tải thông số nền tảng, RBAC và nhật ký bảo mật…',
          ),
        ),
      );
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Notice(_error!, retry: _load),
      );
    }

    final sysStatus = textOf(_system ?? const {}, 'status', 'Đang hoạt động');
    final sysVersion = textOf(_system ?? const {}, 'version', '');
    final activeUsers = (_meSummary?['activeUsersCount'] as num?)?.toInt() ?? 0;
    final sentEmails =
        (_emailSummary?['sentCount'] as num?)?.toInt() ??
        (_emailSummary?['sent'] as num?)?.toInt() ??
        0;
    final failedEmails =
        (_emailSummary?['failedCount'] as num?)?.toInt() ??
        (_emailSummary?['failed'] as num?)?.toInt() ??
        0;
    final pendingEmails =
        (_emailSummary?['pendingCount'] as num?)?.toInt() ??
        (_emailSummary?['pending'] as num?)?.toInt() ??
        0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        SectionHeader(
          'Trạng thái nền tảng',
          icon: Icons.monitor_heart_outlined,
          trailing: StatusBadge(
            sysStatus.toUpperCase() == 'HEALTHY' ||
                    sysStatus.toUpperCase() == 'OK' ||
                    sysStatus.toUpperCase() == 'RUNNING'
                ? 'Đang hoạt động'
                : humanizeDisplayText(sysStatus),
            tone: StatusTone.success,
          ),
        ),
        const SizedBox(height: 10),
        InfoMetaGrid(
          items: [
            InfoMetaItem(
              label: 'Tài khoản hoạt động',
              value: '$activeUsers người dùng',
              icon: Icons.people_outline,
              tone: StatusTone.info,
            ),
            InfoMetaItem(
              label: 'Vai trò RBAC',
              value: _rolesCount != null
                  ? '$_rolesCount vai trò'
                  : 'Đã đồng bộ',
              icon: Icons.verified_user_outlined,
              tone: StatusTone.primary,
            ),
            InfoMetaItem(
              label: 'Hàng đợi Email SMTP',
              value: failedEmails > 0
                  ? '$failedEmails lỗi · $pendingEmails chờ'
                  : '$sentEmails đã gửi · $pendingEmails chờ',
              icon: Icons.mark_email_read_outlined,
              tone: failedEmails > 0 ? StatusTone.danger : StatusTone.success,
            ),
            InfoMetaItem(
              label: 'Phiên bản máy chủ',
              value: sysVersion.isNotEmpty ? sysVersion : 'Trực tuyến',
              icon: Icons.dns_outlined,
              tone: StatusTone.neutral,
            ),
          ],
        ),
        if (_auditLogs.isNotEmpty) ...[
          const SizedBox(height: 18),
          SectionHeader(
            'Hoạt động bảo mật gần đây',
            icon: Icons.shield_outlined,
            trailing: StatusBadge('${_auditLogs.length} sự kiện'),
          ),
          const SizedBox(height: 10),
          for (final log in _auditLogs.take(5))
            RecordTile(
              title: _formatAuditTitle(log),
              subtitle: [
                if (textOf(
                  log,
                  'actorName',
                  textOf(log, 'actorEmail', ''),
                ).isNotEmpty)
                  textOf(log, 'actorName', textOf(log, 'actorEmail', '')),
                if (log['createdAt'] != null || log['occurredAt'] != null)
                  displayDate(log['createdAt'] ?? log['occurredAt']),
              ].join(' · '),
              icon: Icons.security_outlined,
              badge: _auditOutcomeLabel(textOf(log, 'outcome', '')),
              badgeTone:
                  textOf(log, 'outcome', '').toUpperCase().contains('FAIL') ||
                      textOf(
                        log,
                        'outcome',
                        '',
                      ).toUpperCase().contains('DENIED')
                  ? StatusTone.danger
                  : StatusTone.success,
            ),
        ],
      ],
    );
  }

  String _formatAuditTitle(Json log) {
    final summary = textOf(log, 'summary', textOf(log, 'detail', ''));
    if (summary.isNotEmpty) return humanizeDisplayText(summary);
    final action = textOf(log, 'action', 'Hoạt động hệ thống');
    return switch (action.toUpperCase()) {
      'LOGIN_SUCCESS' => 'Đăng nhập hệ thống thành công',
      'LOGIN_FAILED' => 'Đăng nhập thất bại',
      'USER_CREATED' => 'Tạo tài khoản người dùng mới',
      'USER_UPDATED' => 'Cập nhật thông tin tài khoản',
      'ROLE_ASSIGNED' => 'Gán vai trò hệ thống',
      'ROLE_REVOKED' => 'Thu hồi vai trò hệ thống',
      'PASSWORD_CHANGED' => 'Thay đổi mật khẩu tài khoản',
      'PASSWORD_RESET' => 'Đặt lại mật khẩu tài khoản',
      _ => humanizeDisplayText(action.replaceAll('_', ' ')),
    };
  }

  String _auditOutcomeLabel(String outcome) => switch (outcome.toUpperCase()) {
    'SUCCESS' || 'SUCCEEDED' || 'OK' => 'Thành công',
    'FAILED' || 'FAILURE' => 'Thất bại',
    'DENIED' || 'FORBIDDEN' => 'Bị từ chối',
    '' => 'Ghi nhận',
    _ => humanizeDisplayText(outcome),
  };
}
