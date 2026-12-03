import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_pms_mobile/core/api_client.dart';
import 'package:ai_pms_mobile/core/network/v4_error_mapper.dart';
import 'package:ai_pms_mobile/core/realtime_hub_manager.dart';
import 'package:ai_pms_mobile/core/refresh_token_store.dart';
import 'package:ai_pms_mobile/core/signalr_client.dart';
import 'package:ai_pms_mobile/features/auth/auth_controller.dart';
import 'package:ai_pms_mobile/features/auth/google_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'support/mobile_fixtures.dart';

class _TrackingStore implements RefreshTokenStore {
  _TrackingStore([this.value]);
  String? value;
  final List<String> events = [];

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String token) async {
    value = token;
    events.add('write:$token');
  }

  @override
  Future<void> clear() async {
    value = null;
    events.add('clear');
  }
}

class _StubGoogleProvider
    implements GoogleIdTokenProvider, GoogleSessionCleaner {
  _StubGoogleProvider(this.idToken);
  final String idToken;
  int signOutCalls = 0;

  @override
  Future<String> obtainIdToken({
    required String clientId,
    required String nonce,
  }) async => idToken;

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

class _ControllableWebSocketChannel implements WebSocketChannel {
  _ControllableWebSocketChannel({Future<void>? readyFuture})
    : _incoming = StreamController<Object?>.broadcast(),
      _ready = readyFuture ?? Future<void>.value() {
    _sink = _ControllableSink(_incoming);
  }

  final StreamController<Object?> _incoming;
  final Future<void> _ready;
  late final _ControllableSink _sink;

  void pushFromServer(String payload) {
    if (!_incoming.isClosed) _incoming.add(payload);
  }

  @override
  Stream<Object?> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  Future<void> get ready => _ready;

  @override
  int? get closeCode => _sink.closed ? 1000 : null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ControllableSink implements WebSocketSink {
  _ControllableSink(this._incoming);
  final StreamController<Object?> _incoming;
  final Completer<void> _done = Completer<void>();
  bool closed = false;
  final List<Object?> sent = [];

  @override
  void add(Object? data) {
    sent.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<Object?> stream) => stream.forEach(add);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    closed = true;
    if (!_incoming.isClosed) await _incoming.close();
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

class _StalledStreamClient extends http.BaseClient {
  _StalledStreamClient(this.streamController);
  final StreamController<List<int>> streamController;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(
        streamController.stream,
        200,
        headers: {'content-type': 'application/x-ndjson'},
      );
}

String _httpDateString(DateTime utc) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  String two(int v) => v.toString().padLeft(2, '0');
  return '${days[utc.weekday - 1]}, ${two(utc.day)} ${months[utc.month - 1]} ${utc.year} ${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} GMT';
}

void main() {
  group('V4ErrorMapper & UTC helpers', () {
    test(
      'maps 403/409/422/429/503 codes and filters unsafe blocker details',
      () {
        final notPublished = V4ErrorMapper.fromResponse(
          403,
          Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'code': 'RESULT_NOT_PUBLISHED',
                'detail': 'System.Exception: raw stack trace',
              }),
            ),
          ),
        );
        expect(notPublished.errorCode, 'RESULT_NOT_PUBLISHED');
        expect(notPublished.message, contains('chưa được công bố'));
        expect(notPublished.message, isNot(contains('System.Exception')));

        final reopen = V4ErrorMapper.fromResponse(
          422,
          Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'code': 'TASK_REOPEN_REASON_REQUIRED',
                'blockingRequirements': [
                  {'code': 'REASON_EMPTY', 'message': 'Cần nêu lý do mở lại'},
                  {
                    'code': 'SQL_LEAK',
                    'message': 'SELECT * FROM Users; NpgsqlException',
                  },
                ],
              }),
            ),
          ),
        );
        expect(reopen.errorCode, 'TASK_REOPEN_REASON_REQUIRED');
        expect(reopen.blockingRequirements.length, 1);
        expect(reopen.blockingRequirements.single.code, 'REASON_EMPTY');
        expect(reopen.message, contains('Cần nêu lý do mở lại'));
        expect(reopen.message, isNot(contains('SELECT *')));

        final stale = V4ErrorMapper.fromResponse(
          409,
          Uint8List.fromList(
            utf8.encode(jsonEncode({'code': 'STALE_CONCURRENCY_TOKEN'})),
          ),
        );
        expect(stale.errorCode, 'STALE_CONCURRENCY_TOKEN');
        expect(stale.message, contains('tải lại'));

        expect(
          V4ErrorMapper.fromResponse(429, Uint8List(0)).message,
          isNotEmpty,
        );
        expect(
          V4ErrorMapper.fromResponse(503, Uint8List(0)).message,
          isNotEmpty,
        );
      },
    );

    test(
      'parseApiUtcTimestamp and parseHttpDateUtc normalize UTC accurately',
      () {
        final parsed = parseApiUtcTimestamp('2026-06-01T10:30:00');
        expect(parsed, DateTime.utc(2026, 6, 1, 10, 30, 0));
        final httpDate = parseHttpDateUtc('Wed, 03 Dec 2026 06:15:30 GMT');
        expect(httpDate, DateTime.utc(2026, 12, 3, 6, 15, 30));
      },
    );
  });

  group('ApiClient & AuthController hardening', () {
    test('HTTP Date header calibrates serverClockOffset and prevents clock-skew login lockout', () async {
      // Simulate server clock 2 hours behind device clock so expiresAtUtc would look
      // expired to the local phone clock unless calibrated with the HTTP Date header.
      final serverNow = DateTime.now().toUtc().subtract(
        const Duration(hours: 2),
      );
      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          final headers = {
            'content-type': 'application/json; charset=utf-8',
            'date': _httpDateString(serverNow),
          };
          if (request.url.path == '/api/v1/auth/login') {
            return http.Response(
              jsonEncode({
                'accessToken': 'skew-access',
                'refreshToken': 'skew-refresh',
                'tokenType': 'Bearer',
                'expiresAtUtc': serverNow
                    .add(const Duration(minutes: 30))
                    .toIso8601String(),
                'refreshTokenExpiresAtUtc': serverNow
                    .add(const Duration(days: 1))
                    .toIso8601String(),
                'user': user,
              }),
              200,
              headers: headers,
            );
          }
          if (request.url.path == '/api/v1/auth/me') {
            return http.Response(jsonEncode(user), 200, headers: headers);
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      addTearDown(() {
        auth.dispose();
        api.close();
      });

      await auth.signIn('student@example.test', 'password');
      expect(auth.status, SessionStatus.authenticated);
      expect(api.serverClockOffset.inMinutes, lessThan(-100));
    });

    test('requestNdjsonStream times out stalled stream cleanly and rejects invalid upload MIME', () async {
      final stalled = StreamController<List<int>>();
      addTearDown(stalled.close);
      final streamApi = ApiClient(
        origin: 'https://api.example.test',
        client: _StalledStreamClient(stalled),
      );
      addTearDown(streamApi.close);

      await expectLater(
        () => streamApi
            .requestNdjsonStream(
              '/api/v1/academic/assistant/stream',
              idleTimeout: const Duration(milliseconds: 80),
            )
            .toList(),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'timeout message',
            contains('quá thời gian chờ'),
          ),
        ),
      );

      final uploadApi = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((_) async => json({})),
      );
      addTearDown(uploadApi.close);
      await expectLater(
        () => uploadApi.request(
          '/api/v1/upload',
          method: 'POST',
          upload: ApiUpload(
            'bad.txt',
            Uint8List.fromList([1, 2, 3]),
            contentType: 'not a valid mime / type',
          ),
        ),
        throwsA(isA<ApiException>()),
      );
    });

    test('AuthController retries restore after transient failure and clears storage before anonymous publish', () async {
      var offline = true;
      final store = _TrackingStore('stored-refresh');
      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (offline) throw http.ClientException('offline');
          if (request.url.path == '/api/v1/auth/refresh') {
            return json(loginFixture());
          }
          if (request.url.path == '/api/v1/auth/me') {
            return json(user);
          }
          if (request.url.path == '/api/v1/auth/logout') {
            return http.Response('', 204);
          }
          return json({}, 404);
        }),
      );
      final google = _StubGoogleProvider('id-tok');
      final auth = AuthController(
        api: api,
        storage: store,
        googleProvider: google,
      );
      addTearDown(() {
        auth.dispose();
        api.close();
      });

      await auth.restore();
      expect(auth.status, SessionStatus.anonymous);

      offline = false;
      await auth.restore();
      expect(auth.status, SessionStatus.authenticated);

      store.events.clear();
      auth.addListener(() {
        if (auth.status == SessionStatus.anonymous) {
          store.events.add('published:anonymous');
        }
      });
      await auth.signOut();
      expect(
        store.events.indexOf('clear'),
        lessThan(store.events.indexOf('published:anonymous')),
      );
      expect(google.signOutCalls, 1);
    });

    test('AuthController retries NDJSON stream once on 401 and preserves linking 401 without logging out', () async {
      var streamCalls = 0;
      var refreshed = 0;
      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return json(loginFixture());
          }
          if (request.url.path == '/api/v1/auth/me') {
            return json(user);
          }
          if (request.url.path == '/api/v1/auth/refresh') {
            refreshed++;
            return json({...loginFixture(), 'accessToken': 'refreshed-access'});
          }
          if (request.url.path == '/api/v1/academic/assistant/stream') {
            streamCalls++;
            if (streamCalls == 1) {
              return json({'message': 'expired'}, 401);
            }
            expect(request.headers['Authorization'], 'Bearer refreshed-access');
            return http.Response.bytes(
              utf8.encode('${jsonEncode({'type': 'completed'})}\n'),
              200,
              headers: {'content-type': 'application/x-ndjson'},
            );
          }
          if (request.url.path == '/api/v1/auth/google/challenge') {
            return http.Response(
              jsonEncode({
                'challengeId': '11111111-1111-1111-1111-111111111111',
                'clientId': 'client.apps.googleusercontent.com',
                'nonce': 'nonce-1',
                'expiresAtUtc': DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 5))
                    .toIso8601String(),
              }),
              200,
              headers: {
                'content-type': 'application/json',
                'set-cookie': 'aipms-google-binding=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; Path=/api/v1/auth/google',
              },
            );
          }
          if (request.url.path == '/api/v1/auth/google/link') {
            return json({'code': 'INVALID_CURRENT_PASSWORD'}, 401);
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(
        api: api,
        storage: MemoryRefreshTokenStore(),
        googleProvider: _StubGoogleProvider('google-id-token'),
      );
      addTearDown(() {
        auth.dispose();
        api.close();
      });

      await auth.signIn('student@example.test', 'password');
      final lines = await auth
          .requestNdjsonStream('/api/v1/academic/assistant/stream')
          .toList();
      expect(lines.length, 1);
      expect(streamCalls, 2);
      expect(refreshed, 1);

      await expectLater(
        () => auth.linkGoogleAccount('wrong-password'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having(
                (e) => e.message,
                'message',
                contains('Mật khẩu hiện tại'),
              ),
        ),
      );
      // Must NOT log the user out on wrong currentPassword during Google link!
      expect(auth.status, SessionStatus.authenticated);
    });
  });

  group('SignalRHubClient & RealtimeHubManager hardening', () {
    test('handles channel.ready failure safely, refreshes on 401 negotiate, and honors Close allowReconnect:false', () async {
      var negotiateCalls = 0;
      var forceRefreshCalls = 0;
      late _ControllableWebSocketChannel liveChannel;

      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (request.url.path == '/hubs/chat/negotiate') {
            negotiateCalls++;
            if (negotiateCalls == 1) {
              return json({'message': 'unauthorized'}, 401);
            }
            return json({
              'connectionToken': 'conn-token-1',
              'negotiateVersion': 1,
            });
          }
          return json({}, 404);
        }),
      );
      addTearDown(api.close);

      // 1. Verify channel.ready rejection does not leak uncaught error.
      final failingHub = SignalRHubClient(
        api: api,
        hubPath: '/hubs/chat',
        tokenProvider: () async => 'stale-token',
        forceRefreshToken: () async {
          forceRefreshCalls++;
          return 'fresh-token';
        },
        reconnectDelays: const [Duration(seconds: 60)],
        socketFactory: (uri, {headers}) => _ControllableWebSocketChannel(
          readyFuture: Future<void>.error(Exception('socket refused')),
        ),
      );
      await failingHub.start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(negotiateCalls, 2);
      expect(forceRefreshCalls, 1);
      expect(failingHub.status, HubConnectionStatus.reconnecting);
      await failingHub.stop();

      // 2. Verify Close frame with allowReconnect:false stops reconnecting cleanly.
      final hub = SignalRHubClient(
        api: api,
        hubPath: '/hubs/chat',
        tokenProvider: () async => 'fresh-token',
        reconnectDelays: const [Duration(milliseconds: 20)],
        socketFactory: (uri, {headers}) {
          liveChannel = _ControllableWebSocketChannel();
          return liveChannel;
        },
      );
      await hub.start();
      liveChannel.pushFromServer('{}${SignalRHubClient.recordSeparator}');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(hub.isConnected, isTrue);

      liveChannel.pushFromServer(
        '${jsonEncode({'type': 7, 'allowReconnect': false})}${SignalRHubClient.recordSeparator}',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(hub.status, HubConnectionStatus.disconnected);
      await hub.stop();
    });

    test('RealtimeHubManager preserves unreadNotificationBump and ref-counted watches across pause/resume', () async {
      final channels = <String, _ControllableWebSocketChannel>{};
      final api = ApiClient(
        origin: 'https://api.example.test',
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            return json(loginFixture());
          }
          if (request.url.path == '/api/v1/auth/me') {
            return json(user);
          }
          if (request.url.path.endsWith('/negotiate')) {
            return json({'connectionToken': 'tok', 'negotiateVersion': 1});
          }
          return json({}, 404);
        }),
      );
      final auth = AuthController(api: api, storage: MemoryRefreshTokenStore());
      await auth.signIn('student@example.test', 'password');

      final manager = RealtimeHubManager(
        auth: auth,
        socketFactory: (uri, {headers}) {
          final ch = _ControllableWebSocketChannel();
          channels[uri.path] = ch;
          return ch;
        },
      );
      addTearDown(() {
        manager.dispose();
        auth.dispose();
        api.close();
      });

      await Future<void>.delayed(const Duration(milliseconds: 30));
      for (final ch in channels.values) {
        ch.pushFromServer('{}${SignalRHubClient.recordSeparator}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Push live notification and ref-count watch twice, unwatch once.
      channels['/hubs/notifications']!.pushFromServer(
        '${jsonEncode({
          'type': 1,
          'target': 'NotificationReceived',
          'arguments': [
            {'notificationId': 99, 'title': 'Mới', 'content': 'Nội dung'},
          ],
        })}${SignalRHubClient.recordSeparator}',
      );
      await manager.watchConversation('conv-42');
      await manager.watchConversation('conv-42');
      await manager.unwatchConversation('conv-42');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(manager.unreadNotificationBump, 1);

      // Pause app: unread bump MUST be preserved (not wiped!).
      manager.setAppPaused(true);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(manager.unreadNotificationBump, 1);

      // Resume app: ref-counted 'conv-42' MUST be re-watched automatically!
      manager.setAppPaused(false);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final resumedChat = channels['/hubs/chat']!;
      resumedChat.pushFromServer('{}${SignalRHubClient.recordSeparator}');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        resumedChat._sink.sent.any(
          (frame) =>
              frame is String &&
              frame.contains('WatchConversation') &&
              frame.contains('conv-42'),
        ),
        isTrue,
      );
    });
  });
}
