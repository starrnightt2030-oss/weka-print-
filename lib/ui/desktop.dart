import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../services/printer.dart';
import 'file_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'printers_screen.dart';
import 'queue_screen.dart';
import 'scope.dart';
import 'settings_panels.dart';
import 'sheet_preview.dart';
import 'theme.dart';
import 'widgets.dart';

/// Windows / wide-window layout: navigation and printers on the right,
/// the sheet preview in the middle, settings and the print button on the left.
class DesktopShell extends StatelessWidget {
  final int tab;
  final ValueChanged<int> onTab;
  const DesktopShell({super.key, required this.tab, required this.onTab});

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    Widget nav(int i, String t, IconData ic, {int badge = 0}) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Material(
            color: tab == i ? const Color(0xFF2F6BFF) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onTab(i),
              child: SizedBox(
                height: 44,
                child: Row(children: [
                  const SizedBox(width: 12),
                  Icon(ic, color: tab == i ? Colors.white : const Color(0xFFD5DDF0), size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t, style: TextStyle(color: tab == i ? Colors.white : const Color(0xFFD5DDF0), fontWeight: tab == i ? FontWeight.w700 : FontWeight.w400))),
                  if (badge > 0) Badge(label: Text('$badge')),
                  const SizedBox(width: 12),
                ]),
              ),
            ),
          ),
        );
    final active = a.queue.where((j) => !j.finished).length;
    return Scaffold(
      body: Row(children: [
        Container(
          width: 260,
          color: C.navy,
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Row(children: [
              Logo(size: 44),
              SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Printivo', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Colors.white)),
                Text('طباعة ذكية واحترافية', style: TextStyle(fontSize: 11.5, color: Color(0xFFAFC0E6))),
              ]),
            ]),
            const SizedBox(height: 20),
            nav(0, 'طباعة', Icons.print),
            nav(1, 'الطابور', Icons.format_list_bulleted, badge: active),
            nav(2, 'الطابعات', Icons.wifi),
            nav(3, 'السجل والقوالب', Icons.history),
            const SizedBox(height: 14),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: ListView(children: [
                  const Padding(padding: EdgeInsets.fromLTRB(8, 4, 8, 6), child: Lbl('الطابعات')),
                  for (final p in a.printers)
                    Material(
                      color: a.selected?.id == p.id ? C.blueSoft : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => a.select(p),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(children: [
                            Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: a.isWarning(p) ? const Color(0xFFE5484D) : const Color(0xFF16A34A))),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                                Sub(p.conn == Conn.system ? 'متعرّفة على الويندوز' : a.statusLine(p)),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  TextButton(onPressed: () => onTab(2), child: const Text('+ إضافة بالـ IP')),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            const Text('متصل بالشبكة المحلية · من غير نت', style: TextStyle(fontSize: 12, color: Color(0xFFAFC0E6))),
          ]),
        ),
        Expanded(
          child: switch (tab) {
            1 => const _Pane(child: QueueScreen()),
            2 => const _Pane(child: PrintersScreen()),
            3 => const _Pane(child: HistoryScreen()),
            _ => const _PrintPane(),
          },
        ),
      ]),
    );
  }
}

class _Pane extends StatelessWidget {
  final Widget child;
  const _Pane({required this.child});
  @override
  Widget build(BuildContext context) => Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: child));
}

class _PrintPane extends StatefulWidget {
  const _PrintPane();
  @override
  State<_PrintPane> createState() => _PrintPaneState();
}

class _PrintPaneState extends State<_PrintPane> {
  int side = 0;
  @override
  Widget build(BuildContext context) {
    final a = app(context);
    final d = a.doc;
    final l = d == null ? null : a.layoutFor(d, a.settings);
    if (l != null && side >= l.sides.length) side = 0;
    final duplex = l != null && l.duplex != Sides.one;
    return Row(children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const FileCard(),
            const SizedBox(height: 14),
            if (duplex)
              Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 300,
                  child: Seg<int>(options: const [(0, 'وش الورقة'), (1, 'ضهر الورقة')], value: side % 2, onChanged: (v) => setState(() => side = side ~/ 2 * 2 + v)),
                ),
              ),
            const SizedBox(height: 10),
            Expanded(
              child: Container(
                decoration: BoxDecoration(color: const Color(0xFFDCE2EE), borderRadius: BorderRadius.circular(20)),
                padding: const EdgeInsets.all(24),
                child: d == null || l == null || l.sides.isEmpty
                    ? Center(
                        child: Btn('اختار ملف للطباعة', icon: Icons.upload_file, onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FileScreen()))))
                    : Row(children: [
                        IconButton(onPressed: side > 0 ? () => setState(() => side -= duplex ? 2 : 1) : null, icon: const Icon(Icons.chevron_right, size: 32), tooltip: 'السابقة'),
                        Expanded(child: SheetPreview(doc: d, settings: a.settings, layout: l, side: side, margin: a.selected?.caps?.marginPt ?? 11.34, showMargins: true)),
                        IconButton(
                            onPressed: side + (duplex ? 2 : 1) < l.sides.length ? () => setState(() => side += duplex ? 2 : 1) : null,
                            icon: const Icon(Icons.chevron_left, size: 32),
                            tooltip: 'التالية'),
                      ]),
              ),
            ),
            if (l != null && l.sides.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(child: Text('ورقة ${(duplex ? side ~/ 2 : side) + 1} من ${l.sheetsPerCopy}', style: const TextStyle(fontWeight: FontWeight.w700))),
              ),
          ]),
        ),
      ),
      Container(
        width: 380,
        decoration: const BoxDecoration(color: Colors.white, border: Border(right: BorderSide(color: Color(0xFFE1E6F0)))),
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              PrinterCard(onTap: () => context.findAncestorWidgetOfExactType<DesktopShell>()?.onTab(2)),
              const SizedBox(height: 14),
              const BasicSettings(),
              const SizedBox(height: 14),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('متقدم: كتيب · بوستر · الحجم · في الورقة', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(advancedSummary(a.settings), style: const TextStyle(fontSize: 12, color: C.sub)),
                children: const [AdvancedSettings()],
              ),
            ]),
          ),
          const Padding(padding: EdgeInsets.all(12), child: PrintBar()),
        ]),
      ),
    ]);
  }
}
