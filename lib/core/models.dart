/// Shared, platform-independent models for WEKA Print.
library;

/// Paper size in PostScript points (1/72 inch), always given portrait (w <= h).
class PaperSize {
  final String id; // PWG self-describing name, e.g. iso_a4_210x297mm
  final String label;
  final double w;
  final double h;
  const PaperSize(this.id, this.label, this.w, this.h);

  static double mm(double v) => v * 72 / 25.4;

  static final a4 = PaperSize('iso_a4_210x297mm', 'A4', mm(210), mm(297));
  static final a3 = PaperSize('iso_a3_297x420mm', 'A3', mm(297), mm(420));
  static final a5 = PaperSize('iso_a5_148x210mm', 'A5', mm(148), mm(210));
  static final b5 = PaperSize('iso_b5_176x250mm', 'B5', mm(176), mm(250));
  static const letter = PaperSize('na_letter_8.5x11in', 'Letter', 612, 792);
  static const legal = PaperSize('na_legal_8.5x14in', 'Legal', 612, 1008);
  static final standard = [a4, a3, a5, letter, legal, b5];

  factory PaperSize.custom(double wMm, double hMm) {
    final a = wMm < hMm ? wMm : hMm, b = wMm < hMm ? hMm : wMm;
    String f(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
    return PaperSize('custom_${f(a)}x${f(b)}mm_${f(a)}x${f(b)}mm', '${f(a)}×${f(b)} مم', mm(a), mm(b));
  }

  static PaperSize byId(String id) =>
      standard.firstWhere((p) => p.id == id, orElse: () {
        final m = RegExp(r'_(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)mm$').firstMatch(id);
        if (m != null) return PaperSize.custom(double.parse(m[1]!), double.parse(m[2]!));
        return a4;
      });

  /// IPP media-size in hundredths of millimetres.
  int get wHmm => (w * 2540 / 72).round();
  int get hHmm => (h * 2540 / 72).round();

  Map<String, Object> toJson() => {'id': id};
  @override
  bool operator ==(Object other) => other is PaperSize && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

enum ColorMode { color, mono }

enum Quality { draft, normal, high }

enum Sides { one, longEdge, shortEdge }

enum PageOrient { auto, portrait, landscape }

enum Scaling { fit, actual, custom }

enum PageSubset { all, odd, even }

/// Order of pages in an N-up grid.
enum NupOrder { rowsRtl, rowsLtr, colsRtl, colsLtr }

enum BookletDir { rtl, ltr }

class PrintSettings {
  int copies;
  bool collate;
  ColorMode color;
  Quality quality;
  Sides sides;
  PaperSize paper;
  PageOrient orientation;
  Scaling scaling;
  int customScale; // percent
  String pageRange; // "" = all
  PageSubset subset;
  bool reverse;
  int nUp; // 1,2,4,6,8,9,16
  NupOrder nupOrder;
  bool nupBorders;
  bool booklet;
  BookletDir bookletDir;
  int bookletSheetsPerSignature; // 0 = one signature
  bool poster;
  int posterCols;
  int posterRows;
  double posterOverlapMm;
  bool posterCutMarks;
  String tray; // "auto" or IPP media-source keyword

  PrintSettings({
    this.copies = 1,
    this.collate = true,
    this.color = ColorMode.mono,
    this.quality = Quality.normal,
    this.sides = Sides.one,
    PaperSize? paper,
    this.orientation = PageOrient.auto,
    this.scaling = Scaling.fit,
    this.customScale = 100,
    this.pageRange = '',
    this.subset = PageSubset.all,
    this.reverse = false,
    this.nUp = 1,
    this.nupOrder = NupOrder.rowsRtl,
    this.nupBorders = false,
    this.booklet = false,
    this.bookletDir = BookletDir.rtl,
    this.bookletSheetsPerSignature = 0,
    this.poster = false,
    this.posterCols = 2,
    this.posterRows = 2,
    this.posterOverlapMm = 10,
    this.posterCutMarks = true,
    this.tray = 'auto',
  }) : paper = paper ?? PaperSize.a4;

  /// Duplex mode actually sent to the printer (booklet forces short edge, poster forces one side).
  Sides get effectiveSides => poster ? Sides.one : (booklet ? Sides.shortEdge : sides);

  PrintSettings copy() => PrintSettings.fromJson(toJson());

  Map<String, Object> toJson() => {
        'copies': copies,
        'collate': collate,
        'color': color.name,
        'quality': quality.name,
        'sides': sides.name,
        'paper': paper.id,
        'orientation': orientation.name,
        'scaling': scaling.name,
        'customScale': customScale,
        'pageRange': pageRange,
        'subset': subset.name,
        'reverse': reverse,
        'nUp': nUp,
        'nupOrder': nupOrder.name,
        'nupBorders': nupBorders,
        'booklet': booklet,
        'bookletDir': bookletDir.name,
        'bookletSig': bookletSheetsPerSignature,
        'poster': poster,
        'posterCols': posterCols,
        'posterRows': posterRows,
        'posterOverlapMm': posterOverlapMm,
        'posterCutMarks': posterCutMarks,
        'tray': tray,
      };

  factory PrintSettings.fromJson(Map<String, dynamic> j) {
    T e<T extends Enum>(List<T> v, Object? n, T d) =>
        v.firstWhere((x) => x.name == n, orElse: () => d);
    return PrintSettings(
      copies: (j['copies'] as num?)?.toInt() ?? 1,
      collate: j['collate'] as bool? ?? true,
      color: e(ColorMode.values, j['color'], ColorMode.mono),
      quality: e(Quality.values, j['quality'], Quality.normal),
      sides: e(Sides.values, j['sides'], Sides.one),
      paper: PaperSize.byId(j['paper'] as String? ?? ''),
      orientation: e(PageOrient.values, j['orientation'], PageOrient.auto),
      scaling: e(Scaling.values, j['scaling'], Scaling.fit),
      customScale: (j['customScale'] as num?)?.toInt() ?? 100,
      pageRange: j['pageRange'] as String? ?? '',
      subset: e(PageSubset.values, j['subset'], PageSubset.all),
      reverse: j['reverse'] as bool? ?? false,
      nUp: (j['nUp'] as num?)?.toInt() ?? 1,
      nupOrder: e(NupOrder.values, j['nupOrder'], NupOrder.rowsRtl),
      nupBorders: j['nupBorders'] as bool? ?? false,
      booklet: j['booklet'] as bool? ?? false,
      bookletDir: e(BookletDir.values, j['bookletDir'], BookletDir.rtl),
      bookletSheetsPerSignature: (j['bookletSig'] as num?)?.toInt() ?? 0,
      poster: j['poster'] as bool? ?? false,
      posterCols: (j['posterCols'] as num?)?.toInt() ?? 2,
      posterRows: (j['posterRows'] as num?)?.toInt() ?? 2,
      posterOverlapMm: (j['posterOverlapMm'] as num?)?.toDouble() ?? 10,
      posterCutMarks: j['posterCutMarks'] as bool? ?? true,
      tray: j['tray'] as String? ?? 'auto',
    );
  }
}
