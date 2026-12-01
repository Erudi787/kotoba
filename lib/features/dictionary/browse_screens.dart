import 'package:flutter/material.dart';

import '../../core/speech.dart';
import '../../data/dictionary_activity.dart';
import '../../data/dictionary_database.dart';
import '../../data/dictionary_models.dart';
import 'entry_screen.dart';
import 'kanji_screen.dart';

// Browsing the dictionary like a book: a kind of word in あいうえお order,
// kanji by school grade, and example sentences shortest first.

String _count(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// One category (verbs, phrases, idioms...) in dictionary order, with a
/// あ か さ た な bar to jump around and a switch for rare words.
class BrowseScreen extends StatefulWidget {
  final DictionaryDatabase db;
  final DictionaryActivity activity;
  final BrowseCategory category;

  const BrowseScreen({super.key, required this.db, required this.activity, required this.category});

  @override
  State<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends State<BrowseScreen> {
  static const _pageSize = 40;

  late bool _includeRare = widget.category.rareByDefault;

  /// Null while the list is being built (in the background).
  BrowseIndex? _index;
  final Map<int, List<SearchHit>> _pages = {};
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rare = _includeRare;
    final index = await widget.db.browseInBackground(widget.category, includeRare: rare);
    if (!mounted || rare != _includeRare) return; // a newer toggle won
    setState(() {
      _index = index;
      _pages.clear();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The entry at [i], fetching its page of rows the first time it's needed.
  SearchHit? _hitAt(BrowseIndex index, int i) {
    final page = i ~/ _pageSize;
    final rows = _pages.putIfAbsent(page, () {
      final start = page * _pageSize;
      final end = (start + _pageSize).clamp(0, index.length);
      return widget.db.hitsFor(index.ids.sublist(start, end));
    });
    final k = i - page * _pageSize;
    return k < rows.length ? rows[k] : null;
  }

  void _setRare(bool on) {
    setState(() {
      _includeRare = on;
      _index = null;
    });
    _load();
  }

  void _jumpTo(int index, double extent) {
    if (!_scroll.hasClients) return;
    final target = (index * extent).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.jumpTo(target);
  }

  Future<void> _open(int entryId) => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EntryScreen(db: widget.db, activity: widget.activity, entryId: entryId),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final c = widget.category;
    final index = _index;
    // Fixed row height (grows with text size) so the kana bar can jump.
    final extent = MediaQuery.textScalerOf(context).scale(46) + 20;

    return Scaffold(
      appBar: AppBar(title: Text(c.label)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    index == null ? c.description : '${c.description} · ${_count(index.length)}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
              ],
            ),
          ),
          if (c.hasRare)
            SwitchListTile(
              dense: true,
              title: const Text('Include rare words'),
              value: _includeRare,
              onChanged: _setRare,
            ),
          if (index != null && index.sections.length > 1)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final (row, start) in index.sections)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: ActionChip(
                        label: Text(row),
                        tooltip: 'Jump to $row',
                        onPressed: () => _jumpTo(start, extent),
                      ),
                    ),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: index == null
                ? const Center(child: CircularProgressIndicator())
                : index.length == 0
                ? Center(child: Text('Nothing here yet.', style: theme.textTheme.bodyLarge?.copyWith(color: muted)))
                : ListView.builder(
                    key: ValueKey(_includeRare), // a fresh list (back at the top) when the toggle changes
                    controller: _scroll,
                    itemExtent: extent,
                    itemCount: index.length,
                    itemBuilder: (context, i) {
                      final h = _hitAt(index, i);
                      if (h == null) return const SizedBox.shrink();
                      return _BrowseRow(hit: h, onTap: () => _open(h.id));
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _BrowseRow extends StatelessWidget {
  final SearchHit hit;
  final VoidCallback onTap;

  const _BrowseRow({required this.hit, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            // A fixed-width first column so meanings line up down the list.
            SizedBox(
              width: 132,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(hit.headword, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                  if (hit.reading != hit.headword)
                    Text(hit.reading, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(hit.preview, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kanji by when Japanese schoolchildren learn them: grade 1 (一, 日, 山...)
/// through secondary school, plus name kanji.
class KanjiBrowseScreen extends StatefulWidget {
  final DictionaryDatabase db;
  final DictionaryActivity activity;

  const KanjiBrowseScreen({super.key, required this.db, required this.activity});

  @override
  State<KanjiBrowseScreen> createState() => _KanjiBrowseScreenState();
}

class _KanjiBrowseScreenState extends State<KanjiBrowseScreen> {
  KanjiGroup _group = KanjiGroup.grade1;
  late List<KanjiBrief> _kanji = widget.db.kanjiIn(_group);

  void _pick(KanjiGroup g) => setState(() {
        _group = g;
        _kanji = widget.db.kanjiIn(g);
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: const Text('Kanji')),
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final g in KanjiGroup.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ChoiceChip(label: Text(g.label), selected: g == _group, onSelected: (_) => _pick(g)),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('${_count(_kanji.length)} kanji, most common first',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted)),
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: MediaQuery.textScalerOf(context).scale(84),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.82,
              ),
              itemCount: _kanji.length,
              itemBuilder: (context, i) {
                final k = _kanji[i];
                return Material(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => KanjiScreen(db: widget.db, activity: widget.activity, character: k.character),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(k.character, style: theme.textTheme.headlineMedium),
                            ),
                          ),
                          Text(k.meanings, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                              style: theme.textTheme.labelSmall?.copyWith(color: muted)),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Every example sentence, shortest (easiest) first; each opens the word it's
/// an example of.
class SentenceBrowseScreen extends StatefulWidget {
  final DictionaryDatabase db;
  final DictionaryActivity activity;

  const SentenceBrowseScreen({super.key, required this.db, required this.activity});

  @override
  State<SentenceBrowseScreen> createState() => _SentenceBrowseScreenState();
}

class _SentenceBrowseScreenState extends State<SentenceBrowseScreen> {
  static const _pageSize = 30;

  /// Null while it's being built (in the background).
  List<int>? _order;
  final Map<int, List<DailySentence>> _pages = {};

  @override
  void initState() {
    super.initState();
    widget.db.sentenceOrderInBackground().then((order) {
      if (mounted) setState(() => _order = order);
    });
  }

  DailySentence? _at(List<int> order, int i) {
    final page = i ~/ _pageSize;
    final rows = _pages.putIfAbsent(page, () {
      final start = page * _pageSize;
      final end = (start + _pageSize).clamp(0, order.length);
      return widget.db.sentencesFor(order.sublist(start, end));
    });
    final k = i - page * _pageSize;
    return k < rows.length ? rows[k] : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final order = _order;
    return Scaffold(
      appBar: AppBar(title: const Text('Sentences')),
      body: order == null
          ? const Center(child: CircularProgressIndicator())
          : order.isEmpty
          ? Center(child: Text('No example sentences on this phone yet.', style: theme.textTheme.bodyLarge))
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: order.length + 1,
              separatorBuilder: (_, i) => i == 0 ? const SizedBox.shrink() : const Divider(height: 1, indent: 16, endIndent: 16),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text('${_count(order.length)} real sentences (Tatoeba), shortest first',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  );
                }
                final s = _at(order, i - 1);
                if (s == null) return const SizedBox.shrink();
                return InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => EntryScreen(db: widget.db, activity: widget.activity, entryId: s.entryId),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text.rich(
                                highlighted(s.sentence.japanese, s.sentence.surface,
                                    TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(s.sentence.english,
                                  style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                        SpeakButton(text: s.sentence.japanese, size: 20),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
