import 'dart:typed_data';
import 'dart:ui';

import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../core/models.dart';
import 'document.dart';

/// A one-page test sheet: border, alignment marks, gray and color patches, printer name.
SourceDoc testPage(String printerName, PaperSize paper) {
  final d = sf.PdfDocument();
  d.pageSettings.margins.all = 0;
  d.pageSettings.size = Size(paper.w, paper.h);
  final p = d.pages.add();
  final g = p.graphics;
  final w = paper.w, h = paper.h;
  final ink = sf.PdfPen(sf.PdfColor(0, 0, 0), width: 1);
  g.drawRectangle(pen: sf.PdfPen(sf.PdfColor(30, 107, 255), width: 2), bounds: Rect.fromLTWH(14, 14, w - 28, h - 28));
  for (final c in [const Offset(30, 30), Offset(w - 30, 30), Offset(30, h - 30), Offset(w - 30, h - 30)]) {
    g.drawLine(ink, Offset(c.dx - 10, c.dy), Offset(c.dx + 10, c.dy));
    g.drawLine(ink, Offset(c.dx, c.dy - 10), Offset(c.dx, c.dy + 10));
  }
  final big = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 34, style: sf.PdfFontStyle.bold);
  final mid = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
  g.drawString('Printivo', big, brush: sf.PdfSolidBrush(sf.PdfColor(2, 22, 56)), bounds: Rect.fromLTWH(50, 60, w - 100, 44));
  g.drawString('Test page', mid, bounds: Rect.fromLTWH(50, 104, w - 100, 20));
  g.drawString(printerName, mid, bounds: Rect.fromLTWH(50, 126, w - 100, 20));
  g.drawString('${paper.label}  ${DateTime.now().toString().substring(0, 16)}', mid, bounds: Rect.fromLTWH(50, 148, w - 100, 20));
  // Gray ramp
  for (var i = 0; i < 10; i++) {
    final v = 255 - i * 28;
    g.drawRectangle(brush: sf.PdfSolidBrush(sf.PdfColor(v, v, v)), pen: ink, bounds: Rect.fromLTWH(50 + i * (w - 100) / 10, 200, (w - 100) / 10, 40));
  }
  // Color patches
  final cols = [sf.PdfColor(0, 174, 239), sf.PdfColor(236, 0, 140), sf.PdfColor(255, 242, 0), sf.PdfColor(0, 0, 0), sf.PdfColor(255, 0, 0), sf.PdfColor(0, 160, 0), sf.PdfColor(30, 107, 255), sf.PdfColor(255, 159, 28)];
  for (var i = 0; i < cols.length; i++) {
    g.drawRectangle(brush: sf.PdfSolidBrush(cols[i]), bounds: Rect.fromLTWH(50 + i * (w - 100) / cols.length, 260, (w - 100) / cols.length, 60));
  }
  // Fine lines and small text
  for (var i = 0; i < 20; i++) {
    g.drawLine(sf.PdfPen(sf.PdfColor(0, 0, 0), width: 0.25 + i * 0.1), Offset(50, 350 + i * 8.0), Offset(w - 50, 350 + i * 8.0));
  }
  for (var s = 6; s <= 14; s += 2) {
    g.drawString('The quick brown fox jumps over the lazy dog 0123456789 ($s pt)', sf.PdfStandardFont(sf.PdfFontFamily.timesRoman, s.toDouble()),
        bounds: Rect.fromLTWH(50, 530 + (s - 6) * 9.0, w - 100, 20));
  }
  g.drawString('If the blue frame and the four corner marks are all visible, margins and paper size are right.', mid,
      bounds: Rect.fromLTWH(50, h - 90, w - 100, 40));
  final bytes = Uint8List.fromList(d.saveSync());
  d.dispose();
  return SourceDoc.fromPdf('صفحة تجربة', bytes);
}
