/// Page selection and imposition (N-up, booklet, poster, scaling) as pure math.
///
/// Everything is in PostScript points with a top-left origin, y growing down.
/// Output sheets are always physically portrait (w <= h); landscape layouts are
/// built on a logical landscape sheet and rotated 90° clockwise onto it, which
/// is what printers expect when they receive portrait media.
library;

import 'dart:math' as math;

import 'models.dart';

class PRect {
  final double x, y, w, h;
  const PRect(this.x, this.y, this.w, this.h);
  double get r => x + w;
  double get b => y + h;
  @override
  String toString() => 'PRect(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)}, ${w.toStringAsFixed(1)}, ${h.toStringAsFixed(1)})';
}

class PageSize {
  final double w, h;
  const PageSize(this.w, this.h);
  bool get landscape => w > h;
}

/// One source page drawn on a sheet side.
///
/// The source page is rotated clockwise by [rotation] degrees (0, 90, 180, 270),
/// scaled by [scale], and the top-left of the rotated, scaled page is put at
/// ([x], [y]). Drawing is clipped to [clip].
class Placement {
  final int src; // 0-based index in the source document
  final double x, y, scale;
  final int rotation;
  final PRect clip;
  const Placement(this.src, this.x, this.y, this.scale, this.rotation, this.clip);

  /// Size of the drawn page after rotation and scaling.
  PageSize drawn(PageSize p) {
    final sw = rotation % 180 == 0 ? p.w : p.h;
    final sh = rotation % 180 == 0 ? p.h : p.w;
    return PageSize(sw * scale, sh * scale);
  }
}

class SheetSide {
  final List<Placement> items;
  final List<PRect> borders;
  final List<List<double>> lines; // cut marks: [x1,y1,x2,y2]
  final String? label; // e.g. poster tile "A1"
  SheetSide(this.items, {this.borders = const [], this.lines = const [], this.label});
  bool get blank => items.isEmpty;
}

class Layout {
  final double sheetW, sheetH;
  final List<SheetSide> sides; // one copy, in print order
  final Sides duplex;
  const Layout(this.sheetW, this.sheetH, this.sides, this.duplex);

  int get sheetsPerCopy => duplex == Sides.one ? sides.length : (sides.length + 1) ~/ 2;
  int get impressionsPerCopy => sides.where((s) => !s.blank).length;
}

/// Parses "1-3, 5, 8-" into 0-based page indices (in the given order, duplicates allowed).
/// Returns null when the text is not valid.
List<int>? parsePageRange(String text, int pageCount) {
  final norm = _arabicDigits(text).replaceAll('،', ',').replaceAll('–', '-').replaceAll('—', '-').trim();
  if (norm.isEmpty) return List.generate(pageCount, (i) => i);
  final out = <int>[];
  for (final part in norm.split(RegExp(r'[,\s]+'))) {
    if (part.isEmpty) continue;
    final m = RegExp(r'^(\d*)-(\d*)$').firstMatch(part);
    if (m != null) {
      final a = m[1]!.isEmpty ? 1 : int.parse(m[1]!);
      final b = m[2]!.isEmpty ? pageCount : int.parse(m[2]!);
      if (a < 1 || b < 1 || a > pageCount || b > pageCount) return null;
      if (a <= b) {
        for (var i = a; i <= b; i++) {
          out.add(i - 1);
        }
      } else {
        for (var i = a; i >= b; i--) {
          out.add(i - 1);
        }
      }
    } else if (RegExp(r'^\d+$').hasMatch(part)) {
      final n = int.parse(part);
      if (n < 1 || n > pageCount) return null;
      out.add(n - 1);
    } else {
      return null;
    }
  }
  return out;
}

String _arabicDigits(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final c in s.runes) {
    final ch = String.fromCharCode(c);
    final i = ar.indexOf(ch), j = fa.indexOf(ch);
    b.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : ch));
  }
  return b.toString();
}

/// Source pages that will be printed, after range and odd/even filters.
List<int> selectPages(PrintSettings s, int pageCount) {
  var pages = parsePageRange(s.pageRange, pageCount) ?? List.generate(pageCount, (i) => i);
  if (s.subset == PageSubset.odd) pages = pages.where((p) => p.isEven).toList(); // page 1,3,5 -> index 0,2,4
  if (s.subset == PageSubset.even) pages = pages.where((p) => p.isOdd).toList();
  return pages;
}

/// Grid shapes (cols x rows on a portrait logical sheet) for each N-up value.
const nupValues = [1, 2, 4, 6, 8, 9, 16];

class Imposer {
  final PrintSettings s;
  final List<PageSize> pages; // all source pages
  final double margin; // unprintable margin on each edge, points
  Imposer(this.s, this.pages, {this.margin = 11.34});

  double get _pw => s.paper.w;
  double get _ph => s.paper.h;

  Layout build() {
    final sel = selectPages(s, pages.length);
    List<SheetSide> sides;
    if (sel.isEmpty) {
      sides = [];
    } else if (s.poster) {
      sides = _poster(sel);
    } else if (s.booklet) {
      sides = _booklet(sel);
    } else {
      sides = _nup(sel);
    }
    final duplex = s.effectiveSides;
    if (s.reverse) {
      if (duplex == Sides.one) {
        sides = sides.reversed.toList();
      } else {
        if (sides.length.isOdd) sides.add(SheetSide([]));
        final pairs = <List<SheetSide>>[];
        for (var i = 0; i < sides.length; i += 2) {
          pairs.add([sides[i], sides[i + 1]]);
        }
        sides = pairs.reversed.expand((p) => p).toList();
      }
    }
    if (duplex != Sides.one && sides.length.isOdd) sides.add(SheetSide([]));
    return Layout(_pw, _ph, sides, duplex);
  }

  // ---------- helpers ----------

  /// Fits page [p] in box [box]; returns placement with optional auto-rotation.
  Placement _fitIn(int src, PRect box, {required bool allowRotate, required double scaleFactor, bool fit = true, PRect? clip}) {
    final p = pages[src];
    var rot = 0;
    if (allowRotate && (p.landscape != (box.w > box.h)) && p.w != p.h) rot = 90;
    final pw = rot == 0 ? p.w : p.h, ph = rot == 0 ? p.h : p.w;
    double sc;
    if (fit) {
      sc = math.min(box.w / pw, box.h / ph);
    } else {
      sc = scaleFactor;
    }
    final dw = pw * sc, dh = ph * sc;
    return Placement(src, box.x + (box.w - dw) / 2, box.y + (box.h - dh) / 2, sc, rot, clip ?? box);
  }

  /// Maps a placement built on a logical landscape sheet (W x H, W > H) onto
  /// the physical portrait sheet (H x W) by rotating 90° clockwise.
  Placement _rotCw(Placement pl, double logicalH) {
    final p = pages[pl.src];
    final d = pl.drawn(p);
    return Placement(
      pl.src,
      logicalH - (pl.y + d.h),
      pl.x,
      pl.scale,
      (pl.rotation + 90) % 360,
      PRect(logicalH - pl.clip.b, pl.clip.x, pl.clip.h, pl.clip.w),
    );
  }

  PRect _rectCw(PRect r, double logicalH) => PRect(logicalH - r.b, r.x, r.h, r.w);
  List<double> _lineCw(List<double> l, double logicalH) => [logicalH - l[1], l[0], logicalH - l[3], l[2]];

  SheetSide _toPhysical(SheetSide side, bool landscape) {
    if (!landscape) return side;
    final lh = _pw; // logical landscape height = paper short side
    return SheetSide(
      side.items.map((p) => _rotCw(p, lh)).toList(),
      borders: side.borders.map((r) => _rectCw(r, lh)).toList(),
      lines: side.lines.map((l) => _lineCw(l, lh)).toList(),
      label: side.label,
    );
  }

  // ---------- N-up and single page ----------

  List<SheetSide> _nup(List<int> sel) {
    final n = nupValues.contains(s.nUp) ? s.nUp : 1;
    if (n == 1) {
      return sel.map((src) {
        final p = pages[src];
        bool land;
        switch (s.orientation) {
          case PageOrient.portrait:
            land = false;
          case PageOrient.landscape:
            land = true;
          case PageOrient.auto:
            land = p.landscape;
        }
        final lw = land ? _ph : _pw, lh = land ? _pw : _ph;
        final sheet = PRect(0, 0, lw, lh);
        Placement pl;
        if (s.scaling == Scaling.fit) {
          final box = PRect(margin, margin, lw - 2 * margin, lh - 2 * margin);
          pl = _fitIn(src, box, allowRotate: false, scaleFactor: 1, clip: sheet);
        } else {
          final f = s.scaling == Scaling.actual ? 1.0 : s.customScale / 100.0;
          pl = _fitIn(src, sheet, allowRotate: false, scaleFactor: f, fit: false, clip: sheet);
        }
        return _toPhysical(SheetSide([pl]), land);
      }).toList();
    }

    // Choose grid & logical orientation that gives the largest pages.
    final ref = pages[sel.first];
    var best = (cols: 1, rows: n, land: false, score: -1.0);
    for (final land in [false, true]) {
      if (s.orientation == PageOrient.portrait && land) continue;
      if (s.orientation == PageOrient.landscape && !land) continue;
      final lw = land ? _ph : _pw, lh = land ? _pw : _ph;
      for (var c = 1; c <= n; c++) {
        if (n % c != 0) continue;
        final r = n ~/ c;
        final cw = (lw - 2 * margin) / c, ch = (lh - 2 * margin) / r;
        final rot = (ref.landscape != (cw > ch)) && ref.w != ref.h;
        final pw = rot ? ref.h : ref.w, ph = rot ? ref.w : ref.h;
        final sc = math.min(cw / pw, ch / ph);
        // Prefer near-square grids on ties.
        final score = sc * (rot ? 0.999 : 1) - (c - r).abs() * 1e-6;
        if (score > best.score) best = (cols: c, rows: r, land: land, score: score);
      }
    }
    final land = best.land;
    final lw = land ? _ph : _pw, lh = land ? _pw : _ph;
    final cols = best.cols, rows = best.rows;
    final cw = (lw - 2 * margin) / cols, ch = (lh - 2 * margin) / rows;
    const gap = 4.0;
    final cells = <PRect>[];
    for (var k = 0; k < n; k++) {
      int c, r;
      switch (s.nupOrder) {
        case NupOrder.rowsRtl:
          r = k ~/ cols;
          c = cols - 1 - k % cols;
        case NupOrder.rowsLtr:
          r = k ~/ cols;
          c = k % cols;
        case NupOrder.colsRtl:
          c = cols - 1 - k ~/ rows;
          r = k % rows;
        case NupOrder.colsLtr:
          c = k ~/ rows;
          r = k % rows;
      }
      cells.add(PRect(margin + c * cw, margin + r * ch, cw, ch));
    }
    final out = <SheetSide>[];
    for (var i = 0; i < sel.length; i += n) {
      final items = <Placement>[];
      final borders = <PRect>[];
      for (var k = 0; k < n && i + k < sel.length; k++) {
        final cell = cells[k];
        final inner = PRect(cell.x + gap / 2, cell.y + gap / 2, cell.w - gap, cell.h - gap);
        final pl = _fitIn(sel[i + k], inner, allowRotate: true, scaleFactor: 1, clip: inner);
        items.add(pl);
        if (s.nupBorders) {
          final d = pl.drawn(pages[pl.src]);
          borders.add(PRect(pl.x, pl.y, d.w, d.h));
        }
      }
      out.add(_toPhysical(SheetSide(items, borders: borders), land));
    }
    return out;
  }

  // ---------- Booklet ----------

  List<SheetSide> _booklet(List<int> sel) {
    final lw = _ph, lh = _pw; // logical landscape sheet
    final half = lw / 2;
    final left = PRect(margin, margin, half - margin * 1.5, lh - 2 * margin);
    final right = PRect(half + margin / 2, margin, half - margin * 1.5, lh - 2 * margin);
    final sigPages = s.bookletSheetsPerSignature > 0 ? s.bookletSheetsPerSignature * 4 : 1 << 30;
    final out = <SheetSide>[];
    for (var start = 0; start < sel.length; start += sigPages) {
      final chunk = sel.sublist(start, math.min(sel.length, start + sigPages));
      final total = ((chunk.length + 3) ~/ 4) * 4;
      int? at(int i) => i < chunk.length ? chunk[i] : null; // null => blank
      SheetSide side(int? l, int? r) {
        final items = <Placement>[];
        if (l != null) items.add(_fitIn(l, left, allowRotate: true, scaleFactor: 1));
        if (r != null) items.add(_fitIn(r, right, allowRotate: true, scaleFactor: 1));
        return _toPhysical(SheetSide(items), true);
      }

      for (var k = 0; k < total ~/ 4; k++) {
        final a = total - 1 - 2 * k, b = 2 * k, c = 2 * k + 1, d = total - 2 - 2 * k;
        if (s.bookletDir == BookletDir.ltr) {
          out.add(side(at(a), at(b))); // front: last | first
          out.add(side(at(c), at(d))); // back: second | second-last
        } else {
          out.add(side(at(b), at(a))); // Arabic: first page sits on the right
          out.add(side(at(d), at(c)));
        }
      }
    }
    return out;
  }

  // ---------- Poster ----------

  List<SheetSide> _poster(List<int> sel) {
    final cols = math.max(1, s.posterCols), rows = math.max(1, s.posterRows);
    final ov = PaperSize.mm(s.posterOverlapMm);
    final out = <SheetSide>[];
    for (final src in sel) {
      final p = pages[src];
      // Pick the logical sheet orientation that makes the poster biggest.
      var land = false;
      double bestSc = -1;
      for (final l in [false, true]) {
        final sw = (l ? _ph : _pw) - 2 * margin, sh = (l ? _pw : _ph) - 2 * margin;
        final pw = cols * sw - (cols - 1) * ov, ph = rows * sh - (rows - 1) * ov;
        final sc = math.min(pw / p.w, ph / p.h);
        if (sc > bestSc) {
          bestSc = sc;
          land = l;
        }
      }
      final lw = land ? _ph : _pw, lh = land ? _pw : _ph;
      final sw = lw - 2 * margin, sh = lh - 2 * margin; // printable tile
      final posterW = cols * sw - (cols - 1) * ov, posterH = rows * sh - (rows - 1) * ov;
      final dw = p.w * bestSc, dh = p.h * bestSc;
      final ox = (posterW - dw) / 2, oy = (posterH - dh) / 2;
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          final tx = c * (sw - ov), ty = r * (sh - ov);
          final clip = PRect(margin, margin, sw, sh);
          final pl = Placement(src, margin + ox - tx, margin + oy - ty, bestSc, 0, clip);
          final lines = <List<double>>[];
          if (s.posterCutMarks) {
            // Marks where the overlap ends, so pieces can be trimmed and glued.
            const len = 14.0;
            if (c > 0) {
              final x = margin + ov;
              lines..add([x, margin, x, margin + len])..add([x, margin + sh - len, x, margin + sh]);
            }
            if (r > 0) {
              final y = margin + ov;
              lines..add([margin, y, margin + len, y])..add([margin + sw - len, y, margin + sw, y]);
            }
          }
          final label = '${String.fromCharCode(65 + r)}${c + 1}';
          out.add(_toPhysical(SheetSide([pl], lines: lines, label: label), land));
        }
      }
    }
    return out;
  }
}
