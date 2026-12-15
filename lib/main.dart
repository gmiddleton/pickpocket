import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'store.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(PickpocketApp(state: AppState(await Store.open())));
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
