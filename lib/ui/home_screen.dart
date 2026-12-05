import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../services/printer.dart';
import 'advanced_screen.dart';
import 'file_screen.dart';
import 'preview_screen.dart';
import 'print_sheet.dart';
import 'scope.dart';
import 'settings_panels.dart';
import 'shell.dart';
import 'sheet_preview.dart';
import 'theme.dart';
import 'widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    return Stack(children: [
      ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 190),
        children: [
          const _Header(),
          const SizedBox(height: 8),
          PrinterCard(onTap: () => Shell.go(context, 2)),
          const SizedBox(height: 12),
          const FileCard(),
          const SizedBox(height: 12),
          if (a.doc != null) ...[const PreviewCard(), const SizedBox(height: 12)],
          const AppCard(child: BasicSettings()),
          const SizedBox(height: 12),
          AppCard(
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AdvancedScreen())),
            child: Row(children: [
              const IconBox(Icons.tune),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('إعدادات متقدمة', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  Sub(advancedSummary(a.settings)),
                ]),
              ),
              const Icon(Icons.chevron_left, color: C.sub),
            ]),
          ),
        ],
      ),
      const Positioned(left: 12, right: 12, bottom: 10, child: PrintBar()),
    ]);
  }
}

String advancedSummary(PrintSettings s) {
  final q = switch (s.quality) { Quality.draft => 'مسودة', Quality.normal => 'جودة عادية', Quality.high => 'جودة عالية' };
  final sc = switch (s.scaling) { Scaling.fit => 'ملائم للورقة', Scaling.actual => 'الحجم الفعلي', Scaling.custom => '${s.customScale}%' };
  final mode = s.poster ? 'بوستر ${s.posterCols}×${s.posterRows}' : (s.booklet ? 'كتيب ${s.bookletDir == BookletDir.rtl ? 'عربي' : 'إنجليزي'}' : (s.nUp > 1 ? '${s.nUp} في الورقة' : 'صفحة في الورقة'));
  return [q, if (!s.booklet && !s.poster && s.nUp == 1) sc, mode, if (s.reverse) 'ترتيب معكوس'].join(' · ');
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Row(children: [
        const Logo(size: 44),
        const SizedBox(width: 10),
        const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Printivo', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, height: 1.1)),
          Text('طباعة ذكية واحترافية', style: TextStyle(fontSize: 12, color: C.sub, fontWeight: FontWeight.w600)),
        ]),
        const Spacer(),
        IconButton(
          tooltip: 'دوّر على الطابعات',
          onPressed: () => appRead(context).refreshPrinters(),
          icon: const Icon(Icons.refresh, color: C.ink),
        ),
      ]),
    );
  }
}

class PrinterCard extends StatelessWidget {
  final VoidCallback onTap;
  const PrinterCard({super.key, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final p = a.selected;
    final low = p == null ? null : a.lowestMarker(p);
    return Material(
      color: C.navy,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            IconBox(p?.conn == Conn.usb ? Icons.usb : Icons.print, bg: Colors.white.withValues(alpha: .12), fg: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('الطابعة', style: TextStyle(fontSize: 12, color: Color(0xFFAFC0E6))),
                Text(p?.name ?? 'اختار طابعة', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                if (p != null)
                  Wrap(spacing: 10, children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: a.isWarning(p) ? const Color(0xFFFF6B6B) : const Color(0xFF4ADE80))),
                      const SizedBox(width: 4),
                      Text(a.statusLine(p), style: const TextStyle(fontSize: 12, color: Color(0xFFD5DDF0))),
                    ]),
                    if (low != null) Text('حبر ${low.level}%', style: const TextStyle(fontSize: 12, color: Color(0xFFD5DDF0))),
                    Text(p.subtitle, style: const TextStyle(fontSize: 12, color: Color(0xFFD5DDF0))),
                  ])
                else
                  Text(a.searching ? 'بندوّر على الواي فاي…' : 'اضغط هنا لاختيار أو إضافة طابعة', style: const TextStyle(fontSize: 12, color: Color(0xFFD5DDF0))),
              ]),
            ),
            const Text('تغيير', style: TextStyle(fontSize: 13, color: Color(0xFF9DB6FF), fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

class FileCard extends StatelessWidget {
  const FileCard({super.key});
  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final d = a.doc;
    void open() => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FileScreen()));
    if (d == null) {
      return Material(
        color: C.blue,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: open,
          child: const Padding(
            padding: EdgeInsets.all(20),
            child: Row(children: [
              IconBox(Icons.upload_file, bg: Color(0x29FFFFFF), fg: Colors.white, size: 52),
              SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('اختار ملف للطباعة', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
                  Text('PDF أو صور، من الموبايل أو لينك أو من العميل', style: TextStyle(fontSize: 13, color: Color(0xFFDCE5FF))),
                ]),
              ),
            ]),
          ),
        ),
      );
    }
    final mb = (d.byteSize / 1024 / 1024).toStringAsFixed(1);
    return AppCard(
      onTap: open,
      child: Row(children: [
        Container(
          width: 46,
          height: 58,
          alignment: Alignment.bottomCenter,
          padding: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(color: d.origin == 'image' ? C.okSoft : C.badSoft, borderRadius: BorderRadius.circular(8)),
          child: Text(d.origin == 'image' ? 'صور' : 'PDF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: d.origin == 'image' ? C.ok : C.bad)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            Sub('${d.pageCount} صفحة · $mb ميجا'),
          ]),
        ),
        const Text('ملف تاني', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.blue)),
      ]),
    );
  }
}

class PreviewCard extends StatefulWidget {
  const PreviewCard({super.key});
  @override
  State<PreviewCard> createState() => _PreviewCardState();
}

class _PreviewCardState extends State<PreviewCard> {
  int side = 0;
  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final d = a.doc!;
    final l = a.layoutFor(d, a.settings);
    if (l == null || l.sides.isEmpty) {
      return const AppCard(child: Sub('مفيش صفحات مختارة', color: C.bad));
    }
    if (side >= l.sides.length) side = 0;
    final duplex = l.duplex != Sides.one;
    final sheet = duplex ? side ~/ 2 + 1 : side + 1;
    final face = duplex ? (side.isEven ? ' · وش' : ' · ضهر') : '';
    return AppCard(
      child: Column(children: [
        Row(children: [
          const Lbl('المعاينة زي ما هتطلع على الورق'),
          const Spacer(),
          TextButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PreviewScreen(initial: side))),
            child: const Text('تكبير'),
          ),
        ]),
        Container(
          height: 280,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(color: const Color(0xFFE4E9F3), borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            IconButton(onPressed: side > 0 ? () => setState(() => side--) : null, icon: const Icon(Icons.chevron_right), tooltip: 'السابقة'),
            Expanded(
              child: GestureDetector(
                onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PreviewScreen(initial: side))),
                child: SheetPreview(doc: d, settings: a.settings, layout: l, side: side, margin: a.selected?.caps?.marginPt ?? 11.34),
              ),
            ),
            IconButton(onPressed: side < l.sides.length - 1 ? () => setState(() => side++) : null, icon: const Icon(Icons.chevron_left), tooltip: 'التالية'),
          ]),
        ),
        const SizedBox(height: 8),
        Sub('ورقة $sheet من ${l.sheetsPerCopy}$face', size: 13),
      ]),
    );
  }
}

/// Sticky summary + print button.
class PrintBar extends StatelessWidget {
  const PrintBar({super.key});
  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final s = a.settings;
    final e = a.estimate(a.doc, s);
    final ready = a.doc != null && e.sheets > 0;
    final sides = switch (s.effectiveSides) { Sides.one => 'وش واحد', _ => 'وشين' };
    final color = s.color == ColorMode.color ? 'ألوان' : 'أبيض وأسود';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.navy, borderRadius: BorderRadius.circular(22), boxShadow: const [BoxShadow(color: Color(0x400B1B3F), blurRadius: 24, offset: Offset(0, -4))]),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (ready)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${s.copies} نسخة · ${e.sheetsPerCopy} ورق للنسخة · $sides · $color',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Color(0xFFC9D4EE))),
                  Text('${e.sheets} ورقة ${s.paper.label}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                const Text('تقريبًا', style: TextStyle(fontSize: 12, color: Color(0xFFC9D4EE))),
                Text(money(e.cost), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.orange)),
              ]),
            ]),
          ),
        if (ready) const SizedBox(height: 10),
        Row(children: [
          Btn('للطابور', color: Colors.white.withValues(alpha: .12), onTap: ready
              ? () {
                  a.addJob();
                  toast(context, 'اتضاف للطابور');
                }
              : null),
          const SizedBox(width: 8),
          Expanded(
            child: Btn(ready ? 'اطبع دلوقتي' : 'اختار ملف الأول',
                icon: Icons.print, color: const Color(0xFF2F6BFF), height: 52, onTap: ready ? () => showPrintSheet(context) : () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FileScreen()))),
          ),
        ]),
      ]),
    );
  }
}
