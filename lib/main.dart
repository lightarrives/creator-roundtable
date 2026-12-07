import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/roundtable_app.dart';
import 'window/window_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await WindowController.instance.init();
  runApp(const ProviderScope(child: RoundtableApp()));
}
