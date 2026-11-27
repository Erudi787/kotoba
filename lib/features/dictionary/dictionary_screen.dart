import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_database.dart' show RecentLookup;
import '../../data/dictionary_activity.dart';
import '../../data/dictionary_database.dart';
import '../../data/dictionary_models.dart';
import 'credits_screen.dart';
import 'entry_screen.dart';
import 'tag_labels.dart';

/// The Dictionary tab: search Japanese (kanji or kana) or English, tap a result
/// for the full entry. Opens the 73 MB database on first use, which on a first
/// run includes inflating it, so there's an honest loading state.
class DictionaryScreen extends StatefulWidget {
  final DictionaryLoader loader;
  final DictionaryActivity activity;

  const DictionaryScreen({super.key, required this.loader, required this.activity});

  @override
  State<DictionaryScreen> createState() => _DictionaryScreenState();
}

class _DictionaryScreenState extends State<DictionaryScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;

  DictionaryDatabase? _db;
  Object? _error;
  List<SearchHit> _hits = const [];
  List<RecentLookup> _recents = const [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      final db = await widget.loader();
      if (!mounted) return;
      setState(() => _db = db);
      if (_query.isNotEmpty) _search(_query);
      await _loadRecents();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    }
  }

  Future<void> _loadRecents() async {
    final recents = await widget.activity.recent();
    if (mounted) setState(() => _recents = recents);
  }

  Future<void> _clearRecents() async {
    await widget.activity.clearRecents();
    await _loadRecents();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    // Searches take milliseconds, so this only exists to skip work on a fast
    // burst of keystrokes.
    _debounce = Timer(const Duration(milliseconds: 120), () => _search(text));
    setState(() => _query = text.trim()); // so the hint/empty states react at once
  }

  void _search(String text) {
    final db = _db;
    if (db == null || !mounted) return;
    final q = text.trim();
    setState(() {
      _query = q;
      _hits = db.search(q);
    });
  }

  Future<void> _openEntry(int entryId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EntryScreen(db: _db!, activity: widget.activity, entryId: entryId),
      ),
    );
    // Opening an entry records it, so refresh "Recent" on the way back.
    if (mounted) await _loadRecents();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _controller,
              onChanged: _onChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search Japanese or English',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'Clear',
                        onPressed: () {
                          _controller.clear();
                          _onChanged('');
                          _search('');
                        },
                      ),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              ),
            ),
          ),
          Expanded(child: _body(context)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    if (_error != null) {
      return _Message(
        icon: Icons.error_outline,
        title: "Couldn't open the dictionary",
        detail: 'Something went wrong preparing it. Your study progress is unaffected.',
        action: FilledButton(onPressed: _open, child: const Text('Try again')),
      );
    }
    if (_db == null) {
      return const _Message(
        busy: true,
        title: 'Preparing the dictionary…',
        detail: 'The first time takes a few seconds. After that it opens instantly.',
      );
    }
    if (_query.isEmpty && _recents.isNotEmpty) {
      return _RecentList(
        recents: _recents,
        onTap: (r) => _openEntry(r.entryId),
        onClear: _clearRecents,
      );
    }
    if (_query.isEmpty) {
      return _Message(
        icon: Icons.menu_book_outlined,
        title: 'Look anything up',
        detail: 'Try 食べる, たべる or "umbrella". Entries show other ways to say it, '
            'from formal to casual to slang.',
        iconColor: muted,
        action: TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const CreditsScreen()),
          ),
          child: const Text('Credits & licences'),
        ),
      );
    }
    if (_hits.isEmpty) {
      return _Message(
        icon: Icons.search_off,
        title: 'No matches for "$_query"',
        detail: 'Check the spelling, or try the meaning in English.',
        iconColor: muted,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: _hits.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (context, i) => _ResultTile(
        hit: _hits[i],
        db: _db!,
        onTap: () => _openEntry(_hits[i].id),
      ),
    );
  }
}

/// Words you looked at recently, shown under the empty search box so you can
/// get back to one without remembering how you found it.
class _RecentList extends StatelessWidget {
  final List<RecentLookup> recents;
  final ValueChanged<RecentLookup> onTap;
  final VoidCallback onClear;

  const _RecentList({required this.recents, required this.onTap, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Row(
            children: [
              Text('RECENT', style: theme.textTheme.labelSmall?.copyWith(color: muted)),
              const Spacer(),
              TextButton(onPressed: onClear, child: const Text('Clear')),
            ],
          ),
        ),
        for (final r in recents)
          InkWell(
            onTap: () => onTap(r),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 96, maxWidth: 140),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.headword, style: theme.textTheme.titleMedium),
                        if (r.reading != r.headword)
                          Text(r.reading, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      r.meaning,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ResultTile extends StatelessWidget {
  final SearchHit hit;
  final DictionaryDatabase db;
  final VoidCallback onTap;

  const _ResultTile({required this.hit, required this.db, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final showReading = hit.reading != hit.headword;
    final register = Register.classify(hit.tags);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 96, maxWidth: 140),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(hit.headword, style: theme.textTheme.titleLarge),
                  if (showReading)
                    Text(hit.reading, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hit.preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (hasVisibleRegister(hit.tags)) ...[
                    const SizedBox(height: 4),
                    _RegisterChip(register: register),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small pill naming a register ("Honorific", "Slang"). Colour is
/// decoration only: the label always says it too.
class RegisterChipStyle {
  static Color background(BuildContext context, Register r) {
    final s = Theme.of(context).colorScheme;
    switch (r) {
      case Register.neutral:
        return s.surfaceContainerHighest;
      case Register.polite:
      case Register.honorific:
      case Register.humble:
      case Register.formal:
        return s.primaryContainer;
      case Register.casual:
      case Register.slang:
        return s.tertiaryContainer;
      case Register.rude:
        return s.errorContainer;
      case Register.archaic:
        return s.surfaceContainerHighest;
    }
  }
}

class _RegisterChip extends StatelessWidget {
  final Register register;

  const _RegisterChip({required this.register});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: RegisterChipStyle.background(context, register),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Text(register.label, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;
  final bool busy;
  final String title;
  final String detail;
  final Widget? action;

  const _Message({
    this.icon,
    this.iconColor,
    this.busy = false,
    required this.title,
    required this.detail,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const CircularProgressIndicator()
              else if (icon != null)
                Icon(icon, size: 40, color: iconColor ?? theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              if (action != null) ...[const SizedBox(height: 20), action!],
            ],
          ),
        ),
      ),
    );
  }
}
