import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import 'scope.dart';
import 'settings_panels.dart';
import 'widgets.dart';

class AdvancedScreen extends StatelessWidget {
  const AdvancedScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final a = app(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('إعدادات متقدمة'),
        actions: [
          TextButton(
            onPressed: () {
              final copies = a.settings.copies;
              a.settings = PrintSettings(copies: copies, paper: a.settings.paper);
              a.touch();
            },
            child: const Text('رجّع الافتراضي'),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
        const AdvancedSettings(),
        Btn('احفظ الإعدادات دي كقالب', color: const Color(0xFF021638), onTap: () => saveTemplateDialog(context)),
      ]),
    );
  }
}

Future<void> saveTemplateDialog(BuildContext context) async {
  final a = appRead(context);
  final c = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('اسم القالب'),
      content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'مثلًا: ملازم ثانوي')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('احفظ')),
      ],
    ),
  );
  if (name != null && name.isNotEmpty) {
    a.addTemplate(name);
    if (context.mounted) toast(context, 'اتحفظ القالب «$name»');
  }
}
