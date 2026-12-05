import 'package:material_ui/material_ui.dart';

import 'theme.dart';

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final VoidCallback? onTap;
  final Border? border;
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color = C.card, this.onTap, this.border});
  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20), border: border),
      child: child,
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(borderRadius: BorderRadius.circular(20), onTap: onTap, child: box),
    );
  }
}

class Lbl extends StatelessWidget {
  final String text;
  final Color color;
  const Lbl(this.text, {super.key, this.color = C.sub});
  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color));
}

class Sub extends StatelessWidget {
  final String text;
  final Color color;
  final double size;
  const Sub(this.text, {super.key, this.color = C.sub, this.size = 12.5});
  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(fontSize: size, color: color, height: 1.35));
}

/// Segmented control in the Printivo style.
class Seg<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T>? onChanged;
  final bool dark;
  const Seg({super.key, required this.options, required this.value, this.onChanged, this.dark = false});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: dark ? Colors.white.withValues(alpha: .1) : C.seg, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          for (final o in options)
            Expanded(
              child: Semantics(
                selected: o.$1 == value,
                button: true,
                child: GestureDetector(
                  onTap: onChanged == null ? null : () => onChanged!(o.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: o.$1 == value ? (dark ? C.blue : Colors.white) : Colors.transparent,
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: o.$1 == value && !dark ? const [BoxShadow(color: Color(0x2E0B1B3F), blurRadius: 3, offset: Offset(0, 1))] : null,
                    ),
                    child: Text(o.$2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: o.$1 == value ? FontWeight.w700 : FontWeight.w500,
                          color: dark ? Colors.white : (o.$1 == value ? C.ink : const Color(0xFF3A4763)),
                        )),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final bool on;
  final VoidCallback? onTap;
  final double height;
  const Pill(this.text, {super.key, this.on = false, this.onTap, this.height = 44});
  @override
  Widget build(BuildContext context) {
    return Material(
      color: on ? C.blue : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? C.blue : C.line, width: 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: height),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? Colors.white : C.ink)),
        ),
      ),
    );
  }
}

class PillGrid extends StatelessWidget {
  final int columns;
  final List<Widget> children;
  const PillGrid({super.key, required this.columns, required this.children});
  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      rows.add(Row(children: [
        for (var k = 0; k < columns; k++) ...[
          if (k > 0) const SizedBox(width: 6),
          Expanded(child: i + k < children.length ? children[i + k] : const SizedBox()),
        ]
      ]));
    }
    return Column(children: [for (var i = 0; i < rows.length; i++) ...[if (i > 0) const SizedBox(height: 6), rows[i]]]);
  }
}

class ToggleRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool bold;
  const ToggleRow({super.key, required this.title, this.subtitle, required this.value, required this.onChanged, this.bold = false});
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: TextStyle(fontSize: bold ? 16 : 15, fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
              if (subtitle != null) Sub(subtitle!),
            ]),
          ),
          Switch(value: value, onChanged: onChanged, activeThumbColor: Colors.white, activeTrackColor: C.blue),
        ]),
      ),
    );
  }
}

class Stepper2 extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  final int min, max;
  const Stepper2({super.key, required this.value, required this.onChanged, this.min = 1, this.max = 9999});
  @override
  Widget build(BuildContext context) {
    Widget b(String t, bool primary, VoidCallback? f, String label) => Semantics(
          label: label,
          button: true,
          child: Material(
            color: primary ? C.blue : Colors.white,
            borderRadius: BorderRadius.circular(11),
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: f,
              onLongPress: f == null ? null : () => onChanged((value + (primary ? 10 : -10)).clamp(min, max)),
              child: SizedBox(width: 44, height: 44, child: Center(child: Text(t, style: TextStyle(fontSize: 22, color: primary ? Colors.white : C.ink)))),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: C.seg, borderRadius: BorderRadius.circular(14)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        b('−', false, value > min ? () => onChanged(value - 1) : null, 'أقل'),
        GestureDetector(
          onTap: () async {
            final c = TextEditingController(text: '$value');
            final v = await showDialog<int>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('عدد النسخ'),
                content: TextField(controller: c, keyboardType: TextInputType.number, autofocus: true),
                actions: [TextButton(onPressed: () => Navigator.pop(ctx, int.tryParse(c.text)), child: const Text('تمام'))],
              ),
            );
            if (v != null) onChanged(v.clamp(min, max));
          },
          child: SizedBox(width: 52, child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
        ),
        b('+', true, value < max ? () => onChanged(value + 1) : null, 'أكتر'),
      ]),
    );
  }
}

class Btn extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool secondary;
  final Color? color;
  final Color? textColor;
  final IconData? icon;
  final double height;
  const Btn(this.text, {super.key, this.onTap, this.secondary = false, this.color, this.textColor, this.icon, this.height = 50});
  @override
  Widget build(BuildContext context) {
    final bg = color ?? (secondary ? Colors.white : C.blue);
    final fg = textColor ?? (secondary ? C.ink : Colors.white);
    return Opacity(
      opacity: onTap == null ? .5 : 1,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: secondary ? const BorderSide(color: C.line, width: 1.5) : BorderSide.none),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(minHeight: height),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, color: fg, size: 20), const SizedBox(width: 8)],
              Flexible(child: Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg))),
            ]),
          ),
        ),
      ),
    );
  }
}

class Tag extends StatelessWidget {
  final String text;
  final Color fg, bg;
  const Tag(this.text, {super.key, this.fg = C.ok, this.bg = C.okSoft});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
      );
}

class IconBox extends StatelessWidget {
  final IconData icon;
  final Color bg, fg;
  final double size;
  const IconBox(this.icon, {super.key, this.bg = C.blueSoft, this.fg = C.blue, this.size = 44});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: fg, size: size * .5),
      );
}

class Bar extends StatelessWidget {
  final double value;
  final Color color;
  final double height;
  const Bar(this.value, {super.key, this.color = C.blue, this.height = 8});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: height, color: color, backgroundColor: const Color(0xFFE4E9F3)),
      );
}

class Logo extends StatelessWidget {
  final double size;
  const Logo({super.key, this.size = 40});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(size * .22),
        child: Image.asset('assets/images/logo.png', width: size, height: size, fit: BoxFit.cover),
      );
}

void toast(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg, style: const TextStyle(fontFamily: 'Plex'))));

String money(double v) => v == v.roundToDouble() ? '${v.toInt()} ج' : '${v.toStringAsFixed(1)} ج';
