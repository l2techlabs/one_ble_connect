import 'package:flutter/material.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

void main() => runApp(const ExampleApp());

/// Phase 0 example: shows the host platform version from the native side.
class ExampleApp extends StatelessWidget {
  /// Creates the example app.
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'one_ble_connect example',
      home: Scaffold(
        appBar: AppBar(title: const Text('one_ble_connect')),
        body: Center(
          child: FutureBuilder<String>(
            future: hostPlatformVersion(),
            builder: (context, snapshot) => Text(
              snapshot.hasError
                  ? 'Error: ${snapshot.error}'
                  : 'Running on: ${snapshot.data ?? '…'}',
              key: const Key('platformVersion'),
            ),
          ),
        ),
      ),
    );
  }
}
