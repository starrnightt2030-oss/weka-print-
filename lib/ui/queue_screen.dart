import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/models.dart';
import '../services/engine.dart';
import '../services/printer.dart';
import 'file_screen.dart';
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';

class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});
  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  final Set<String> chosen = {};
  bool bySpeed = true;

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final waiting = a.queue.where((j) => !j.finished).toList();
    final sheets = waiting.fold<int>(0, (s, j) => s + j.sheets);
    final online = a.printers.where((p) => p.online && p.conn != Conn.system).toList();
    chosen.removeWhere((id) => !online.any((p) => p.id == id));
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('طابور الطباعة', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            Sub('${waiting.length} شغلانة · $sheets ورقة', size: 13),
          ]),
        ),
        Btn('+ ملف', secondary: true, height: 44, onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FileScreen()))),
      ]),
      const SizedBox(height: 12),
      if (a.queue.isEmpty)
        const AppCard(child: Sub('الطابور فاضي. من شاشة الطباعة اختار ملف وإعداداته واضغط «للطابور»، وكرر لكل ملف، وبعدين اطبعهم كلهم مرة واحدة.', size: 14)),
      for (final j in a.queue) ...[_JobCard(j), const SizedBox(height: 12)],
      if (a.doc != null)
        AppCard(
          color: C.navy,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('وزّع النسخ على أكتر من طابعة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
            const SizedBox(height: 4),
            Text('${a.doc!.name} · ${a.settings.copies} نسخة. اختار الطابعات، والتطبيق يقسم النسخ ويبعت لكل واحدة نصيبها.',
                style: const TextStyle(fontSize: 13, color: Color(0xFFC9D4EE))),
            const SizedBox(height: 10),
            if (online.isEmpty) const Text('مفيش طابعات شغالة دلوقتي', style: TextStyle(color: Color(0xFFFFD08A))),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final p in online)
                FilterChip(
                  label: Text(p.name, style: TextStyle(color: chosen.contains(p.id) ? Colors.white : C.ink)),
                  selected: chosen.contains(p.id),
                  selectedColor: const Color(0xFF2F6BFF),
                  checkmarkColor: Colors.white,
                  onSelected: (v) => setState(() => v ? chosen.add(p.id) : chosen.remove(p.id)),
                ),
            ]),
            const SizedBox(height: 10),
            Seg<bool>(dark: true, options: const [(false, 'بالتساوي'), (true, 'حسب السرعة')], value: bySpeed, onChanged: (v) => setState(() => bySpeed = v)),
            if (chosen.length > 1) ...[
              const SizedBox(height: 8),
              Builder(builder: (_) {
                final ps = online.where((p) => chosen.contains(p.id)).toList();
                final c = bySpeed ? AppState.split(a.settings.copies, ps) : AppState.split(a.settings.copies, ps.map((p) => Printer(id: p.id, name: p.name, conn: p.conn, speedPpm: 1)).toList());
                return Text([for (var i = 0; i < ps.length; i++) '${ps[i].name}: ${c[i]}'].join(' · '), style: const TextStyle(color: Color(0xFFDCE5FF), fontSize: 13));
              }),
            ],
            const SizedBox(height: 10),
            Btn('أضف للطابور موزّع', color: const Color(0xFF2F6BFF), onTap: chosen.length < 2
                ? null
                : () {
                    a.addJob(on: online.where((p) => chosen.contains(p.id)).toList(), evenly: !bySpeed);
                    toast(context, 'اتضاف موزّع على ${chosen.length} طابعات');
                  }),
          ]),
        ),
      const SizedBox(height: 12),
      Btn('اطبع الطابور كله', height: 56, onTap: waiting.any((j) => j.parts.any((p) => p.state == PartState.waiting)) ? a.runAll : null),
    ]);
  }
}

class _JobCard extends StatelessWidget {
  final Job j;
  const _JobCard(this.j);
  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final s = j.s;
    final sides = s.effectiveSides == Sides.one ? 'وش واحد' : 'وشين';
    final color = s.color == ColorMode.color ? 'ألوان' : 'أبيض وأسود';
    final mode = s.booklet ? ' · كتيب' : (s.poster ? ' · بوستر' : (s.nUp > 1 ? ' · ${s.nUp} في الورقة' : ''));
    final (tag, fg, bg) = j.failed
        ? ('محصلتش', C.bad, C.badSoft)
        : j.done
            ? ('خلصت', C.ok, C.okSoft)
            : j.active
                ? ('بيطبع', C.blue, C.blueSoft)
                : (j.parts.length > 1 ? 'موزّع على ${j.parts.length}' : 'مستني', C.sub, C.seg);
    return AppCard(
      border: j.active ? Border.all(color: C.blue, width: 2) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(j.doc.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          Tag(tag, fg: fg, bg: bg),
        ]),
        Sub('${j.copies} نسخة · ${s.paper.label} · $sides · $color$mode · ${j.sheets} ورقة', size: 13),
        const SizedBox(height: 8),
        for (final p in j.parts)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(p.printer.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                Text('${p.copies} نسخة · ${_st(p.state)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 4),
              Bar(p.state == PartState.done ? 1 : (p.state == PartState.printing ? p.progress : (p.state == PartState.sending ? p.progress * .5 : 0)),
                  color: p.state == PartState.failed ? C.bad : C.blue),
              if (p.detail != null) Padding(padding: const EdgeInsets.only(top: 4), child: Sub(p.detail!, color: p.state == PartState.failed ? C.bad : C.sub)),
            ]),
          ),
        Row(children: [
          if (!j.active && !j.done)
            Expanded(child: Btn(j.failed ? 'حاول تاني' : 'اطبع', height: 44, onTap: () => a.runJob(j))),
          if (!j.active && !j.done) const SizedBox(width: 8),
          Expanded(
            child: Btn(j.active ? 'إلغاء' : 'شيل من الطابور', secondary: true, textColor: C.bad, height: 44, onTap: () => j.active ? a.cancelJob(j) : a.removeJob(j)),
          ),
        ]),
      ]),
    );
  }

  static String _st(PartState s) => switch (s) {
        PartState.waiting => 'مستني',
        PartState.preparing => 'بيجهّز',
        PartState.sending => 'بيتبعت',
        PartState.printing => 'بيطبع',
        PartState.done => 'خلص',
        PartState.failed => 'فشل',
        PartState.canceled => 'اتلغى',
      };
}
