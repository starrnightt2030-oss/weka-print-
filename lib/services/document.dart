/// Source documents: loading PDFs and images, imposing them into a print-ready
/// PDF, and rasterizing sheets for printers that need bitmaps.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

import 'package:pdfrx/pdfrx.dart' as rx;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../core/imposition.dart';
import '../core/models.dart';
import '../core/raster/encoders.dart';

class SourceDoc {
  final String name;
  final Uint8List pdf;
  final List<PageSize> sizes; // displayed (rotated) sizes in points
  final List<int> rotations; // /Rotate of each page
  final List<Size> natural; // unrotated sizes
  final String origin; // 'pdf' | 'image' | 'link' | 'share'
  sf.PdfDocument? _sf;
  final Map<int, sf.PdfTemplate> _templates = {};

  SourceDoc._(this.name, this.pdf, this.sizes, this.rotations, this.natural, this.origin);

  int get pageCount => sizes.length;
  int get byteSize => pdf.length;

  static int _rot(sf.PdfPageRotateAngle a) => switch (a) {
        sf.PdfPageRotateAngle.rotateAngle90 => 90,
        sf.PdfPageRotateAngle.rotateAngle180 => 180,
        sf.PdfPageRotateAngle.rotateAngle270 => 270,
        _ => 0,
      };

  /// Loads a PDF. Throws [FormatException] with an Arabic message when it cannot be read.
  static SourceDoc fromPdf(String name, Uint8List bytes, {String origin = 'pdf', String? password}) {
    sf.PdfDocument d;
    try {
      d = sf.PdfDocument(inputBytes: bytes, password: password);
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('password')) throw const FormatException('الملف ده محمي بباسورد');
      throw const FormatException('الملف ده مش PDF سليم');
    }
    final sizes = <PageSize>[], rots = <int>[], nat = <Size>[];
    for (var i = 0; i < d.pages.count; i++) {
      final p = d.pages[i];
      final s = p.size;
      final r = _rot(p.rotation);
      nat.add(s);
      rots.add(r);
      sizes.add(r % 180 == 0 ? PageSize(s.width, s.height) : PageSize(s.height, s.width));
    }
    if (sizes.isEmpty) throw const FormatException('الملف فاضي');
    final doc = SourceDoc._(name, bytes, sizes, rots, nat, origin);
    doc._sf = d;
    return doc;
  }

  /// Builds one PDF from images (each image on its own page).
  /// [fitPaper] puts each image on a page of that paper size; otherwise the page has the image's shape.
  static SourceDoc fromImages(String name, List<Uint8List> images, {PaperSize? fitPaper, String origin = 'image'}) {
    final out = sf.PdfDocument();
    out.pageSettings.margins.all = 0;
    for (final img in images) {
      final bmp = sf.PdfBitmap(img);
      double w, h;
      if (fitPaper != null) {
        final land = bmp.width > bmp.height;
        w = land ? fitPaper.h : fitPaper.w;
        h = land ? fitPaper.w : fitPaper.h;
      } else {
        // Long side = A4 long side, keeps the photo's proportions.
        final k = PaperSize.a4.h / math.max(bmp.width, bmp.height);
        w = bmp.width * k;
        h = bmp.height * k;
      }
      final sec = out.sections!.add();
      sec.pageSettings.margins.all = 0;
      sec.pageSettings.size = Size(w, h);
      final page = sec.pages.add();
      final sc = math.min(w / bmp.width, h / bmp.height);
      final dw = bmp.width * sc, dh = bmp.height * sc;
      page.graphics.drawImage(bmp, Rect.fromLTWH((w - dw) / 2, (h - dh) / 2, dw, dh));
    }
    final bytes = Uint8List.fromList(out.saveSync());
    out.dispose();
    return fromPdf(name, bytes, origin: origin);
  }

  static Future<SourceDoc> fromFile(String path, {String origin = 'pdf'}) async {
    final bytes = await File(path).readAsBytes();
    final name = path.split(RegExp(r'[\\/]')).last;
    return fromBytes(name, bytes, origin: origin);
  }

  static SourceDoc fromBytes(String name, Uint8List bytes, {String origin = 'pdf'}) {
    if (isPdf(bytes)) return fromPdf(name, bytes, origin: origin);
    if (isImage(bytes)) return fromImages(name, [bytes], origin: origin);
    final lower = name.toLowerCase();
    if (lower.endsWith('.doc') || lower.endsWith('.docx')) {
      throw const FormatException('ملفات Word: افتحها في Word أو Google Docs واختار «حفظ PDF» أو «مشاركة ← ويكا برينت»');
    }
    throw const FormatException('نوع الملف ده مش مدعوم. التطبيق بيقبل PDF والصور');
  }

  static bool isPdf(Uint8List b) {
    final n = math.min(b.length, 1024);
    for (var i = 0; i + 4 < n; i++) {
      if (b[i] == 0x25 && b[i + 1] == 0x50 && b[i + 2] == 0x44 && b[i + 3] == 0x46) return true; // %PDF
    }
    return false;
  }

  static bool isImage(Uint8List b) {
    if (b.length < 12) return false;
    if (b[0] == 0xFF && b[1] == 0xD8) return true; // JPEG
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return true; // PNG
    if (b[0] == 0x42 && b[1] == 0x4D) return true; // BMP
    if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) return true; // GIF
    if (b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) return true; // WEBP
    return false;
  }

  sf.PdfTemplate _template(int i) => _templates.putIfAbsent(i, () => _sf!.pages[i].createTemplate());

  /// Writes the given sheet sides (all by default) of [layout] as a PDF.
  Uint8List impose(Layout layout, {Iterable<int>? only, bool grayscaleHint = false}) {
    _templates.clear(); // templates belong to one output document
    final out = sf.PdfDocument();
    out.pageSettings.margins.all = 0;
    out.pageSettings.size = Size(layout.sheetW, layout.sheetH);
    final idx = only ?? List.generate(layout.sides.length, (i) => i);
    for (final i in idx) {
      final side = layout.sides[i];
      final page = out.pages.add();
      final g = page.graphics;
      for (final pl in side.items) {
        final nat = natural[pl.src];
        final rot = (pl.rotation + rotations[pl.src]) % 360;
        final tw = nat.width * pl.scale, th = nat.height * pl.scale;
        final d = pl.drawn(sizes[pl.src]);
        final st = g.save();
        g.setClip(bounds: Rect.fromLTWH(pl.clip.x, pl.clip.y, pl.clip.w, pl.clip.h));
        switch (rot) {
          case 90:
            g.translateTransform(pl.x + d.w, pl.y);
          case 180:
            g.translateTransform(pl.x + d.w, pl.y + d.h);
          case 270:
            g.translateTransform(pl.x, pl.y + d.h);
          default:
            g.translateTransform(pl.x, pl.y);
        }
        if (rot != 0) g.rotateTransform(rot.toDouble());
        g.drawPdfTemplate(_template(pl.src), Offset.zero, Size(tw, th));
        g.restore(st);
      }
      final pen = sf.PdfPen(sf.PdfColor(60, 60, 60), width: 0.6);
      for (final b in side.borders) {
        g.drawRectangle(pen: pen, bounds: Rect.fromLTWH(b.x, b.y, b.w, b.h));
      }
      final cut = sf.PdfPen(sf.PdfColor(0, 0, 0), width: 0.5);
      for (final l in side.lines) {
        g.drawLine(cut, Offset(l[0], l[1]), Offset(l[2], l[3]));
      }
      if (side.label != null) {
        g.drawString(side.label!, sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 7),
            brush: sf.PdfSolidBrush(sf.PdfColor(120, 120, 120)), bounds: Rect.fromLTWH(layout.sheetW - 40, layout.sheetH - 14, 30, 10));
      }
    }
    final bytes = Uint8List.fromList(out.saveSync());
    out.dispose();
    return bytes;
  }

  void dispose() {
    _sf?.dispose();
    _sf = null;
    _templates.clear();
  }
}

/// Renders pages of a (usually imposed) PDF with PDFium.
class Rasterizer {
  final rx.PdfDocument doc;
  Rasterizer._(this.doc);

  static Future<Rasterizer> open(Uint8List pdf) async => Rasterizer._(await rx.PdfDocument.openData(pdf));

  int get pageCount => doc.pages.length;

  /// Renders page [i] (0-based) at [dpi]. [gray] gives 1 channel, otherwise RGB.
  Future<RasterPage> render(int i, {required int dpi, required bool gray}) async {
    final p = doc.pages[i];
    final w = (p.width / 72 * dpi).round(), h = (p.height / 72 * dpi).round();
    final img = await p.render(fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xffffffff);
    if (img == null) throw StateError('render failed');
    final bgra = img.pixels;
    final iw = img.width, ih = img.height;
    final ch = gray ? 1 : 3;
    final out = Uint8List(iw * ih * ch);
    for (var k = 0, j = 0; k < iw * ih; k++, j += 4) {
      final b = bgra[j], g = bgra[j + 1], r = bgra[j + 2];
      if (gray) {
        out[k] = (r * 77 + g * 150 + b * 29) >> 8;
      } else {
        out[k * 3] = r;
        out[k * 3 + 1] = g;
        out[k * 3 + 2] = b;
      }
    }
    img.dispose();
    return RasterPage(iw, ih, ch, dpi, out);
  }

  void dispose() => doc.dispose();
}
