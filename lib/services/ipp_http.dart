/// IPP over HTTP(S) on the local network.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../core/ipp/ipp.dart';
import '../core/ipp/ipp_client.dart';

class HttpIppTransport implements IppTransport {
  final String host;
  final int port;
  final String path;
  final bool tls;
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 6)
    ..idleTimeout = const Duration(seconds: 5)
    // Printers use self-signed certificates on the local network.
    ..badCertificateCallback = (cert, host, port) => true;

  HttpIppTransport(this.host, {this.port = 631, this.path = '/ipp/print', this.tls = false});

  @override
  String get printerUri => '${tls ? 'ipps' : 'ipp'}://$host:$port$path';

  @override
  Future<IppMessage> send(Uint8List header, {Stream<List<int>>? doc, int docLength = 0, Duration timeout = const Duration(seconds: 20)}) async {
    final url = Uri(scheme: tls ? 'https' : 'http', host: host, port: port, path: path);
    final req = await _http.postUrl(url).timeout(const Duration(seconds: 8));
    req.headers.contentType = ContentType('application', 'ipp');
    req.headers.set(HttpHeaders.hostHeader, '$host:$port');
    req.contentLength = header.length + docLength;
    req.persistentConnection = false;
    req.add(header);
    if (doc != null) await req.addStream(doc);
    final res = await req.close().timeout(timeout);
    final b = BytesBuilder(copy: false);
    await for (final c in res.timeout(timeout)) {
      b.add(c);
    }
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}', uri: url);
    }
    return IppMessage.decode(b.takeBytes());
  }

  @override
  void close() => _http.close(force: true);
}
