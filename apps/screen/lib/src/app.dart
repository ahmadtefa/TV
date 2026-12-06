import 'package:material_ui/material_ui.dart';

import 'services/screen_service.dart';
import 'theme.dart';
import 'ui/screen_page.dart';

/// The whole reception screen app.
class KayanScreenApp extends StatefulWidget {
  const KayanScreenApp({super.key});

  @override
  State<KayanScreenApp> createState() => _KayanScreenAppState();
}

class _KayanScreenAppState extends State<KayanScreenApp> {
  late final ScreenService _service;

  @override
  void initState() {
    super.initState();
    _service = ScreenService();
    _service.start();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: kAppName,
      debugShowCheckedModeBanner: false,
      theme: kayanTheme(),
      locale: const Locale('ar', 'EG'),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: ScreenPage(service: _service),
    );
  }
}
