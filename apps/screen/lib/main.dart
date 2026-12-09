import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'src/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // A TV box has little memory and one screen: keep at most a couple of
  // pictures decoded at once, at the size they are drawn. A full-size 4000px
  // photo is 48 MB decoded; at the size of the panel it is a few MB.
  PaintingBinding.instance.imageCache
    ..maximumSize = 8
    ..maximumSizeBytes = 24 << 20;
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const KayanScreenApp());
}
