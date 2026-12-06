import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'theme.dart';
import 'ui/display_page.dart';

class DisplayApp extends StatefulWidget {
  const DisplayApp({super.key});

  @override
  State<DisplayApp> createState() => _DisplayAppState();
}

class _DisplayAppState extends State<DisplayApp> {
  final DisplayController _controller = DisplayController();

  @override
  void initState() {
    super.initState();
    _controller.start();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'برنامج العرض',
      debugShowCheckedModeBanner: false,
      theme: kayanTheme(),
      locale: const Locale('ar', 'EG'),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: DisplayPage(controller: _controller),
    );
  }
}
