import 'package:material_ui/material_ui.dart';

import '../app_state.dart';

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState super.notifier, required super.child});
}

AppState app(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
AppState appRead(BuildContext c) => c.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
