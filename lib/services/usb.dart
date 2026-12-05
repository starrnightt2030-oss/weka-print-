/// USB OTG printing on Android (see UsbPrinterChannel.kt).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../core/ipp/ipp.dart';
import '../core/ipp/ipp_client.dart';

class UsbDeviceInfo {
  final String key;
  final int vid, pid;
  final String? manufacturer, product, serial;
  final bool ippUsb, permission;
  UsbDeviceInfo.fromMap(Map m)
      : key = m['key'] as String,
        vid = m['vid'] as int,
        pid = m['pid'] as int,
        manufacturer = m['manufacturer'] as String?,
        product = m['product'] as String?,
        serial = m['serial'] as String?,
        ippUsb = m['ippUsb'] as bool? ?? false,
        permission = m['permission'] as bool? ?? false;

  String get name => [manufacturer, product].whereType<String>().join(' ').trim().isEmpty
      ? 'طابعة USB'
      : [manufacturer, product].whereType<String>().join(' ');
  String get stableId => 'usb:${vid.toRadixString(16)}:${pid.toRadixString(16)}:${serial ?? ''}';
}

class Usb {
  static const _ch = MethodChannel('weka/usb');
  static bool get supported => Platform.isAndroid;
  static final _changes = StreamController<void>.broadcast();
  static bool _init = false;

  static Stream<void> get changes {
    if (!_init && supported) {
      _init = true;
      _ch.setMethodCallHandler((c) async {
        if (c.method == 'changed') _changes.add(null);
      });
    }
    return _changes.stream;
  }

  static Future<List<UsbDeviceInfo>> list() async {
    if (!supported) return [];
    final r = await _ch.invokeListMethod<Map>('list') ?? [];
    return r.map(UsbDeviceInfo.fromMap).toList();
  }

  static Future<bool> requestPermission(String key) async =>
      await _ch.invokeMethod<bool>('requestPermission', {'key': key}) ?? false;

  static Future<String?> deviceId(String key) => _ch.invokeMethod<String>('deviceId', {'key': key});

  static Future<UsbPipe> open(String key, {required bool ippUsb}) async {
    final h = await _ch.invokeMethod<int>('open', {'key': key, 'ippUsb': ippUsb});
    return UsbPipe._(h!);
  }
}

class UsbPipe {
  final int h;
  UsbPipe._(this.h);

  Future<void> write(List<int> data) async {
    const max = 256 * 1024;
    for (var i = 0; i < data.length; i += max) {
      final end = i + max < data.length ? i + max : data.length;
      await Usb._ch.invokeMethod('write', {'h': h, 'data': Uint8List.fromList(data.sublist(i, end))});
    }
  }

  Future<Uint8List> read({int max = 16384, int timeoutMs = 5000}) async =>
      await Usb._ch.invokeMethod<Uint8List>('read', {'h': h, 'max': max, 'timeout': timeoutMs}) ?? Uint8List(0);

  Future<void> close() => Usb._ch.invokeMethod('close', {'h': h});
}

/// IPP carried as HTTP/1.1 over a USB printer interface (IPP-USB, protocol 4).
class UsbIppTransport implements IppTransport {
  final String key;
  UsbPipe? _pipe;
  UsbIppTransport(this.key);

  @override
  String get printerUri => 'ipp://localhost/ipp/print';

  @override
  Future<IppMessage> send(Uint8List header, {Stream<List<int>>? doc, int docLength = 0, Duration timeout = const Duration(seconds: 20)}) async {
    final pipe = _pipe ??= await Usb.open(key, ippUsb: true);
    final len = header.length + docLength;
    await pipe.write(latin1.encode('POST /ipp/print HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/ipp\r\nContent-Length: $len\r\n\r\n'));
    await pipe.write(header);
    if (doc != null) {
      final buf = BytesBuilder(copy: false);
      await for (final c in doc) {
        buf.add(c);
        if (buf.length >= 256 * 1024) await pipe.write(buf.takeBytes());
      }
      if (buf.isNotEmpty) await pipe.write(buf.takeBytes());
    }
    return _readResponse(pipe, timeout);
  }

  Future<IppMessage> _readResponse(UsbPipe pipe, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    final all = BytesBuilder(copy: false);
    var data = Uint8List(0);
    int? headerEnd;
    int? contentLength;
    var chunked = false;
    while (DateTime.now().isBefore(deadline)) {
      final r = await pipe.read(max: 65536, timeoutMs: 2000);
      if (r.isNotEmpty) {
        all.add(r);
        data = all.toBytes();
      }
      if (headerEnd == null) {
        final s = latin1.decode(data, allowInvalid: true);
        final i = s.indexOf('\r\n\r\n');
        if (i >= 0) {
          headerEnd = i + 4;
          final head = s.substring(0, i).toLowerCase();
          final m = RegExp(r'content-length:\s*(\d+)').firstMatch(head);
          contentLength = m != null ? int.parse(m[1]!) : null;
          chunked = head.contains('transfer-encoding: chunked');
          if (head.startsWith('http/1.1 100')) {
            // 100 Continue: drop it and keep reading
            all.clear();
            all.add(data.sublist(headerEnd));
            data = all.toBytes();
            headerEnd = null;
            continue;
          }
        }
      }
      if (headerEnd != null) {
        final body = data.sublist(headerEnd);
        if (contentLength != null && body.length >= contentLength) {
          return IppMessage.decode(Uint8List.sublistView(body, 0, contentLength));
        }
        if (chunked) {
          final dec = _dechunk(body);
          if (dec != null) return IppMessage.decode(dec);
        }
      }
    }
    throw TimeoutException('USB printer did not answer');
  }

  static Uint8List? _dechunk(Uint8List b) {
    final out = BytesBuilder(copy: false);
    var p = 0;
    while (true) {
      final s = latin1.decode(b.sublist(p, p + 16 > b.length ? b.length : p + 16), allowInvalid: true);
      final e = s.indexOf('\r\n');
      if (e < 0) return null;
      final n = int.tryParse(s.substring(0, e).split(';').first.trim(), radix: 16);
      if (n == null) return null;
      p += e + 2;
      if (n == 0) return out.takeBytes();
      if (p + n + 2 > b.length) return null;
      out.add(b.sublist(p, p + n));
      p += n + 2;
    }
  }

  @override
  void close() {
    _pipe?.close();
    _pipe = null;
  }
}
