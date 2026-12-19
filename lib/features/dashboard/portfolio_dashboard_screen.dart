import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/formatting/vietnamese_humanizer.dart';
import '../../core/realtime_hub_manager.dart';
import '../../ui/app_theme.dart';
import '../../ui/keyboard_safe_sheet.dart';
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
  int? _semesterId;
  List<Json> _semesters = const [];
  Json? _brief;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSemesters();
    _loadLatest();
  }

  Future<void> _loadSemesters() async {
    try {
      final raw = await widget.auth.request(
        '/api/v1/academic/semesters?page=1&pageSize=20',
      );
      if (!mounted) return;
      final items = raw is Map && raw['items'] is List
          ? recordsOf(raw['items'])
          : raw is List
          ? recordsOf(raw)
          : const <Json>[];
      if (items.isNotEmpty) {
        setState(() => _semesters = items);
      }
    } catch (_) {}
  }

  Future<void> _loadLatest() async {
    final version = ++_loadVersion;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = _semesterId != null ? '?semesterId=$_semesterId' : '';
      final raw = await widget.auth.request(
        '/api/v1/ai-suite/department/executive-brief/latest$q',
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
          body: {if (_semesterId != null) 'semesterId': _semesterId},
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

  Future<void> _copyMarkdown() async {
    final brief = _brief;
    if (brief == null) return;
    final buf = StringBuffer()
      ..writeln('# ${textOf(brief, 'headline', 'Bản tin điều hành AI')}')
      ..writeln()
      ..writeln(textOf(brief, 'executiveSummary', ''))
      ..writeln();
    if (brief['weeklyPriorityActions'] is List) {
      final actions = (brief['weeklyPriorityActions'] as List)
          .whereType<String>()
          .toList();
      if (actions.isNotEmpty) {
        buf.writeln('## Ưu tiên trong tuần');
        for (final a in actions) {
          buf.writeln('- $a');
        }
        buf.writeln();
      }
    }
    if (brief['topRiskProjects'] is List) {
      final risks = recordsOf(brief['topRiskProjects']);
      if (risks.isNotEmpty) {
        buf.writeln('## Đồ án rủi ro nổi bật');
        for (final p in risks) {
          buf.writeln(
            '- **${textOf(p, 'projectCode')} · ${textOf(p, 'projectTitle')}** (${statusText(p['riskLevel'])}): ${textOf(p, 'reason')}',
          );
        }
      }
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã sao chép bản tin dạng Markdown.')),
    );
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
      appBar: AppBar(
        title: const Text('Bản tin điều hành AI'),
        actions: [
          if (brief != null)
            IconButton(
              key: const Key('dept-brief-copy-md-btn'),
              tooltip: 'Sao chép Markdown',
              onPressed: _copyMarkdown,
              icon: const Icon(Icons.copy_all_outlined),
            ),
        ],
      ),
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
                  if (_semesters.isNotEmpty) ...[
                    DropdownButtonFormField<int?>(
                      key: const Key('dept-brief-semester-dropdown'),
                      initialValue: _semesterId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Phạm vi học kỳ',
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('Học kỳ hiện tại (mặc định)'),
                        ),
                        for (final s in _semesters)
                          DropdownMenuItem<int?>(
                            value: idOf(s),
                            child: Text(
                              textOf(s, 'name', textOf(s, 'code', 'Học kỳ')),
                            ),
                          ),
                      ],
                      onChanged: _generating
                          ? null
                          : (v) {
                              setState(() => _semesterId = v);
                              _loadLatest();
                            },
                    ),
                    const SizedBox(height: 12),
                  ],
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
                            final modelVersion = textOf(
                              meta ?? const {},
                              'modelVersion',
                              '',
                            );
                            final createdByName = textOf(
                              meta ?? const {},
                              'createdByName',
                              textOf(brief, 'createdByName', ''),
                            );
                            final isSimulated =
                                meta?['isSimulatedFallback'] == true;
                            return [
                              if (ts != null ||
                                  createdByName.isNotEmpty ||
                                  modelVersion.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    if (ts != null)
                                      'Cập nhật: ${displayDate(ts)}',
                                    if (createdByName.isNotEmpty)
                                      'Người tạo: $createdByName',
                                    if (modelVersion.isNotEmpty)
                                      'Mô hình: $modelVersion',
                                  ].join(' · '),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                              if (isSimulated) ...[
                                const SizedBox(height: 6),
                                const StatusBadge(
                                  'Dữ liệu tổng hợp dự phòng',
                                  tone: StatusTone.warning,
                                ),
                              ],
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
  String _statusFilter = '';
  int? _semesterFilter;
  int? _majorFilter;
  int? _supervisorFilter; // -1 means unassigned
  String _searchQuery = '';
  List<Json> _semesters = const [];
  List<Json> _urgentActions = const [];
  Json? _portfolio;
  final List<Json> _projects = <Json>[];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSemesters();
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

  Future<void> _loadSemesters() async {
    try {
      final raw = await widget.auth.request(
        '/api/v1/academic/semesters?page=1&pageSize=20',
      );
      if (!mounted) return;
      final items = raw is Map && raw['items'] is List
          ? recordsOf(raw['items'])
          : raw is List
          ? recordsOf(raw)
          : const <Json>[];
      if (items.isNotEmpty) {
        setState(() => _semesters = items);
      }
    } catch (_) {}
  }

  int get _activeFilterCount {
    var c = 0;
    if (_semesterFilter != null) c++;
    if (_majorFilter != null) c++;
    if (_statusFilter.isNotEmpty) c++;
    if (_supervisorFilter != null) c++;
    if (_searchQuery.isNotEmpty) c++;
    return c;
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
        if (_statusFilter.isNotEmpty) 'status': _statusFilter,
        if (_semesterFilter != null) 'semesterId': '$_semesterFilter',
        if (_majorFilter != null) 'majorId': '$_majorFilter',
        if (_supervisorFilter != null && _supervisorFilter! > 0)
          'supervisorId': '$_supervisorFilter',
        if (_searchQuery.isNotEmpty) 'search': _searchQuery,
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

      // Load urgent actions for the Department Staff's department on page 1.
      final deptId =
          (map?['departmentId'] as num?)?.toInt() ??
          widget.auth.user?.departmentId;
      if (!append && deptId != null && deptId > 0) {
        widget.auth
            .request('/api/v1/departments/$deptId/urgent-actions')
            .then((uRaw) {
              if (!mounted || version != _loadVersion) return;
              final uItems = uRaw is Map && uRaw['items'] is List
                  ? recordsOf(uRaw['items'])
                  : uRaw is List
                  ? recordsOf(uRaw)
                  : const <Json>[];
              setState(() => _urgentActions = uItems);
            })
            .catchError((_) {});
      }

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

  Future<void> _openFilterSheet(
    List<Json> majors,
    List<Json> supervisors,
  ) async {
    var nextSem = _semesterFilter;
    var nextMajor = _majorFilter;
    var nextStatus = _statusFilter;
    var nextSup = _supervisorFilter;
    final searchCtrl = TextEditingController(text: _searchQuery);

    final applied = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setSheet) => KeyboardSafeSheet(
          title: 'Lọc danh mục đồ án',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('portfolio-filter-search-field'),
                controller: searchCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tìm theo mã hoặc tên đồ án',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              if (_semesters.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  initialValue: nextSem,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Học kỳ'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Tất cả học kỳ'),
                    ),
                    for (final s in _semesters)
                      DropdownMenuItem<int?>(
                        value: idOf(s),
                        child: Text(
                          textOf(s, 'name', textOf(s, 'code', 'Học kỳ')),
                        ),
                      ),
                  ],
                  onChanged: (v) => setSheet(() => nextSem = v),
                ),
              ],
              if (majors.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  initialValue: nextMajor,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Ngành học'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Tất cả ngành'),
                    ),
                    for (final m in majors)
                      DropdownMenuItem<int?>(
                        value: (m['majorId'] as num?)?.toInt() ?? idOf(m),
                        child: Text(
                          '${textOf(m, 'code')} · ${textOf(m, 'name')} (${m['projectCount'] ?? 0})',
                        ),
                      ),
                  ],
                  onChanged: (v) => setSheet(() => nextMajor = v),
                ),
              ],
              if (supervisors.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  initialValue: nextSup,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Giảng viên HD'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Tất cả giảng viên'),
                    ),
                    const DropdownMenuItem<int?>(
                      value: -1,
                      child: Text('Chưa có GVHD'),
                    ),
                    for (final s in supervisors)
                      if ((s['userId'] as num?) != null)
                        DropdownMenuItem<int?>(
                          value: (s['userId'] as num).toInt(),
                          child: Text(
                            '${textOf(s, 'name', 'GVHD')} (${s['projectCount'] ?? 0} nhóm)',
                          ),
                        ),
                  ],
                  onChanged: (v) => setSheet(() => nextSup = v),
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: nextStatus,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Trạng thái đồ án',
                ),
                items: const [
                  DropdownMenuItem(value: '', child: Text('Mọi trạng thái')),
                  DropdownMenuItem(
                    value: 'ACTIVE',
                    child: Text('Đang thực hiện'),
                  ),
                  DropdownMenuItem(
                    value: 'FINAL_SUBMISSION',
                    child: Text('Đang bàn giao'),
                  ),
                  DropdownMenuItem(
                    value: 'SUPERVISOR_PENDING',
                    child: Text('Chờ GVHD'),
                  ),
                  DropdownMenuItem(
                    value: 'APPROVED',
                    child: Text('Đã phê duyệt'),
                  ),
                  DropdownMenuItem(
                    value: 'UNDER_REVIEW',
                    child: Text('Đang thẩm định'),
                  ),
                  DropdownMenuItem(
                    value: 'COMPLETED',
                    child: Text('Hoàn thành'),
                  ),
                ],
                onChanged: (v) => setSheet(() => nextStatus = v ?? ''),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () {
                      searchCtrl.clear();
                      setSheet(() {
                        nextSem = null;
                        nextMajor = null;
                        nextStatus = '';
                        nextSup = null;
                      });
                    },
                    child: const Text('Đặt lại'),
                  ),
                  FilledButton(
                    key: const Key('portfolio-filter-apply-btn'),
                    onPressed: () => Navigator.pop(sheetCtx, true),
                    child: const Text('Áp dụng'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    final queryText = searchCtrl.text.trim();
    searchCtrl.dispose();
    if (applied == true && mounted) {
      setState(() {
        _semesterFilter = nextSem;
        _majorFilter = nextMajor;
        _statusFilter = nextStatus;
        _supervisorFilter = nextSup;
        _searchQuery = queryText;
      });
      await _load(page: 1, append: false);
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
    final summaryMajors = summary['majors'] is List
        ? recordsOf(summary['majors'])
        : const <Json>[];
    final summarySupervisors = summary['supervisors'] is List
        ? recordsOf(summary['supervisors'])
        : const <Json>[];
    final viewerDeptId =
        (_portfolio!['departmentId'] as num?)?.toInt() ??
        widget.auth.user?.departmentId;
    final projects = _projects.where((p) {
      if (_supervisorFilter == -1) {
        final sup = p['supervisor'];
        if (sup is Map && sup['userId'] != null) return false;
      }
      if (_riskFilter.isNotEmpty) {
        final analysis = p['analysis'] is Map
            ? objectOf(p['analysis'])
            : const <String, dynamic>{};
        final risk = textOf(analysis, 'riskLevel', '').toUpperCase();
        if (_riskFilter == 'HIGH') {
          if (risk != 'HIGH' && risk != 'CRITICAL') return false;
        } else if (risk != _riskFilter) {
          return false;
        }
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        SectionHeader(
          widget.isAdmin ? 'Tổng quan toàn hệ thống' : 'Tổng quan Bộ môn',
          icon: Icons.bar_chart_outlined,
          trailing: Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusBadge('$totalProjects đồ án', tone: StatusTone.primary),
              OutlinedButton.icon(
                key: const Key('portfolio-filter-btn'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () =>
                    _openFilterSheet(summaryMajors, summarySupervisors),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: Text(
                  _activeFilterCount > 0 ? 'Lọc ($_activeFilterCount)' : 'Lọc',
                ),
              ),
            ],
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
                  title: 'Phân bổ theo trạng thái (chạm để lọc)',
                  segments: [
                    for (final s in states)
                      DistributionSegment(
                        label: statusText(s['status']),
                        count: (s['count'] as num?)?.toInt() ?? 0,
                        color: chartColorForTone(
                          StatusBadge.toneForStatus(s['status'] as String?),
                        ),
                        selected:
                            _statusFilter ==
                            textOf(s, 'status', '').toUpperCase(),
                        onTap: () {
                          final code = textOf(s, 'status', '').toUpperCase();
                          setState(
                            () => _statusFilter = _statusFilter == code
                                ? ''
                                : code,
                          );
                          _load(page: 1, append: false);
                        },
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
              if (summaryMajors.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  'Theo ngành học',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in summaryMajors)
                      ActionChip(
                        label: Text(
                          '${textOf(m, 'code', textOf(m, 'name'))}: ${m['projectCount'] ?? 0}',
                        ),
                        backgroundColor:
                            _majorFilter == (m['majorId'] as num?)?.toInt()
                            ? AppColors.primarySoft
                            : null,
                        onPressed: () {
                          final mid = (m['majorId'] as num?)?.toInt();
                          setState(
                            () =>
                                _majorFilter = _majorFilter == mid ? null : mid,
                          );
                          _load(page: 1, append: false);
                        },
                      ),
                  ],
                ),
              ],
              if (summarySupervisors.isNotEmpty) ...[
                const SizedBox(height: 12),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 4),
                  title: Text(
                    'Tải giảng viên (${summarySupervisors.length})',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  children: [
                    for (final s in summarySupervisors.take(8))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                textOf(s, 'name', 'Chưa phân công GVHD'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            StatusBadge(
                              '${s['projectCount'] ?? 0} nhóm',
                              tone: StatusTone.primary,
                            ),
                            if ((s['overdueTasks'] as num? ?? 0) > 0) ...[
                              const SizedBox(width: 4),
                              StatusBadge(
                                '${s['overdueTasks']} trễ',
                                tone: StatusTone.danger,
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (_urgentActions.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionHeader(
            'Việc gấp của Bộ môn',
            icon: Icons.priority_high_outlined,
            trailing: StatusBadge(
              '${_urgentActions.length} mục',
              tone: StatusTone.warning,
            ),
          ),
          const SizedBox(height: 8),
          for (final item in _urgentActions.take(5))
            RecordTile(
              title: humanizeDisplayText(textOf(item, 'title')),
              subtitle: [
                if (textOf(item, 'projectCode', '').isNotEmpty)
                  textOf(item, 'projectCode'),
                if (item['dueAt'] != null) 'Hạn ${displayDate(item['dueAt'])}',
              ].join(' · '),
              icon: Icons.notifications_active_outlined,
              urgent: true,
              badge: statusText(item['status'] ?? item['severity'] ?? 'URGENT'),
              badgeTone: StatusTone.warning,
              onTap: (item['projectId'] as num?) != null
                  ? () => Navigator.push(
                      context,
                      AppPageRoute<void>(
                        builder: (_) => SupervisorProjectDetailScreen(
                          auth: widget.auth,
                          projectId: (item['projectId'] as num).toInt(),
                          onChanged: () {
                            widget.onChanged?.call();
                            _load();
                          },
                          realtime: widget.realtime,
                        ),
                      ),
                    )
                  : null,
            ),
        ],
        if (_projects.isNotEmpty ||
            _riskFilter.isNotEmpty ||
            _activeFilterCount > 0) ...[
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
                'INSUFFICIENT_DATA': 'Chưa đủ dữ liệu',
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
              title: 'Không có đồ án nào thuộc bộ lọc hiện tại.',
              subtitle:
                  'Chọn "Tất cả" hoặc đặt lại bộ lọc để xem toàn bộ danh sách.',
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
                final healthPulse = textOf(
                  p,
                  'healthPulseStatus',
                  textOf(analysis, 'healthPulseStatus', ''),
                );
                final sup = p['supervisor'] is Map
                    ? textOf(objectOf(p['supervisor']), 'name', '')
                    : '';
                final pDeptId = (p['departmentId'] as num?)?.toInt();
                final scopeTag =
                    (!widget.isAdmin && viewerDeptId != null && pDeptId != null)
                    ? (pDeptId == viewerDeptId
                          ? 'Khoa chủ trì'
                          : 'Khoa phối hợp')
                    : '';
                final projectId = p['id'] is int ? p['id'] as int : 0;
                return RecordTile(
                  title: '${textOf(p, 'code')} · ${textOf(p, 'title')}',
                  subtitle: [
                    if (scopeTag.isNotEmpty) scopeTag,
                    if (sup.isNotEmpty) 'GVHD: $sup',
                    if (healthPulse.isNotEmpty)
                      'Sức khỏe: ${statusText(healthPulse)}',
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
  bool _retryingEmails = false;
  bool _loadingMoreAudit = false;
  String? _error;
  String? _actionNotice;
  Json? _system;
  Json? _meSummary;
  Json? _emailSummary;
  int? _rolesCount;
  int? _globalRolesCount;
  List<Json> _auditLogs = const [];
  int _auditPage = 1;
  int _auditTotalPages = 1;
  List<Json> _accessEvents = const [];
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
        _fetchWithError('/api/v1/security/audit-logs?page=1&pageSize=10'),
        _fetchWithError('/api/v1/security/access-events?page=1&pageSize=5'),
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
      int? globalRolesCount;
      List<Json>? roleItems;
      if (results[3].$1 is Map) {
        final map = objectOf(results[3].$1);
        roleItems = map['items'] is List ? recordsOf(map['items']) : null;
        rolesCount = (map['totalCount'] as num?)?.toInt() ?? roleItems?.length;
      } else if (results[3].$1 is List) {
        roleItems = recordsOf(results[3].$1);
        rolesCount = roleItems.length;
      }
      if (roleItems != null && roleItems.isNotEmpty) {
        final globalItems = roleItems
            .where(
              (r) =>
                  r['isAssignableGlobalRole'] == true ||
                  textOf(r, 'assignmentKind', '').toUpperCase() == 'GLOBAL',
            )
            .toList();
        if (globalItems.isNotEmpty) {
          globalRolesCount = globalItems.length;
        }
      }

      List<Json> audits = const [];
      var auditTotalPages = 1;
      if (results[4].$1 is Map) {
        final map = objectOf(results[4].$1);
        if (map['items'] is List) {
          audits = recordsOf(map['items']);
        }
        auditTotalPages = (map['totalPages'] as num?)?.toInt() ?? 1;
      } else if (results[4].$1 is List) {
        audits = recordsOf(results[4].$1);
      }

      List<Json> accessEvents = const [];
      if (results[5].$1 is Map) {
        final map = objectOf(results[5].$1);
        if (map['items'] is List) accessEvents = recordsOf(map['items']);
      } else if (results[5].$1 is List) {
        accessEvents = recordsOf(results[5].$1);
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
        _globalRolesCount = globalRolesCount;
        _auditLogs = audits;
        _auditPage = 1;
        _auditTotalPages = auditTotalPages;
        _accessEvents = accessEvents;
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

  Future<void> _retryFailedEmails() async {
    if (_retryingEmails) return;
    setState(() {
      _retryingEmails = true;
      _actionNotice = null;
    });
    try {
      final res = await widget.auth.request(
        '/api/v1/notifications/email-deliveries/retry-failed',
        method: 'POST',
      );
      if (!mounted) return;
      final count = res is Map ? (res['requeuedCount'] as num?)?.toInt() : null;
      setState(() {
        _actionNotice = count != null
            ? 'Đã đưa lại $count email lỗi vào hàng đợi gửi lại.'
            : 'Đã gửi yêu cầu thử lại các email lỗi.';
      });
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _actionNotice = errorText(error));
      }
    } finally {
      if (mounted) setState(() => _retryingEmails = false);
    }
  }

  Future<void> _loadMoreAudits() async {
    if (_loadingMoreAudit || _auditPage >= _auditTotalPages) return;
    setState(() => _loadingMoreAudit = true);
    try {
      final nextPage = _auditPage + 1;
      final raw = await widget.auth.request(
        '/api/v1/security/audit-logs?page=$nextPage&pageSize=10',
      );
      if (!mounted) return;
      if (raw is Map && raw['items'] is List) {
        setState(() {
          _auditLogs = [..._auditLogs, ...recordsOf(raw['items'])];
          _auditPage = nextPage;
          _auditTotalPages =
              (raw['totalPages'] as num?)?.toInt() ?? _auditTotalPages;
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingMoreAudit = false);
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
            subtitle: 'Tải thông số nền tảng, phân quyền và nhật ký bảo mật…',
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
    final commitSha = textOf(_system ?? const {}, 'commitSha', '');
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
    final retryPendingEmails =
        (_emailSummary?['retryPendingCount'] as num?)?.toInt() ?? 0;
    final sendingEmails =
        (_emailSummary?['sendingCount'] as num?)?.toInt() ?? 0;
    final oldestPending = _emailSummary?['oldestPendingAtUtc'];
    final recentEmailFailures = _emailSummary?['recentFailures'] is List
        ? recordsOf(_emailSummary!['recentFailures'])
        : const <Json>[];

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
              label: 'Vai trò phân quyền',
              value: rolesFailed || _rolesCount == null
                  ? 'Lỗi tải dữ liệu'
                  : _globalRolesCount != null
                  ? '$_globalRolesCount toàn cục / $_rolesCount vai trò'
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
                  : (failedEmails ?? 0) > 0 || retryPendingEmails > 0
                  ? '${failedEmails ?? 0} lỗi · $retryPendingEmails chờ gửi lại · ${pendingEmails ?? 0} chờ'
                  : '${sentEmails ?? 0} đã gửi · $sendingEmails đang gửi · ${pendingEmails ?? 0} chờ',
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
                  ? (commitSha.isNotEmpty
                        ? '$sysVersion (${commitSha.length > 7 ? commitSha.substring(0, 7) : commitSha})'
                        : sysVersion)
                  : 'Trực tuyến',
              icon: Icons.dns_outlined,
              tone: sysFailed ? StatusTone.danger : StatusTone.neutral,
            ),
          ],
        ),
        if (_actionNotice != null) ...[
          const SizedBox(height: 10),
          FeedbackBanner(
            _actionNotice!,
            onDismiss: () => setState(() => _actionNotice = null),
          ),
        ],
        if (!emailFailed &&
            ((failedEmails ?? 0) > 0 ||
                retryPendingEmails > 0 ||
                oldestPending != null ||
                recentEmailFailures.isNotEmpty)) ...[
          const SizedBox(height: 12),
          Surface(
            accentColor: (failedEmails ?? 0) > 0
                ? AppColors.danger
                : AppColors.warning,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Chi tiết hàng đợi Email SMTP',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                    if ((failedEmails ?? 0) > 0 || retryPendingEmails > 0)
                      OutlinedButton.icon(
                        key: const Key('admin-retry-failed-emails-btn'),
                        onPressed: _retryingEmails ? null : _retryFailedEmails,
                        icon: _retryingEmails
                            ? const SizedBox.square(
                                dimension: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.replay_rounded, size: 17),
                        label: const Text('Thử gửi lại email lỗi'),
                      ),
                  ],
                ),
                if (oldestPending != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Email chờ lâu nhất: ${displayDate(oldestPending)}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
                if (recentEmailFailures.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final f in recentEmailFailures.take(5))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '• ${textOf(f, 'recipientEmail')} (${statusText(f['notificationType'])}, lần ${f['attemptCount'] ?? 1}): ${textOf(f, 'lastError', 'Lỗi gửi email')}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
        if (_accessEvents.isNotEmpty) ...[
          const SizedBox(height: 18),
          SectionHeader(
            'Nhật ký truy cập gần đây',
            icon: Icons.login_outlined,
            trailing: StatusBadge('${_accessEvents.length} lượt'),
          ),
          const SizedBox(height: 10),
          for (final ev in _accessEvents.take(5))
            RecordTile(
              title:
                  '${textOf(ev, 'fullName', textOf(ev, 'email', 'Tài khoản'))} · ${_formatAccessEventType(textOf(ev, 'eventType', ''))}',
              subtitle: [
                if (textOf(ev, 'authenticationMethod', '').isNotEmpty)
                  _formatAuthMethod(textOf(ev, 'authenticationMethod')),
                if (textOf(ev, 'ipAddress', '').isNotEmpty)
                  'IP ${textOf(ev, 'ipAddress')}',
                if (ev['occurredAt'] != null) displayDate(ev['occurredAt']),
              ].join(' · '),
              icon: Icons.verified_user_outlined,
              badge: _auditOutcomeLabel(textOf(ev, 'outcome', '')),
              badgeTone:
                  textOf(ev, 'outcome', '').toUpperCase().contains('FAIL') ||
                      textOf(ev, 'outcome', '').toUpperCase().contains('DENIED')
                  ? StatusTone.danger
                  : StatusTone.success,
            ),
        ],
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
          for (final log in _auditLogs)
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
          if (_auditPage < _auditTotalPages) ...[
            const SizedBox(height: 6),
            OutlinedButton(
              onPressed: _loadingMoreAudit ? null : _loadMoreAudits,
              child: Text(
                _loadingMoreAudit
                    ? 'Đang tải thêm…'
                    : 'Xem thêm nhật ký (Trang $_auditPage/$_auditTotalPages)',
              ),
            ),
          ],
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
      _ => _humanizeAuditAction(action),
    };
    final entityName = textOf(log, 'entityDisplayName', '');
    return entityName.isNotEmpty ? '$base · $entityName' : base;
  }

  String _humanizeAuditAction(String action) {
    final cleaned = humanizeDisplayText(action);
    if (cleaned != action && !RegExp(r'^[A-Z0-9_ ]+$').hasMatch(cleaned)) {
      return cleaned;
    }
    return 'Hoạt động hệ thống';
  }

  String _formatAccessEventType(String raw) =>
      switch (raw.trim().toUpperCase()) {
        'LOGIN' || 'LOGIN_SUCCESS' || 'SIGN_IN' => 'Đăng nhập',
        'LOGIN_FAILED' || 'SIGN_IN_FAILED' => 'Đăng nhập thất bại',
        'LOGOUT' || 'SIGN_OUT' => 'Đăng xuất',
        'TOKEN_REFRESH' || 'REFRESH' => 'Làm mới phiên',
        'PASSWORD_CHANGE' || 'PASSWORD_CHANGED' => 'Đổi mật khẩu',
        'ACCESS' || '' => 'Truy cập hệ thống',
        _ => 'Truy cập hệ thống',
      };

  String _formatAuthMethod(String raw) => switch (raw.trim().toUpperCase()) {
    'PASSWORD' || 'LOCAL' || 'EMAIL_PASSWORD' => 'Mật khẩu tài khoản',
    'GOOGLE' || 'GOOGLE_OAUTH' || 'GOOGLE_SSO' => 'Google FPTU',
    'REFRESH_TOKEN' || 'TOKEN' => 'Phiên đăng nhập',
    _ => raw,
  };

  String _auditOutcomeLabel(String outcome) => switch (outcome.toUpperCase()) {
    'SUCCESS' || 'SUCCEEDED' || 'OK' => 'Thành công',
    'FAILED' || 'FAILURE' => 'Thất bại',
    'DENIED' || 'FORBIDDEN' => 'Bị từ chối',
    '' => 'Ghi nhận',
    _ => humanizeDisplayText(outcome),
  };
}
