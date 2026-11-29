import 'package:material_ui/material_ui.dart';

import 'car/car_map.dart';
import 'l10n/lang.dart';
import 'screens/drive_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Lang.load();
  runApp(const CairoNavApp());
}

/// The CarPlay screen's map, started by ios/Runner/CarPlay.swift in its own engine.
@pragma('vm:entry-point')
Future<void> carMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Lang.load();
  runApp(const CarMapApp());
}

class CairoNavApp extends StatelessWidget {
  const CairoNavApp({super.key});

  @override
  Widget build(BuildContext context) {
    // English or Arabic (right to left), switched in Map options
    return ValueListenableBuilder<bool>(
      valueListenable: Lang.notifier,
      builder: (context, ar, _) => MaterialApp(
        title: 'Cairo Nav',
        debugShowCheckedModeBanner: false,
        locale: Locale(ar ? 'ar' : 'en'),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E5BFF), brightness: Brightness.dark),
          useMaterial3: true,
        ),
        home: const DriveScreen(),
      ),
    );
  }
}
