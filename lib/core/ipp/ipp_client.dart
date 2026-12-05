/// IPP client: printer capabilities, job submission and job tracking.
/// Works over any [IppTransport]: HTTP on the network, or HTTP over USB (IPP-USB).
library;

import 'dart:async';
import 'dart:typed_data';

import '../models.dart';
import 'ipp.dart';

/// Sends one IPP request (header + optional document bytes) and returns the decoded response.
abstract class IppTransport {
  /// [docLength] and [doc] describe the document appended after the IPP header.
  Future<IppMessage> send(Uint8List header, {Stream<List<int>>? doc, int docLength = 0, Duration timeout});
  String get printerUri;
  void close() {}
}

class MarkerLevel {
  final String name;
  final String color; // #RRGGBB or 'none'
  final int level; // 0-100, -1 unknown, -2 unknown, -3 'some remaining'
  final String type;
  const MarkerLevel(this.name, this.color, this.level, this.type);
}

/// What a printer reported about itself.
class PrinterCaps {
  final Map<String, IppAttr> raw;
  PrinterCaps(this.raw);

  List<String> _s(String n) => raw[n]?.strings ?? const [];
  int? _i(String n) => raw[n]?.integer;

  String get makeModel => raw['printer-make-and-model']?.string ?? raw['printer-name']?.string ?? '';
  String get name => raw['printer-info']?.string ?? raw['printer-name']?.string ?? makeModel;
  String? get uuid => raw['printer-uuid']?.string;
  String? get deviceId => raw['printer-device-id']?.string;
  int get state => _i('printer-state') ?? 3; // 3 idle, 4 processing, 5 stopped
  List<String> get stateReasons => _s('printer-state-reasons').where((r) => r != 'none').toList();
  String? get stateMessage => raw['printer-state-message']?.string;
  List<String> get formats => _s('document-format-supported').map((f) => f.toLowerCase()).toList();
  bool get acceptingJobs => raw['printer-is-accepting-jobs']?.value != false;

  bool get color {
    final m = _s('print-color-mode-supported');
    if (m.isNotEmpty) return m.contains('color');
    return raw['color-supported']?.value == true;
  }

  bool get duplex => _s('sides-supported').any((s) => s.startsWith('two-sided'));
  List<String> get sides => _s('sides-supported');
  List<String> get media => <String>{..._s('media-supported'), ..._s('media-ready')}.toList();
  List<String> get mediaReady => _s('media-ready');
  List<String> get sources => _s('media-source-supported');
  List<int> get qualities => raw['print-quality-supported']?.ints ?? const [];
  int get maxCopies {
    final v = raw['copies-supported']?.value;
    return v is IppRange ? v.hi : 1;
  }

  bool get collateSupported =>
      _s('multiple-document-handling-supported').contains('separate-documents-collated-copies');

  List<IppResolution> get pwgResolutions =>
      raw['pwg-raster-document-resolution-supported']?.values.whereType<IppResolution>().toList() ?? const [];
  List<String> get pwgTypes => _s('pwg-raster-document-type-supported');
  String get pwgSheetBack => raw['pwg-raster-document-sheet-back']?.string ?? 'normal';
  List<String> get urf => _s('urf-supported');
  List<String> get scaling => _s('print-scaling-supported');

  /// Hardware margins in points (largest of the reported minimums).
  double get marginPt {
    int maxOf(String n) {
      final v = raw[n]?.ints ?? const [];
      if (v.isEmpty) return 423; // ~4.2 mm default
      return v.reduce((a, b) => a < b ? a : b);
    }

    final m = [maxOf('media-top-margin-supported'), maxOf('media-bottom-margin-supported'), maxOf('media-left-margin-supported'), maxOf('media-right-margin-supported')]
        .reduce((a, b) => a > b ? a : b);
    return m * 72 / 2540;
  }

  List<MarkerLevel> get markers {
    final names = _s('marker-names');
    final colors = _s('marker-colors');
    final levels = raw['marker-levels']?.ints ?? const [];
    final types = _s('marker-types');
    return [
      for (var i = 0; i < names.length; i++)
        MarkerLevel(names[i], i < colors.length ? colors[i] : 'none', i < levels.length ? levels[i] : -1, i < types.length ? types[i] : ''),
    ];
  }

  bool supportsMedia(PaperSize p) => media.isEmpty || media.contains(p.id) || media.any((m) => m.startsWith(p.id.split('_').take(2).join('_')));
}

class IppJobStatus {
  final int id;
  final int state; // 3 pending,4 held,5 processing,6 stopped,7 canceled,8 aborted,9 completed
  final List<String> reasons;
  final int impressionsCompleted;
  final int sheetsCompleted;
  const IppJobStatus(this.id, this.state, this.reasons, this.impressionsCompleted, this.sheetsCompleted);
  bool get done => state >= 7;
  bool get failed => state == 7 || state == 8;
}

class IppException implements Exception {
  final int status;
  final String message;
  IppException(this.status, this.message);
  @override
  String toString() => 'IPP ${ippStatusText(status)}: $message';
}

class IppClient {
  final IppTransport t;
  final String user;
  int _rid = 1;
  int version = 0x0200;
  IppClient(this.t, {this.user = 'weka-print'});

  IppMessage _req(int op) {
    final m = IppMessage(op, version: version, requestId: _rid++);
    final g = m.group(Tag.operation);
    g.add('attributes-charset', Tag.charset, 'utf-8');
    g.add('attributes-natural-language', Tag.naturalLanguage, 'en');
    g.add('printer-uri', Tag.uri, t.printerUri);
    return m;
  }

  Future<IppMessage> _send(IppMessage m, {Stream<List<int>>? doc, int docLength = 0, Duration timeout = const Duration(seconds: 20)}) async {
    var r = await t.send(m.encode(), doc: doc, docLength: docLength, timeout: timeout);
    if (r.code == 0x0503 && m.version != 0x0101 && doc == null) {
      // Old printer: retry with IPP/1.1.
      version = 0x0101;
      m.version = 0x0101;
      r = await t.send(m.encode(), timeout: timeout);
    }
    return r;
  }

  Future<PrinterCaps> getAttributes() async {
    final m = _req(Op.getPrinterAttributes);
    m.group(Tag.operation).add('requested-attributes', Tag.keyword, ['all', 'media-col-database']);
    final r = await _send(m, timeout: const Duration(seconds: 8));
    if (!r.ok && r.attrsOf(Tag.printer).isEmpty) {
      throw IppException(r.code, r['status-message']?.string ?? '');
    }
    return PrinterCaps(r.attrsOf(Tag.printer));
  }

  /// Job template attributes for these settings, limited to what the printer supports.
  void _jobAttrs(IppMessage m, PrintSettings s, PrinterCaps caps, {required int copies, required String format}) {
    final g = m.group(Tag.job);
    if (copies > 1) g.add('copies', Tag.integer, copies);
    if (copies > 1 && caps.collateSupported) {
      g.add('multiple-document-handling', Tag.keyword,
          s.collate ? 'separate-documents-collated-copies' : 'separate-documents-uncollated-copies');
    }
    final sides = switch (s.effectiveSides) {
      Sides.one => 'one-sided',
      Sides.longEdge => 'two-sided-long-edge',
      Sides.shortEdge => 'two-sided-short-edge',
    };
    if (caps.sides.isEmpty || caps.sides.contains(sides)) g.add('sides', Tag.keyword, sides);
    final cm = s.color == ColorMode.color ? 'color' : 'monochrome';
    final cms = caps.raw['print-color-mode-supported']?.strings ?? const [];
    if (cms.contains(cm)) g.add('print-color-mode', Tag.keyword, cm);
    final q = switch (s.quality) { Quality.draft => 3, Quality.normal => 4, Quality.high => 5 };
    if (caps.qualities.contains(q)) g.add('print-quality', Tag.enumeration, q);
    if (s.tray != 'auto' && caps.sources.contains(s.tray)) {
      g.add('media-col', Tag.begCollection, {
        'media-size': member('media-size', Tag.begCollection, {
          'x-dimension': member('x-dimension', Tag.integer, s.paper.wHmm),
          'y-dimension': member('y-dimension', Tag.integer, s.paper.hHmm),
        }),
        'media-source': member('media-source', Tag.keyword, s.tray),
      });
    } else if (caps.supportsMedia(s.paper)) {
      g.add('media', Tag.keyword, s.paper.id);
    }
    // We already laid the pages out exactly on the sheet: ask the printer not to rescale.
    if (caps.scaling.contains('none') && format == 'application/pdf') g.add('print-scaling', Tag.keyword, 'none');
  }

  Future<int> printJob({
    required Stream<List<int>> doc,
    required int length,
    required String format,
    required String jobName,
    required PrintSettings settings,
    required PrinterCaps caps,
    int copies = 1,
  }) async {
    final m = _req(Op.printJob);
    final op = m.group(Tag.operation);
    op.add('requesting-user-name', Tag.name, user);
    op.add('job-name', Tag.name, jobName);
    op.add('document-format', Tag.mimeMediaType, format);
    _jobAttrs(m, settings, caps, copies: copies, format: format);
    final r = await _send(m, doc: doc, docLength: length, timeout: const Duration(minutes: 10));
    if (!r.ok) throw IppException(r.code, r['status-message']?.string ?? '');
    return r['job-id']?.integer ?? 0;
  }

  Future<IppJobStatus> jobStatus(int jobId) async {
    final m = _req(Op.getJobAttributes);
    final op = m.group(Tag.operation);
    op.add('job-id', Tag.integer, jobId);
    op.add('requesting-user-name', Tag.name, user);
    op.add('requested-attributes', Tag.keyword, ['job-state', 'job-state-reasons', 'job-impressions-completed', 'job-media-sheets-completed']);
    final r = await _send(m);
    final a = r.attrsOf(Tag.job);
    return IppJobStatus(jobId, a['job-state']?.integer ?? 9, a['job-state-reasons']?.strings ?? const [],
        a['job-impressions-completed']?.integer ?? 0, a['job-media-sheets-completed']?.integer ?? 0);
  }

  Future<bool> cancel(int jobId) async {
    final m = _req(Op.cancelJob);
    final op = m.group(Tag.operation);
    op.add('job-id', Tag.integer, jobId);
    op.add('requesting-user-name', Tag.name, user);
    final r = await _send(m);
    return r.ok;
  }
}

/// Arabic text for common printer-state-reasons keywords.
String reasonText(String r) {
  final k = r.replaceAll(RegExp(r'-(report|warning|error)$'), '');
  const t = {
    'media-empty': 'الورق خلص',
    'media-needed': 'محتاجة ورق',
    'media-jam': 'ورق محشور',
    'media-low': 'الورق قرّب يخلص',
    'toner-low': 'التونر قرّب يخلص',
    'toner-empty': 'التونر خلص',
    'marker-supply-low': 'الحبر قرّب يخلص',
    'marker-supply-empty': 'الحبر خلص',
    'marker-waste-almost-full': 'علبة الحبر الفاضي قرّبت تتملي',
    'marker-waste-full': 'علبة الحبر الفاضي مليانة',
    'door-open': 'في غطا مفتوح',
    'cover-open': 'في غطا مفتوح',
    'input-tray-missing': 'درج الورق مش متركب',
    'output-area-full': 'درج الخروج مليان',
    'paused': 'الطابعة متوقفة مؤقتًا',
    'offline': 'الطابعة مش متصلة',
    'shutdown': 'الطابعة بتقفل',
    'connecting-to-device': 'بيتصل بالطابعة',
    'other': 'مشكلة في الطابعة',
    'spool-area-full': 'ذاكرة الطابعة مليانة',
    'cartridge-missing': 'خرطوشة مش متركبة',
    'interpreter-resource-unavailable': 'الطابعة مش قادرة تقرا الملف',
  };
  return t[k] ?? r;
}
