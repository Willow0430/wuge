import 'package:flutter/material.dart';

import 'ui/home_page.dart';

void main() {
  runApp(const WugeApp());
}

class WugeApp extends StatefulWidget {
  const WugeApp({super.key});

  @override
  State<WugeApp> createState() => _WugeAppState();
}

class _WugeAppState extends State<WugeApp> {
  ThemeMode _mode = ThemeMode.system;

  void _toggleTheme() {
    setState(() {
      _mode = _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '物格 沈阳建筑',
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2F6FED)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6C9BFF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: HomePage(onToggleTheme: _toggleTheme),
    );
  }
}
