import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'credits.dart';
import 'pocket/link.dart';
import 'speech/model_store.dart';
import 'store.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerCredits();
  final state = AppState(
    await Store.open(),
    builtInModels: ModelSet.parse(await rootBundle.loadString('models.json')),
    builtInSummaryModel: ModelSet.parse(
      await rootBundle.loadString('summary_model.json'),
      engines: kSummaryEngines,
      names: kSummaryFiles,
    ),
  );
  unawaited(state.loadModels());
  unawaited(state.loadSummaryModel());
  state.watchBluetooth(BleLink.switchedOff);
  if (Platform.isAndroid) _listenToWidget(state);
  runApp(PickpocketApp(state: state));
}

/// The home-screen widget's Record and Stop buttons open the app and say
/// which was tapped: once at the start, and again if the app is open.
void _listenToWidget(AppState state) {
  const channel = MethodChannel('pickpocket/widget');
  void act(Object? action) {
    if (action == 'record' || action == 'stop') {
      state.fromWidget(start: action == 'record');
    }
  }

  channel.setMethodCallHandler((call) async {
    if (call.method == 'action') act(call.arguments);
  });
  channel.invokeMethod<String>('take').then(act).ignore();
}

class PickpocketApp extends StatelessWidget {
  const PickpocketApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF2F6F5E),
        brightness: brightness,
      ),
    );
    return MaterialApp(
      title: 'pickpocket',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: HomePage(state: state),
    );
  }
}
