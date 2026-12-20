import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<void> openPdf(Uint8List data, {required int page}) async {
  final blob = web.Blob(
    [data.toJS].toJS,
    web.BlobPropertyBag(type: 'application/pdf'),
  );
  final url = web.URL.createObjectURL(blob);
  final tab = web.window.open('$url#page=$page', '_blank');
  Timer(const Duration(minutes: 2), () => web.URL.revokeObjectURL(url));
  if (tab == null) throw StateError('PDF popup blocked');
  tab.opener = null;
}
