import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/models.dart';
import '../services/engine.dart';
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> showPrintSheet(BuildContext context) async {
  final a = appRead(context);
  if (a.doc == null) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => AppScope(notifier: a, child: const _PrintSheet()),
  );
}

class _PrintSheet extends StatefulWidget {
  const _PrintSheet();
  @override
  State<_PrintSheet> createState() => _PrintSheetState();
}

class _PrintSheetState extends State<_PrintSheet> {
  Job? job;

  Widget row(String k, String v) => Container(
        constraints: const BoxConstraints(minHeight: 38),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFEEF1F6)))),
        child: Row(children: [
          Sub(k, size: 14),
          const SizedBox(width: 12),
          Expanded(child: Text(v, textAlign: TextAlign.left, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final s = job?.s ?? a.settings;
    final d = job?.doc ?? a.doc!;
    final p = a.selected;
    final e = a.estimate(d, s);
    final sides = switch (s.effectiveSides) { Sides.one => 'وش واحد', Sides.longEdge => 'وشين طولي', Sides.shortEdge => 'وشين عرضي' };
    final color = s.color == ColorMode.color ? 'ألوان' : 'أبيض وأسود';
    final q = switch (s.quality) { Quality.draft => 'مسودة', Quality.normal => 'عادية', Quality.high => 'عالية' };
    final part = job?.parts.firstOrNull;
    final price = s.color == ColorMode.color ? a.prices.color : a.prices.mono;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 40, height: 5, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(3)))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text(job == null ? 'تأكيد الطباعة' : _title(part!.state), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
            Flexible(child: Sub(p?.name ?? 'خدمة الطباعة في الموبايل', size: 13)),
          ]),
          const SizedBox(height: 10),
          row('الملف', '${d.name} · ${d.pageCount} صفحة'),
          row('النسخ', '${s.copies} نسخة${s.copies > 1 ? (s.collate ? ' مجمّعة' : ' غير مجمّعة') : ''}'),
          row('الإعدادات', '${s.paper.label} · $sides · $color · $q'),
          row('الورق', '${e.sheetsPerCopy} للنسخة · ${e.sheets} ورقة'),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: C.orangeSoft, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('التكلفة التقريبية', style: TextStyle(fontSize: 13, color: Color(0xFF6B4E00))),
                  Text('${e.impressions} وش × ${money(price)} (سعرك من السجل)', style: const TextStyle(fontSize: 12, color: Color(0xFF6B4E00))),
                ]),
              ),
              Text(money(e.cost), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            ]),
          ),
          if (part != null) ...[
            const SizedBox(height: 14),
            _Step('تجهيز الصفحات', _stepState(part.state, PartState.preparing), part.state == PartState.preparing ? part.progress : null),
            _Step('إرسال للطابعة', _stepState(part.state, PartState.sending), part.state == PartState.sending ? part.progress : null),
            _Step('الطابعة بتطبع', _stepState(part.state, PartState.printing), part.state == PartState.printing && part.progress > 0 ? part.progress : null),
            if (part.detail != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: part.state == PartState.failed ? C.badSoft : C.blueSoft, borderRadius: BorderRadius.circular(10)),
                  child: Text(part.detail!, style: TextStyle(color: part.state == PartState.failed ? C.bad : const Color(0xFF1E3A8A))),
                ),
              ),
          ],
          const SizedBox(height: 16),
          if (job == null)
            Row(children: [
              Btn('إلغاء', secondary: true, onTap: () => Navigator.pop(context)),
              const SizedBox(width: 8),
              Expanded(
                child: Btn('اطبع', icon: Icons.print, onTap: () {
                  final j = a.addJob();
                  setState(() => job = j);
                  a.runJob(j);
                }),
              ),
            ])
          else if (part!.state == PartState.failed)
            Row(children: [
              Btn('قفل', secondary: true, onTap: () => Navigator.pop(context)),
              const SizedBox(width: 8),
              Expanded(child: Btn('حاول تاني', onTap: () => a.runJob(job!))),
            ])
          else if (job!.finished)
            Btn('تمام', onTap: () => Navigator.pop(context))
          else
            Row(children: [
              Btn('إلغاء', secondary: true, textColor: C.bad, onTap: () {
                a.cancelJob(job!);
                Navigator.pop(context);
              }),
              const SizedBox(width: 8),
              Expanded(child: Btn('كمّل في الخلفية', onTap: () => Navigator.pop(context))),
            ]),
        ]),
      ),
    );
  }

  static String _title(PartState s) => switch (s) {
        PartState.waiting || PartState.preparing => 'بيجهّز الصفحات',
        PartState.sending => 'بيتبعت للطابعة',
        PartState.printing => 'الطابعة بتطبع',
        PartState.done => 'خلصت ✓',
        PartState.failed => 'محصلتش الطباعة',
        PartState.canceled => 'اتلغت',
      };

  static int _stepState(PartState cur, PartState step) {
    const order = [PartState.waiting, PartState.preparing, PartState.sending, PartState.printing, PartState.done];
    if (cur == PartState.failed || cur == PartState.canceled) return -1;
    final c = order.indexOf(cur), s = order.indexOf(step);
    if (c > s) return 2;
    if (c == s) return 1;
    return 0;
  }
}

class _Step extends StatelessWidget {
  final String text;
  final int st; // 0 todo, 1 active, 2 done, -1 failed
  final double? progress;
  const _Step(this.text, this.st, this.progress);
  @override
  Widget build(BuildContext context) {
    Widget dot;
    if (st == 2) {
      dot = const CircleAvatar(radius: 14, backgroundColor: C.ok, child: Icon(Icons.check, size: 16, color: Colors.white));
    } else if (st == 1) {
      dot = const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3));
    } else if (st == -1) {
      dot = const CircleAvatar(radius: 14, backgroundColor: C.badSoft, child: Icon(Icons.close, size: 16, color: C.bad));
    } else {
      dot = Container(width: 28, height: 28, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.line, width: 2)));
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          dot,
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 15, fontWeight: st == 1 ? FontWeight.w700 : FontWeight.w400, color: st == 0 ? C.sub : C.ink))),
          if (progress != null) Sub('${(progress! * 100).round()}%'),
        ]),
        if (progress != null) Padding(padding: const EdgeInsets.only(right: 38, top: 6), child: Bar(progress!)),
      ]),
    );
  }
}
