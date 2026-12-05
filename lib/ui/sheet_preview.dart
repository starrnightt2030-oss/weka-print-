import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart' as rx;

import '../core/imposition.dart';
import '../core/models.dart';
import '../services/document.dart';
import 'theme.dart';

/// Draws one sheet side exactly as it will be sent to the printer:
/// the same imposed PDF the printer gets, rendered by PDFium.
class SheetPreview extends StatefulWidget {
  final SourceDoc doc;
  final PrintSettings settings;
  final Layout layout;
  final int side;
  final double margin; // hardware margin to outline, points
  final bool showMargins;
  const SheetPreview({super.key, required this.doc, required this.settings, required this.layout, required this.side, this.margin = 11.34, this.showMargins = false});

  @override
  State<SheetPreview> createState() => _SheetPreviewState();
}

class _SheetPreviewState extends State<SheetPreview> {
  static final Map<String, ui.Image> _cache = {};
  static final List<String> _order = [];
  ui.Image? _img;
  String? _key;
  bool _busy = false;

  String _k(int px) => '${identityHashCode(widget.doc)}|${jsonEncode(widget.settings.toJson())}|${widget.side}|$px';

  Future<void> _render(int px) async {
    final key = _k(px);
    if (key == _key) return;
    _key = key;
    final hit = _cache[key];
    if (hit != null) {
      setState(() => _img = hit);
      return;
    }
    if (_busy) return;
    _busy = true;
    try {
      if (widget.side >= widget.layout.sides.length) return;
      final pdf = widget.doc.impose(widget.layout, only: [widget.side]);
      final d = await rx.PdfDocument.openData(pdf);
      final p = d.pages.first;
      final h = (px * p.height / p.width).round();
      final im = await p.render(fullWidth: px.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xffffffff);
      final img = await im?.createImage();
      im?.dispose();
      await d.dispose();
      if (img != null) {
        _cache[key] = img;
        _order.add(key);
        if (_order.length > 24) _cache.remove(_order.removeAt(0))?.dispose();
        if (mounted && _key == key) setState(() => _img = img);
      }
    } catch (_) {
      // leave the previous image
    } finally {
      _busy = false;
      if (mounted && _key != null && _key != key) {
        final again = _key!;
        _key = null;
        final px2 = int.parse(again.split('|').last);
        _render(px2);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.layout;
    return LayoutBuilder(builder: (ctx, c) {
      final ratio = l.sheetW / l.sheetH;
      var w = c.maxWidth, h = w / ratio;
      if (c.maxHeight.isFinite && h > c.maxHeight) {
        h = c.maxHeight;
        w = h * ratio;
      }
      final px = (w * MediaQuery.devicePixelRatioOf(ctx)).clamp(100, 1400).round();
      WidgetsBinding.instance.addPostFrameCallback((_) => _render(px));
      final blank = widget.side < l.sides.length && l.sides[widget.side].blank;
      return Center(
        child: Container(
          width: w,
          height: h,
          decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x380B1B3F), blurRadius: 18, offset: Offset(0, 6))]),
          child: Stack(fit: StackFit.expand, children: [
            if (_img != null && !blank) RawImage(image: _img, fit: BoxFit.fill),
            if (_img == null && !blank) const Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))),
            if (blank) const Center(child: Text('ضهر فاضي', style: TextStyle(color: C.sub, fontSize: 13))),
            if (widget.showMargins)
              Positioned.fill(
                child: Padding(
                  padding: EdgeInsets.all(widget.margin / l.sheetW * w),
                  child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: C.orange.withValues(alpha: .8), width: 1))),
                ),
              ),
          ]),
        ),
      );
    });
  }
}
