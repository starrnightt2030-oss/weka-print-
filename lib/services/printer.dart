/// Saved printer description and how to reach it.
library;

import '../core/ipp/ipp_client.dart';

enum Conn {
  ipp, // IPP over the network (http, port 631 usually)
  ipps, // IPP over TLS
  raw, // AppSocket / JetDirect port 9100
  usb, // USB OTG (Android)
  system, // printer installed in Windows, or the Android system print dialog
}

/// Page description language used for raw (9100 / USB) printing.
enum Lang { auto, pdf, postscript, pcl, pwg, urf }

class Printer {
  String id; // stable key: uuid, host, or usb serial
  String name;
  Conn conn;
  String host;
  int port;
  String path; // IPP resource path, e.g. /ipp/print
  Lang lang;
  bool color;
  bool duplex;
  String? deviceId; // IEEE 1284 device id (USB or IPP)
  String? usbKey; // Android USB device name
  int speedPpm; // used to split copies across printers
  PrinterCaps? caps; // last fetched capabilities (not persisted)
  String? lastError;
  bool online;

  Printer({
    required this.id,
    required this.name,
    required this.conn,
    this.host = '',
    this.port = 631,
    this.path = '/ipp/print',
    this.lang = Lang.auto,
    this.color = false,
    this.duplex = false,
    this.deviceId,
    this.usbKey,
    this.speedPpm = 20,
    this.caps,
    this.lastError,
    this.online = false,
  });

  String get uri => '${conn == Conn.ipps ? 'ipps' : 'ipp'}://$host:$port$path';

  String get subtitle {
    switch (conn) {
      case Conn.ipp:
      case Conn.ipps:
        return '$host · IPP';
      case Conn.raw:
        return '$host · منفذ $port';
      case Conn.usb:
        return 'وصلة USB';
      case Conn.system:
        return 'متعرّفة على الجهاز';
    }
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'conn': conn.name,
        'host': host,
        'port': port,
        'path': path,
        'lang': lang.name,
        'color': color,
        'duplex': duplex,
        'deviceId': deviceId,
        'usbKey': usbKey,
        'speed': speedPpm,
      };

  factory Printer.fromJson(Map<String, dynamic> j) => Printer(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        conn: Conn.values.firstWhere((c) => c.name == j['conn'], orElse: () => Conn.ipp),
        host: j['host'] as String? ?? '',
        port: (j['port'] as num?)?.toInt() ?? 631,
        path: j['path'] as String? ?? '/ipp/print',
        lang: Lang.values.firstWhere((c) => c.name == j['lang'], orElse: () => Lang.auto),
        color: j['color'] as bool? ?? false,
        duplex: j['duplex'] as bool? ?? false,
        deviceId: j['deviceId'] as String?,
        usbKey: j['usbKey'] as String?,
        speedPpm: (j['speed'] as num?)?.toInt() ?? 20,
      );
}

/// Parsed IEEE 1284 device ID, e.g. "MFG:HP;MDL:LaserJet M404;CMD:PJL,PCL,POSTSCRIPT,PDF;"
class DeviceId {
  final Map<String, String> f;
  DeviceId(String s)
      : f = {
          for (final p in s.split(';'))
            if (p.contains(':')) p.substring(0, p.indexOf(':')).trim().toUpperCase(): p.substring(p.indexOf(':') + 1).trim()
        };

  String get make => f['MFG'] ?? f['MANUFACTURER'] ?? '';
  String get model => f['MDL'] ?? f['MODEL'] ?? '';
  List<String> get commands =>
      (f['CMD'] ?? f['COMMAND SET'] ?? '').split(',').map((e) => e.trim().toUpperCase()).where((e) => e.isNotEmpty).toList();

  bool has(String c) => commands.any((x) => x == c || x.startsWith(c));

  /// Best language this device understands, or null for host-based (GDI) printers.
  Lang? get bestLang {
    // Raw links (USB classic / port 9100) handle page languages far more
    // reliably than raster streams, so those come first.
    if (has('PDF')) return Lang.pdf;
    if (has('POSTSCRIPT') || has('PS') || has('BR-SCRIPT') || has('KPDL')) return Lang.postscript;
    if (has('PCL') || has('PCLXL') || has('PCL6')) return Lang.pcl;
    if (has('PWG')) return Lang.pwg;
    if (has('URF')) return Lang.urf;
    return null;
  }

  /// Known proprietary host-based languages we cannot drive directly.
  String? get hostBased {
    for (final c in commands) {
      if (c.contains('CAPT')) return 'Canon CAPT';
      if (c.contains('ZJS') || c.contains('ZJSTREAM')) return 'HP ZjStream';
      if (c.contains('GDI') || c.contains('QPDL') || c.contains('SPL')) return 'GDI';
      if (c.contains('LIDIL')) return 'HP LIDIL';
      if (c.contains('XPS')) return 'XPS';
    }
    return null;
  }
}
