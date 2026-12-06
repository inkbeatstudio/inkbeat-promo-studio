import 'package:flutter/material.dart';

import 'src/app_services.dart';
import 'src/projects_screen.dart';
import 'src/theme.dart';

void main() {
  runApp(InkBeatApp(services: AppServices.production()));
}

class InkBeatApp extends StatefulWidget {
  const InkBeatApp({super.key, required this.services});

  final AppServices services;

  @override
  State<InkBeatApp> createState() => _InkBeatAppState();
}

class _InkBeatAppState extends State<InkBeatApp> {
  ThemeMode _mode = ThemeMode.system;

  void _toggleTheme(Brightness current) {
    setState(() {
      _mode = current == Brightness.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'InkBeat Promo Studio',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(InkBeatColors.light),
      darkTheme: buildTheme(InkBeatColors.dark),
      themeMode: _mode,
      home: ProjectsScreen(services: widget.services, onToggleTheme: _toggleTheme),
    );
  }
}
