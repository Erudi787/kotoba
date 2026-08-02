import 'package:flutter/material.dart';

import 'features/review/review_screen.dart';

void main() {
  runApp(const KotobaApp());
}

class KotobaApp extends StatelessWidget {
  const KotobaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'kotoba',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const ReviewScreen(),
    );
  }
}
