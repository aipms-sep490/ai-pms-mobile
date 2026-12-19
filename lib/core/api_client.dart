import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'http_client_factory.dart';
import 'network/v4_error_mapper.dart';

export 'network/v4_error_mapper.dart'
    show ApiProblemBlocker, V4ErrorMapper, V4MappedError, parseApiUtcTimestamp;

class ApiException implements Exception {
  const ApiException(
    this.message, {
    this.statusCode = 0,
    this.errorCode,
    this.blockingRequirements = const [],
    this.fieldErrors = const {},
    this.isNetworkError = false,
  });

  final String message;
  final int statusCode;
  final String? errorCode;
  final List<String> blockingRequirements;
  final Map<String, List<String>> fieldErrors;
  final bool isNetworkError;

  static const _concurrencyReloadCodes = <String>{
    'STALE_CONCURRENCY_TOKEN',
    'CONCURRENCY_CONFLICT',
    'PEER_STALE',
    'PEER_ROSTER_CHANGED',
    'WORKING_AGREEMENT_STALE',
    'CHAT_STALE',
    'CHAT_CONCURRENT_WRITE',
    'AI_CONVERSATION_STALE',
    'STALE_REVIEW_ROUND',
    'STALE_EVIDENCE_VERSION',
    'RESULT_REVISION_STALE',
    'STALE_LATEST_VERSION',
  };

  bool get hasBlockers => blockingRequirements.isNotEmpty;

  /// True ONLY when the server reports a stale concurrency/version conflict
  /// (not on normal V5.2 business-rule 409 blocks like PEER_VOTING_REQUIRED or
  /// MENTOR_MKT_REVIEW_REQUIRED).
  bool get requiresReload =>
      (errorCode != null &&
          _concurrencyReloadCodes.contains(errorCode!.toUpperCase())) ||
      (statusCode == 409 && (errorCode == null || errorCode!.isEmpty));

  bool get isConditionBlock =>
      (statusCode == 409 && !requiresReload) ||
      statusCode == 422 ||
      statusCode == 410 ||
      hasBlockers;

  /// Returns a formatted message including deduplicated backend blockers if present.
  String get detailedMessage {
    if (blockingRequirements.isEmpty) return message;
    final extra = blockingRequirements
        .where((b) => !message.contains(b))
        .take(4)
        .toList();
    if (extra.isEmpty) return message;
    return '$message (${extra.join('; ')})';
  }

  @override
  String toString() => message;
}

class ApiUpload {
  const ApiUpload(
    this.name,
    this.bytes, {
    this.field = 'File',
    this.contentType = 'application/octet-stream',
  });
  final String name;
  final Uint8List bytes;
  final String field;
  final String contentType;
}

class ApiResponseData {
  const ApiResponseData({
    required this.body,
    required this.headers,
    required this.statusCode,
  });

  final Object? body;
  final Map<String, String> headers;
  final int statusCode;
}

class ApiClient {
  ApiClient({
    required String origin,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : _origin = origin.trim(),
       _client = client ?? createPlatformHttpClient();

  final String _origin;
  final http.Client _client;
  final Duration timeout;
  Duration _serverClockOffset = Duration.zero;
  bool _hasServerDate = false;

  String get origin => _origin;
  Duration get serverClockOffset => _serverClockOffset;
  bool get hasServerDate => _hasServerDate;

  DateTime serverNowUtc() => DateTime.now().toUtc().add(_serverClockOffset);

  void _recordServerDate(Map<String, String> headers) {
    final rawDate = headers['date'] ?? headers['Date'];
    final serverUtc = parseHttpDateUtc(rawDate);
    if (serverUtc != null) {
      _serverClockOffset = serverUtc.difference(DateTime.now().toUtc());
      _hasServerDate = true;
    }
  }

  Uri validatedOrigin() {
    final base = Uri.tryParse(_origin);
    if (base == null ||
        !['http', 'https'].contains(base.scheme) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        (base.path.isNotEmpty && base.path != '/') ||
        base.hasQuery ||
        base.hasFragment) {
      throw const ApiException(
        'Chưa cấu hình địa chỉ API hợp lệ. Kiểm tra API_BASE_URL.',
      );
    }
    return base;
  }

  Uri _requestUri(String path, {bool allowHub = false}) {
    final base = validatedOrigin();
    final relative = Uri.tryParse(path);
    final validPrefix =
        path.startsWith('/api/v1/') || (allowHub && path.startsWith('/hubs/'));
    if (relative == null ||
        !validPrefix ||
        relative.hasScheme ||
        relative.hasAuthority ||
        relative.hasFragment ||
        path.contains('\\') ||
        _hasUnsafeSegments(path) ||
        relative.pathSegments.any(
          (part) =>
              part == '.' ||
              part == '..' ||
              part.contains('/') ||
              part.contains('\\'),
        )) {
      throw const ApiException('Đường dẫn API không hợp lệ.');
    }
    final resolved = base.resolveUri(relative);
    final validResolved =
        resolved.path.startsWith('/api/v1/') ||
        (allowHub && resolved.path.startsWith('/hubs/'));
    if (resolved.origin != base.origin || !validResolved) {
      throw const ApiException('Đường dẫn API không hợp lệ.');
    }
    return resolved;
  }

  http.BaseRequest _buildRequest(
    Uri uri, {
    required String method,
    Map<String, String>? headers,
    Object? body,
    ApiUpload? upload,
    List<ApiUpload> uploads = const [],
    String accept = 'application/json',
  }) {
    final allUploads = [?upload, ...uploads];
    final http.BaseRequest request;
    if (allUploads.isNotEmpty || accept == 'application/x-ndjson') {
      final multipart = http.MultipartRequest(method, uri);
      for (final file in allUploads) {
        final http.MediaType mediaType;
        try {
          mediaType = http.MediaType.parse(file.contentType);
        } on FormatException {
          throw const ApiException('Định dạng tệp tải lên không hợp lệ.');
        }
        multipart.files.add(
          http.MultipartFile.fromBytes(
            file.field,
            file.bytes,
            filename: file.name,
            contentType: mediaType,
          ),
        );
      }
      if (body is Map) {
        for (final entry in body.entries) {
          if (entry.value != null) {
            multipart.fields['${entry.key}'] = '${entry.value}';
          }
        }
      }
      request = multipart;
    } else {
      final jsonRequest = http.Request(method, uri);
      if (body != null) {
        jsonRequest.headers['Content-Type'] = 'application/json';
        jsonRequest.body = jsonEncode(body);
      }
      request = jsonRequest;
    }
    request
      ..followRedirects = false
      ..headers.addAll({'Accept': accept, ...?headers});
    return request;
  }

  Future<Object?> request(
    String path, {
    String method = 'GET',
    Map<String, String>? headers,
    Object? body,
    Duration? requestTimeout,
    ApiUpload? upload,
    List<ApiUpload> uploads = const [],
    bool binary = false,
    bool allowHub = false,
  }) async {
    final result = await requestRaw(
      path,
      method: method,
      headers: headers,
      body: body,
      requestTimeout: requestTimeout,
      upload: upload,
      uploads: uploads,
      binary: binary,
      allowHub: allowHub,
    );
    return result.body;
  }

  Future<ApiResponseData> requestRaw(
    String path, {
    String method = 'GET',
    Map<String, String>? headers,
    Object? body,
    Duration? requestTimeout,
    ApiUpload? upload,
    List<ApiUpload> uploads = const [],
    bool binary = false,
    bool allowHub = false,
  }) async {
    final uri = _requestUri(path, allowHub: allowHub);
    try {
      final req = _buildRequest(
        uri,
        method: method,
        headers: headers,
        body: body,
        upload: upload,
        uploads: uploads,
      );
      final response = await (() async {
        final stream = await _client.send(req);
        return http.Response.fromStream(stream);
      })().timeout(requestTimeout ?? timeout);
      _recordServerDate(response.headers);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _errorFromResponse(response.statusCode, response.bodyBytes);
      }
      if (response.statusCode == 204 || response.bodyBytes.isEmpty) {
        return ApiResponseData(
          body: null,
          headers: response.headers,
          statusCode: response.statusCode,
        );
      }
      if (binary) {
        return ApiResponseData(
          body: response.bodyBytes,
          headers: response.headers,
          statusCode: response.statusCode,
        );
      }
      try {
        return ApiResponseData(
          body: jsonDecode(utf8.decode(response.bodyBytes)),
          headers: response.headers,
          statusCode: response.statusCode,
        );
      } on FormatException {
        throw const ApiException('Phản hồi từ máy chủ không hợp lệ.');
      }
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(
        'Kết nối quá thời gian chờ. Vui lòng thử lại.',
        isNetworkError: true,
      );
    } catch (_) {
      throw const ApiException(
        'Không kết nối được máy chủ. Kiểm tra mạng và thử lại.',
        isNetworkError: true,
      );
    }
  }

  /// Sends a multipart NDJSON streaming request (used by AI Assistant V4).
  Stream<String> requestNdjsonStream(
    String path, {
    String method = 'POST',
    Map<String, String>? headers,
    Map<String, String>? fields,
    List<ApiUpload> uploads = const [],
    Duration? requestTimeout,
    Duration? idleTimeout,
  }) {
    final uri = _requestUri(path);
    final controller = StreamController<String>();
    StreamSubscription<String>? sub;
    Timer? idleTimer;
    var cancelled = false;

    void finishError(Object error) {
      idleTimer?.cancel();
      idleTimer = null;
      if (!controller.isClosed) {
        controller.addError(error);
        unawaited(controller.close());
      }
    }

    controller.onCancel = () {
      cancelled = true;
      idleTimer?.cancel();
      idleTimer = null;
      final active = sub;
      sub = null;
      return active?.cancel();
    };

    controller.onListen = () {
      unawaited(() async {
        final http.BaseRequest req;
        final http.StreamedResponse response;
        try {
          req = _buildRequest(
            uri,
            method: method,
            headers: headers,
            body: fields,
            uploads: uploads,
            accept: 'application/x-ndjson',
          );
          response = await _client
              .send(req)
              .timeout(requestTimeout ?? const Duration(seconds: 90));
        } on ApiException catch (error) {
          finishError(error);
          return;
        } on TimeoutException {
          finishError(
            const ApiException(
              'Kết nối quá thời gian chờ. Vui lòng thử lại.',
              isNetworkError: true,
            ),
          );
          return;
        } catch (_) {
          finishError(
            const ApiException(
              'Không kết nối được máy chủ. Kiểm tra mạng và thử lại.',
              isNetworkError: true,
            ),
          );
          return;
        }
        if (cancelled || controller.isClosed) {
          final cancelSub = response.stream.listen((_) {});
          unawaited(cancelSub.cancel().catchError((Object _) {}));
          return;
        }
        _recordServerDate(response.headers);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          Uint8List bytes;
          try {
            bytes = await response.stream.toBytes().timeout(
              const Duration(seconds: 15),
            );
          } catch (_) {
            bytes = Uint8List(0);
          }
          finishError(_errorFromResponse(response.statusCode, bytes));
          return;
        }
        final chunkTimeout = idleTimeout ?? const Duration(seconds: 30);
        void armIdleTimer() {
          idleTimer?.cancel();
          idleTimer = Timer(chunkTimeout, () {
            final active = sub;
            sub = null;
            unawaited(active?.cancel());
            finishError(
              const ApiException(
                'Kết nối quá thời gian chờ. Vui lòng thử lại.',
              ),
            );
          });
        }

        armIdleTimer();
        sub = response.stream
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(const LineSplitter())
            .listen(
              (line) {
                armIdleTimer();
                final trimmed = line.trim();
                if (trimmed.isNotEmpty && !controller.isClosed) {
                  controller.add(trimmed);
                }
              },
              onError: (Object error) {
                if (error is ApiException) {
                  finishError(error);
                } else if (error is TimeoutException) {
                  finishError(
                    const ApiException(
                      'Kết nối quá thời gian chờ. Vui lòng thử lại.',
                    ),
                  );
                } else {
                  finishError(
                    const ApiException(
                      'Kết nối bị gián đoạn trong khi nhận phản hồi. Mở lại lịch sử để kiểm tra.',
                    ),
                  );
                }
              },
              onDone: () {
                idleTimer?.cancel();
                idleTimer = null;
                sub = null;
                if (!controller.isClosed) {
                  unawaited(controller.close());
                }
              },
              cancelOnError: true,
            );
      }());
    };

    return controller.stream;
  }

  void close() => _client.close();
}

ApiException _errorFromResponse(int statusCode, Uint8List bodyBytes) {
  final parsed = parseV4ApiError(statusCode, bodyBytes);
  return ApiException(
    parsed.message,
    statusCode: statusCode,
    errorCode: parsed.errorCode,
    blockingRequirements: parsed.blockingRequirements,
    fieldErrors: parsed.fieldErrors,
  );
}

bool _hasUnsafeSegments(String path) {
  try {
    // Uri.parse normalizes dot segments, so inspect the original path first.
    return path.split('?').first.split('/').any((segment) {
      final decoded = Uri.decodeComponent(segment);
      return decoded == '.' ||
          decoded == '..' ||
          decoded.contains('/') ||
          decoded.contains('\\');
    });
  } on FormatException {
    return true;
  }
}
