import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:printivo/core/imposition.dart';
import 'package:printivo/core/models.dart';
import 'package:printivo/services/document.dart';

Uint8List sample(int n, {bool landscapeAt3 = false}) {
  final d = sf.PdfDocument();
  for (var i = 1; i <= n; i++) {
    final sec = d.sections!.add();
    sec.pageSettings.margins.all = 0;
    final land = landscapeAt3 && i == 3;
    sec.pageSettings.size = land ? Size(PaperSize.a4.h, PaperSize.a4.w) : Size(PaperSize.a4.w, PaperSize.a4.h);
    final p = sec.pages.add();
    final s = p.getClientSize();
    p.graphics.drawRectangle(pen: sf.PdfPen(sf.PdfColor(0, 0, 200), width: 6), bounds: Rect.fromLTWH(3, 3, s.width - 6, s.height - 6));
    p.graphics.drawRectangle(brush: sf.PdfSolidBrush(sf.PdfColor(220, 0, 0)), bounds: const Rect.fromLTWH(20, 20, 120, 40));
    p.graphics.drawString('$i', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 200), bounds: Rect.fromLTWH(s.width / 2 - 80, s.height / 2 - 120, 300, 260));
    p.graphics.drawString('TOP', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 30), bounds: Rect.fromLTWH(s.width / 2 - 30, 20, 120, 40));
  }
  return Uint8List.fromList(d.saveSync());
}

void main() {
  test('writes imposed PDFs for visual check', () {
    final dir = Directory('/tmp/impose')..createSync(recursive: true);
    final src = SourceDoc.fromPdf('s.pdf', sample(8, landscapeAt3: true));
    void out(String n, PrintSettings s) {
      final l = Imposer(s, src.sizes).build();
      File('${dir.path}/$n.pdf').writeAsBytesSync(src.impose(l));
    }

    out('1up', PrintSettings());
    out('2up', PrintSettings(nUp: 2));
    out('4up', PrintSettings(nUp: 4, nupBorders: true));
    out('6up', PrintSettings(nUp: 6));
    out('booklet_rtl', PrintSettings(booklet: true));
    out('booklet_ltr', PrintSettings(booklet: true, bookletDir: BookletDir.ltr));
    out('poster', PrintSettings(poster: true, pageRange: '1'));
    out('actual50', PrintSettings(scaling: Scaling.custom, customScale: 50));
  });
}
