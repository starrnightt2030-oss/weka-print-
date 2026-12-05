/// Lets customers send files from their own phone over the shop's Wi-Fi:
/// they scan a QR code, a small upload page opens, and files land in the app. No internet needed.
library;

import 'dart:async';
import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';

import 'discovery.dart';

class ReceivedFile {
  final String path;
  final String name;
  final DateTime at;
  ReceivedFile(this.path, this.name, this.at);
}

class ReceiveServer {
  HttpServer? _server;
  final void Function(ReceivedFile f) onFile;
  ReceiveServer(this.onFile);

  bool get running => _server != null;
  String? url;

  Future<String?> start() async {
    if (_server != null) return url;
    final addrs = await Discovery.localAddresses();
    if (addrs.isEmpty) return null;
    HttpServer s;
    try {
      s = await HttpServer.bind(InternetAddress.anyIPv4, 8765);
    } catch (_) {
      s = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _server = s;
    url = 'http://${addrs.first.address}:${s.port}/';
    s.listen(_handle, onError: (_) {});
    return url;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    url = null;
  }

  static const _page = '''<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Printivo</title>
<style>body{margin:0;font-family:system-ui,Tahoma,sans-serif;background:#021638;color:#fff;display:flex;min-height:100vh;align-items:center;justify-content:center}
.c{background:#fff;color:#021638;border-radius:24px;padding:28px 22px;width:min(92vw,420px);display:flex;flex-direction:column;gap:16px}
h1{margin:0;font-size:24px}p{margin:0;color:#41506d}label{display:block;border:2px dashed #1E6BFF;border-radius:16px;padding:28px;text-align:center;font-weight:700;color:#1E6BFF}
input{display:none}button{min-height:52px;border:0;border-radius:14px;background:#1E6BFF;color:#fff;font-size:18px;font-weight:700}#n{font-size:14px;color:#41506d}</style></head>
<body><form class="c" method="post" action="/upload" enctype="multipart/form-data"><h1>ابعت ملفك للطباعة</h1>
<p>اختار ملف PDF أو صور، وهيوصل للمحل على طول.</p>
<label for="f">اضغط هنا واختار الملفات</label><input id="f" name="f" type="file" multiple accept="application/pdf,image/*" onchange="n.textContent=[...this.files].map(x=>x.name).join('، ')">
<div id="n"></div><button>ابعت</button></form></body></html>''';

  static const _done = '''<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<style>body{margin:0;font-family:system-ui,Tahoma,sans-serif;background:#021638;color:#fff;display:flex;min-height:100vh;align-items:center;justify-content:center;text-align:center}a{color:#FF9F1C}</style></head>
<body><div><h1>وصل ✔</h1><p>الملف وصل للمحل. تقدر تبعت ملف تاني <a href="/">من هنا</a>.</p></div></body></html>''';

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      if (req.method == 'GET') {
        res.headers.contentType = ContentType.html;
        res.write(_page);
      } else if (req.method == 'POST' && req.uri.path == '/upload') {
        final ct = req.headers.contentType;
        final boundary = ct?.parameters['boundary'];
        if (boundary == null) throw const FormatException('no boundary');
        final dir = await getTemporaryDirectory();
        await for (final part in req.cast<List<int>>().transform(MimeMultipartTransformer(boundary))) {
          final disp = part.headers['content-disposition'] ?? '';
          final m = RegExp(r'filename="([^"]*)"').firstMatch(disp);
          if (m == null || m[1]!.isEmpty) {
            await part.drain<void>();
            continue;
          }
          final name = m[1]!.split(RegExp(r'[\\/]')).last;
          final path = '${dir.path}/in_${DateTime.now().microsecondsSinceEpoch}_${name.replaceAll(RegExp(r'[^\w.\-]'), '_')}';
          final sink = File(path).openWrite();
          var size = 0;
          await for (final c in part) {
            size += c.length;
            if (size > 200 * 1024 * 1024) throw const FormatException('too big');
            sink.add(c);
          }
          await sink.close();
          onFile(ReceivedFile(path, name, DateTime.now()));
        }
        res.headers.contentType = ContentType.html;
        res.write(_done);
      } else {
        res.statusCode = 404;
      }
    } catch (_) {
      res.statusCode = 400;
    } finally {
      await res.close();
    }
  }
}
