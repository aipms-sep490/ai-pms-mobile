import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/push/device_notification_coordinator.dart';
import 'core/push/push_notification_service.dart';
import 'core/realtime_hub_manager.dart';
import 'core/routing/deep_link_router.dart';
import 'core/sync/workspace_sync_bus.dart';
import 'core/update/apk_update_service.dart';
import 'features/ai/ai_screen.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/force_change_password_screen.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/chat/chat_screen.dart';
import 'features/chat/in_app_chat_bubble.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/profile/profile_screen.dart';
import 'features/supervisor/supervisor_screens.dart';
import 'features/workspace/inbox_screen.dart';
import 'features/workspace/project_screen.dart';
import 'features/workspace/tasks_screen.dart';
import 'features/workspace/workspace_models.dart';
import 'ui/app_theme.dart';
import 'ui/mobile_components.dart';
import 'ui/motion_widgets.dart';
import 'ui/tri_ribbon_wave_background.dart';

class AiPmsApp extends StatefulWidget {
  const AiPmsApp({
    super.key,
    required this.auth,
    this.realtime,
    this.pushService,
    this.notificationCoordinator,
    this.enableRealtime = false,
  });

  final AuthController auth;
  final RealtimeHubManager? realtime;
  final PushNotificationService? pushService;
  final DeviceNotificationCoordinator? notificationCoordinator;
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
    final hub = _realtime;
    if (hub != null && widget.notificationCoordinator != null) {
      widget.notificationCoordinator!.attachRealtime(hub);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hub = _realtime;
    unawaited(widget.notificationCoordinator?.handleLifecycleState(state));
    if (state == AppLifecycleState.resumed) {
      hub?.setAppPaused(false);
      if (widget.auth.status == SessionStatus.authenticated) {
        WorkspaceSyncBus.instance.emit(const {
          SyncTopic.dashboard,
          SyncTopic.inbox,
          SyncTopic.chat,
          SyncTopic.calendar,
        });
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      hub?.setAppPaused(true);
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
              backgroundColor: Colors.transparent,
              body: TriRibbonWaveBackground(
                variant: TriRibbonVariant.splash,
                child: SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      padding: const EdgeInsets.all(28),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (constraints.maxHeight - 56).clamp(
                            0.0,
                            double.infinity,
                          ),
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    padding: const EdgeInsets.all(5),
                                    decoration: BoxDecoration(
                                      color: AppColors.surface,
                                      borderRadius: BorderRadius.circular(11),
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                    ),
                                    child: Image.asset(
                                      'assets/branding/app_logo.png',
                                      fit: BoxFit.contain,
                                      filterQuality: FilterQuality.medium,
                                      semanticLabel: 'Logo AI-PMS',
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  const Flexible(
                                    child: Text(
                                      'AI-PMS',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                        color: AppColors.navy,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              const AipmsMascotLoader(
                                variant: FoxLoaderVariant.bootstrap,
                                message: 'Đang tải…',
                                subtitle: '',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SessionStatus.anonymous => SignInScreen(auth: widget.auth),
            SessionStatus.authenticated =>
              widget.auth.user!.mustChangePassword
                  ? ForceChangePasswordScreen(auth: widget.auth)
                  : _Workspace(
                      key: ValueKey(widget.auth.user!.id),
                      auth: widget.auth,
                      realtime: _realtime,
                      pushService: widget.pushService,
                      notificationCoordinator: widget.notificationCoordinator,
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
    this.notificationCoordinator,
  });

  final AuthController auth;
  final RealtimeHubManager? realtime;
  final PushNotificationService? pushService;
  final DeviceNotificationCoordinator? notificationCoordinator;

  @override
  State<_Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<_Workspace> {
  int _selected = 0;
  int _dashboardRev = 0;
  int _projectRev = 0;
  int _tasksRev = 0;
  int _inboxRev = 0;
  bool _preferDepartmentShell = false;
  final _visited = <int>{0};
  final _pages = PageController();
  StreamSubscription<SyncEvent>? _syncSub;
  StreamSubscription<PushNotificationPayload>? _pushTapSub;
  StreamSubscription<PushNotificationPayload>? _nativeTapSub;

  _ShellMode get _mode {
    final user = widget.auth.user;
    if (user == null) return _ShellMode.basic;
    if (user.isStudent) return _ShellMode.student;
    if (user.isDualLecturerDepartment && _preferDepartmentShell) {
      return _ShellMode.basic;
    }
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
    _bindPush(widget.pushService);
    _bindNativeNotifications(widget.notificationCoordinator);
    unawaited(ApkUpdateService.instance.checkSilently());
  }

  @override
  void didUpdateWidget(covariant _Workspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pushService != widget.pushService) {
      _pushTapSub?.cancel();
      _pushTapSub = null;
      _bindPush(widget.pushService);
    }
    if (oldWidget.notificationCoordinator != widget.notificationCoordinator) {
      _nativeTapSub?.cancel();
      _nativeTapSub = null;
      _bindNativeNotifications(widget.notificationCoordinator);
    }
  }

  void _bindNativeNotifications(DeviceNotificationCoordinator? coordinator) {
    if (coordinator == null) return;
    _nativeTapSub = coordinator.tapPayloads.listen((payload) {
      if (!mounted) return;
      unawaited(_openNativeNotificationPayload(payload));
    });
    final pending = coordinator.consumePendingTap();
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_openNativeNotificationPayload(pending));
      });
    }
  }

  Future<void> _openNativeNotificationPayload(
    PushNotificationPayload payload,
  ) async {
    final type = payload.entityType.trim().toUpperCase();
    if (type == 'CHAT_INBOX') {
      widget.realtime?.clearChatUnread();
      await Navigator.push(
        context,
        AppPageRoute<void>(
          builder: (_) =>
              ChatInboxScreen(auth: widget.auth, realtime: widget.realtime),
        ),
      );
      return;
    }
    if (type == 'INBOX') {
      final inboxIdx = _inboxTabIndex;
      if (inboxIdx != null) _select(inboxIdx);
      return;
    }
    await DeepLinkRouter.openEntity(
      context,
      widget.auth,
      EntityTarget(type, payload.entityId),
      _changed,
      realtime: widget.realtime,
      projectId: payload.projectId,
    );
  }

  void _bindPush(PushNotificationService? push) {
    if (push == null) return;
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
    final hub = widget.realtime;
    if (hub != null) {
      unawaited(hub.syncUnreadCounts());
    }
    final pending = push.consumePendingTap();
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          push.handleNotificationTap(
            context,
            pending,
            _changed,
            realtime: widget.realtime,
          ),
        );
      });
    }
  }

  void _toggleDualRoleShell() {
    setState(() {
      _preferDepartmentShell = !_preferDepartmentShell;
      _selected = 0;
      _visited
        ..clear()
        ..add(0);
      _dashboardRev++;
    });
    if (_pages.hasClients) {
      _pages.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    _pushTapSub?.cancel();
    _nativeTapSub?.cancel();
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
        SyncTopic.gates,
        SyncTopic.results,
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
            SyncTopic.gates,
            SyncTopic.results,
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
        final count = hub.totalUnreadNotifications;
        return Semantics(
          label: count > 0 ? '$count thông báo chưa đọc' : null,
          child: ExcludeSemantics(
            excluding: count > 0,
            child: Badge(
              isLabelVisible: count > 0,
              backgroundColor: AppColors.primary,
              label: Text(count > 99 ? '99+' : '$count'),
              child: icon,
            ),
          ),
        );
      },
    );
  }

  Widget _chatActionButton() {
    final hub = widget.realtime;
    void openChat() {
      hub?.clearChatUnread();
      Navigator.push(
        context,
        AppPageRoute<void>(
          builder: (_) =>
              ChatInboxScreen(auth: widget.auth, realtime: widget.realtime),
        ),
      );
    }

    if (hub == null) {
      return IconButton(
        tooltip: 'Trò chuyện nhóm (F-Froggy)',
        icon: const FroggyChatMascot(variant: FroggyMascotVariant.badge),
        onPressed: openChat,
      );
    }
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        final unread = hub.unreadChatCount;
        return IconButton(
          tooltip: unread > 0
              ? 'Trò chuyện nhóm ($unread chưa đọc)'
              : 'Trò chuyện nhóm (F-Froggy)',
          icon: ExcludeSemantics(
            child: Badge(
              isLabelVisible: unread > 0,
              backgroundColor: AppColors.chatPrimary,
              label: Text(unread > 99 ? '99+' : '$unread'),
              child: FroggyChatMascot(
                variant: FroggyMascotVariant.badge,
                online: hub.isLive,
              ),
            ),
          ),
          onPressed: openChat,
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
          child: ProfileScreen(
            auth: widget.auth,
            showHeading: false,
            notificationCoordinator: widget.notificationCoordinator,
          ),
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
          child: ProfileScreen(
            auth: widget.auth,
            showHeading: false,
            notificationCoordinator: widget.notificationCoordinator,
          ),
        ),
      ],
      _ShellMode.basic => [
        _RetainedPage(
          child: DashboardScreen(
            auth: widget.auth,
            realtime: widget.realtime,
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
          child: ProfileScreen(
            auth: widget.auth,
            showHeading: false,
            notificationCoordinator: widget.notificationCoordinator,
          ),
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

    final isDualRole = widget.auth.user?.isDualLecturerDepartment ?? false;
    final hub = widget.realtime;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          titles[_selected.clamp(0, titles.length - 1)],
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (isDualRole)
            IconButton(
              key: const Key('dual-role-switch-btn'),
              tooltip: _preferDepartmentShell
                  ? 'Chuyển sang giao diện Giảng viên'
                  : 'Chuyển sang giao diện Bộ môn',
              onPressed: _toggleDualRoleShell,
              icon: Icon(
                _preferDepartmentShell
                    ? Icons.school_outlined
                    : Icons.account_balance_outlined,
                color: AppColors.navy,
              ),
            ),
          if (hub != null)
            ListenableBuilder(
              listenable: hub,
              builder: (_, _) => CompactLiveDot(
                connected: hub.isLive,
                reconnecting: hub.isReconnecting,
              ),
            ),
          if (hasChat) _chatActionButton(),
          IconButton(
            tooltip: 'Trợ lý Octo-AI',
            icon: const OctoAiMascot(variant: OctoMascotVariant.badge),
            onPressed: () => Navigator.push(
              context,
              AppPageRoute<void>(
                builder: (_) => AiHomeScreen(auth: widget.auth),
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: TriRibbonWaveBackground(
        variant: TriRibbonVariant.workspace,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              ListenableBuilder(
                listenable: ApkUpdateService.instance,
                builder: (context, _) {
                  final updates = ApkUpdateService.instance;
                  if (!updates.shouldShowBanner) return const SizedBox.shrink();
                  final release = updates.availableRelease!;
                  return _ApkUpdateBannerStrip(
                    release: release,
                    onDismiss: updates.dismissBanner,
                  );
                },
              ),
              Expanded(
                child: Stack(
                  children: [
                    PageView(
                      key: const Key('workspace-pages'),
                      controller: _pages,
                      physics: MediaQuery.viewInsetsOf(context).bottom > 0
                          ? const NeverScrollableScrollPhysics()
                          : const PageScrollPhysics(),
                      onPageChanged: (index) => setState(() {
                        _selected = index;
                        _visited.add(index);
                      }),
                      children: [
                        for (var i = 0; i < pages.length; i++)
                          ExcludeFocus(
                            excluding: i != _selected,
                            child: pages[i],
                          ),
                      ],
                    ),
                    if (hasChat)
                      Positioned.fill(
                        child: InAppChatBubbleOverlay(
                          auth: widget.auth,
                          realtime: widget.realtime,
                          coordinator: widget.notificationCoordinator,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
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

class _ApkUpdateBannerStrip extends StatelessWidget {
  const _ApkUpdateBannerStrip({required this.release, required this.onDismiss});

  final ApkReleaseInfo release;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: const BoxDecoration(
        color: AppColors.attentionBg,
        border: Border(bottom: BorderSide(color: AppColors.attentionBorder)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.system_update_outlined,
            size: 18,
            color: AppColors.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Đã có AI-PMS v${release.versionName}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            key: const Key('workspace-update-download-btn'),
            onPressed: () => launchUrl(
              release.downloadUri,
              mode: LaunchMode.externalApplication,
            ),
            child: const Text('Tải APK'),
          ),
          IconButton(
            tooltip: 'Đóng thông báo cập nhật',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: onDismiss,
            icon: const Icon(Icons.close, size: 18, color: AppColors.textMuted),
          ),
        ],
      ),
    ),
  );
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
