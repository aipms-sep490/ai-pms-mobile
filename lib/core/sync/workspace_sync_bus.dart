import 'dart:async';

enum SyncTopic {
  dashboard,
  project,
  tasks,
  milestones,
  meetings,
  reports,
  inbox,
  chat,
  calendar,
  profile,
  gates,
  results,
}

class SyncEvent {
  const SyncEvent({required this.topics, this.projectId});

  final Set<SyncTopic> topics;
  final int? projectId;
}

/// Lightweight cross-module invalidation bus so mutations inside pushed routes
/// (Chat-to-Task, AI draft tasks, Action Items, Reports, Tasks, Gates, etc.) refresh
/// all relevant mounted tabs and pushed screens without resetting scroll.
class WorkspaceSyncBus {
  WorkspaceSyncBus._();

  static final WorkspaceSyncBus instance = WorkspaceSyncBus._();

  final _controller = StreamController<SyncEvent>.broadcast();

  Stream<SyncEvent> get stream => _controller.stream;

  void emit(Set<SyncTopic> topics, {int? projectId}) {
    if (_controller.isClosed || topics.isEmpty) return;
    _controller.add(
      SyncEvent(
        topics: Set<SyncTopic>.unmodifiable(topics),
        projectId: projectId,
      ),
    );
  }

  Stream<SyncEvent> onTopics(Set<SyncTopic> watched) =>
      stream.where((event) => event.topics.any(watched.contains));
}
