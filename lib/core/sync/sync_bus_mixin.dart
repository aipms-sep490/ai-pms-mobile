import 'dart:async';

import 'package:flutter/widgets.dart';

import 'workspace_sync_bus.dart';

/// Mixin that subscribes a pushed route or embedded screen to [WorkspaceSyncBus]
/// with automatic topic/projectId filtering, burst debouncing, and cleanup in [dispose].
mixin SyncBusMixin<T extends StatefulWidget> on State<T> {
  StreamSubscription<SyncEvent>? _syncSub;
  Timer? _syncDebounce;

  /// Topics this screen cares about.
  Set<SyncTopic> get syncTopics;

  /// Optional project scope filter; when non-null, events tagged with a different
  /// `projectId` are ignored while global events (`projectId == null`) still trigger.
  int? get syncProjectId => null;

  /// Called on the UI frame after matching sync events settle.
  void onSyncBusEvent(SyncEvent event);

  @override
  void initState() {
    super.initState();
    _syncSub = WorkspaceSyncBus.instance.stream.listen(_handleSyncEvent);
  }

  void _handleSyncEvent(SyncEvent event) {
    if (!mounted) return;
    final topics = syncTopics;
    if (topics.isEmpty || !event.topics.any(topics.contains)) return;
    final scope = syncProjectId;
    if (scope != null && event.projectId != null && event.projectId != scope) {
      return;
    }
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(milliseconds: 180), () {
      if (mounted) onSyncBusEvent(event);
    });
  }

  @override
  void dispose() {
    _syncDebounce?.cancel();
    _syncSub?.cancel();
    super.dispose();
  }
}
