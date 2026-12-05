/// Turns a document + settings into bytes a specific printer understands, and sends them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart' as pr;

import '../core/imposition.dart';
import '../core/ipp/ipp.dart';
import '../core/ipp/ipp_client.dart';
import '../core/models.dart';
import '../core/raster/encoders.dart';
import 'document.dart';
import 'ipp_http.dart';
import 'printer.dart';
import 'usb.dart';

enum PartState { waiting, preparing, sending, printing, done, failed, canceled }

class PrintFailure implements Exception {
  final String message; // Arabic, shown to the user
  PrintFailure(this.message);
  @override
  String toString() => message;
}

/// Progress callback: state, 0..1, optional Arabic detail.
typedef OnProgress = void Function(PartState state, double progress, String? detail);

class PrintEngine {
  bool _cancel = false;
  int? _ippJob;
  IppClient? _client;

  Future<void> cancel() async {
    _cancel = true;
    final c = _client, j = _ippJob;
    if (c != null && j != null) {
      try {
        await c.cancel(j);
      } catch (_) {}
    }
  }

  void _check() {
    if (_cancel) throw PrintFailure('اتلغى');
  }

  /// Order of sheet sides for [copies] when the printer can't make copies itself.
  static List<int> sideOrder(Layout l, int copies, bool collate) {
    final n = l.sides.length;
    if (copies <= 1) return List.generate(n, (i) => i);
    if (collate) return [for (var c = 0; c < copies; c++) ...List.generate(n, (i) => i)];
    if (l.duplex == Sides.one) return [for (var i = 0; i < n; i++) ...List.filled(copies, i)];
    return [
      for (var i = 0; i < n; i += 2)
        for (var c = 0; c < copies; c++) ...[i, i + 1]
    ];
  }

  static Future<File> _tmp(String ext) async {
    final d = await getTemporaryDirectory();
    return File('${d.path}/weka_${DateTime.now().microsecondsSinceEpoch}.$ext');
  }

  Future<void> run({
    required SourceDoc doc,
    required PrintSettings s,
    required Printer printer,
    required int copies,
    required String jobName,
    required OnProgress onProgress,
  }) async {
    _cancel = false;
    onProgress(PartState.preparing, 0, null);
    switch (printer.conn) {
      case Conn.ipp:
      case Conn.ipps:
        final t = HttpIppTransport(printer.host, port: printer.port, path: printer.path, tls: printer.conn == Conn.ipps);
        try {
          await _viaIpp(t, doc, s, printer, copies, jobName, onProgress);
        } finally {
          t.close();
        }
      case Conn.usb:
        await _viaUsb(doc, s, printer, copies, jobName, onProgress);
      case Conn.raw:
        await _viaRaw(doc, s, printer, copies, jobName, onProgress, (bytes) async {
          final sock = await Socket.connect(printer.host, printer.port, timeout: const Duration(seconds: 8));
          return _SocketOut(sock);
        });
      case Conn.system:
        await _viaSystem(doc, s, printer, copies, jobName, onProgress);
    }
  }

  // ---------------- IPP ----------------

  Future<void> _viaIpp(IppTransport t, SourceDoc doc, PrintSettings s, Printer printer, int copies, String jobName, OnProgress onProgress) async {
    final client = _client = IppClient(t);
    PrinterCaps caps;
    try {
      caps = await client.getAttributes();
    } on SocketException {
      throw PrintFailure('الطابعة مش بترد. اتأكد إنها شغالة وعلى نفس الواي فاي');
    } on TimeoutException {
      throw PrintFailure('الطابعة مش بترد. اتأكد إنها شغالة وعلى نفس الواي فاي');
    } on HttpException {
      throw PrintFailure('الطابعة رفضت الاتصال. جرّب تضيفها تاني من شاشة الطابعات');
    }
    printer.caps = caps;
    if (!caps.acceptingJobs || caps.state == 5) {
      final why = caps.stateReasons.map(reasonText).join('، ');
      throw PrintFailure(why.isEmpty ? 'الطابعة متوقفة ومش بتستقبل شغل' : 'الطابعة متوقفة: $why');
    }
    final layout = Imposer(s, doc.sizes, margin: caps.marginPt).build();
    if (layout.sides.isEmpty) throw PrintFailure('مفيش صفحات مختارة للطباعة');
    final f = caps.formats;
    final want = printer.lang;
    String format;
    if ((want == Lang.auto || want == Lang.pdf) && f.contains('application/pdf')) {
      format = 'application/pdf';
    } else if ((want == Lang.auto || want == Lang.pwg) && f.contains('image/pwg-raster')) {
      format = 'image/pwg-raster';
    } else if ((want == Lang.auto || want == Lang.urf) && f.contains('image/urf')) {
      format = 'image/urf';
    } else if ((want == Lang.auto || want == Lang.postscript) && f.contains('application/postscript')) {
      format = 'application/postscript';
    } else if ((want == Lang.auto || want == Lang.pcl) && f.contains('application/vnd.hp-pcl')) {
      format = 'application/vnd.hp-pcl';
    } else if (f.contains('application/pdf')) {
      format = 'application/pdf';
    } else if (f.contains('application/octet-stream') || f.isEmpty) {
      format = 'application/pdf';
    } else {
      throw PrintFailure('الطابعة دي مش بتقبل أي صيغة يقدر التطبيق يبعتها (${f.join(', ')})');
    }

    final printerCopies = caps.maxCopies >= copies && format != 'application/vnd.hp-pcl';
    final order = sideOrder(layout, printerCopies ? 1 : copies, s.collate);
    final gray = s.color == ColorMode.mono || !caps.color;
    final file = await _tmp('bin');
    try {
      await _build(file, format, doc, layout, order, s, caps: caps, gray: gray, copies: printerCopies ? copies : 1, onProgress: onProgress);
      _check();
      final len = await file.length();
      onProgress(PartState.sending, 0, null);
      var sent = 0;
      final stream = file.openRead().map((c) {
        sent += c.length;
        onProgress(PartState.sending, sent / len, null);
        return c;
      });
      int jobId;
      try {
        jobId = await client.printJob(
            doc: stream, length: len, format: format, jobName: jobName, settings: s, caps: caps, copies: printerCopies ? copies : 1);
      } on IppException catch (e) {
        if (e.status == 0x040B || e.status == 0x0400) {
          // Some printers reject an option: retry with the bare minimum.
          final plain = PrintSettings(paper: s.paper, copies: 1);
          final len2 = await file.length();
          jobId = await client.printJob(
              doc: file.openRead(), length: len2, format: format, jobName: jobName, settings: plain, caps: PrinterCaps({}), copies: 1);
        } else {
          throw PrintFailure('الطابعة رفضت الشغل: ${ippStatusText(e.status)}');
        }
      }
      _ippJob = jobId;
      await _track(client, jobId, layout.impressionsPerCopy * copies, onProgress);
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> _track(IppClient c, int jobId, int expected, OnProgress onProgress) async {
    onProgress(PartState.printing, 0, null);
    if (jobId == 0) {
      onProgress(PartState.done, 1, null);
      return;
    }
    final start = DateTime.now();
    var errors = 0;
    while (true) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (_cancel) throw PrintFailure('اتلغى');
      IppJobStatus st;
      try {
        st = await c.jobStatus(jobId);
        errors = 0;
      } catch (_) {
        if (++errors > 5) {
          // The printer accepted the job; it just stopped answering status queries.
          onProgress(PartState.done, 1, 'اتبعت للطابعة');
          return;
        }
        continue;
      }
      final p = expected > 0 ? math.min(1.0, st.impressionsCompleted / expected) : 0.0;
      final why = st.reasons.where((r) => r != 'none' && !r.startsWith('job-')).map(reasonText).join('، ');
      if (st.state == 9) {
        onProgress(PartState.done, 1, null);
        return;
      }
      if (st.failed) throw PrintFailure(why.isEmpty ? 'الطابعة لغت الشغل' : why);
      onProgress(PartState.printing, p, st.state == 6 ? (why.isEmpty ? 'الطابعة واقفة' : why) : null);
      if (DateTime.now().difference(start) > const Duration(hours: 2)) return;
    }
  }

  // ---------------- building the document ----------------

  static int _pickDpi(List<int> available, Quality q, PaperSize paper, int channels) {
    final av = available.isEmpty ? [300] : ([...available]..sort());
    int target = switch (q) { Quality.draft => 150, Quality.normal => 300, Quality.high => 600 };
    var dpi = av.firstWhere((d) => d >= target, orElse: () => av.last);
    if (q == Quality.draft) dpi = av.first;
    // Keep one rendered side under ~70 MB.
    while (paper.w / 72 * dpi * paper.h / 72 * dpi * channels > 70e6) {
      final lower = av.where((d) => d < dpi);
      if (lower.isEmpty) {
        dpi = dpi ~/ 2;
        break;
      }
      dpi = lower.last;
    }
    return dpi;
  }

  Future<void> _build(File file, String format, SourceDoc doc, Layout layout, List<int> order, PrintSettings s,
      {PrinterCaps? caps, required bool gray, required int copies, required OnProgress onProgress, bool pjl = false}) async {
    if (format == 'application/pdf') {
      var pdf = doc.impose(layout, only: order);
      if (pjl) {
        final b = BytesBuilder(copy: false)
          ..add(latin1.encode(pjlHeader(language: 'PDF', copies: copies, sides: layout.duplex, collate: s.collate)))
          ..add(pdf)
          ..add(latin1.encode(pjlFooter()));
        pdf = b.takeBytes();
      }
      await file.writeAsBytes(pdf, flush: true);
      return;
    }
    // Raster formats: impose to PDF, then render each side.
    final unique = order.toSet().toList()..sort();
    final imposed = doc.impose(layout, only: unique);
    final index = {for (var i = 0; i < unique.length; i++) unique[i]: i};
    final r = await Rasterizer.open(imposed);
    final sink = file.openWrite();
    void w(List<int> b) => sink.add(b);
    try {
      final ch = gray ? 1 : 3;
      switch (format) {
        case 'image/pwg-raster':
          final types = caps?.pwgTypes ?? const [];
          final useGray = gray || !(types.contains('srgb_8') || types.contains('rgb_8'));
          final res = caps?.pwgResolutions.map((e) => e.x).toList() ?? [300];
          final dpi = _pickDpi(res, s.quality, s.paper, useGray ? 1 : 3);
          final wr = PwgRasterWriter(w, paper: s.paper, sides: layout.duplex, sheetBack: caps?.pwgSheetBack ?? 'normal', totalPages: order.length, quality: s.quality);
          for (var k = 0; k < order.length; k++) {
            _check();
            final page = await r.render(index[order[k]]!, dpi: dpi, gray: useGray);
            wr.page(page, back: layout.duplex != Sides.one && order[k].isOdd);
            onProgress(PartState.preparing, (k + 1) / order.length, null);
          }
        case 'image/urf':
          final urf = caps?.urf ?? const [];
          final rs = urf.firstWhere((e) => e.startsWith('RS'), orElse: () => 'RS300').substring(2).split('-').map(int.tryParse).whereType<int>().toList();
          final useGray = gray || !urf.any((e) => e.startsWith('SRGB'));
          final dpi = _pickDpi(rs, s.quality, s.paper, useGray ? 1 : 3);
          final wr = UrfWriter(w, totalPages: order.length, sides: layout.duplex, sheetBack: UrfWriter.sheetBackFromUrf(urf), quality: s.quality);
          for (var k = 0; k < order.length; k++) {
            _check();
            final page = await r.render(index[order[k]]!, dpi: dpi, gray: useGray);
            wr.page(page, back: layout.duplex != Sides.one && order[k].isOdd);
            onProgress(PartState.preparing, (k + 1) / order.length, null);
          }
        case 'application/postscript':
          final dpi = _pickDpi([200, 300], s.quality, s.paper, ch);
          final wr = PostScriptWriter(w, paper: s.paper, copies: copies, sides: layout.duplex, collate: s.collate, totalPages: order.length, pjl: pjl);
          for (var k = 0; k < order.length; k++) {
            _check();
            wr.page(await r.render(index[order[k]]!, dpi: dpi, gray: gray));
            onProgress(PartState.preparing, (k + 1) / order.length, null);
          }
          wr.end(pjl: pjl);
        case 'application/vnd.hp-pcl':
          final dpi = s.quality == Quality.high ? 600 : 300;
          final wr = PclWriter(w, paper: s.paper, dpi: dpi, copies: copies, sides: layout.duplex, collate: s.collate);
          for (var k = 0; k < order.length; k++) {
            _check();
            wr.page(await r.render(index[order[k]]!, dpi: dpi, gray: true));
            onProgress(PartState.preparing, (k + 1) / order.length, null);
          }
          wr.end();
        default:
          throw PrintFailure('صيغة مش مدعومة: $format');
      }
    } finally {
      await sink.close();
      r.dispose();
    }
  }

  // ---------------- raw (port 9100) and classic USB ----------------

  static Lang resolveLang(Printer p, PrintSettings s) {
    if (p.lang != Lang.auto) return p.lang;
    if (p.deviceId != null) {
      final d = DeviceId(p.deviceId!);
      final best = d.bestLang;
      if (best != null) {
        // Prefer PostScript for color when the printer has it; PCL output here is monochrome.
        if (best == Lang.pcl && s.color == ColorMode.color && d.has('POSTSCRIPT')) return Lang.postscript;
        return best;
      }
    }
    return s.color == ColorMode.color ? Lang.postscript : Lang.pcl;
  }

  Future<void> _viaRaw(SourceDoc doc, PrintSettings s, Printer printer, int copies, String jobName, OnProgress onProgress,
      Future<_Out> Function(int bytes) open) async {
    if (printer.deviceId != null) {
      final hb = DeviceId(printer.deviceId!).hostBased;
      if (hb != null && DeviceId(printer.deviceId!).bestLang == null) {
        throw PrintFailure('الطابعة دي بتشتغل بلغة مغلقة ($hb) ومحتاجة تعريف خاص بيها على الكمبيوتر. اطبع عليها من نسخة الكمبيوتر، أو وصّلها بالشبكة لو فيها واي فاي');
      }
    }
    final lang = resolveLang(printer, s);
    final layout = Imposer(s, doc.sizes).build();
    if (layout.sides.isEmpty) throw PrintFailure('مفيش صفحات مختارة للطباعة');
    // PJL / setpagedevice copies are honoured by most lasers; replicate otherwise.
    final langCopies = lang == Lang.pdf || lang == Lang.postscript;
    final order = sideOrder(layout, langCopies ? 1 : copies, s.collate);
    final format = switch (lang) {
      Lang.pdf => 'application/pdf',
      Lang.postscript => 'application/postscript',
      Lang.pwg => 'image/pwg-raster',
      Lang.urf => 'image/urf',
      _ => 'application/vnd.hp-pcl',
    };
    final gray = s.color == ColorMode.mono || !printer.color && lang == Lang.pcl;
    final file = await _tmp('prn');
    try {
      await _build(file, format, doc, layout, order, s,
          gray: gray, copies: langCopies ? copies : 1, onProgress: onProgress, pjl: lang == Lang.pdf || lang == Lang.postscript);
      _check();
      final len = await file.length();
      onProgress(PartState.sending, 0, null);
      final out = await open(len);
      try {
        var sent = 0;
        await for (final c in file.openRead()) {
          _check();
          await out.add(c);
          sent += c.length;
          onProgress(PartState.sending, sent / len, null);
        }
      } finally {
        await out.close();
      }
      onProgress(PartState.done, 1, 'اتبعت للطابعة');
    } on SocketException {
      throw PrintFailure('مش قادر أوصل للطابعة على ${printer.host}:${printer.port}');
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> _viaUsb(SourceDoc doc, PrintSettings s, Printer printer, int copies, String jobName, OnProgress onProgress) async {
    final devs = await Usb.list();
    final d = devs.where((e) => e.key == printer.usbKey || e.stableId == printer.id).firstOrNull ?? devs.firstOrNull;
    if (d == null) throw PrintFailure('الطابعة مش متوصلة. اتأكد من وصلة الـ OTG وإن الطابعة شغالة');
    if (!await Usb.requestPermission(d.key)) throw PrintFailure('لازم توافق على إذن الوصول للطابعة');
    printer.usbKey = d.key;
    printer.deviceId ??= await Usb.deviceId(d.key);
    if (d.ippUsb) {
      final t = UsbIppTransport(d.key);
      try {
        await _viaIpp(t, doc, s, printer, copies, jobName, onProgress);
        return;
      } catch (e) {
        if (e is PrintFailure) rethrow;
        // fall back to the classic interface
      } finally {
        t.close();
      }
    }
    await _viaRaw(doc, s, printer, copies, jobName, onProgress, (_) async => _UsbOut(await Usb.open(d.key, ippUsb: false)));
  }

  // ---------------- OS printing (Windows drivers, Android print services) ----------------

  Future<void> _viaSystem(SourceDoc doc, PrintSettings s, Printer printer, int copies, String jobName, OnProgress onProgress) async {
    final layout = Imposer(s, doc.sizes).build();
    if (layout.sides.isEmpty) throw PrintFailure('مفيش صفحات مختارة للطباعة');
    final pdf = doc.impose(layout, only: sideOrder(layout, copies, s.collate));
    onProgress(PartState.sending, 0.5, null);
    bool ok;
    if (Platform.isWindows && printer.host.isNotEmpty) {
      ok = await pr.Printing.directPrintPdf(
        printer: pr.Printer(url: printer.host, name: printer.name),
        name: jobName,
        onLayout: (_) async => pdf,
        usePrinterSettings: true,
      );
    } else {
      ok = await pr.Printing.layoutPdf(name: jobName, onLayout: (_) async => pdf, usePrinterSettings: true);
    }
    if (!ok) throw PrintFailure('اتلغت من شاشة الطباعة');
    onProgress(PartState.done, 1, null);
  }
}

abstract class _Out {
  Future<void> add(List<int> b);
  Future<void> close();
}

class _SocketOut implements _Out {
  final Socket s;
  _SocketOut(this.s);
  @override
  Future<void> add(List<int> b) async {
    s.add(b);
    await s.flush();
  }

  @override
  Future<void> close() async {
    await s.flush();
    await s.close();
    s.destroy();
  }
}

class _UsbOut implements _Out {
  final UsbPipe p;
  _UsbOut(this.p);
  @override
  Future<void> add(List<int> b) => p.write(b);
  @override
  Future<void> close() => p.close();
}
