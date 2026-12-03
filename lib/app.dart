import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/push/push_notification_service.dart';
import 'core/realtime_hub_manager.dart';
import 'core/sync/workspace_sync_bus.dart';
import 'features/ai/ai_screen.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/chat/chat_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/profile/profile_screen.dart';
import 'features/supervisor/supervisor_screens.dart';
import 'features/workspace/inbox_screen.dart';
import 'features/workspace/project_screen.dart';
import 'features/workspace/tasks_screen.dart';
import 'features/workspace/workspace_models.dart';
import 'ui/app_theme.dart';

class AiPmsApp extends StatefulWidget {
  const AiPmsApp({
    super.key,
    required this.auth,
    this.realtime,
    this.pushService,
    this.enableRealtime = false,
  });

  final AuthController auth;
  final RealtimeHubManager? realtime;
  final PushNotificationService? pushService;
  final bool enableRealtime;

  @override
  State<AiPmsApp> createState() => _AiPmsAppState();
}

class _AiPmsAppState extends State<AiPmsApp> with WidgetsBindingObserver {
  RealtimeHubManager? _ownedRealtime;

  RealtimeHubManager? get _realtime => widget.realtime ?? _ownedRealtime;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.realtime == null && widget.enableRealtime) {
      _ownedRealtime = RealtimeHubManager(auth: widget.auth);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hub = _realtime;
    if (hub == null) return;
    if (state == AppLifecycleState.resumed) {
      hub.setAppPaused(false);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      hub.setAppPaused(true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ownedRealtime?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.auth,
      builder: (context, _) {
        final sortedRoles = [...?widget.auth.user?.roles]..sort();
        return MaterialApp(
          // Reset every pushed detail route when identity/role changes, including logout.
          key: ValueKey('${widget.auth.user?.id}/${sortedRoles.join(',')}'),
          title: 'AI-PMS',
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(),
          locale: const Locale('vi'),
          supportedLocales: const [Locale('vi'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: switch (widget.auth.status) {
            SessionStatus.loading => Scaffold(
              body: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: AppColors.navy,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x24151B27),
                                blurRadius: 16,
                                offset: Offset(0, 6),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.layers_outlined,
                            size: 30,
                            color: AppColors.amber,
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'AI-PMS',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Đang mở không gian của bạn…',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 18),
                        const SizedBox(
                          width: 140,
                          child: ClipRRect(
                            borderRadius: BorderRadius.all(Radius.circular(99)),
                            child: LinearProgressIndicator(
                              minHeight: 4,
                              color: AppColors.primary,
                              backgroundColor: AppColors.primarySoft,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SessionStatus.anonymous => SignInScreen(auth: widget.auth),
            SessionStatus.authenticated => _Workspace(
              key: ValueKey(widget.auth.user!.id),
              auth: widget.auth,
              realtime: _realtime,
              pushService: widget.pushService,
            ),
          },
        );
      },
    );
  }
}

enum _ShellMode { student, lecturer, basic }

class _Workspace extends StatefulWidget {
  const _Workspace({
    super.key,
    required this.auth,
    this.realtime,
    this.pushService,
  });

  final AuthController auth;
  final RealtimeHubManager? realtime;
  final PushNotificationService? pushService;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  int _selected = 0;
  int _dashboardRev = 0;
  int _projectRev = 0;
  int _tasksRev = 0;
  int _inboxRev = 0;
  final _visited = <int>{0};
  final _pages = PageController();
  StreamSubscription<SyncEvent>? _syncSub;
  StreamSubscription<PushNotificationPayload>? _pushTapSub;

  _ShellMode get _mode {
    final user = widget.auth.user;
    if (user == null) return _ShellMode.basic;
    if (user.isStudent) return _ShellMode.student;
    if (user.isLecturer) return _ShellMode.lecturer;
    return _ShellMode.basic;
  }

  int? get _inboxTabIndex => switch (_mode) {
    _ShellMode.student => 3,
    _ShellMode.lecturer => 2,
    _ShellMode.basic => 1,
  };

  @override
  void initState() {
    super.initState();
    _syncSub = WorkspaceSyncBus.instance.stream.listen((event) {
      if (!mounted) return;
      _applyTopics(event.topics);
    });
    final push = widget.pushService;
    if (push != null) {
      unawaited(push.syncRegistration());
      _pushTapSub = push.provider.notificationTaps.listen((payload) {
        if (!mounted) return;
        unawaited(
          push.handleNotificationTap(
            context,
            payload,
            _changed,
            realtime: widget.realtime,
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    _pushTapSub?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _applyTopics(Set<SyncTopic> topics) {
    final inboxIdx = _inboxTabIndex;
    var dash = false;
    var proj = false;
    var tasks = false;
    var inbox = false;
    if (topics.any(
      const {
        SyncTopic.dashboard,
        SyncTopic.project,
        SyncTopic.tasks,
        SyncTopic.milestones,
        SyncTopic.meetings,
        SyncTopic.reports,
        SyncTopic.inbox,
      }.contains,
    )) {
      dash = true;
    }
    if (_visited.contains(1) &&
        topics.any(
          const {
            SyncTopic.project,
            SyncTopic.tasks,
            SyncTopic.milestones,
            SyncTopic.meetings,
            SyncTopic.reports,
          }.contains,
        )) {
      proj = true;
    }
    if (_mode == _ShellMode.student &&
        _visited.contains(2) &&
        topics.any(const {SyncTopic.tasks, SyncTopic.milestones}.contains)) {
      tasks = true;
    }
    if (inboxIdx != null &&
        _visited.contains(inboxIdx) &&
        topics.contains(SyncTopic.inbox)) {
      inbox = true;
    }
    if (!dash && !proj && !tasks && !inbox) return;
    setState(() {
      if (dash) _dashboardRev++;
      if (proj) _projectRev++;
      if (tasks) _tasksRev++;
      if (inbox) _inboxRev++;
    });
  }

  void _changed() {
    if (!mounted) return;
    final inboxIdx = _inboxTabIndex;
    setState(() {
      _dashboardRev++;
      if (_visited.contains(1)) _projectRev++;
      if (_mode == _ShellMode.student && _visited.contains(2)) _tasksRev++;
      if (inboxIdx != null && _visited.contains(inboxIdx)) _inboxRev++;
    });
  }

  void _select(int index) {
    FocusScope.of(context).unfocus();
    final animate =
        (_selected - index).abs() == 1 &&
        !MediaQuery.disableAnimationsOf(context);
    setState(() {
      _visited.add(index);
      _selected = index;
    });
    if (!_pages.hasClients) return;
    if (animate) {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      _pages.jumpToPage(index);
    }
  }

  Widget _inboxIcon({bool selected = false}) {
    final hub = widget.realtime;
    final icon = Icon(selected ? Icons.inbox : Icons.inbox_outlined);
    if (hub == null) return icon;
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        final count = hub.unreadNotificationBump;
        return Badge(
          isLabelVisible: count > 0,
          backgroundColor: AppColors.primary,
          label: Text(count > 99 ? '99+' : '$count'),
          child: icon,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final mode = _mode;
    final hasChat = mode == _ShellMode.student || mode == _ShellMode.lecturer;
    final titles = switch (mode) {
      _ShellMode.student => const [
        'Tổng quan',
        'Đồ án',
        'Công việc',
        'Hộp thư',
        'Tài khoản',
      ],
      _ShellMode.lecturer => const [
        'Tổng quan',
        'Đồ án',
        'Hộp thư',
        'Tài khoản',
      ],
      _ShellMode.basic => const ['Tổng quan', 'Hộp thư', 'Tài khoản'],
    };

    final pages = switch (mode) {
      _ShellMode.student => [
        _RetainedPage(
          child: DashboardScreen(
            auth: widget.auth,
            realtime: widget.realtime,
            revision: _dashboardRev,
            showHeading: false,
            onChanged: _changed,
            onOpenProject: () => _select(1),
            onOpenDeadline: (deadline) => openEntity(
              context,
              widget.auth,
              EntityTarget(
                deadline.isMilestone ? 'MILESTONE' : 'TASK',
                deadline.id,
              ),
              _changed,
              realtime: widget.realtime,
            ),
          ),
        ),
        _RetainedPage(
          child: _visited.contains(1)
              ? ProjectScreen(
                  auth: widget.auth,
                  realtime: widget.realtime,
                  onChanged: _changed,
                  revision: _projectRev,
                  showHeading: false,
                )
              : const SizedBox.shrink(),
        ),
        _RetainedPage(
          child: _visited.contains(2)
              ? TasksScreen(
                  auth: widget.auth,
                  onChanged: _changed,
                  revision: _tasksRev,
                  showHeading: false,
                )
              : const SizedBox.shrink(),
        ),
        _RetainedPage(
          child: _visited.contains(3)
              ? InboxScreen(
                  auth: widget.auth,
                  realtime: widget.realtime,
                  onChanged: _changed,
                  revision: _inboxRev,
                  showHeading: false,
                  isActiveTab: _selected == 3,
                )
              : const SizedBox.shrink(),
        ),
        _RetainedPage(
          child: ProfileScreen(auth: widget.auth, showHeading: false),
        ),
      ],
      _ShellMode.lecturer => [
        _RetainedPage(
          child: SupervisorDashboardScreen(
            auth: widget.auth,
            onChanged: _changed,
            onOpenProjects: () => _select(1),
            realtime: widget.realtime,
            revision: _dashboardRev,
            showHeading: false,
          ),
        ),
        _RetainedPage(
          child: _visited.contains(1)
              ? SupervisorProjectsScreen(
                  auth: widget.auth,
                  onChanged: _changed,
                  realtime: widget.realtime,
                  revision: _projectRev,
                  showHeading: false,
                )
              : const SizedBox.shrink(),
        ),
        _RetainedPage(
          child: _visited.contains(2)
              ? InboxScreen(
                  auth: widget.auth,
                  realtime: widget.realtime,
                  onChanged: _changed,
                  revision: _inboxRev,
                  showHeading: false,
                  isActiveTab: _selected == 2,
                )
              : const SizedBox.shrink(),
        ),
        _RetainedPage(
          child: ProfileScreen(auth: widget.auth, showHeading: false),
        ),
      ],
      _ShellMode.basic => [
        _RetainedPage(
          child: DashboardScreen(
            auth: widget.auth,
            revision: _dashboardRev,
            showHeading: false,
            onChanged: _changed,
          ),
        ),
        _RetainedPage(
          child: _visited.contains(1)
              ? InboxScreen(
                  auth: widget.auth,
                  realtime: widget.realtime,
                  onChanged: _changed,
                  revision: _inboxRev,
                  showHeading: false,
                  isActiveTab: _selected == 1,
                )
              : const SizedBox.shrink(),
        ),
        _RetainedPage(
          child: ProfileScreen(auth: widget.auth, showHeading: false),
        ),
      ],
    };

    final destinations = switch (mode) {
      _ShellMode.student => [
        const NavigationDestination(
          icon: Icon(Icons.grid_view_outlined),
          selectedIcon: Icon(Icons.grid_view_rounded),
          label: 'Tổng quan',
        ),
        const NavigationDestination(
          icon: Icon(Icons.folder_outlined),
          selectedIcon: Icon(Icons.folder),
          label: 'Đồ án',
        ),
        const NavigationDestination(
          icon: Icon(Icons.check_box_outlined),
          selectedIcon: Icon(Icons.check_box),
          label: 'Công việc',
        ),
        NavigationDestination(
          icon: _inboxIcon(),
          selectedIcon: _inboxIcon(selected: true),
          label: 'Hộp thư',
        ),
        const NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Tài khoản',
        ),
      ],
      _ShellMode.lecturer => [
        const NavigationDestination(
          icon: Icon(Icons.grid_view_outlined),
          selectedIcon: Icon(Icons.grid_view_rounded),
          label: 'Tổng quan',
        ),
        const NavigationDestination(
          icon: Icon(Icons.folder_outlined),
          selectedIcon: Icon(Icons.folder),
          label: 'Đồ án',
        ),
        NavigationDestination(
          icon: _inboxIcon(),
          selectedIcon: _inboxIcon(selected: true),
          label: 'Hộp thư',
        ),
        const NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Tài khoản',
        ),
      ],
      _ShellMode.basic => [
        const NavigationDestination(
          icon: Icon(Icons.grid_view_outlined),
          selectedIcon: Icon(Icons.grid_view_rounded),
          label: 'Tổng quan',
        ),
        NavigationDestination(
          icon: _inboxIcon(),
          selectedIcon: _inboxIcon(selected: true),
          label: 'Hộp thư',
        ),
        const NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Tài khoản',
        ),
      ],
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(
          titles[_selected.clamp(0, titles.length - 1)],
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (hasChat)
            IconButton(
              tooltip: 'Trò chuyện',
              icon: const Icon(Icons.chat_bubble_outline),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ChatInboxScreen(
                    auth: widget.auth,
                    realtime: widget.realtime,
                  ),
                ),
              ),
            ),
          IconButton(
            tooltip: 'Trợ lý AI',
            icon: const Icon(
              Icons.auto_awesome_outlined,
              color: AppColors.primary,
            ),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => AiHomeScreen(auth: widget.auth),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: PageView(
          key: const Key('workspace-pages'),
          controller: _pages,
          physics: MediaQuery.viewInsetsOf(context).bottom > 0
              ? const NeverScrollableScrollPhysics()
              : const PageScrollPhysics(),
          onPageChanged: (index) => setState(() {
            _selected = index;
            _visited.add(index);
          }),
          children: pages,
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: NavigationBar(
          selectedIndex: _selected.clamp(0, destinations.length - 1),
          onDestinationSelected: _select,
          height: (68 + MediaQuery.textScalerOf(context).scale(12)).clamp(
            76.0,
            108.0,
          ),
          destinations: destinations,
        ),
      ),
    );
  }
}

class _RetainedPage extends StatefulWidget {
  const _RetainedPage({required this.child});
  final Widget child;
  @override
  State<_RetainedPage> createState() => _RetainedPageState();
}

class _RetainedPageState extends State<_RetainedPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
