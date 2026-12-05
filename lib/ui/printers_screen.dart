import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/ipp/ipp_client.dart';
import '../core/models.dart';
import '../services/engine.dart';
import '../services/printer.dart';
import '../services/test_page.dart';
import '../services/usb.dart';
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';

class PrintersScreen extends StatefulWidget {
  const PrintersScreen({super.key});
  @override
  State<PrintersScreen> createState() => _PrintersScreenState();
}

class _PrintersScreenState extends State<PrintersScreen> {
  final ip = TextEditingController();
  int mode = 0;
  bool adding = false;
  String? addMsg;

  Future<void> add() async {
    final a = appRead(context);
    if (ip.text.trim().isEmpty) return;
    setState(() {
      adding = true;
      addMsg = null;
    });
    final p = await a.addByIp(ip.text, mode);
    if (!mounted) return;
    setState(() {
      adding = false;
      addMsg = p == null ? 'مفيش طابعة بترد على ${ip.text.trim()}. اتأكد من الرقم وإن الطابعة شغالة وعلى نفس الشبكة' : 'اتضافت: ${p.name}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final list = [...a.printers]..sort((x, y) => (y.online ? 1 : 0) - (x.online ? 1 : 0));
    final online = list.where((p) => p.online).length;
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
      Row(children: [
        const Expanded(child: Text('الطابعات', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
        Btn('دوّر تاني', secondary: true, icon: Icons.refresh, height: 44, onTap: a.searching ? null : a.refreshPrinters),
      ]),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: C.blueSoft, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            if (a.searching) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) else const Icon(Icons.wifi, size: 18, color: C.blue),
            const SizedBox(width: 8),
            Expanded(child: Text(a.searching ? 'بندوّر على الشبكة وعلى وصلة USB…' : 'لقينا $online طابعة شغالة', style: const TextStyle(color: Color(0xFF1E3A8A)))),
            TextButton(onPressed: a.scanProgress >= 0 ? null : a.deepScan, child: const Text('بحث عميق')),
          ]),
          if (a.scanProgress >= 0) ...[
            Bar(a.scanProgress, height: 6),
            const SizedBox(height: 4),
            const Sub('بنفحص كل الأجهزة على الشبكة… الطابعات اللي مش بتعلن عن نفسها هتظهر هنا'),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      for (final p in list) ...[_PrinterTile(p), const SizedBox(height: 12)],
      if (list.isEmpty && !a.searching)
        const AppCard(child: Sub('مفيش طابعات لسه. اتأكد إن الموبايل على نفس واي فاي الطابعة، أو جرّب «بحث عميق»، أو ضيفها بالـ IP تحت، أو وصّلها بوصلة OTG.', size: 14)),
      if (Usb.supported)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppCard(
            onTap: () {
              final s = a.systemDialog;
              a.upsertPrinter(s, select: true);
            },
            child: const Row(children: [
              IconBox(Icons.phone_android),
              SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('خدمة الطباعة في الموبايل', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  Sub('حل احتياطي: بيستخدم إضافات الطباعة المتسطبة (Mopria، HP، Canon…) لو طابعتك مش بتشتغل مباشرة'),
                ]),
              ),
            ]),
          ),
        ),
      AppCard(
        color: C.navy,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('إضافة طابعة بالـ IP', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
          const SizedBox(height: 4),
          const Text('عنوان الطابعة بتلاقيه في ورقة الإعدادات اللي بتطبعها الطابعة، أو من شاشتها في «الشبكة»', style: TextStyle(fontSize: 13, color: Color(0xFFC9D4EE))),
          const SizedBox(height: 10),
          TextField(
            controller: ip,
            textDirection: TextDirection.ltr,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(color: C.ink),
            decoration: const InputDecoration(hintText: '192.168.1.50', fillColor: Colors.white),
            onSubmitted: (_) => add(),
          ),
          const SizedBox(height: 10),
          Seg<int>(dark: true, options: const [(0, 'تلقائي'), (1, 'IPP'), (2, 'منفذ 9100')], value: mode, onChanged: (v) => setState(() => mode = v)),
          const SizedBox(height: 10),
          Btn(adding ? 'بيجرّب الاتصال…' : 'جرّب الاتصال وضيفها', color: const Color(0xFF2F6BFF), onTap: adding ? null : add),
          if (addMsg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(addMsg!, style: const TextStyle(color: Color(0xFFFFD08A)))),
        ]),
      ),
    ]);
  }
}

class _PrinterTile extends StatelessWidget {
  final Printer p;
  const _PrinterTile(this.p);

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final sel = a.selected?.id == p.id;
    final warn = a.isWarning(p);
    final caps = p.caps;
    final markers = caps?.markers.where((m) => m.level >= 0).toList() ?? [];
    final reasons = caps?.stateReasons.where((r) => !r.endsWith('-report')).map(reasonTextAr).toSet().toList() ?? [];
    final feats = <String>[
      if (p.color || caps?.color == true) 'ألوان' else 'أبيض وأسود',
      if (p.duplex || caps?.duplex == true) 'وشين أوتوماتيك',
      if (caps?.formats.contains('application/pdf') == true) 'بتقبل PDF مباشرة',
      if (caps != null && caps.formats.contains('image/pwg-raster')) 'IPP Everywhere',
      if (p.conn == Conn.raw || p.conn == Conn.usb && caps == null) 'لغة: ${_langName(PrintEngine.resolveLang(p, a.settings))}',
    ];
    return AppCard(
      onTap: () => a.select(p),
      border: sel ? Border.all(color: C.blue, width: 2) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          sel
              ? const IconBox(Icons.check, bg: C.blue, fg: Colors.white)
              : IconBox(p.conn == Conn.usb ? Icons.usb : (p.conn == Conn.system ? Icons.computer : Icons.print), bg: warn ? C.badSoft : C.blueSoft, fg: warn ? C.bad : C.blue),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              Sub(p.subtitle),
            ]),
          ),
          Tag(a.statusLine(p), fg: warn ? C.bad : C.ok, bg: warn ? C.badSoft : C.okSoft),
          IconButton(tooltip: 'إعدادات الطابعة', icon: const Icon(Icons.more_vert), onPressed: () => _printerSheet(context, p)),
        ]),
        if (markers.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final m in markers.take(6)) ...[
              Expanded(
                child: Column(children: [
                  Bar(m.level / 100, color: _hex(m.color)),
                  const SizedBox(height: 3),
                  Text('${_markerLabel(m.name, m.color)} ${m.level}%', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: C.sub)),
                ]),
              ),
              const SizedBox(width: 6),
            ],
          ]),
        ],
        if (reasons.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: warn ? C.badSoft : C.orangeSoft, borderRadius: BorderRadius.circular(10)),
            child: Text(reasons.join('، '), style: TextStyle(fontSize: 13, color: warn ? C.bad : const Color(0xFF8A3B00))),
          ),
        ],
        if (p.lastError != null && !p.online) ...[const SizedBox(height: 6), Sub(p.lastError!, color: C.bad)],
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final f in feats)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8)),
              child: Text(f, style: const TextStyle(fontSize: 12)),
            ),
        ]),
      ]),
    );
  }
}

String reasonTextAr(String r) => reasonText(r);

String _langName(Lang l) => switch (l) {
      Lang.auto => 'تلقائي',
      Lang.pdf => 'PDF',
      Lang.postscript => 'PostScript',
      Lang.pcl => 'PCL',
      Lang.pwg => 'PWG Raster',
      Lang.urf => 'AirPrint',
    };

Color _hex(String c) {
  final m = RegExp(r'#([0-9a-fA-F]{6})').firstMatch(c);
  if (m == null) return C.navy;
  return Color(int.parse('ff${m[1]}', radix: 16));
}

String _markerLabel(String name, String color) {
  final n = name.toLowerCase(), c = color.toLowerCase();
  if (n.contains('cyan') || c.contains('#00ffff')) return 'سيان';
  if (n.contains('magenta') || c.contains('#ff00ff')) return 'ماجنتا';
  if (n.contains('yellow') || c.contains('#ffff00')) return 'أصفر';
  if (n.contains('drum') || n.contains('imaging')) return 'درام';
  if (n.contains('waste')) return 'الحبر الفاضي';
  if (n.contains('toner')) return 'تونر';
  if (n.contains('black') || c.contains('#000000')) return 'أسود';
  return name;
}

Future<void> _printerSheet(BuildContext context, Printer p) async {
  final a = appRead(context);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => AppScope(
      notifier: a,
      child: StatefulBuilder(builder: (ctx, setS) {
        final raw = p.conn == Conn.raw || p.conn == Conn.usb;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(p.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              Sub(p.subtitle),
              if (p.deviceId != null) Sub(p.deviceId!, size: 11),
              const SizedBox(height: 14),
              const Lbl('طريقة الإرسال'),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final l in raw ? Lang.values : const [Lang.auto, Lang.pdf, Lang.pwg, Lang.urf])
                  Pill(_langName(l), on: p.lang == l, onTap: () {
                    p.lang = l;
                    a.upsertPrinter(p);
                    setS(() {});
                  }),
              ]),
              const Sub('سيبها «تلقائي» إلا لو الطباعة بتطلع غلط'),
              const SizedBox(height: 14),
              Row(children: [
                const Expanded(child: Text('سرعتها (ورقة في الدقيقة)\nبتستخدم في توزيع النسخ')),
                Stepper2(value: p.speedPpm, min: 1, max: 200, onChanged: (v) {
                  p.speedPpm = v;
                  a.upsertPrinter(p);
                  setS(() {});
                }),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: Btn('اطبع صفحة تجربة', onTap: () {
                    Navigator.pop(ctx);
                    final doc = testPage(p.name, a.settings.paper);
                    final s = PrintSettings(paper: a.settings.paper, scaling: Scaling.actual);
                    final job = Job('t${DateTime.now().millisecondsSinceEpoch}', doc, s, [JobPart(p, 1)], 1, 1, 0);
                    a.queue.add(job);
                    a.runJob(job);
                    toast(context, 'صفحة التجربة اتبعتت، تابعها في الطابور');
                  }),
                ),
                const SizedBox(width: 8),
                Btn('شيلها', secondary: true, textColor: C.bad, onTap: () {
                  a.removePrinter(p);
                  Navigator.pop(ctx);
                }),
              ]),
            ]),
          ),
        );
      }),
    ),
  );
}
