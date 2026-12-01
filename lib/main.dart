import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import 'data/app_database.dart';
import 'data/content_database.dart';
import 'data/dictionary_database.dart';
import 'data/prefs.dart';
import 'features/shell/app_shell.dart';

void main() {
  runApp(KotobaApp(contentDb: ContentDatabase(), appDb: AppDatabase(), firstLaunchSetup: Platform.isAndroid));
}

class KotobaApp extends StatefulWidget {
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
    this.firstLaunchSetup = false,
  });

  /// Show the reminder setup on first launch (the real app passes true on
  /// Android; tests leave it off).
  final bool firstLaunchSetup;

  @override
  State<KotobaApp> createState() => _KotobaAppState();
}

class _KotobaAppState extends State<KotobaApp> {
  late final Prefs _prefs = Prefs(widget.appDb)..load();

  @override
  void dispose() {
    _prefs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PrefsScope(
      prefs: _prefs,
      child: ListenableBuilder(
        listenable: _prefs,
        builder: (context, _) => MaterialApp(
          title: 'kotoba',
          theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
          darkTheme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true, brightness: Brightness.dark),
          themeMode: _prefs.theme,
          home: AppShell(
            contentDb: widget.contentDb,
            appDb: widget.appDb,
            dictionaryLoader: widget.dictionaryLoader,
            firstLaunchSetup: widget.firstLaunchSetup,
          ),
        ),
      ),
    );
  }
}
