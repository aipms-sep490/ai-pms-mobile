import 'package:http/http.dart' as http;

import 'http_client_factory_io.dart'
    if (dart.library.js_interop) 'http_client_factory_web.dart'
    as impl;

/// Creates the platform-appropriate HTTP client.
/// On Flutter Web, sets `withCredentials = true` so HttpOnly OAuth binding cookies work.
http.Client createPlatformHttpClient() => impl.createPlatformHttpClient();
