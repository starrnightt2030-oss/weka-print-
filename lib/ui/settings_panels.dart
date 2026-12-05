import 'package:material_ui/material_ui.dart';

import '../core/imposition.dart';
import '../core/models.dart';
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';

const _gap = SizedBox(height: 12);
const _gap6 = SizedBox(height: 6);

/// Copies, color, sides, paper, pages: the everyday settings.
class BasicSettings extends StatelessWidget {
  final bool showTemplates;
  const BasicSettings({super.key, this.showTemplates = true});

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final s = a.settings;
    final caps = a.selected?.caps;
    final colorOk = a.selected == null || a.selected!.color || caps == null || caps.color;
    void set(VoidCallback f) {
      f();
      a.touch();
    }

    final custom = !PaperSize.standard.take(3).contains(s.paper);
    final pages = a.doc?.pageCount ?? 0;
    final rangeMode = s.pageRange.isEmpty ? 0 : 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (showTemplates && a.templates.isNotEmpty) ...[
        SizedBox(
          height: 40,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final t in a.templates) ...[
              Pill(t.name, height: 38, onTap: () {
                a.applyTemplate(t);
                toast(context, 'اتطبّق قالب «${t.name}»');
              }),
              const SizedBox(width: 8),
            ],
          ]),
        ),
        _gap,
      ],
      Row(children: [
        const Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Lbl('عدد النسخ')]),
        ),
        Stepper2(value: s.copies, onChanged: (v) => set(() => s.copies = v)),
      ]),
      if (s.copies > 1)
        ToggleRow(
          title: 'تجميع النسخ',
          subtitle: s.collate ? 'كل نسخة كاملة ورا التانية' : 'كل صفحة بعدد النسخ',
          value: s.collate,
          onChanged: (v) => set(() => s.collate = v),
        ),
      _gap,
      const Lbl('اللون'),
      _gap6,
      Seg<ColorMode>(
        options: const [(ColorMode.color, 'ألوان'), (ColorMode.mono, 'أبيض وأسود')],
        value: colorOk ? s.color : ColorMode.mono,
        onChanged: colorOk ? (v) => set(() => s.color = v) : null,
      ),
      if (!colorOk) const Padding(padding: EdgeInsets.only(top: 4), child: Sub('الطابعة دي أبيض وأسود بس')),
      _gap,
      const Lbl('الطباعة على الورقة'),
      _gap6,
      Seg<Sides>(
        options: const [(Sides.one, 'وش واحد'), (Sides.longEdge, 'وشين · طولي'), (Sides.shortEdge, 'وشين · عرضي')],
        value: s.booklet ? Sides.shortEdge : s.sides,
        onChanged: s.booklet || s.poster ? null : (v) => set(() => s.sides = v),
      ),
      if (s.sides != Sides.one && a.selected != null && !a.selected!.duplex && caps != null && !caps.duplex)
        const Padding(padding: EdgeInsets.only(top: 4), child: Sub('الطابعة دي ممكن متكونش بتطبع وشين أوتوماتيك', color: C.bad)),
      _gap,
      const Lbl('مقاس الورق'),
      _gap6,
      PillGrid(columns: 4, children: [
        for (final p in PaperSize.standard.take(3)) Pill(p.label, on: s.paper == p, onTap: () => set(() => s.paper = p)),
        Pill(custom ? s.paper.label : 'المزيد', on: custom, onTap: () => _paperSheet(context)),
      ]),
      _gap,
      Row(children: [const Lbl('الصفحات'), const Spacer(), if (pages > 0) Sub('$pages صفحة في الملف')]),
      _gap6,
      Seg<int>(
        options: const [(0, 'الكل'), (1, 'صفحات محددة')],
        value: rangeMode,
        onChanged: (v) {
          if (v == 0) {
            set(() => s.pageRange = '');
          } else {
            _rangeDialog(context);
          }
        },
      ),
      if (rangeMode == 1) Padding(padding: const EdgeInsets.only(top: 6), child: Sub('الصفحات: ${s.pageRange}', color: C.ink, size: 13.5)),
      _gap6,
      Seg<PageSubset>(
        options: const [(PageSubset.all, 'كل الصفحات'), (PageSubset.odd, 'الفردي'), (PageSubset.even, 'الزوجي')],
        value: s.subset,
        onChanged: (v) => set(() => s.subset = v),
      ),
    ]);
  }
}

Future<void> _rangeDialog(BuildContext context) async {
  final a = appRead(context);
  final c = TextEditingController(text: a.settings.pageRange);
  final n = a.doc?.pageCount ?? 9999;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final sel = parsePageRange(c.text, n);
      return AlertDialog(
        title: const Text('الصفحات اللي هتتطبع'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Sub('اكتب الأرقام أو المدى وافصل بفاصلة، مثلًا: 1-5, 8, 11-13'),
          const SizedBox(height: 10),
          TextField(
            controller: c,
            autofocus: true,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.text,
            onChanged: (_) => setS(() {}),
          ),
          const SizedBox(height: 6),
          if (c.text.trim().isNotEmpty)
            Sub(sel == null ? 'في رقم غلط أو أكبر من عدد الصفحات ($n)' : '${sel.length} صفحة من $n', color: sel == null ? C.bad : C.ok),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: sel == null && c.text.trim().isNotEmpty
                ? null
                : () {
                    a.settings.pageRange = c.text.trim();
                    a.touch();
                    Navigator.pop(ctx);
                  },
            child: const Text('تمام'),
          ),
        ],
      );
    }),
  );
}

Future<void> _paperSheet(BuildContext context) async {
  final a = appRead(context);
  final w = TextEditingController(), h = TextEditingController();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('مقاس الورق', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        PillGrid(columns: 3, children: [
          for (final p in PaperSize.standard)
            Pill(p.label, on: a.settings.paper == p, onTap: () {
              a.settings.paper = p;
              a.touch();
              Navigator.pop(ctx);
            }),
        ]),
        const SizedBox(height: 16),
        const Lbl('مقاس مخصص بالملّي'),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: TextField(controller: w, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'العرض'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: h, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'الطول'))),
          const SizedBox(width: 8),
          Btn('تمام', onTap: () {
            final a1 = double.tryParse(w.text), b1 = double.tryParse(h.text);
            if (a1 == null || b1 == null || a1 < 50 || b1 < 50 || a1 > 1200 || b1 > 1200) return;
            a.settings.paper = PaperSize.custom(a1, b1);
            a.touch();
            Navigator.pop(ctx);
          }),
        ]),
      ]),
    ),
  );
}

/// Quality, orientation, tray, scaling, N-up, booklet, poster.
class AdvancedSettings extends StatelessWidget {
  const AdvancedSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final s = a.settings;
    final caps = a.selected?.caps;
    void set(VoidCallback f) {
      f();
      a.touch();
    }

    Widget card(List<Widget> c) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: c)),
        );
    final sources = caps?.sources ?? const [];
    final layout = a.doc == null ? null : a.layoutFor(a.doc!, s);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      card([
        const Lbl('جودة الطباعة'),
        _gap6,
        Seg<Quality>(
          options: const [(Quality.draft, 'مسودة · سريع'), (Quality.normal, 'عادية'), (Quality.high, 'عالية · أبطأ')],
          value: s.quality,
          onChanged: (v) => set(() => s.quality = v),
        ),
      ]),
      card([
        const Lbl('ترتيب الورق'),
        ToggleRow(
          title: 'اعكس ترتيب الورق',
          subtitle: 'آخر ورقة تطلع الأول، مفيد للطابعات اللي بتطلّع الورق وشه لفوق',
          value: s.reverse,
          onChanged: (v) => set(() => s.reverse = v),
        ),
      ]),
      card([
        const Lbl('اتجاه الورقة'),
        _gap6,
        Seg<PageOrient>(
          options: const [(PageOrient.auto, 'تلقائي'), (PageOrient.portrait, 'طولي'), (PageOrient.landscape, 'عرضي')],
          value: s.orientation,
          onChanged: (v) => set(() => s.orientation = v),
        ),
        if (sources.length > 1) ...[
          _gap,
          const Lbl('درج الورق'),
          _gap6,
          Wrap(spacing: 6, runSpacing: 6, children: [
            Pill('تلقائي', on: s.tray == 'auto', onTap: () => set(() => s.tray = 'auto')),
            for (final t in sources.where((t) => t != 'auto'))
              Pill(_trayName(t), on: s.tray == t, onTap: () => set(() => s.tray = t)),
          ]),
        ],
      ]),
      card([
        const Lbl('ضبط حجم الصفحة على الورقة'),
        _gap6,
        Seg<Scaling>(
          options: const [(Scaling.fit, 'ملائم للورقة'), (Scaling.actual, 'الحجم الفعلي'), (Scaling.custom, 'نسبة مخصصة')],
          value: s.scaling,
          onChanged: s.nUp > 1 || s.booklet || s.poster ? null : (v) => set(() => s.scaling = v),
        ),
        if (s.scaling == Scaling.custom && s.nUp == 1 && !s.booklet && !s.poster) ...[
          _gap6,
          Row(children: [const Text('النسبة'), const Spacer(), Text('${s.customScale}%', style: const TextStyle(fontWeight: FontWeight.w700))]),
          Slider(value: s.customScale.toDouble(), min: 25, max: 400, divisions: 75, onChanged: (v) => set(() => s.customScale = v.round())),
        ],
        if (s.nUp > 1 || s.booklet || s.poster) const Sub('بيتظبط لوحده مع الإعداد اللي تحت'),
      ]),
      card([
        const Lbl('أكتر من صفحة في الورقة'),
        _gap6,
        PillGrid(columns: 4, children: [
          for (final n in nupValues)
            _NupButton(n: n, on: s.nUp == n && !s.booklet && !s.poster, onTap: () => set(() {
                  s.nUp = n;
                  if (n > 1) {
                    s.booklet = false;
                    s.poster = false;
                  }
                })),
        ]),
        if (s.nUp > 1) ...[
          _gap,
          const Lbl('ترتيب الصفحات'),
          _gap6,
          PillGrid(columns: 2, children: [
            for (final o in const [
              (NupOrder.rowsRtl, 'أفقي · من اليمين'),
              (NupOrder.rowsLtr, 'أفقي · من الشمال'),
              (NupOrder.colsRtl, 'رأسي · من اليمين'),
              (NupOrder.colsLtr, 'رأسي · من الشمال'),
            ])
              Pill(o.$2, on: s.nupOrder == o.$1, onTap: () => set(() => s.nupOrder = o.$1)),
          ]),
          ToggleRow(title: 'إطار حوالين كل صفحة', value: s.nupBorders, onChanged: (v) => set(() => s.nupBorders = v)),
        ],
      ]),
      card([
        ToggleRow(
          title: 'كتيب',
          bold: true,
          subtitle: 'الصفحات تترتب عشان تطبّق الورق من النص وتدبّسه',
          value: s.booklet,
          onChanged: (v) => set(() {
            s.booklet = v;
            if (v) {
              s.poster = false;
              s.nUp = 1;
            }
          }),
        ),
        if (s.booklet) ...[
          _gap6,
          Seg<BookletDir>(
            options: const [(BookletDir.rtl, 'عربي · يفتح من اليمين'), (BookletDir.ltr, 'إنجليزي · من الشمال')],
            value: s.bookletDir,
            onChanged: (v) => set(() => s.bookletDir = v),
          ),
          _gap6,
          Row(children: [
            const Expanded(child: Text('قسّمه ملازم (عدد الورق في الملزمة)')),
            Stepper2(value: s.bookletSheetsPerSignature, min: 0, max: 50, onChanged: (v) => set(() => s.bookletSheetsPerSignature = v)),
          ]),
          const Sub('صفر = كتيب واحد'),
          _gap6,
          if (layout != null)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: C.blueSoft, borderRadius: BorderRadius.circular(10)),
              child: Text(
                  '${a.doc!.pageCount} صفحة = ${layout.sheetsPerCopy} ورقة ${s.paper.label} وشين على الحافة القصيرة. الإعداد ده بيتظبط لوحده، والكتيب المطبّق بيطلع ${_half(s.paper)}',
                  style: const TextStyle(fontSize: 13, color: Color(0xFF1E3A8A))),
            ),
        ],
      ]),
      card([
        ToggleRow(
          title: 'بوستر',
          bold: true,
          subtitle: 'تكبير الصفحة على كذا ورقة وتلزقهم جنب بعض',
          value: s.poster,
          onChanged: (v) => set(() {
            s.poster = v;
            if (v) {
              s.booklet = false;
              s.nUp = 1;
            }
          }),
        ),
        if (s.poster) ...[
          _gap6,
          PillGrid(columns: 4, children: [
            for (final g in const [(2, 2), (3, 3), (4, 4), (2, 3)])
              Pill('${g.$1} × ${g.$2}', on: s.posterCols == g.$1 && s.posterRows == g.$2, onTap: () => set(() {
                    s.posterCols = g.$1;
                    s.posterRows = g.$2;
                  })),
          ]),
          _gap6,
          Row(children: [
            const Expanded(child: Text('تداخل للّزق (ملّي)')),
            Stepper2(value: s.posterOverlapMm.round(), min: 0, max: 30, onChanged: (v) => set(() => s.posterOverlapMm = v.toDouble())),
          ]),
          ToggleRow(title: 'علامات القص', value: s.posterCutMarks, onChanged: (v) => set(() => s.posterCutMarks = v)),
          const Sub('كل ورقة عليها حرف ورقم (A1، A2…) عشان تعرف مكانها'),
        ],
      ]),
    ]);
  }
}

String _half(PaperSize p) => switch (p.label) { 'A4' => 'مقاس A5', 'A3' => 'مقاس A4', 'A5' => 'مقاس A6', _ => 'نص المقاس' };

String _trayName(String t) {
  const m = {'main': 'الدرج الرئيسي', 'manual': 'يدوي', 'by-pass-tray': 'يدوي', 'tray-1': 'درج 1', 'tray-2': 'درج 2', 'tray-3': 'درج 3', 'top': 'فوق', 'bottom': 'تحت', 'rear': 'ورا', 'photo': 'ورق صور'};
  return m[t] ?? t;
}

class _NupButton extends StatelessWidget {
  final int n;
  final bool on;
  final VoidCallback onTap;
  const _NupButton({required this.n, required this.on, required this.onTap});
  @override
  Widget build(BuildContext context) {
    const shapes = {1: (1, 1, false), 2: (2, 1, true), 4: (2, 2, false), 6: (3, 2, true), 8: (4, 2, true), 9: (3, 3, false), 16: (4, 4, false)};
    final g = shapes[n]!;
    final w = g.$3 ? 34.0 : 24.0, h = g.$3 ? 24.0 : 34.0;
    final fg = on ? Colors.white : const Color(0xFF8D9AB5);
    return Material(
      color: on ? C.blue : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: on ? C.blue : C.line, width: 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: 76,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
              width: w,
              height: h,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(border: Border.all(color: fg, width: 1.5), borderRadius: BorderRadius.circular(2)),
              child: GridView.count(
                crossAxisCount: g.$1,
                mainAxisSpacing: 1.5,
                crossAxisSpacing: 1.5,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: ((w - 7) / g.$1) / ((h - 7) / g.$2),
                children: List.generate(n, (_) => DecoratedBox(decoration: BoxDecoration(color: on ? Colors.white : const Color(0xFFB7C3DA), borderRadius: BorderRadius.circular(1)))),
              ),
            ),
            const SizedBox(height: 6),
            Text('$n', style: TextStyle(fontWeight: FontWeight.w700, color: on ? Colors.white : C.ink)),
          ]),
        ),
      ),
    );
  }
}
