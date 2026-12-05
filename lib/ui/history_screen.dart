import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import 'advanced_screen.dart';
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final t = a.today;
    Widget stat(String v, String l, {Color c = Colors.white}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(child: Text(v, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: c))),
            Text(l, style: const TextStyle(fontSize: 12, color: Color(0xFFDCE5FF))),
          ]),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
      const Text('السجل والحسابات', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: C.blue, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('النهارده', style: TextStyle(fontSize: 13, color: Color(0xFFDCE5FF))),
          const SizedBox(height: 6),
          Row(children: [stat('${t.sheets}', 'ورقة'), stat('${t.jobs}', 'شغلانة'), stat(money(t.money), 'تقريبًا', c: const Color(0xFFFFD08A))]),
        ]),
      ),
      const SizedBox(height: 12),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Lbl('آخر الشغل'),
          const SizedBox(height: 6),
          if (a.history.isEmpty) const Sub('لسه مفيش شغل.'),
          for (final h in a.history.take(40))
            Container(
              constraints: const BoxConstraints(minHeight: 60),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F6)))),
              child: Row(children: [
                IconBox(h.status == 'done' ? Icons.check : (h.status == 'failed' ? Icons.error_outline : Icons.block),
                    bg: h.status == 'done' ? C.okSoft : (h.status == 'failed' ? C.badSoft : C.seg),
                    fg: h.status == 'done' ? C.ok : (h.status == 'failed' ? C.bad : C.sub),
                    size: 40),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(h.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    Sub([
                      '${h.copies} نسخة',
                      '${h.sheets} ورقة',
                      h.printer,
                      '${h.at.hour.toString().padLeft(2, '0')}:${h.at.minute.toString().padLeft(2, '0')}${_day(h.at)}',
                    ].join(' · ')),
                    if (h.error != null) Sub(h.error!, color: C.bad),
                  ]),
                ),
                Text(h.status == 'done' ? money(h.cost) : (h.status == 'failed' ? 'فشل' : 'اتلغى'),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: h.status == 'done' ? C.ink : C.sub)),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Expanded(child: Lbl('القوالب')),
            TextButton(onPressed: () => saveTemplateDialog(context), child: const Text('+ احفظ الإعدادات الحالية')),
          ]),
          for (final t in a.templates)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(_summary(t.s), style: const TextStyle(fontSize: 12, color: C.sub)),
              onTap: () {
                a.applyTemplate(t);
                toast(context, 'اتطبّق «${t.name}»');
              },
              trailing: IconButton(tooltip: 'احذف', icon: const Icon(Icons.delete_outline), onPressed: () => a.deleteTemplate(t)),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Lbl('أسعارك (للحساب التقريبي)'),
          _Price('وش أبيض وأسود A4', a.prices.mono, (v) => a.prices.mono = v),
          _Price('وش ألوان A4', a.prices.color, (v) => a.prices.color = v),
          _Price('A3 بـ (× سعر A4)', a.prices.a3Factor, (v) => a.prices.a3Factor = v),
        ]),
      ),
    ]);
  }

  static String _day(DateTime d) {
    final n = DateTime.now();
    if (d.year == n.year && d.month == n.month && d.day == n.day) return '';
    return ' · ${d.day}/${d.month}';
  }

  static String _summary(PrintSettings s) {
    final parts = <String>[s.paper.label, s.effectiveSides == Sides.one ? 'وش واحد' : 'وشين', s.color == ColorMode.color ? 'ألوان' : 'أبيض وأسود'];
    if (s.booklet) parts.add('كتيب');
    if (s.poster) parts.add('بوستر');
    if (s.nUp > 1) parts.add('${s.nUp} في الورقة');
    return parts.join(' · ');
  }
}

class _Price extends StatefulWidget {
  final String label;
  final double value;
  final ValueChanged<double> set;
  const _Price(this.label, this.value, this.set);
  @override
  State<_Price> createState() => _PriceState();
}

class _PriceState extends State<_Price> {
  late final c = TextEditingController(text: _fmt(widget.value));
  static String _fmt(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 58,
      child: Row(children: [
        Expanded(child: Text(widget.label, style: const TextStyle(fontSize: 15))),
        SizedBox(
          width: 90,
          child: TextField(
            controller: c,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (t) {
              final v = double.tryParse(t.replaceAll('٫', '.'));
              if (v != null && v >= 0) {
                widget.set(v);
                appRead(context).savePrices();
              }
            },
          ),
        ),
        const SizedBox(width: 6),
        const Text('ج'),
      ]),
    );
  }
}
