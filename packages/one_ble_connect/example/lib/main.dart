import 'package:flutter/material.dart';

void main() => runApp(const ExampleApp());

/// Example app. Phase 2 builds its screens in demo mode (T-220a–c).
class ExampleApp extends StatelessWidget {
  /// Creates the example app.
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'one_ble_connect example',
      home: Scaffold(
        appBar: AppBar(title: const Text('one_ble_connect')),
        body: const Center(child: Text('Example screens arrive in Phase 2.')),
      ),
    );
  }
}
