import 'package:material_ui/material_ui.dart';

import '../../core/api_client.dart';
import '../../core/network/offline_cache_store.dart';
import '../../core/realtime_hub_manager.dart';
import '../../core/routing/deep_link_router.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../../ui/remote_page.dart';
import '../ai/ai_screen.dart';
import '../auth/auth_controller.dart';
import '../calendar/calendar_screen.dart';
import '../chat/chat_screen.dart';
import '../workspace/workspace_models.dart';
import 'dashboard_model.dart';
import 'portfolio_dashboard_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.auth,
    this.realtime,
    this.onOpenProject,
    this.onOpenDeadline,
    this.onChanged,
    this.revision = 0,
    this.showHeading = true,
  });

  final AuthController auth;
  final RealtimeHubManager? realtime;
  final VoidCallback? onOpenProject;
  final ValueChanged<DashboardDeadline>? onOpenDeadline;
  final VoidCallback? onChanged;
  final int revision;
  final bool showHeading;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  StudentDashboard? _data;
  List<Json> _nextActions = const [];
  String? _nextActionsError;
  String? _error;
  DateTime? _offlineSavedAt;
  bool _loading = true;
  int _loadVersion = 0;

  bool get _isStudent => widget.auth.user?.roles.contains('STUDENT') ?? false;

  @override
  void initState() {
    super.initState();
    if (_isStudent) {
      _load();
    } else {
      _loading = false;
    }
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision && _isStudent) {
      _load(refresh: true);
    }
  }

  @override
  void dispose() {
    _loadVersion++;
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    if (!_isStudent) return;
    final version = ++_loadVersion;
    final accountId = widget.auth.user?.id;
    if (refresh) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    String? nextActionsError;
    try {
      final results = await Future.wait<Object?>([
        widget.auth.getJson('/api/v1/dashboards/student'),
        widget.auth.request('/api/v1/students/me/next-actions').catchError((
          Object e,
        ) {
          if (e is ApiException && e.statusCode == 404) return null;
          nextActionsError = errorText(e);
          return null;
        }),
      ]);
      final dashboardJson = results[0] as Json;
      final dashboard = StudentDashboard.fromJson(dashboardJson);
      final actionsJson = results[1] is Json ? results[1] as Json : null;
      final actions = actionsJson != null && actionsJson['items'] is List
          ? recordsOf(actionsJson['items'])
          : const <Json>[];
      if (!mounted ||
          version != _loadVersion ||
          accountId != widget.auth.user?.id) {
        return;
      }
      OfflineCacheStore.instance.save(accountId, 'student_dashboard', 'home', {
        'dashboard': dashboardJson,
        'nextActions': actions,
      });
      setState(() {
        _data = dashboard;
        _nextActions = actions;
        _nextActionsError = nextActionsError;
        _error = null;
        _offlineSavedAt = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted ||
          version != _loadVersion ||
          accountId != widget.auth.user?.id) {
        return;
      }
      if (OfflineCacheStore.isNetworkOfflineError(error)) {
        final cached = OfflineCacheStore.instance.read(
          accountId,
          'student_dashboard',
          'home',
        );
        if (cached != null && cached.data is Json) {
          final map = cached.data as Json;
          setState(() {
            _data = StudentDashboard.fromJson(objectOf(map['dashboard']));
            _nextActions = map['nextActions'] is List
                ? recordsOf(map['nextActions'])
                : const <Json>[];
            _offlineSavedAt = cached.savedAtUtc;
            _error = null;
            _loading = false;
          });
          return;
        }
      }
      setState(() {
        _offlineSavedAt = null;
        _error = error is ApiException
            ? error.message
            : 'Không thể tải tổng quan. Vui lòng thử lại.';
        _loading = false;
        if (error is ApiException &&
            [401, 403, 404].contains(error.statusCode)) {
          OfflineCacheStore.instance.wipeUser(accountId);
          _data = null;
          _nextActions = const [];
          _nextActionsError = null;
        }
      });
    }
  }

  Future<void> _openNextAction(Json item) async {
    await DeepLinkRouter.openNextAction(
      context,
      widget.auth,
      item,
      widget.onChanged ?? () {},
      currentProjectId: _data?.project?.id,
      onOpenProject: widget.onOpenProject,
      realtime: widget.realtime,
    );
    if (mounted) await _load(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: _isStudent ? _overview() : _unsupportedRole(),
      ),
    );
  }

  Future<void> _openCalendar() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CalendarScreen(
          auth: widget.auth,
          onChanged: widget.onChanged ?? () {},
        ),
      ),
    );
    if (mounted && _isStudent) await _load(refresh: true);
  }

  Widget _overview() {
    final dashboard = _data;
    final userName = widget.auth.user?.fullName ?? '';
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      color: AppColors.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              InitialsAvatar(name: userName, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.showHeading)
                      Semantics(
                        header: true,
                        child: Text(
                          'Tổng quan',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                    Text(
                      'Xin chào, $userName',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    if (dashboard?.semesterName != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Học kỳ · ${dashboard!.semesterName!}',
                        style: _caption,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Lịch tổng hợp',
                onPressed: _openCalendar,
                icon: const Icon(Icons.calendar_month_outlined),
              ),
              IconButton(
                key: const Key('refresh-dashboard-button'),
                tooltip: 'Làm mới tổng quan',
                onPressed: _loading ? null : () => _load(refresh: true),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: _loading
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel: 'Đang cập nhật tổng quan',
                        ),
                      )
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading && dashboard == null)
            const SkeletonList(includeHero: true, itemCount: 3),
          if (_offlineSavedAt != null) ...[
            OfflineCacheBanner(
              savedAtUtc: _offlineSavedAt!,
              retrying: _loading,
              onRetry: () => _load(refresh: true),
            ),
            const SizedBox(height: 16),
          ],
          if (_error != null) ...[_errorNotice(), const SizedBox(height: 18)],
          if (dashboard != null) ...[
            _project(dashboard),
            const SizedBox(height: 14),
            _metrics(dashboard),
            const SizedBox(height: 14),
            QuickActionGrid(
              items: [
                QuickActionItem(
                  label: 'Lịch tổng hợp',
                  subtitle: 'Họp & hạn sắp tới',
                  icon: Icons.calendar_month_outlined,
                  tone: StatusTone.info,
                  onTap: _openCalendar,
                ),
                QuickActionItem(
                  label: 'Trợ lý AI',
                  subtitle: 'Hỏi đáp & tiến độ',
                  icon: Icons.auto_awesome_outlined,
                  tone: StatusTone.primary,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => AiHomeScreen(
                        auth: widget.auth,
                        projectId: dashboard.project?.id,
                      ),
                    ),
                  ),
                ),
                QuickActionItem(
                  label: 'Trò chuyện',
                  subtitle: 'Nhắn tin với nhóm',
                  icon: Icons.chat_bubble_outline,
                  tone: StatusTone.success,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ChatInboxScreen(
                        auth: widget.auth,
                        realtime: widget.realtime,
                      ),
                    ),
                  ),
                ),
                if (widget.onOpenProject != null)
                  QuickActionItem(
                    label: 'Không gian đồ án',
                    subtitle: dashboard.project?.code ?? 'Xem mốc & nhóm',
                    icon: Icons.folder_outlined,
                    tone: StatusTone.warning,
                    onTap: widget.onOpenProject,
                  ),
              ],
            ),
            if (_nextActions.isNotEmpty || _nextActionsError != null) ...[
              const SizedBox(height: 22),
              SectionHeader(
                'Việc cần xử lý ngay',
                icon: Icons.bolt_outlined,
                trailing: _nextActionsError == null
                    ? StatusBadge(
                        '${_nextActions.length} mục',
                        tone: StatusTone.primary,
                      )
                    : null,
              ),
              const SizedBox(height: 10),
              if (_nextActionsError != null)
                Notice(
                  _nextActionsError!,
                  retry: _loading ? null : () => _load(refresh: true),
                )
              else
                for (final item in _nextActions.take(5))
                  RecordTile(
                    title: textOf(item, 'title'),
                    icon: DeepLinkRouter.iconForKind(textOf(item, 'kind', '')),
                    urgent: const {
                      'HIGH',
                      'CRITICAL',
                      'URGENT',
                    }.contains(textOf(item, 'severity', '').toUpperCase()),
                    badge: statusText(item['status']),
                    badgeTone: StatusBadge.toneForStatus(
                      item['status'] as String?,
                    ),
                    subtitle: item['dueAt'] != null
                        ? '${DeepLinkRouter.labelForKind(textOf(item, 'kind', ''))} · Hạn ${displayDate(item['dueAt'])}'
                        : DeepLinkRouter.labelForKind(textOf(item, 'kind', '')),
                    onTap: () => _openNextAction(item),
                  ),
            ],
            const SizedBox(height: 22),
            SectionHeader(
              'Hạn cần theo dõi',
              icon: Icons.event_note_outlined,
              trailing: StatusBadge('${dashboard.deadlines.length} mục'),
            ),
            const SizedBox(height: 10),
            _deadlines(dashboard),
            const SizedBox(height: 24),
            Text(
              'Cập nhật ${formatVietnamTime(dashboard.asOfUtc)} · Giờ Việt Nam',
              style: _caption,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  Widget _unsupportedRole() {
    final user = widget.auth.user;
    final roles = user?.roles ?? const <String>[];
    final canSeePortfolio =
        (user?.isAdmin ?? false) || (user?.isDepartmentStaff ?? false);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        NavyHeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  InitialsAvatar(
                    name: user?.fullName ?? 'AI-PMS',
                    size: 46,
                    darkSurface: true,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (user?.isAdmin ?? false)
                              ? 'KHÔNG GIAN QUẢN TRỊ'
                              : (user?.isDepartmentStaff ?? false)
                              ? 'KHÔNG GIAN BỘ MÔN'
                              : 'AI-PMS MOBILE',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: AppColors.amber,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Xin chào, ${user?.fullName ?? ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: AppColors.onNavy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (roles.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final role in roles)
                      StatusBadge(
                        roleDisplayName(role),
                        tone: roleStatusTone(role),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                canSeePortfolio
                    ? 'Theo dõi nhanh danh mục đồ án, mức rủi ro, bản tin điều hành AI hàng tuần và thông báo hệ thống ngay trên điện thoại.'
                    : 'Tài khoản đã được kết nối đồng bộ. Bạn có thể theo dõi lịch, thông báo hệ thống và hỏi trợ lý AI học vụ ngay trên ứng dụng.',
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: AppColors.onNavyMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const SectionHeader('Truy cập nhanh', icon: Icons.bolt_outlined),
        const SizedBox(height: 10),
        QuickActionGrid(
          items: [
            if (canSeePortfolio)
              QuickActionItem(
                label: 'Bản tin AI Bộ môn',
                subtitle: 'Rủi ro & ưu tiên tuần',
                icon: Icons.summarize_outlined,
                tone: StatusTone.primary,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        DepartmentExecutiveBriefScreen(auth: widget.auth),
                  ),
                ),
              ),
            QuickActionItem(
              label: 'Lịch tổng hợp',
              subtitle: 'Lịch họp & mốc liên quan',
              icon: Icons.calendar_month_outlined,
              tone: StatusTone.info,
              onTap: _openCalendar,
            ),
            QuickActionItem(
              label: 'Trợ lý AI học vụ',
              subtitle: 'Tra cứu quy chế & hướng dẫn',
              icon: Icons.auto_awesome_outlined,
              tone: StatusTone.primary,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => AiHomeScreen(auth: widget.auth),
                ),
              ),
            ),
            QuickActionItem(
              label: 'Trò chuyện',
              subtitle: 'Nhắn tin nội bộ',
              icon: Icons.chat_bubble_outline,
              tone: StatusTone.success,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ChatInboxScreen(
                    auth: widget.auth,
                    realtime: widget.realtime,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (canSeePortfolio)
          PortfolioOverviewSection(
            auth: widget.auth,
            isAdmin: user?.isAdmin ?? false,
          ),
        const SizedBox(height: 16),
        const AttentionBanner(
          title: 'Nghiệp vụ chuyên sâu trên AI-PMS Web',
          message: 'Các biểu mẫu quản trị học kỳ, phân công hội đồng, thiết lập rubric và phê duyệt chính thức được tối ưu đầy đủ trên phiên bản web.',
          icon: Icons.laptop_mac_outlined,
        ),
      ],
    );
  }

  Widget _errorNotice() => Semantics(
    liveRegion: true,
    child: Surface(
      borderColor: AppColors.dangerBorder,
      color: AppColors.dangerSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _data == null
                ? 'Chưa tải được tổng quan'
                : 'Chưa cập nhật được dữ liệu',
            style: const TextStyle(
              fontSize: 16,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: AppColors.danger,
            ),
          ),
          const SizedBox(height: 8),
          Text(_error!, style: _body),
          if (_data != null) ...[
            const SizedBox(height: 8),
            const Text(
              'Bạn đang xem dữ liệu từ lần tải thành công gần nhất.',
              style: _caption,
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _loading ? null : () => _load(refresh: true),
            icon: const Icon(Icons.refresh),
            label: const Text('Thử lại'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          ),
        ],
      ),
    ),
  );

  Widget _metrics(StudentDashboard dashboard) => LayoutBuilder(
    builder: (context, constraints) {
      final largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
      final stacked = largeText || constraints.maxWidth < 300;
      final metrics = [
        _Metric(
          value: dashboard.assignedOpenTasks,
          label: 'Việc đang mở',
          icon: Icons.check_box_outlined,
          accent: AppColors.info,
          horizontal: stacked,
        ),
        _Metric(
          value: dashboard.assignedOverdueTasks,
          label: 'Việc quá hạn',
          icon: Icons.schedule_outlined,
          accent: dashboard.assignedOverdueTasks > 0
              ? AppColors.danger
              : AppColors.success,
          danger: dashboard.assignedOverdueTasks > 0,
          horizontal: stacked,
        ),
        _Metric(
          value: dashboard.unreadNotifications,
          label: 'Thông báo chưa đọc',
          icon: Icons.notifications_outlined,
          accent: AppColors.primary,
          horizontal: stacked,
        ),
      ];
      return Surface(
        padding: EdgeInsets.zero,
        child: stacked
            ? Column(
                children: [
                  for (var i = 0; i < metrics.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, color: AppColors.border),
                    metrics[i],
                  ],
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < metrics.length; i++) ...[
                      if (i > 0)
                        const VerticalDivider(
                          width: 1,
                          color: AppColors.border,
                        ),
                      Expanded(child: metrics[i]),
                    ],
                  ],
                ),
              ),
      );
    },
  );

  Widget _project(StudentDashboard dashboard) {
    final project = dashboard.project;
    if (project == null) {
      return Surface(
        accentColor: AppColors.attentionBorder,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.folder_open_outlined,
              size: 30,
              color: AppColors.primary,
            ),
            const SizedBox(height: 12),
            Text(
              dashboard.teamName == null
                  ? 'Chưa có đồ án để theo dõi'
                  : 'Nhóm chưa có đồ án',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              dashboard.teamName == null
                  ? 'Hoàn tất tham gia nhóm và đăng ký đồ án trên web AI-PMS. Thông tin sẽ xuất hiện tại đây sau khi được cập nhật.'
                  : 'Bạn đang tham gia ${dashboard.teamName}. Hoàn tất đăng ký đồ án trên web để theo dõi tiến độ tại đây.',
              style: _body,
            ),
          ],
        ),
      );
    }
    return NavyHeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'ĐỒ ÁN CỦA BẠN · ${project.code}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: AppColors.amber,
                ),
              ),
              StatusBadge(
                dashboardStatusLabel(project.status),
                tone: StatusBadge.toneForStatus(project.status),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Semantics(
            header: true,
            child: Text(
              project.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 19,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: AppColors.onNavy,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Expanded(
                child: Text(
                  'Tiến độ công việc',
                  style: TextStyle(fontSize: 13, color: AppColors.onNavyMuted),
                ),
              ),
              Text(
                project.progressPercentage == null
                    ? '—'
                    : '${project.progressPercentage!.round()}%',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.onNavy,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (project.progressPercentage != null)
            LinearProgressIndicator(
              value: (project.progressPercentage! / 100).clamp(0.0, 1.0),
              minHeight: 7,
              color: AppColors.teal,
              backgroundColor: AppColors.navyRaised,
              borderRadius: BorderRadius.circular(4),
              semanticsLabel: 'Tiến độ công việc của đồ án',
              semanticsValue: '${project.progressPercentage!.round()}%',
            )
          else
            const Text(
              'Chưa đủ dữ liệu để hiển thị tiến độ.',
              style: TextStyle(fontSize: 13, color: AppColors.onNavyMuted),
            ),
          if (widget.onOpenProject != null) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.onNavy,
                  backgroundColor: AppColors.navyRaised,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: widget.onOpenProject,
                icon: const Icon(Icons.arrow_forward, size: 18),
                label: const Text('Xem chi tiết đồ án'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _deadlines(StudentDashboard dashboard) {
    if (dashboard.deadlines.isEmpty) {
      return const EmptyStateCard(
        icon: Icons.event_available_outlined,
        tone: StatusTone.success,
        title: 'Chưa có hạn công việc hoặc mốc tiến độ cần theo dõi.',
        subtitle:
            'Mọi hạn mới của đồ án và công việc sẽ tự động hiển thị tại đây.',
      );
    }
    return Surface(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var index = 0; index < dashboard.deadlines.length; index++) ...[
            if (index > 0) const Divider(height: 1, color: AppColors.border),
            InkWell(
              onTap: widget.onOpenDeadline == null
                  ? null
                  : () => widget.onOpenDeadline!(dashboard.deadlines[index]),
              child: _DeadlineRow(deadline: dashboard.deadlines[index]),
            ),
          ],
        ],
      ),
    );
  }
}

const _body = TextStyle(fontSize: 15, height: 1.5, color: AppColors.textMuted);
const _caption = TextStyle(
  fontSize: 13,
  height: 1.45,
  color: AppColors.textMuted,
);

class _Metric extends StatelessWidget {
  const _Metric({
    required this.value,
    required this.label,
    required this.icon,
    required this.accent,
    this.danger = false,
    this.horizontal = false,
  });
  final int value;
  final String label;
  final IconData icon;
  final Color accent;
  final bool danger;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final color = danger ? AppColors.danger : AppColors.navy;
    final valueText = Text(
      '$value',
      style: TextStyle(
        fontSize: 22,
        height: 1.2,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    );
    final iconBox = Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: accent.withAlpha(24),
        borderRadius: BorderRadius.circular(9),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: 17, color: accent),
    );
    return Padding(
      padding: const EdgeInsets.all(13),
      child: horizontal
          ? Row(
              children: [
                iconBox,
                const SizedBox(width: 12),
                Expanded(child: Text(label, style: _caption)),
                const SizedBox(width: 12),
                valueText,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: valueText),
                    const SizedBox(width: 4),
                    iconBox,
                  ],
                ),
                const SizedBox(height: 6),
                Text(label, style: _caption),
              ],
            ),
    );
  }
}

class _DeadlineRow extends StatelessWidget {
  const _DeadlineRow({required this.deadline});
  final DashboardDeadline deadline;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(15),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: deadline.isOverdue
                  ? AppColors.dangerSoft
                  : AppColors.primarySoft,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(
              deadline.isMilestone
                  ? Icons.flag_outlined
                  : Icons.check_box_outlined,
              size: 20,
              color: deadline.isOverdue ? AppColors.danger : AppColors.primary,
            ),
          ),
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
                  Text(
                    deadline.isMilestone ? 'Mốc tiến độ' : 'Công việc',
                    style: _caption,
                  ),
                  StatusBadge(
                    dashboardStatusLabel(deadline.status),
                    tone: StatusBadge.toneForStatus(deadline.status),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                deadline.title,
                style: const TextStyle(
                  fontSize: 15.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${deadline.isOverdue ? 'Quá hạn' : 'Hạn'} · ${deadline.formattedDue}',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: deadline.isOverdue
                      ? AppColors.danger
                      : AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
