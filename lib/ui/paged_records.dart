import 'package:material_ui/material_ui.dart';

import '../core/network/offline_cache_store.dart';
import '../features/auth/auth_controller.dart';
import '../features/workspace/workspace_models.dart';
import 'keyboard_safe_sheet.dart';
import 'mobile_components.dart';
import 'remote_page.dart';

class PagedRecords extends StatefulWidget {
  const PagedRecords({
    super.key,
    required this.auth,
    required this.path,
    required this.title,
    required this.item,
    required this.emptyText,
    this.revision = 0,
    this.leading = const [],
    this.showHeading = true,
    this.cacheScope,
    this.onOfflineChanged,
    this.filter,
  });
  final AuthController auth;
  final String path;
  final String title;
  final String emptyText;
  final Widget Function(BuildContext, Json, Future<void> Function()) item;
  final int revision;
  final List<Widget> leading;
  final bool showHeading;
  final String? cacheScope;
  final ValueChanged<bool>? onOfflineChanged;
  final bool Function(Json)? filter;
  @override
  State<PagedRecords> createState() => _PagedRecordsState();
}

class _PagedRecordsState extends State<PagedRecords> {
  int _page = 1;
  int _loadVersion = 0;
  int _reloadTick = 0;
  DateTime? _offlineSavedAt;

  @override
  void didUpdateWidget(covariant PagedRecords oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.path != oldWidget.path) {
      _page = 1;
      _offlineSavedAt = null;
      _loadVersion++;
      _reloadTick++;
    }
  }

  Future<PageData> _load(String path, int page) async {
    final version = ++_loadVersion;
    final userId = widget.auth.user?.id;
    final separator = path.contains('?') ? '&' : '?';
    final cacheKey = '$path::$page';
    try {
      final raw = await widget.auth.request(
        '$path${separator}page=$page&pageSize=20',
      );
      final data = PageData.fromJson(raw);
      if (widget.cacheScope != null && raw is Json) {
        OfflineCacheStore.instance.save(
          userId,
          widget.cacheScope!,
          cacheKey,
          raw,
        );
      }
      if (_offlineSavedAt != null) {
        _offlineSavedAt = null;
        widget.onOfflineChanged?.call(false);
      }
      // Move the actual page state too: later refreshes must not revisit a page
      // that disappeared after a mutation. A superseded request cannot move it.
      if (mounted &&
          version == _loadVersion &&
          widget.path == path &&
          _page == page &&
          data.items.isEmpty &&
          page > 1 &&
          data.totalPages < page) {
        setState(() {
          _page = data.totalPages < 1 ? 1 : data.totalPages;
          _reloadTick++;
        });
      }
      return data;
    } catch (error) {
      if (widget.cacheScope != null &&
          OfflineCacheStore.isNetworkOfflineError(error)) {
        final cached = OfflineCacheStore.instance.read(
          userId,
          widget.cacheScope!,
          cacheKey,
        );
        if (cached != null && cached.data is Json) {
          _offlineSavedAt = cached.savedAtUtc;
          widget.onOfflineChanged?.call(true);
          return PageData.fromJson(cached.data);
        }
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.path;
    final page = _page;
    return OfflineReadOnlyScope(
      isOffline: _offlineSavedAt != null,
      child: RemotePage<PageData>(
        title: widget.title,
        showHeading: widget.showHeading,
        scopeKey: path,
        revision: widget.revision + _reloadTick,
        leading: widget.leading,
        load: () => _load(path, page),
        content: (context, data, refresh) {
          final visible = widget.filter == null
              ? data.items
              : data.items.where(widget.filter!).toList();
          return [
            if (_offlineSavedAt != null) ...[
              OfflineCacheBanner(
                savedAtUtc: _offlineSavedAt!,
                onRetry: refresh,
              ),
              const SizedBox(height: 12),
            ],
            if (visible.isEmpty) EmptyStateCard(title: widget.emptyText),
            for (final row in visible) widget.item(context, row, refresh),
            if (data.totalCount > 0) ...[
              const SizedBox(height: 8),
              Pagination(
                data: data,
                change: (nextPage) => setState(() {
                  _page = nextPage;
                  _reloadTick++;
                }),
              ),
            ],
          ];
        },
      ),
    );
  }
}
