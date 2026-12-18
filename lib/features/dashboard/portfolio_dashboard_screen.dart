import 'package:material_ui/material_ui.dart';

import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/realtime_hub_manager.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/motion_widgets.dart';
import '../../ui/remote_page.dart';
import '../auth/auth_controller.dart';
import '../supervisor/supervisor_screens.dart';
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
                  AcademicHeroCard(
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
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.9,
                            color: AppColors.primary,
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
                            color: AppColors.text,
                          ),
                        ),
                        if (brief != null)
                          ...() {
                            final meta = brief['meta'] is Map
                                ? objectOf(brief['meta'])
                                : null;
                            final ts =
                                meta?['generatedAt'] ??
                                brief['generatedAt'] ??
                                brief['createdAt'];
                            if (ts == null) return const <Widget>[];
                            return [
                              const SizedBox(height: 4),
                              Text(
                                'Cập nhật: ${displayDate(ts)}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ];
                          }(),
                        if (brief != null) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              StatusBadge(
                                '${brief['totalActiveProjects'] ?? 0} đồ án hoạt động',
                                icon: Icons.folder_outlined,
                                tone: StatusTone.primary,
                              ),
                              StatusBadge(
                                '${brief['atRiskProjectCount'] ?? 0} nguy cơ cao',
                                icon: Icons.warning_amber_rounded,
                                tone:
                                    (brief['atRiskProjectCount'] as num? ?? 0) >
                                        0
                                    ? StatusTone.danger
                                    : StatusTone.neutral,
                              ),
                              StatusBadge(
                                '${brief['silentTeamCount'] ?? 0} nhóm ít họp',
                                icon: Icons.volume_off_outlined,
                                tone: StatusTone.warning,
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 14),
                        AcademicAction(
                          buttonKey: const Key('dept-brief-generate-btn'),
                          label: _generating
                              ? 'AI đang tổng hợp bản tin…'
                              : brief == null
                              ? 'Tạo bản tin điều hành tuần'
                              : 'Cập nhật bản tin mới',
                          intent: ActionIntent.primary,
                          glyph: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 18,
                          ),
                          loading: _generating,
                          onPressed: _generate,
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
                        Builder(
                          builder: (context) {
                            final pid = (p['projectId'] ?? p['id']) as num?;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Surface(
                                padding: EdgeInsets.zero,
                                accentColor: statusTonePalette(
                                  StatusBadge.toneForStatus(
                                    p['riskLevel'] as String?,
                                  ),
                                ).$1,
                                child: InkWell(
                                  onTap: pid != null && pid.toInt() > 0
                                      ? () => Navigator.push(
                                          context,
                                          AppPageRoute<void>(
                                            builder: (_) =>
                                                SupervisorProjectDetailScreen(
                                                  auth: widget.auth,
                                                  projectId: pid.toInt(),
                                                  onChanged: _loadLatest,
                                                ),
                                          ),
                                        )
                                      : null,
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              '${textOf(p, 'projectCode')} · ${textOf(p, 'projectTitle')}',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.text,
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
                              ),
                            );
                          },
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
  bool _loadingMore = false;
  int _loadVersion = 0;
  int _page = 1;
  int _totalPages = 1;
  int? _totalFilteredCount;
  String _riskFilter = '';
  Json? _portfolio;
  final List<Json> _projects = <Json>[];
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

  Future<void> _load({int page = 1, bool append = false}) async {
    final version = ++_loadVersion;
    setState(() {
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
        _error = null;
      }
    });
    // Backend authorizes both DEPARTMENT_STAFF and ADMIN on /dashboards/department.
    const basePath = '/api/v1/dashboards/department';
    final query = Uri(
      queryParameters: {
        'page': '$page',
        'pageSize': '10',
        if (_riskFilter.isNotEmpty) 'riskLevel': _riskFilter,
      },
    ).query;
    final path = '$basePath?$query';
    try {
      final raw = await widget.auth.request(path);
      if (!mounted || version != _loadVersion) return;
      final map = raw is Map ? objectOf(raw) : null;
      final projectsPage = map != null && map['projects'] is Map
          ? objectOf(map['projects'])
          : const <String, dynamic>{};
      final incoming = projectsPage['items'] is List
          ? recordsOf(projectsPage['items'])
          : const <Json>[];
      final totalPages = (projectsPage['totalPages'] as num?)?.toInt() ?? 1;
      final totalCount = (projectsPage['totalCount'] as num?)?.toInt();
      setState(() {
        _portfolio = map;
        _page = page;
        _totalPages = totalPages;
        _totalFilteredCount = totalCount;
        if (!append) _projects.clear();
        _projects.addAll(incoming);
        _loading = false;
        _loadingMore = false;
      });
    } catch (error) {
      if (mounted && version == _loadVersion) {
        setState(() {
          _error = errorText(error);
          _loading = false;
          _loadingMore = false;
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
    final projects = _riskFilter.isEmpty
        ? _projects
        : _projects.where((p) {
            final analysis = p['analysis'] is Map
                ? objectOf(p['analysis'])
                : const <String, dynamic>{};
            final risk = textOf(analysis, 'riskLevel', '').toUpperCase();
            return _riskFilter == 'HIGH'
                ? (risk == 'HIGH' || risk == 'CRITICAL')
                : risk == _riskFilter;
          }).toList();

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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (states.isNotEmpty) ...[
                SegmentedDistributionBar(
                  key: const Key('portfolio-status-distribution-bar'),
                  title: 'Phân bổ theo trạng thái',
                  segments: [
                    for (final s in states)
                      DistributionSegment(
                        label: statusText(s['status']),
                        count: (s['count'] as num?)?.toInt() ?? 0,
                        color: chartColorForTone(
                          StatusBadge.toneForStatus(s['status'] as String?),
                        ),
                      ),
                  ],
                ),
              ],
              if (risks.isNotEmpty) ...[
                if (states.isNotEmpty) const SizedBox(height: 16),
                SegmentedDistributionBar(
                  key: const Key('portfolio-risk-distribution-bar'),
                  title: 'Phân bố mức độ rủi ro (chạm để lọc)',
                  segments: [
                    for (final r in risks)
                      DistributionSegment(
                        label: statusText(r['status']),
                        count: (r['count'] as num?)?.toInt() ?? 0,
                        color: chartColorForTone(
                          StatusBadge.toneForStatus(r['status'] as String?),
                        ),
                        selected:
                            _riskFilter ==
                            textOf(r, 'status', '').toUpperCase(),
                        onTap: () {
                          final code = textOf(r, 'status', '').toUpperCase();
                          final next = _riskFilter == code ? '' : code;
                          setState(() => _riskFilter = next);
                          _load(page: 1, append: false);
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (_projects.isNotEmpty || _riskFilter.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionHeader(
            'Đồ án cần chú ý',
            icon: Icons.folder_outlined,
            trailing: StatusBadge('${_totalFilteredCount ?? projects.length}'),
          ),
          const SizedBox(height: 8),
          HorizontalChoices(
            children: [
              for (final entry in const {
                '': 'Tất cả',
                'CRITICAL': 'Nghiêm trọng',
                'HIGH': 'Rủi ro cao',
                'MEDIUM': 'Trung bình',
                'LOW': 'Ổn định',
              }.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: _riskFilter == entry.key,
                  onSelected: (_) {
                    if (_riskFilter == entry.key) return;
                    setState(() => _riskFilter = entry.key);
                    _load(page: 1, append: false);
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (projects.isEmpty)
            const EmptyStateCard(
              icon: Icons.check_circle_outline,
              tone: StatusTone.success,
              title: 'Không có đồ án nào thuộc mức rủi ro này.',
              subtitle: 'Chọn "Tất cả" để xem toàn bộ danh sách đồ án.',
            ),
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
                final progress = rawPct is num
                    ? (rawPct.toDouble() / 100).clamp(0.0, 1.0)
                    : null;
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
                  progress: progress,
                  progressLabel: progress == null ? null : 'Tiến độ',
                  onTap: projectId > 0
                      ? () => Navigator.push(
                          context,
                          AppPageRoute<void>(
                            builder: (_) => SupervisorProjectDetailScreen(
                              auth: widget.auth,
                              projectId: projectId,
                              onChanged: () {
                                widget.onChanged?.call();
                                _load();
                              },
                              realtime: widget.realtime,
                            ),
                          ),
                        )
                      : null,
                );
              },
            ),
          if (_page < _totalPages) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _loadingMore
                  ? null
                  : () => _load(page: _page + 1, append: true),
              child: Text(
                _loadingMore
                    ? 'Đang tải thêm…'
                    : 'Xem thêm đồ án (Trang $_page/$_totalPages)',
              ),
            ),
          ],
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
  final Map<String, String> _endpointErrors = <String, String>{};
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

  Future<(Object?, String?)> _fetchWithError(String path) async {
    try {
      return (await widget.auth.request(path), null);
    } catch (error) {
      return (null, errorText(error));
    }
  }

  Future<void> _load() async {
    final version = ++_loadVersion;
    setState(() {
      _loading = true;
      _error = null;
      _endpointErrors.clear();
    });
    try {
      final results = await Future.wait<(Object?, String?)>([
        _fetchWithError('/api/v1/system'),
        _fetchWithError('/api/v1/dashboards/me'),
        _fetchWithError('/api/v1/notifications/email-deliveries/summary'),
        _fetchWithError('/api/v1/security/roles?page=1&pageSize=100'),
        _fetchWithError('/api/v1/security/audit-logs?page=1&pageSize=5'),
      ]);
      if (!mounted || version != _loadVersion) return;

      final errors = <String, String>{};
      if (results[0].$2 != null) errors['system'] = results[0].$2!;
      if (results[1].$2 != null) errors['me'] = results[1].$2!;
      if (results[2].$2 != null) errors['email'] = results[2].$2!;
      if (results[3].$2 != null) errors['roles'] = results[3].$2!;
      if (results[4].$2 != null) errors['audit'] = results[4].$2!;

      final system = results[0].$1 is Map ? objectOf(results[0].$1) : null;
      final me = results[1].$1 is Map ? objectOf(results[1].$1) : null;
      final email = results[2].$1 is Map ? objectOf(results[2].$1) : null;
      int? rolesCount;
      if (results[3].$1 is Map) {
        final map = objectOf(results[3].$1);
        final items = map['items'] is List ? recordsOf(map['items']) : null;
        rolesCount = (map['totalCount'] as num?)?.toInt() ?? items?.length;
      } else if (results[3].$1 is List) {
        rolesCount = (results[3].$1 as List).length;
      }

      List<Json> audits = const [];
      if (results[4].$1 is Map) {
        final map = objectOf(results[4].$1);
        if (map['items'] is List) {
          audits = recordsOf(map['items']);
        }
      } else if (results[4].$1 is List) {
        audits = recordsOf(results[4].$1);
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
        _endpointErrors
          ..clear()
          ..addAll(errors);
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

    final sysFailed = _system == null && _endpointErrors.containsKey('system');
    final meFailed = _meSummary == null && _endpointErrors.containsKey('me');
    final emailFailed =
        _emailSummary == null && _endpointErrors.containsKey('email');
    final rolesFailed =
        _rolesCount == null && _endpointErrors.containsKey('roles');
    final auditFailed =
        _auditLogs.isEmpty && _endpointErrors.containsKey('audit');

    final sysStatus = textOf(_system ?? const {}, 'status', 'Đang hoạt động');
    final sysVersion = textOf(_system ?? const {}, 'version', '');
    // BE ActorDashboardDto returns `activeAccounts`; fall back to legacy test key.
    final activeUsers =
        (_meSummary?['activeAccounts'] as num?)?.toInt() ??
        (_meSummary?['activeUsersCount'] as num?)?.toInt();
    final sentEmails =
        (_emailSummary?['sentCount'] as num?)?.toInt() ??
        (_emailSummary?['sent'] as num?)?.toInt();
    final failedEmails =
        (_emailSummary?['failedCount'] as num?)?.toInt() ??
        (_emailSummary?['failed'] as num?)?.toInt();
    final pendingEmails =
        (_emailSummary?['pendingCount'] as num?)?.toInt() ??
        (_emailSummary?['pending'] as num?)?.toInt();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        SectionHeader(
          'Trạng thái nền tảng',
          icon: Icons.monitor_heart_outlined,
          trailing: StatusBadge(
            sysFailed
                ? 'Chưa tải được'
                : sysStatus.toUpperCase() == 'HEALTHY' ||
                      sysStatus.toUpperCase() == 'OK' ||
                      sysStatus.toUpperCase() == 'RUNNING'
                ? 'Đang hoạt động'
                : humanizeDisplayText(sysStatus),
            tone: sysFailed ? StatusTone.danger : StatusTone.success,
          ),
        ),
        if (_endpointErrors.isNotEmpty) ...[
          const SizedBox(height: 10),
          Notice(
            'Một số chỉ số nền tảng chưa đồng bộ được từ máy chủ (${_endpointErrors.length} dịch vụ). Không hiển thị số 0 giả — chạm Thử lại để cập nhật.',
            retry: _load,
          ),
        ],
        const SizedBox(height: 10),
        InfoMetaGrid(
          items: [
            InfoMetaItem(
              label: 'Tài khoản hoạt động',
              value: meFailed || activeUsers == null
                  ? 'Lỗi tải dữ liệu'
                  : '$activeUsers người dùng',
              icon: Icons.people_outline,
              tone: meFailed || activeUsers == null
                  ? StatusTone.danger
                  : StatusTone.info,
            ),
            InfoMetaItem(
              label: 'Vai trò RBAC',
              value: rolesFailed || _rolesCount == null
                  ? 'Lỗi tải dữ liệu'
                  : '$_rolesCount vai trò',
              icon: Icons.verified_user_outlined,
              tone: rolesFailed || _rolesCount == null
                  ? StatusTone.danger
                  : StatusTone.primary,
            ),
            InfoMetaItem(
              label: 'Hàng đợi Email SMTP',
              value:
                  emailFailed ||
                      (sentEmails == null &&
                          failedEmails == null &&
                          pendingEmails == null)
                  ? 'Lỗi tải dữ liệu'
                  : (failedEmails ?? 0) > 0
                  ? '${failedEmails ?? 0} lỗi · ${pendingEmails ?? 0} chờ'
                  : '${sentEmails ?? 0} đã gửi · ${pendingEmails ?? 0} chờ',
              icon: Icons.mark_email_read_outlined,
              tone: emailFailed || (failedEmails ?? 0) > 0
                  ? StatusTone.danger
                  : StatusTone.success,
            ),
            InfoMetaItem(
              label: 'Phiên bản máy chủ',
              value: sysFailed
                  ? 'Lỗi tải dữ liệu'
                  : sysVersion.isNotEmpty
                  ? sysVersion
                  : 'Trực tuyến',
              icon: Icons.dns_outlined,
              tone: sysFailed ? StatusTone.danger : StatusTone.neutral,
            ),
          ],
        ),
        if (auditFailed && _endpointErrors.length <= 1) ...[
          const SizedBox(height: 14),
          Notice(
            'Không tải được nhật ký bảo mật: ${_endpointErrors['audit']}',
            retry: _load,
          ),
        ] else if (_auditLogs.isNotEmpty) ...[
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
    final base = switch (action.toUpperCase()) {
      'LOGIN_SUCCESS' ||
      'AUTH_LOGIN_SUCCESS' => 'Đăng nhập hệ thống thành công',
      'LOGIN_FAILED' || 'AUTH_LOGIN_FAILED' => 'Đăng nhập thất bại',
      'USER_CREATED' => 'Tạo tài khoản người dùng mới',
      'USER_UPDATED' => 'Cập nhật thông tin tài khoản',
      'ROLE_ASSIGNED' => 'Gán vai trò hệ thống',
      'ROLE_REVOKED' => 'Thu hồi vai trò hệ thống',
      'PASSWORD_CHANGED' => 'Thay đổi mật khẩu tài khoản',
      'PASSWORD_RESET' => 'Đặt lại mật khẩu tài khoản',
      'PROJECT_LOCKED' ||
      'FINAL_SUBMISSION_CONFIRMED' => 'Xác nhận khóa bản nộp cuối',
      'GATE_REVIEW_SUBMITTED' => 'Gửi đánh giá Chặng',
      _ => humanizeDisplayText(action.replaceAll('_', ' ')),
    };
    final entityName = textOf(log, 'entityDisplayName', '');
    return entityName.isNotEmpty ? '$base · $entityName' : base;
  }

  String _auditOutcomeLabel(String outcome) => switch (outcome.toUpperCase()) {
    'SUCCESS' || 'SUCCEEDED' || 'OK' => 'Thành công',
    'FAILED' || 'FAILURE' => 'Thất bại',
    'DENIED' || 'FORBIDDEN' => 'Bị từ chối',
    '' => 'Ghi nhận',
    _ => humanizeDisplayText(outcome),
  };
}
