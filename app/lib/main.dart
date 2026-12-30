// Parts Quest: choose a lesson, find its parts, show them to the camera.
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'client_stub.dart' if (dart.library.io) 'client_io.dart';
import 'parts/part_screen.dart';
import 'pip/pip.dart';
import 'screens/connect.dart';
import 'screens/home.dart';
import 'screens/profile.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent));
  trustLocalServer();
  await Api.instance.load();
  await Pip.loadMe();
  runApp(const PartsQuestApp());
}

class PartsQuestApp extends StatelessWidget {
  const PartsQuestApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Parts Quest',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        // the profile is set up once (name, level, Pip's voice, plan); then Home, and Profile to change it
        // ?part=led opens the part explainer straight away (to look at a part's 3D model)
        home: Uri.base.queryParameters['part'] != null
            ? PartScreen(name: Uri.base.queryParameters['part']!, lesson: Uri.base.queryParameters['lesson'])
            : !Api.instance.ready ? const ConnectScreen() : Pip.profileDone ? const HomeScreen() : const ProfileSetupScreen(),
      );
}
