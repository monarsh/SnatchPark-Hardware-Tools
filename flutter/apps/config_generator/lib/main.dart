import 'package:material_ui/material_ui.dart';

const appTitle = 'SnatchPark Mainboard Config Generator';
// CI sets the version: flutter build --dart-define=APP_VERSION=1.0.0
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appTitle,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1565C0), useMaterial3: true),
      home: Scaffold(
        appBar: AppBar(title: const Text('$appTitle $appVersion')),
        body: const Center(child: Text('Phase 0: empty app.')),
      ),
    );
  }
}
