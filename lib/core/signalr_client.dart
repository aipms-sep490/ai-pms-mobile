import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api_client.dart';
import 'ws_connector.dart';

enum HubConnectionStatus { disconnected, connecting, connected, reconnecting }

typedef HubEventHandler = void Function(List<Object?> arguments);

/// Minimal ASP.NET Core SignalR JSON Hub Protocol v1 client over WebSocket.
/// Works identically across Android, iOS, and Flutter Web with zero native bridge bloat.
class SignalRHubClient {
  SignalRHubClient({
    required this.api,
    required this.hubPath,
    required this.tokenProvider,
    this.forceRefreshToken,
    WebSocketFactory? socketFactory,
    this.heartbeatInterval = const Duration(seconds: 20),
    this.handshakeTimeout = const Duration(seconds: 10),
    this.serverActivityTimeout = const Duration(seconds: 45),
    this.reconnectDelays = const [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 10),
      Duration(seconds: 20),
      Duration(seconds: 30),
    ],
  }) : _socketFactory = socketFactory ?? connectWebSocket;

  static const String recordSeparator = '\u001e';
  static const int maxBufferBytes = 512 * 1024;

  final ApiClient api;
  final String hubPath;
  final Future<String> Function() tokenProvider;
  final Future<String> Function()? forceRefreshToken;
  final WebSocketFactory _socketFactory;
  final Duration heartbeatInterval;
  final Duration handshakeTimeout;
  final Duration serverActivityTimeout;
  final List<Duration> reconnectDelays;

  final _handlers = <String, List<HubEventHandler>>{};
  final _statusListeners = <ValueChanged<HubConnectionStatus>>[];

  HubConnectionStatus _status = HubConnectionStatus.disconnected;
  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _subscription;
  Timer? _heartbeat;
  Timer? _handshakeTimer;
  Timer? _reconnectTimer;
  DateTime _lastServerActivity = DateTime.now();
  String _buffer = '';
  bool _handshakeDone = false;
  bool _stopped = true;
  int _reconnectAttempt = 0;
  int _generation = 0;
  int _invocationSeq = 0;
  bool _authRefreshInFlight = false;

  HubConnectionStatus get status => _status;
  bool get isConnected =>
      _status == HubConnectionStatus.connected && _handshakeDone;

  void on(String target, HubEventHandler handler) {
    _handlers.putIfAbsent(target.toLowerCase(), () => []).add(handler);
  }

  void off(String target, HubEventHandler handler) {
    _handlers[target.toLowerCase()]?.remove(handler);
  }

  void addStatusListener(ValueChanged<HubConnectionStatus> listener) {
    _statusListeners.add(listener);
  }

  void removeStatusListener(ValueChanged<HubConnectionStatus> listener) {
    _statusListeners.remove(listener);
  }

  void _setStatus(HubConnectionStatus next) {
    if (_status == next) return;
    _status = next;
    for (final listener in List<ValueChanged<HubConnectionStatus>>.of(
      _statusListeners,
    )) {
      try {
        listener(next);
      } catch (_) {}
    }
  }

  Future<void> start() async {
    _stopped = false;
    _reconnectAttempt = 0;
    _reconnectTimer?.cancel();
    await _connect(reconnecting: false);
  }

  Future<void> stop() async {
    _stopped = true;
    _generation++;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _teardownChannel();
    _setStatus(HubConnectionStatus.disconnected);
  }

  Future<void> invoke(
    String target, [
    List<Object?> arguments = const [],
  ]) async {
    if (!isConnected || _channel == null) return;
    final frame = jsonEncode({
      'type': 1,
      'invocationId': '${++_invocationSeq}',
      'target': target,
      'arguments': arguments,
    });
    try {
      _channel!.sink.add('$frame$recordSeparator');
    } catch (_) {
      // Transport disconnect will be handled by the stream listener.
    }
  }

  Future<void> _connect({required bool reconnecting}) async {
    final version = ++_generation;
    await _teardownChannel();
    if (_stopped) return;
    _setStatus(
      reconnecting
          ? HubConnectionStatus.reconnecting
          : HubConnectionStatus.connecting,
    );

    try {
      var token = await tokenProvider();
      if (_stopped || version != _generation) return;

      String? connectionToken;
      var refreshedForNegotiate = false;
      while (true) {
        try {
          final negotiated = await api.request(
            '$hubPath/negotiate?negotiateVersion=1',
            method: 'POST',
            headers: {'Authorization': 'Bearer $token'},
            allowHub: true,
          );
          if (negotiated is Map<String, dynamic>) {
            final rawToken =
                negotiated['connectionToken'] ?? negotiated['connectionId'];
            if (rawToken is String && rawToken.isNotEmpty) {
              connectionToken = rawToken;
            }
          }
          break;
        } on ApiException catch (error) {
          if (error.statusCode == 401 &&
              !refreshedForNegotiate &&
              forceRefreshToken != null) {
            refreshedForNegotiate = true;
            try {
              token = await forceRefreshToken!();
              if (_stopped || version != _generation) return;
              continue;
            } catch (_) {
              _setStatus(HubConnectionStatus.disconnected);
              return;
            }
          }
          if (error.statusCode == 401 || error.statusCode == 403) {
            _setStatus(HubConnectionStatus.disconnected);
            return;
          }
          if (error.statusCode == 0 || error.statusCode >= 500) {
            // Network/server outage: back off instead of opening a doomed WS.
            _scheduleReconnect(version);
            return;
          }
          // Fall through to direct WebSocket connect only if negotiate endpoint is unsupported.
          break;
        }
      }
      if (_stopped || version != _generation) return;

      final base = api.validatedOrigin();
      final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
      final query = <String, String>{
        'id': ?connectionToken,
        // Browser WebSockets cannot send Authorization headers during upgrade.
        if (kIsWeb) 'access_token': token,
      };
      final wsUri = Uri(
        scheme: wsScheme,
        host: base.host,
        port: base.hasPort ? base.port : null,
        path: hubPath,
        queryParameters: query.isEmpty ? null : query,
      );

      final channel = _socketFactory(
        wsUri,
        headers: kIsWeb ? null : {'Authorization': 'Bearer $token'},
      );
      _channel = channel;
      _buffer = '';
      _handshakeDone = false;
      _lastServerActivity = DateTime.now();

      // Attach error handler to channel.ready so failed upgrades never escape
      // as unhandled async WebSocketChannelException crashes.
      unawaited(
        channel.ready.catchError((Object _) {
          _handleDisconnect(version);
        }),
      );

      _subscription = channel.stream.listen(
        (raw) => _handleData(raw, version),
        onError: (_) => _handleDisconnect(version),
        onDone: () => _handleDisconnect(version),
        cancelOnError: true,
      );

      _handshakeTimer?.cancel();
      _handshakeTimer = Timer(handshakeTimeout, () {
        if (!_handshakeDone && !_stopped && version == _generation) {
          _handleDisconnect(version);
        }
      });

      channel.sink.add(
        '${jsonEncode({'protocol': 'json', 'version': 1})}$recordSeparator',
      );
    } on ApiException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        _setStatus(HubConnectionStatus.disconnected);
        return;
      }
      if (!_stopped && version == _generation) {
        _scheduleReconnect(version);
      }
    } catch (_) {
      if (!_stopped && version == _generation) {
        _scheduleReconnect(version);
      }
    }
  }

  void _handleData(Object? raw, int version) {
    if (_stopped || version != _generation) return;
    _lastServerActivity = DateTime.now();
    final chunk = raw is String
        ? raw
        : raw is List<int>
        ? utf8.decode(raw, allowMalformed: true)
        : '';
    if (chunk.isEmpty) return;
    if (_buffer.length + chunk.length > maxBufferBytes) {
      _buffer = '';
      _handleDisconnect(version);
      return;
    }
    _buffer += chunk;

    while (true) {
      final sep = _buffer.indexOf(recordSeparator);
      if (sep < 0) break;
      final frame = _buffer.substring(0, sep);
      _buffer = _buffer.substring(sep + 1);
      if (frame.trim().isEmpty) continue;
      _processFrame(frame, version);
      if (_stopped || version != _generation) return;
    }
  }

  void _processFrame(String frame, int version) {
    Object? decoded;
    try {
      decoded = jsonDecode(frame);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;

    if (!_handshakeDone) {
      _handshakeTimer?.cancel();
      _handshakeTimer = null;
      if (decoded['error'] is String &&
          (decoded['error'] as String).isNotEmpty) {
        _handleDisconnect(version);
        return;
      }
      _handshakeDone = true;
      _reconnectAttempt = 0;
      _lastServerActivity = DateTime.now();
      _setStatus(HubConnectionStatus.connected);
      _startHeartbeat(version);
      return;
    }

    final type = decoded['type'];
    if (type == 1) {
      // Invocation
      final target = decoded['target'];
      if (target is String && target.isNotEmpty) {
        final args = decoded['arguments'] is List
            ? List<Object?>.from(decoded['arguments'] as List)
            : const <Object?>[];
        final listeners = _handlers[target.toLowerCase()];
        if (listeners != null) {
          for (final handler in List<HubEventHandler>.of(listeners)) {
            try {
              handler(args);
            } catch (_) {
              // Isolate faulty event listeners so the socket stays healthy.
            }
          }
        }
      }
    } else if (type == 6) {
      // Ping keepalive
      try {
        _channel?.sink.add('{"type":6}$recordSeparator');
      } catch (_) {}
    } else if (type == 7) {
      // Close frame from server (ASP.NET Core sends allowReconnect=false when JWT expires
      // under CloseOnAuthenticationExpiration=true). Try refreshing the JWT once before
      // permanently stopping so foreground realtime self-heals seamlessly.
      final allowReconnect = decoded['allowReconnect'] != false;
      if (!allowReconnect) {
        if (!_stopped &&
            forceRefreshToken != null &&
            !_authRefreshInFlight &&
            version == _generation) {
          _authRefreshInFlight = true;
          final nextVersion = ++_generation;
          _reconnectTimer?.cancel();
          _reconnectTimer = null;
          _setStatus(HubConnectionStatus.reconnecting);
          unawaited(
            _teardownChannel()
                .then((_) => forceRefreshToken!())
                .then((_) {
                  _authRefreshInFlight = false;
                  if (!_stopped && nextVersion == _generation) {
                    _reconnectAttempt = 0;
                    unawaited(_connect(reconnecting: true));
                  }
                })
                .catchError((Object _) {
                  _authRefreshInFlight = false;
                  if (nextVersion == _generation) {
                    _stopped = true;
                    _setStatus(HubConnectionStatus.disconnected);
                  }
                }),
          );
        } else {
          _stopped = true;
          _generation++;
          _reconnectTimer?.cancel();
          _reconnectTimer = null;
          unawaited(_teardownChannel());
          _setStatus(HubConnectionStatus.disconnected);
        }
      } else {
        _handleDisconnect(version);
      }
    }
  }

  void _startHeartbeat(int version) {
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(heartbeatInterval, (_) {
      if (_stopped || version != _generation || !isConnected) return;
      if (DateTime.now().difference(_lastServerActivity) >
          serverActivityTimeout) {
        _handleDisconnect(version);
        return;
      }
      try {
        _channel?.sink.add('{"type":6}$recordSeparator');
        unawaited(invoke('Ping'));
      } catch (_) {}
    });
  }

  void _handleDisconnect(int version) {
    if (_stopped || version != _generation) return;
    final nextVersion = ++_generation;
    unawaited(_teardownChannel());
    _scheduleReconnect(nextVersion);
  }

  void _scheduleReconnect(int version) {
    if (_stopped || version != _generation) return;
    _setStatus(HubConnectionStatus.reconnecting);
    final delay =
        reconnectDelays[_reconnectAttempt < reconnectDelays.length
            ? _reconnectAttempt
            : reconnectDelays.length - 1];
    _reconnectAttempt++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      if (!_stopped && version == _generation) {
        unawaited(_connect(reconnecting: true));
      }
    });
  }

  Future<void> _teardownChannel() async {
    _heartbeat?.cancel();
    _heartbeat = null;
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    _handshakeDone = false;
    final sub = _subscription;
    _subscription = null;
    final ch = _channel;
    _channel = null;
    try {
      await sub?.cancel();
    } catch (_) {}
    try {
      await ch?.sink.close();
    } catch (_) {}
  }

  Future<void> dispose() => stop();
}
