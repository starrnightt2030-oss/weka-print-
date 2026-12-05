/// App-wide state: printers, current document and settings, the queue, history and templates.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:printing/printing.dart' as pr;

import 'core/imposition.dart';
import 'core/ipp/ipp_client.dart';
import 'core/models.dart';
import 'services/discovery.dart';
import 'services/document.dart';
import 'services/engine.dart';
import 'services/printer.dart';
import 'services/store.dart';
import 'services/usb.dart';

class Prices {
  double mono; // per A4 side
  double color;
  double a3Factor;
  Prices({this.mono = 0.75, this.color = 3, this.a3Factor = 2});
  Map<String, Object> toJson() => {'mono': mono, 'color': color, 'a3': a3Factor};
  factory Prices.fromJson(Map<String, dynamic>? j) => Prices(
        mono: (j?['mono'] as num?)?.toDouble() ?? 0.75,
        color: (j?['color'] as num?)?.toDouble() ?? 3,
        a3Factor: (j?['a3'] as num?)?.toDouble() ?? 2,
      );
}

class Template {
  final String name;
  final PrintSettings s;
  Template(this.name, this.s);
  Map<String, Object> toJson() => {'name': name, 's': s.toJson()};
  factory Template.fromJson(Map<String, dynamic> j) =>
      Template(j['name'] as String, PrintSettings.fromJson((j['s'] as Map).cast<String, dynamic>()));
}

class JobPart {
  final Printer printer;
  final int copies;
  PartState state = PartState.waiting;
  double progress = 0;
  String? detail;
  final PrintEngine engine = PrintEngine();
  JobPart(this.printer, this.copies);
}

class Job {
  final String id;
  final SourceDoc doc;
  final PrintSettings s;
  final List<JobPart> parts;
  final DateTime created = DateTime.now();
  final int sheets; // physical sheets for all copies
  final int impressions;
  final double cost;
  Job(this.id, this.doc, this.s, this.parts, this.sheets, this.impressions, this.cost);

  bool get done => parts.every((p) => p.state == PartState.done);
  bool get failed => parts.any((p) => p.state == PartState.failed);
  bool get finished => parts.every((p) => p.state == PartState.done || p.state == PartState.failed || p.state == PartState.canceled);
  bool get active => parts.any((p) => p.state == PartState.preparing || p.state == PartState.sending || p.state == PartState.printing);
  double get progress => parts.isEmpty ? 0 : parts.map((p) => p.state == PartState.done ? 1.0 : p.progress * (p.state == PartState.printing ? 1 : 0.3)).reduce((a, b) => a + b) / parts.length;
  int get copies => parts.fold(0, (a, p) => a + p.copies);
}

class HistoryEntry {
  final String name;
  final String printer;
  final int sheets;
  final int copies;
  final double cost;
  final String status; // done | failed | canceled
  final String? error;
  final DateTime at;
  HistoryEntry(this.name, this.printer, this.sheets, this.copies, this.cost, this.status, this.error, this.at);
  Map<String, Object?> toJson() =>
      {'name': name, 'printer': printer, 'sheets': sheets, 'copies': copies, 'cost': cost, 'status': status, 'error': error, 'at': at.toIso8601String()};
  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
      j['name'] as String? ?? '',
      j['printer'] as String? ?? '',
      (j['sheets'] as num?)?.toInt() ?? 0,
      (j['copies'] as num?)?.toInt() ?? 1,
      (j['cost'] as num?)?.toDouble() ?? 0,
      j['status'] as String? ?? 'done',
      j['error'] as String?,
      DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now());
}

/// Estimate for the summary bar.
class Estimate {
  final int sheetsPerCopy, sheets, impressions;
  final double cost;
  const Estimate(this.sheetsPerCopy, this.sheets, this.impressions, this.cost);
}

class AppState extends ChangeNotifier {
  final Store store;
  AppState(this.store);

  final List<Printer> printers = [];
  Printer? selected;
  SourceDoc? doc;
  PrintSettings settings = PrintSettings();
  final List<Job> queue = [];
  final List<HistoryEntry> history = [];
  final List<Template> templates = [];
  Prices prices = Prices();
  bool searching = false;
  double scanProgress = -1; // -1: not scanning
  String? notice;
  Discovery? _disc;
  int _jobSeq = 0;
  final List<String> incomingFiles = []; // files received from customers (share sheet)

  // ---------------- startup / persistence ----------------

  Future<void> load() async {
    final ps = store.read('printers');
    if (ps is List) {
      printers.addAll(ps.whereType<Map>().map((e) => Printer.fromJson(e.cast<String, dynamic>())));
    }
    final sel = store.read('selected');
    selected = printers.where((p) => p.id == sel).firstOrNull ?? printers.firstOrNull;
    final st = store.read('settings');
    if (st is Map) settings = PrintSettings.fromJson(st.cast<String, dynamic>());
    settings.pageRange = '';
    final h = store.read('history');
    if (h is List) history.addAll(h.whereType<Map>().map((e) => HistoryEntry.fromJson(e.cast<String, dynamic>())));
    final t = store.read('templates');
    if (t is List) {
      templates.addAll(t.whereType<Map>().map((e) => Template.fromJson(e.cast<String, dynamic>())));
    } else {
      templates.addAll([
        Template('ملازم طلبة', PrintSettings(sides: Sides.longEdge, nUp: 2)),
        Template('كتيب A5', PrintSettings(booklet: true)),
        Template('صور ألوان', PrintSettings(color: ColorMode.color, quality: Quality.high)),
        Template('مستندات', PrintSettings()),
      ]);
    }
    final pr0 = store.read('prices');
    prices = Prices.fromJson(pr0 is Map ? pr0.cast<String, dynamic>() : null);
    notifyListeners();
    unawaited(refreshPrinters());
    if (Usb.supported) Usb.changes.listen((_) => refreshUsb());
  }

  void _savePrinters() {
    store.write('printers', printers.map((p) => p.toJson()).toList());
    store.write('selected', selected?.id);
  }

  void saveSettings() => store.write('settings', settings.toJson());
  void _saveHistory() => store.write('history', history.take(300).map((e) => e.toJson()).toList());
  void saveTemplates() => store.write('templates', templates.map((e) => e.toJson()).toList());
  void savePrices() {
    store.write('prices', prices.toJson());
    notifyListeners();
  }

  void touch() {
    saveSettings();
    notifyListeners();
  }

  // ---------------- printers ----------------

  void upsertPrinter(Printer p, {bool select = false}) {
    final i = printers.indexWhere((e) => e.id == p.id || (e.host.isNotEmpty && e.host == p.host && e.conn == p.conn));
    if (i >= 0) {
      final old = printers[i];
      p.speedPpm = old.speedPpm;
      if (old.lang != Lang.auto) p.lang = old.lang;
      p.caps ??= old.caps;
      p.deviceId ??= old.deviceId;
      // A printer found by IPP is better than the same host on raw 9100.
      if (old.conn == Conn.ipp && p.conn == Conn.raw) {
        old.online = true;
        notifyListeners();
        return;
      }
      printers[i] = p;
      if (selected?.id == old.id) selected = p;
    } else {
      final dup = printers.indexWhere((e) => e.host.isNotEmpty && e.host == p.host);
      if (dup >= 0 && printers[dup].conn == Conn.raw && p.conn != Conn.raw) {
        printers[dup] = p;
      } else if (dup >= 0 && p.conn == Conn.raw) {
        printers[dup].online = true;
        notifyListeners();
        return;
      } else {
        printers.add(p);
      }
    }
    if (select || selected == null) selected = p;
    _savePrinters();
    notifyListeners();
  }

  void removePrinter(Printer p) {
    printers.remove(p);
    if (selected == p) selected = printers.firstOrNull;
    _savePrinters();
    notifyListeners();
  }

  void select(Printer p) {
    selected = p;
    _savePrinters();
    notifyListeners();
    unawaited(refreshCaps(p));
  }

  Future<void> refreshPrinters() async {
    searching = true;
    notifyListeners();
    for (final p in printers) {
      p.online = false;
    }
    _disc ??= Discovery((p) => upsertPrinter(p));
    await _disc!.start();
    await refreshUsb();
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) await _systemPrinters();
    // Check saved network printers directly too (mDNS can be blocked on shop routers).
    await Future.wait(printers.where((p) => p.conn == Conn.ipp || p.conn == Conn.ipps).map(refreshCaps));
    await Future.wait(printers.where((p) => p.conn == Conn.raw).map((p) async {
      try {
        final s = await Socket.connect(p.host, p.port, timeout: const Duration(seconds: 2));
        s.destroy();
        p.online = true;
      } catch (_) {}
    }));
    Timer(const Duration(seconds: 6), () {
      searching = false;
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> refreshCaps(Printer p) async {
    if (p.conn != Conn.ipp && p.conn != Conn.ipps) return;
    final probe = await Discovery.probe(p.host, port: p.port);
    if (probe != null && probe.caps != null) {
      p.caps = probe.caps;
      p.online = true;
      p.color = probe.caps!.color;
      p.duplex = probe.caps!.duplex;
      p.path = probe.path;
      p.conn = probe.conn;
      p.lastError = null;
    } else {
      p.online = false;
    }
    notifyListeners();
  }

  Future<void> refreshUsb() async {
    if (!Usb.supported) return;
    try {
      final list = await Usb.list();
      for (final d in list) {
        String? id;
        if (d.permission) id = await Usb.deviceId(d.key);
        final did = id != null ? DeviceId(id) : null;
        final name = did != null && did.model.isNotEmpty ? '${did.make} ${did.model}'.trim() : d.name;
        upsertPrinter(Printer(
          id: d.stableId,
          name: name,
          conn: Conn.usb,
          usbKey: d.key,
          deviceId: id,
          color: did?.has('URF') == true || did?.has('PWG') == true,
          duplex: false,
          online: true,
        ));
      }
      for (final p in printers.where((p) => p.conn == Conn.usb)) {
        p.online = list.any((d) => d.key == p.usbKey || d.stableId == p.id);
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _systemPrinters() async {
    try {
      final list = await pr.Printing.listPrinters();
      for (final s in list) {
        upsertPrinter(Printer(id: 'sys:${s.url}', name: s.name, conn: Conn.system, host: s.url, online: s.isAvailable));
      }
    } catch (_) {}
  }

  Future<void> deepScan() async {
    scanProgress = 0;
    notifyListeners();
    await Discovery.scanSubnets(
      onFound: (p) => upsertPrinter(p),
      progress: (v) {
        scanProgress = v;
        notifyListeners();
      },
    );
    scanProgress = -1;
    notifyListeners();
  }

  /// Adds a printer by IP. [mode]: 0 auto, 1 IPP only, 2 port 9100.
  Future<Printer?> addByIp(String ip, int mode) async {
    final host = ip.trim();
    if (host.isEmpty) return null;
    Printer? p;
    if (mode == 2) {
      p = await Discovery.probe(host, port: 9100, preferRaw: true);
    } else {
      p = await Discovery.probe(host);
      if (p == null && mode == 0) p = await Discovery.probe(host, port: 9100, preferRaw: true);
    }
    if (p != null) upsertPrinter(p, select: true);
    return p;
  }

  /// Fallback that always works on Android: the system print dialog (Mopria / brand plug-ins).
  Printer get systemDialog => Printer(id: 'sys:dialog', name: 'خدمة الطباعة في الموبايل', conn: Conn.system);

  // ---------------- document ----------------

  void setDoc(SourceDoc d) {
    doc?.dispose();
    doc = d;
    settings.pageRange = '';
    notifyListeners();
  }

  /// Opens files shared from other apps: several images become one document.
  Future<void> openShared(List<String> paths) async {
    try {
      if (paths.length == 1) {
        await openPath(paths.first);
      } else {
        final bytes = <Uint8List>[];
        for (final p in paths) {
          bytes.add(await File(p).readAsBytes());
        }
        if (bytes.every(SourceDoc.isImage)) {
          setDoc(SourceDoc.fromImages('${paths.length} صور', bytes, origin: 'share'));
        } else {
          await openPath(paths.first);
        }
      }
      notice = 'وصل ملف جديد: ${doc?.name ?? ''}';
    } catch (e) {
      notice = e is FormatException ? e.message : 'مش قادر أفتح الملف';
    }
    notifyListeners();
  }

  Future<void> openPath(String path) async {
    final d = await SourceDoc.fromFile(path);
    setDoc(d);
  }

  Future<SourceDoc> openLink(String text) async {
    var url = text.trim();
    if (!url.startsWith('http')) url = 'https://$url';
    var uri = Uri.parse(url);
    // Google Drive share links -> direct download.
    final drive = RegExp(r'drive\.google\.com/(?:file/d/|open\?id=|uc\?id=)([\w-]+)').firstMatch(url);
    if (drive != null) uri = Uri.parse('https://drive.google.com/uc?export=download&id=${drive[1]}');
    var res = await http.get(uri, headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android 14) Printivo'}).timeout(const Duration(seconds: 40));
    var bytes = res.bodyBytes;
    var name = uri.pathSegments.isNotEmpty ? Uri.decodeComponent(uri.pathSegments.last) : 'ملف من لينك';
    if (!SourceDoc.isPdf(bytes) && !SourceDoc.isImage(bytes)) {
      // An HTML page (Facebook post, Drive confirm page…): look for the real file.
      final html = String.fromCharCodes(bytes.take(400000));
      final m = RegExp(r'''<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)''').firstMatch(html) ??
          RegExp(r'''href=["']([^"']+\.pdf[^"']*)["']''').firstMatch(html) ??
          RegExp(r'''href=["'](/uc\?export=download[^"']+)["']''').firstMatch(html);
      if (m == null) throw const FormatException('مش لاقي ملف PDF أو صورة في اللينك ده');
      var next = m[1]!.replaceAll('&amp;', '&');
      if (next.startsWith('/')) next = '${uri.scheme}://${uri.host}$next';
      res = await http.get(Uri.parse(next), headers: {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 40));
      bytes = res.bodyBytes;
      name = 'ملف من لينك';
    }
    final d = SourceDoc.fromBytes(name, Uint8List.fromList(bytes), origin: 'link');
    setDoc(d);
    return d;
  }

  // ---------------- estimates ----------------

  Layout? layoutFor(SourceDoc d, PrintSettings s) {
    try {
      return Imposer(s, d.sizes, margin: selected?.caps?.marginPt ?? 11.34).build();
    } catch (_) {
      return null;
    }
  }

  Estimate estimate(SourceDoc? d, PrintSettings s, {int? copies}) {
    if (d == null) return const Estimate(0, 0, 0, 0);
    final l = layoutFor(d, s);
    if (l == null) return const Estimate(0, 0, 0, 0);
    final c = copies ?? s.copies;
    final per = l.sheetsPerCopy;
    final imp = l.impressionsPerCopy * c;
    final factor = s.paper.w * s.paper.h > PaperSize.a4.w * PaperSize.a4.h * 1.5 ? prices.a3Factor : 1.0;
    final price = (s.color == ColorMode.color ? prices.color : prices.mono) * factor;
    return Estimate(per, per * c, imp, imp * price);
  }

  // ---------------- queue ----------------

  /// Splits [copies] over [ps] by their speed.
  static List<int> split(int copies, List<Printer> ps) {
    final total = ps.fold<int>(0, (a, p) => a + math.max(1, p.speedPpm));
    final out = ps.map((p) => copies * math.max(1, p.speedPpm) ~/ total).toList();
    var rest = copies - out.fold<int>(0, (a, b) => a + b);
    for (var i = 0; rest > 0; i = (i + 1) % out.length, rest--) {
      out[i]++;
    }
    return out;
  }

  Job addJob({List<Printer>? on, bool evenly = false}) {
    final d = doc!;
    final s = settings.copy();
    final targets = on ?? [selected ?? systemDialog];
    final counts = evenly
        ? split(s.copies, targets.map((p) => Printer(id: p.id, name: p.name, conn: p.conn, speedPpm: 1)).toList())
        : split(s.copies, targets);
    final parts = <JobPart>[
      for (var i = 0; i < targets.length; i++)
        if (counts[i] > 0) JobPart(targets[i], counts[i])
    ];
    final e = estimate(d, s);
    final job = Job('j${++_jobSeq}', d, s, parts, e.sheets, e.impressions, e.cost);
    queue.add(job);
    notifyListeners();
    return job;
  }

  Future<void> runJob(Job job) async {
    await Future.wait(job.parts.where((p) => p.state == PartState.waiting || p.state == PartState.failed).map((part) => _runPart(job, part)));
    _record(job);
  }

  Future<void> runAll() async {
    // Jobs on the same printer run one after another; different printers in parallel.
    final byPrinter = <String, List<(Job, JobPart)>>{};
    for (final j in queue) {
      for (final p in j.parts.where((p) => p.state == PartState.waiting)) {
        byPrinter.putIfAbsent(p.printer.id, () => []).add((j, p));
      }
    }
    await Future.wait(byPrinter.values.map((list) async {
      for (final (j, p) in list) {
        await _runPart(j, p);
        if (j.finished) _record(j);
      }
    }));
  }

  Future<void> _runPart(Job job, JobPart part) async {
    part.state = PartState.preparing;
    part.progress = 0;
    part.detail = null;
    notifyListeners();
    try {
      await part.engine.run(
        doc: job.doc,
        s: job.s,
        printer: part.printer,
        copies: part.copies,
        jobName: job.doc.name,
        onProgress: (st, p, detail) {
          part.state = st;
          part.progress = p;
          part.detail = detail;
          notifyListeners();
        },
      );
      part.state = PartState.done;
      part.progress = 1;
    } catch (e) {
      part.state = part.state == PartState.canceled ? PartState.canceled : PartState.failed;
      part.detail = e is PrintFailure ? e.message : 'حصلت مشكلة: $e';
      part.printer.lastError = part.detail;
    }
    notifyListeners();
  }

  Future<void> cancelJob(Job job) async {
    for (final p in job.parts) {
      if (!job.finished) {
        p.state = PartState.canceled;
        await p.engine.cancel();
      }
    }
    queue.remove(job);
    history.insert(0, HistoryEntry(job.doc.name, job.parts.map((p) => p.printer.name).join('، '), job.sheets, job.copies, 0, 'canceled', null, DateTime.now()));
    _saveHistory();
    notifyListeners();
  }

  void removeJob(Job job) {
    queue.remove(job);
    notifyListeners();
  }

  void _record(Job job) {
    if (!job.finished) return;
    final status = job.done ? 'done' : (job.failed ? 'failed' : 'canceled');
    history.insert(
        0,
        HistoryEntry(job.doc.name, job.parts.map((p) => p.printer.name).join('، '), job.sheets, job.copies, job.done ? job.cost : 0, status,
            job.parts.map((p) => p.detail).whereType<String>().where((d) => job.failed).firstOrNull, DateTime.now()));
    _saveHistory();
    if (job.done) queue.remove(job);
    notifyListeners();
  }

  // ---------------- templates ----------------

  void applyTemplate(Template t) {
    final copies = settings.copies;
    settings = t.s.copy()..copies = copies;
    touch();
  }

  void addTemplate(String name) {
    templates.add(Template(name, settings.copy()..pageRange = ''));
    saveTemplates();
    notifyListeners();
  }

  void deleteTemplate(Template t) {
    templates.remove(t);
    saveTemplates();
    notifyListeners();
  }

  // ---------------- today ----------------

  ({int sheets, int jobs, double money}) get today {
    final now = DateTime.now();
    final t = history.where((h) => h.status == 'done' && h.at.year == now.year && h.at.month == now.month && h.at.day == now.day);
    return (sheets: t.fold(0, (a, h) => a + h.sheets), jobs: t.length, money: t.fold(0.0, (a, h) => a + h.cost));
  }

  String statusLine(Printer p) {
    final c = p.caps;
    if (!p.online) return 'مش متصلة';
    if (c == null) return 'جاهزة';
    final r = c.stateReasons.where((r) => !r.endsWith('-report')).map(reasonText).toList();
    if (r.isNotEmpty) return r.first;
    return switch (c.state) { 4 => 'بتطبع', 5 => 'متوقفة', _ => 'جاهزة' };
  }

  bool isWarning(Printer p) {
    final c = p.caps;
    if (!p.online) return true;
    if (c == null) return false;
    return c.state == 5 || c.stateReasons.any((r) => r.endsWith('-error') || r.contains('jam') || r.contains('empty') || r.contains('open'));
  }

  MarkerLevel? lowestMarker(Printer p) {
    final m = p.caps?.markers.where((m) => m.level >= 0).toList() ?? [];
    if (m.isEmpty) return null;
    m.sort((a, b) => a.level.compareTo(b.level));
    return m.first;
  }
}
