/// Finds printers on the local network: mDNS/DNS-SD first, then an optional
/// subnet scan of ports 631 (IPP) and 9100 (raw) for printers that hide.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nsd/nsd.dart' as nsd;

import '../core/ipp/ipp_client.dart';
import 'ipp_http.dart';
import 'printer.dart';

class Discovery {
  final void Function(Printer p) onFound;
  final List<nsd.Discovery> _active = [];
  Discovery(this.onFound);

  static const _types = ['_ipp._tcp', '_ipps._tcp', '_pdl-datastream._tcp'];

  Future<void> start() async {
    await stop();
    for (final t in _types) {
      try {
        final d = await nsd.startDiscovery(t, ipLookupType: nsd.IpLookupType.v4);
        d.addServiceListener((s, status) {
          if (status == nsd.ServiceStatus.found) _handle(s);
        });
        _active.add(d);
      } catch (_) {
        // mDNS not available on this network/device: the subnet scan still works.
      }
    }
  }

  Future<void> stop() async {
    for (final d in _active) {
      try {
        await nsd.stopDiscovery(d);
      } catch (_) {}
    }
    _active.clear();
  }

  static String? _txt(nsd.Service s, String k) {
    final v = s.txt?[k];
    if (v == null) return null;
    return utf8.decode(v, allowMalformed: true);
  }

  void _handle(nsd.Service s) {
    final addr = s.addresses?.where((a) => a.type == InternetAddressType.IPv4).firstOrNull?.address ?? s.host;
    if (addr == null || s.port == null) return;
    final type = s.type ?? '';
    final model = _txt(s, 'ty') ?? _txt(s, 'product')?.replaceAll(RegExp(r'[()]'), '') ?? s.name ?? addr;
    final uuid = _txt(s, 'UUID');
    if (type.startsWith('_pdl-datastream')) {
      onFound(Printer(id: 'raw:$addr', name: model, conn: Conn.raw, host: addr, port: s.port!, online: true));
      return;
    }
    final rp = _txt(s, 'rp') ?? 'ipp/print';
    final p = Printer(
      id: uuid != null ? 'uuid:${uuid.toLowerCase()}' : 'ipp:$addr',
      name: model,
      conn: type.startsWith('_ipps') ? Conn.ipps : Conn.ipp,
      host: addr,
      port: s.port!,
      path: '/${rp.replaceFirst(RegExp('^/'), '')}',
      color: _txt(s, 'Color') == 'T',
      duplex: _txt(s, 'Duplex') == 'T',
      online: true,
    );
    onFound(p);
  }

  /// Our own IPv4 addresses on private networks.
  static Future<List<InternetAddress>> localAddresses() async {
    final out = <InternetAddress>[];
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in i.addresses) {
        final b = a.rawAddress;
        final private = b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 192 && b[1] == 168);
        if (private) out.add(a);
      }
    }
    return out;
  }

  static Future<bool> _open(String host, int port, Duration t) async {
    try {
      final s = await Socket.connect(host, port, timeout: t);
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Scans every /24 we are on. Reports progress 0..1.
  static Future<void> scanSubnets({required void Function(Printer) onFound, void Function(double)? progress}) async {
    final addrs = await localAddresses();
    final hosts = <String>[];
    for (final a in addrs) {
      final b = a.rawAddress;
      for (var i = 1; i < 255; i++) {
        final h = '${b[0]}.${b[1]}.${b[2]}.$i';
        if (h != a.address) hosts.add(h);
      }
    }
    var done = 0;
    const t = Duration(milliseconds: 450);
    final queue = [...hosts];
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final h = queue.removeLast();
        final ipp = await _open(h, 631, t);
        final raw = await _open(h, 9100, t);
        if (ipp || raw) {
          final p = await probe(h, preferRaw: !ipp);
          if (p != null) onFound(p);
        }
        done++;
        progress?.call(done / hosts.length);
      }
    }

    await Future.wait(List.generate(48, (_) => worker()));
  }

  /// Identifies the printer at [host]: tries IPP on the usual paths, then raw 9100.
  static Future<Printer?> probe(String host, {int? port, bool preferRaw = false}) async {
    if (!preferRaw && (port == null || port != 9100)) {
      for (final tls in [false, true]) {
        for (final path in ['/ipp/print', '/ipp', '/ipp/printer', '/printer', '/']) {
          final t = HttpIppTransport(host, port: port ?? 631, path: path, tls: tls);
          try {
            final caps = await IppClient(t).getAttributes();
            final id = caps.uuid != null ? 'uuid:${caps.uuid!.replaceFirst('urn:uuid:', '').toLowerCase()}' : 'ipp:$host';
            return Printer(
              id: id,
              name: caps.makeModel.isNotEmpty ? caps.makeModel : caps.name,
              conn: tls ? Conn.ipps : Conn.ipp,
              host: host,
              port: port ?? 631,
              path: path,
              color: caps.color,
              duplex: caps.duplex,
              deviceId: caps.deviceId,
              caps: caps,
              online: true,
            );
          } catch (_) {
            // try next
          } finally {
            t.close();
          }
        }
      }
    }
    final rp = port ?? 9100;
    if (await _open(host, rp, const Duration(seconds: 2))) {
      final id = await pjlInfoId(host, rp);
      return Printer(
        id: 'raw:$host',
        name: id ?? 'طابعة على $host',
        conn: Conn.raw,
        host: host,
        port: rp,
        online: true,
      );
    }
    return null;
  }

  /// Asks a raw-port printer for its model with PJL (HP, Kyocera, Ricoh, Sharp, Konica, Canon iR, Xerox…).
  static Future<String?> pjlInfoId(String host, int port) async {
    Socket? s;
    try {
      s = await Socket.connect(host, port, timeout: const Duration(seconds: 2));
      s.add(latin1.encode('\x1B%-12345X@PJL INFO ID\r\n\x1B%-12345X'));
      await s.flush();
      final b = BytesBuilder();
      await for (final c in s.timeout(const Duration(seconds: 2), onTimeout: (sink) => sink.close())) {
        b.add(c);
        if (b.length > 4 && String.fromCharCodes(b.toBytes()).contains('\f')) break;
      }
      final txt = latin1.decode(b.toBytes(), allowInvalid: true);
      final m = RegExp(r'@PJL INFO ID\s*\r?\n\s*"?([^"\r\n]+)"?').firstMatch(txt);
      return m?.group(1)?.trim();
    } catch (_) {
      return null;
    } finally {
      s?.destroy();
    }
  }
}

