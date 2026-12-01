import 'package:flutter/material.dart';

import '../../data/app_database.dart';
import '../../data/content_database.dart';
import '../../data/dictionary_activity.dart';
import '../../data/dictionary_database.dart';
import '../../data/settings_store.dart';
import '../dictionary/dictionary_screen.dart';
import '../home/home_screen.dart';
import '../quiz/quiz_screen.dart';
import '../setup/reminder_setup_screen.dart';

/// The app's top level: Home, Dictionary and Quiz behind a bottom bar. Session
/// screens are pushed *over* this (full screen, no bar), so a review is still
/// one focused thing at a time.
class AppShell extends StatefulWidget {
  final ContentDatabase contentDb;
  final AppDatabase appDb;
  final DictionaryLoader dictionaryLoader;

  /// Show the reminder setup once, on the first launch (Android only; off in
  /// tests, which run on a desktop).
  final bool firstLaunchSetup;

  const AppShell({
    super.key,
    required this.contentDb,
    required this.appDb,
    required this.dictionaryLoader,
    this.firstLaunchSetup = false,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  static const _setupShownKey = 'setup.reminders.shown';

  @override
  void initState() {
    super.initState();
    if (widget.firstLaunchSetup) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowSetup());
    }
  }

  /// First launch (or first launch since this screen existed): explain what
  /// the reminder needs, once. Marked shown before it opens, so a crash or a
  /// swipe-away can never make it nag.
  Future<void> _maybeShowSetup() async {
    final store = SettingsStore(widget.appDb);
    try {
      if (await store.get(_setupShownKey) != null) return;
      await store.set(_setupShownKey, 'true');
    } catch (_) {
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ReminderSetupScreen(appDb: widget.appDb, firstLaunch: true)),
    );
    _homeShown.value++; // the reminder may have been turned on
  }

  late final DictionaryActivity _activity =
      DictionaryActivity(app: widget.appDb, content: widget.contentDb);

  // The dictionary is a 73 MB database that's inflated on first use, so its
  // screen isn't even built until the tab is first opened: launching the app
  // (and Home) never pays for it. IndexedStack then keeps it alive, so your
  // search and scroll position survive switching tabs.
  bool _dictionaryOpened = false;
  bool _quizOpened = false;

  /// Bumped whenever Home is shown again, so it re-reads its counts: the
  /// other tabs change them (a quiz miss makes a card due, an added word is a
  /// new card).
  final _homeShown = ValueNotifier<int>(0);

  // Dictionary and Quiz share one opened dictionary. Two separate opens on a
  // first run would both inflate into the same file at once.
  Future<DictionaryDatabase>? _dictionary;

  Future<DictionaryDatabase> _loadDictionary() async {
    final pending = _dictionary ??= widget.dictionaryLoader();
    try {
      return await pending;
    } catch (_) {
      if (identical(_dictionary, pending)) _dictionary = null; // let "Try again" retry
      rethrow;
    }
  }

  /// The dictionary if it's open or ready to open instantly, else null: for
  /// extras (example sentences in the learn flow) that must never trigger the
  /// slow first-run inflate in the middle of a review.
  Future<DictionaryDatabase?> _dictionaryIfReady() async {
    try {
      if (_dictionary != null || await DictionaryDatabase.readyOnDisk()) return await _loadDictionary();
    } catch (_) {}
    return null;
  }

  @override
  void dispose() {
    _homeShown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          HomeScreen(
            contentDb: widget.contentDb,
            appDb: widget.appDb,
            shown: _homeShown,
            exampleSource: _dictionaryIfReady,
          ),
          if (_dictionaryOpened)
            DictionaryScreen(loader: _loadDictionary, activity: _activity)
          else
            const SizedBox.shrink(),
          if (_quizOpened)
            QuizScreen(contentDb: widget.contentDb, appDb: widget.appDb, dictionaryLoader: _loadDictionary)
          else
            const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          if (i == 0 && _index != 0) _homeShown.value++;
          _index = i;
          if (i == 1) _dictionaryOpened = true;
          if (i == 2) _quizOpened = true;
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
          NavigationDestination(
            icon: Icon(Icons.quiz_outlined),
            selectedIcon: Icon(Icons.quiz),
            label: 'Quiz',
          ),
        ],
      ),
    );
  }
}
