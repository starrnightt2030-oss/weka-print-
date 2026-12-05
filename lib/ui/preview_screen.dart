import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import 'advanced_screen.dart';
import 'scope.dart';
import 'sheet_preview.dart';
import 'theme.dart';
import 'widgets.dart';

class PreviewScreen extends StatefulWidget {
  final int initial;
  const PreviewScreen({super.key, this.initial = 0});
  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  late int side = widget.initial;
  bool margins = true;

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final d = a.doc;
    final l = d == null ? null : a.layoutFor(d, a.settings);
    if (d == null || l == null || l.sides.isEmpty) {
      return Scaffold(appBar: AppBar(title: const Text('المعاينة')), body: const Center(child: Text('مفيش صفحات')));
    }
    if (side >= l.sides.length) side = l.sides.length - 1;
    final duplex = l.duplex != Sides.one;
    final sheet = duplex ? side ~/ 2 : side;
    final s = a.settings;
    final dir = s.booklet
        ? (s.bookletDir == BookletDir.rtl ? 'الكتيب بيفتح من اليمين زي الكتب العربي' : 'الكتيب بيفتح من الشمال')
        : (s.nUp > 1 ? (s.nupOrder.name.endsWith('Rtl') ? 'الصفحات بتترتب من اليمين للشمال' : 'الصفحات بتترتب من الشمال لليمين') : 'صفحة في كل ورقة');
    return Scaffold(
      appBar: AppBar(title: const Text('المعاينة'), actions: [
        Padding(padding: const EdgeInsets.only(left: 12), child: Center(child: Sub('${s.paper.label} · ${l.sheetsPerCopy} ورقة', size: 13))),
      ]),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(children: [
          if (duplex)
            Seg<int>(
              options: const [(0, 'وش الورقة'), (1, 'ضهر الورقة')],
              value: side % 2,
              onChanged: (v) => setState(() => side = sheet * 2 + v),
            ),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: const Color(0xFFDCE2EE), borderRadius: BorderRadius.circular(20)),
              child: InteractiveViewer(
                maxScale: 5,
                child: SheetPreview(doc: d, settings: s, layout: l, side: side, margin: a.selected?.caps?.marginPt ?? 11.34, showMargins: margins),
              ),
            ),
          ),
          const SizedBox(height: 6),
          InkWell(
            onTap: () => setState(() => margins = !margins),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 16, height: 0, decoration: BoxDecoration(border: Border(top: BorderSide(color: margins ? C.orange : C.line, width: 2)))),
                const SizedBox(width: 6),
                Sub(margins ? 'الخط البرتقالي: الحواف اللي الطابعة مش بتطبعها' : 'إظهار حواف الطابعة', color: const Color(0xFF7A4A12)),
              ]),
            ),
          ),
          Row(children: [
            Btn('›', secondary: true, onTap: side > 0 ? () => setState(() => side -= duplex ? 2 : 1) : null),
            Expanded(
              child: Column(children: [
                Text('ورقة ${sheet + 1} من ${l.sheetsPerCopy}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                Sub(l.sides[side].label != null ? 'قطعة ${l.sides[side].label}' : _pagesOn(l.sides[side].items.map((e) => e.src + 1).toList())),
              ]),
            ),
            Btn('‹', secondary: true, onTap: (duplex ? sheet * 2 + 2 : side + 1) < l.sides.length ? () => setState(() => side = duplex ? sheet * 2 + 2 : side + 1) : null),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            height: 58,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: l.sheetsPerCopy,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => InkWell(
                onTap: () => setState(() => side = duplex ? i * 2 : i),
                child: Container(
                  width: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: i == sheet ? C.blue : C.line, width: i == sheet ? 2.5 : 1.5)),
                  child: Text('${i + 1}', style: TextStyle(fontWeight: i == sheet ? FontWeight.w700 : FontWeight.w400)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(children: [
              Expanded(child: Text(dir)),
              TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AdvancedScreen())), child: const Text('تعديل')),
            ]),
          ),
        ]),
      ),
    );
  }

  static String _pagesOn(List<int> p) {
    if (p.isEmpty) return 'فاضية';
    if (p.length == 1) return 'صفحة ${p.first}';
    return 'صفحات ${p.join('، ')}';
  }
}
