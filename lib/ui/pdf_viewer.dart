import 'package:flutter/services.dart';

Future<void> openPdf(Uint8List data, {required int page}) =>
    const MethodChannel('ai_pms/pdf')
        .invokeMethod<void>('view', {'data': data, 'page': page});
