import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api_client.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';

String chatId(Json value, [String key = 'id']) {
  final id = value[key];
  if (id is! String || !RegExp(r'^[1-9][0-9]*$').hasMatch(id)) {
    throw const FormatException('Invalid chat id');
  }
  return id;
}

class ChatPage {
  ChatPage(Object? value) {
    final json = objectOf(value);
    items = recordsOf(json['items']);
    cursor = json['nextCursor'] as String?;
    hasMore = json['hasMore'] == true;
    if (hasMore && (cursor == null || cursor!.isEmpty)) {
      throw const FormatException('Invalid cursor');
    }
  }
  late final List<Json> items;
  late final String? cursor;
  late final bool hasMore;
}

BigInt _sequenceOf(Json m) => BigInt.parse('${m['sequence']}');

List<Json> mergeChatMessages(List<Json> current, List<Json> incoming) {
  final rows = {for (final message in current) chatId(message): message};
  for (final message in incoming) {
    rows[chatId(message)] = message;
  }
  return rows.values.toList()
    ..sort((a, b) => _sequenceOf(a).compareTo(_sequenceOf(b)));
}

class ChatController extends ChangeNotifier {
  ChatController(this.auth, this.id);

  static const int _maxCatchUpPages = 5;

  final AuthController auth;
  final String id;
  Json? conversation;
  List<Json> messages = [];
  bool loading = false;
  bool hasMore = false;
  String? error;
  String? _cursor;
  String? _lastRead;
  bool _disposed = false;
  DateTime? _backoff;
  bool _pendingRefresh = false;
  bool _pendingQuiet = true;
  bool _pendingMarkRead = false;

  void revokeAccess([
    String message = 'Bạn không còn quyền truy cập cuộc trò chuyện này.',
  ]) {
    if (_disposed) return;
    conversation = null;
    messages = [];
    hasMore = false;
    _cursor = null;
    _lastRead = null;
    _pendingRefresh = false;
    error = message;
    notifyListeners();
  }

  /// Applies an incremental V5.3 `MessageLinksChanged` event (or local promote result)
  /// directly onto the matching message without refetching conversation history.
  bool applyMessageLinkUpdate(Json payload) {
    if (_disposed) return false;
    final messageId = '${payload['messageId'] ?? ''}'.trim();
    if (messageId.isEmpty) return false;
    final index = messages.indexWhere((m) => '${m['id']}' == messageId);
    if (index < 0) return false;

    final linkId = payload['linkId'] ?? payload['id'];
    final targetId = payload['targetId'];
    final linkType = '${payload['linkType'] ?? ''}'.trim().toUpperCase();
    if (linkId == null || linkType.isEmpty) return false;

    final updatedLink = <String, dynamic>{
      'id': linkId,
      'linkType': linkType,
      'targetId': targetId,
      if (payload['secondaryTaskId'] != null)
        'secondaryTaskId': payload['secondaryTaskId'],
      if (payload['targetLabel'] != null) 'targetLabel': payload['targetLabel'],
      if (payload['liveStatus'] != null) 'liveStatus': payload['liveStatus'],
      if (payload['targetCode'] != null) 'targetCode': payload['targetCode'],
    };

    final messageCopy = Json.from(messages[index]);
    final existingLinks = messageCopy['links'] is List
        ? recordsOf(messageCopy['links'])
        : <Json>[];
    final nextLinks = <Json>[];
    var replaced = false;
    for (final link in existingLinks) {
      if ('${link['id']}' == '$linkId') {
        nextLinks.add({...link, ...updatedLink});
        replaced = true;
      } else {
        nextLinks.add(link);
      }
    }
    if (!replaced) {
      nextLinks.add(updatedLink);
    }
    messageCopy['links'] = nextLinks;
    final nextMessages = List<Json>.from(messages);
    nextMessages[index] = messageCopy;
    messages = nextMessages;
    notifyListeners();
    return true;
  }

  Future<void> refresh({
    bool older = false,
    bool quiet = false,
    bool markRead = true,
  }) async {
    if (_disposed ||
        (quiet && _backoff != null && DateTime.now().isBefore(_backoff!))) {
      return;
    }
    if (loading) {
      // Coalesce concurrent realtime/lifecycle refreshes instead of dropping them.
      if (!older) {
        _pendingRefresh = true;
        _pendingQuiet = _pendingQuiet && quiet;
        _pendingMarkRead = _pendingMarkRead || markRead;
      }
      return;
    }
    loading = true;
    if (!quiet) {
      error = null;
      notifyListeners();
    }
    var shouldReadLatest = false;
    try {
      if (older && conversation != null) {
        if (_cursor == null) return;
        final query = Uri(
          queryParameters: {'pageSize': '50', 'before': _cursor!},
        ).query;
        final page = ChatPage(
          await auth.request('/api/v1/chat/conversations/$id/messages?$query'),
        );
        if (_disposed) return;
        // Preserve conversation version so older pagination never skips newer messages.
        messages = mergeChatMessages(messages, page.items);
        _cursor = page.cursor;
        hasMore = page.hasMore;
        error = null;
        return;
      }

      final detail = await auth.getJson('/api/v1/chat/conversations/$id');
      if (_disposed) return;
      if (quiet && detail['version'] == conversation?['version']) {
        shouldReadLatest = markRead;
        return;
      }
      final oldest = messages.isEmpty ? null : _sequenceOf(messages.first);
      final fetched = <Json>[];
      String? before = older ? _cursor : null;
      ChatPage page;
      var pagesFetched = 0;
      do {
        final query = Uri(
          queryParameters: {'pageSize': '50', 'before': ?before},
        ).query;
        page = ChatPage(
          await auth.request('/api/v1/chat/conversations/$id/messages?$query'),
        );
        if (_disposed) return;
        fetched.addAll(page.items);
        before = page.cursor;
        pagesFetched++;
        if (older ||
            oldest == null ||
            !page.hasMore ||
            page.items.isEmpty ||
            pagesFetched >= _maxCatchUpPages) {
          break;
        }
        final earliest = page.items
            .map(_sequenceOf)
            .reduce((a, b) => a < b ? a : b);
        if (earliest <= oldest) break;
      } while (true);
      conversation = detail;
      final hadHistory = messages.isNotEmpty;
      final earliestFetched = fetched.isEmpty
          ? null
          : fetched.map(_sequenceOf).reduce((a, b) => a < b ? a : b);
      // Preserve loaded older pages (>5 pages deep) during live SignalR catch-up
      // instead of wiping earlier scrolled history.
      final reachedOldest =
          !hadHistory ||
          oldest == null ||
          (earliestFetched != null && earliestFetched <= oldest);
      messages = mergeChatMessages(hadHistory ? messages : const [], fetched);
      if (reachedOldest) {
        _cursor = page.cursor;
        hasMore = page.hasMore;
      }
      error = null;
      shouldReadLatest = markRead && !older;
    } catch (failure) {
      if (_disposed) return;
      error = errorText(failure);
      if (failure is ApiException) {
        if ([401, 403, 404].contains(failure.statusCode)) {
          conversation = null;
          messages = [];
          hasMore = false;
          _cursor = null;
          _lastRead = null;
          _pendingRefresh = false;
        }
        if (failure.statusCode == 429) {
          _backoff = DateTime.now().add(const Duration(seconds: 30));
        }
      }
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }

    if (shouldReadLatest && !_disposed) {
      try {
        await _readLatest();
      } catch (_) {
        // Read receipt failure must never wipe loaded messages or break chat UX.
      }
    }

    if (_pendingRefresh && !_disposed) {
      final nextQuiet = _pendingQuiet;
      final nextMarkRead = _pendingMarkRead;
      _pendingRefresh = false;
      _pendingQuiet = true;
      _pendingMarkRead = false;
      unawaited(refresh(quiet: nextQuiet, markRead: nextMarkRead));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _readLatest() async {
    if (messages.isNotEmpty && _lastRead != chatId(messages.last)) {
      final latest = chatId(messages.last);
      await auth.request(
        '/api/v1/chat/conversations/$id/read',
        method: 'PUT',
        body: {'messageId': latest},
      );
      if (!_disposed) _lastRead = latest;
    }
  }
}
