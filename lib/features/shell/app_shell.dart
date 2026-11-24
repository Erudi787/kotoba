import 'package:flutter/material.dart';

import '../../data/app_database.dart';
import '../../data/content_database.dart';
import '../../data/dictionary_activity.dart';
import '../../data/dictionary_database.dart';
import '../dictionary/dictionary_screen.dart';
import '../home/home_screen.dart';

/// The app's top level: Home and Dictionary behind a bottom bar. Session
/// screens are pushed *over* this (full screen, no bar), so a review is still
/// one focused thing at a time.
class AppShell extends StatefulWidget {
  final ContentDatabase contentDb;
  final AppDatabase appDb;
  final DictionaryLoader dictionaryLoader;

  const AppShell({
    super.key,
    required this.contentDb,
    required this.appDb,
    required this.dictionaryLoader,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  late final DictionaryActivity _activity =
      DictionaryActivity(app: widget.appDb, content: widget.contentDb);

  // The dictionary is a 73 MB database that's inflated on first use, so its
  // screen isn't even built until the tab is first opened: launching the app
  // (and Home) never pays for it. IndexedStack then keeps it alive, so your
  // search and scroll position survive switching tabs.
  bool _dictionaryOpened = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomeScreen(contentDb: widget.contentDb, appDb: widget.appDb),
          if (_dictionaryOpened)
            DictionaryScreen(loader: widget.dictionaryLoader, activity: _activity)
          else
            const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          if (i == 1) _dictionaryOpened = true;
        }),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book),
            label: 'Dictionary',
          ),
        ],
      ),
    );
  }
}
