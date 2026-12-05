import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import 'app_state.dart';
import 'services/store.dart';
import 'ui/scope.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await pdfrxFlutterInitialize();
  final state = AppState(await Store.open());
  await state.load();
  runApp(PrintivoApp(state: state));
  if (Platform.isAndroid) _listenForShares(state);
}

/// Files shared to Printivo from WhatsApp, Files, Gallery…
void _listenForShares(AppState state) {
  Future<void> take(List<SharedMediaFile> files) async {
    final paths = files.map((f) => f.path).where((p) => p.isNotEmpty).toList();
    if (paths.isEmpty) return;
    await state.openShared(paths);
  }

  ReceiveSharingIntent.instance.getInitialMedia().then((f) {
    take(f);
    ReceiveSharingIntent.instance.reset();
  });
  ReceiveSharingIntent.instance.getMediaStream().listen(take, onError: (_) {});
}

class PrintivoApp extends StatelessWidget {
  final AppState state;
  const PrintivoApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      notifier: state,
      child: MaterialApp(
        title: 'Printivo',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('ar'),
        builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
        home: const Shell(),
      ),
    );
  }
}
