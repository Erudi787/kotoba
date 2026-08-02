import 'package:flutter/material.dart';

import 'data/app_database.dart';
import 'data/content_database.dart';
import 'features/review/review_screen.dart';

void main() {
  runApp(KotobaApp(contentDb: ContentDatabase(), appDb: AppDatabase()));
}

class KotobaApp extends StatelessWidget {
  final ContentDatabase contentDb;
  final AppDatabase appDb;

  const KotobaApp({super.key, required this.contentDb, required this.appDb});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'kotoba',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: ReviewScreen(contentDb: contentDb, appDb: appDb),
    );
  }
}
