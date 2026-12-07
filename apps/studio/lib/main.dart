import 'package:flutter/material.dart';

import 'src/app_services.dart';
import 'src/fonts.dart';
import 'src/platform/platform_files.dart';
import 'src/projects_screen.dart';
import 'src/settings.dart';
import 'src/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  await initPlatformFolders();
  final services = AppServices.production();
  final settings = await services.settings.load();
  runApp(InkBeatApp(services: services, initialSettings: settings));
}

class InkBeatApp extends StatefulWidget {
  const InkBeatApp({super.key, required this.services, this.initialSettings = const AppSettings()});

  final AppServices services;
  final AppSettings initialSettings;

  @override
  State<InkBeatApp> createState() => _InkBeatAppState();
}

class _InkBeatAppState extends State<InkBeatApp> {
  late AppSettings _settings = widget.initialSettings;

  Future<void> _update(AppSettings next) async {
    setState(() => _settings = next);
    try {
      await widget.services.settings.save(next);
    } on Exception {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'InkBeat Promo Studio',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(InkBeatColors.light),
      darkTheme: buildTheme(InkBeatColors.dark),
      themeMode: _settings.themeMode,
      home: ProjectsScreen(services: widget.services, settings: _settings, onSettingsChanged: _update),
    );
  }
}
