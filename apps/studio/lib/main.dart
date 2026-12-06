import 'package:flutter/material.dart';

import 'src/home_screen.dart';
import 'src/theme.dart';

void main() {
  runApp(const InkBeatApp());
}

class InkBeatApp extends StatefulWidget {
  const InkBeatApp({super.key});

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
      home: HomeScreen(onToggleTheme: _toggleTheme),
    );
  }
}
