import 'package:flutter/material.dart';

import 'data/app_database.dart';
import 'data/content_database.dart';
import 'data/dictionary_database.dart';
import 'features/shell/app_shell.dart';

void main() {
  runApp(KotobaApp(contentDb: ContentDatabase(), appDb: AppDatabase()));
}

class KotobaApp extends StatelessWidget {
  final ContentDatabase contentDb;
  final AppDatabase appDb;

  /// How the Dictionary tab gets its database. The app uses the bundled asset
  /// (inflated on first use); tests hand in a ready-made file.
  final DictionaryLoader dictionaryLoader;

  const KotobaApp({
    super.key,
    required this.contentDb,
    required this.appDb,
    this.dictionaryLoader = DictionaryDatabase.openFromAssets,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'kotoba',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: AppShell(
        contentDb: contentDb,
        appDb: appDb,
        dictionaryLoader: dictionaryLoader,
      ),
    );
  }
}
