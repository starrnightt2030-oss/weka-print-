import 'package:material_ui/material_ui.dart';

import 'desktop.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'printers_screen.dart';
import 'queue_screen.dart';
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// Phone layout with bottom navigation; wide windows get the desktop layout.
class Shell extends StatefulWidget {
  const Shell({super.key});
  static void go(BuildContext c, int tab) => c.findAncestorStateOfType<_ShellState>()?.setTab(tab);
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  void setTab(int t) => setState(() => tab = t);

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    if (a.notice != null) {
      final n = a.notice!;
      a.notice = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          toast(context, n);
          setState(() => tab = 0);
        }
      });
    }
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    if (wide) return DesktopShell(tab: tab, onTab: setTab);
    final active = a.queue.where((j) => !j.finished).length;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: tab, children: const [HomeScreen(), QueueScreen(), PrintersScreen(), HistoryScreen()]),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: setTab,
        backgroundColor: Colors.white,
        indicatorColor: C.blueSoft,
        height: 68,
        destinations: [
          const NavigationDestination(icon: Icon(Icons.print_outlined), selectedIcon: Icon(Icons.print, color: C.blue), label: 'طباعة'),
          NavigationDestination(
            icon: Badge(isLabelVisible: active > 0, label: Text('$active'), child: const Icon(Icons.format_list_bulleted)),
            selectedIcon: const Icon(Icons.format_list_bulleted, color: C.blue),
            label: 'الطابور',
          ),
          const NavigationDestination(icon: Icon(Icons.wifi), selectedIcon: Icon(Icons.wifi, color: C.blue), label: 'الطابعات'),
          const NavigationDestination(icon: Icon(Icons.history), selectedIcon: Icon(Icons.history, color: C.blue), label: 'السجل'),
        ],
      ),
    );
  }
}
