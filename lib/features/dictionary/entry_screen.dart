import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/romaji.dart';
import '../../core/speech.dart';
import '../../data/dictionary_activity.dart';
import '../../data/dictionary_database.dart';
import '../../data/dictionary_models.dart';
import '../../data/prefs.dart';
import '../../data/study_session.dart' show isKanjiChar;
import 'credits_screen.dart';
import 'dictionary_screen.dart' show RegisterChipStyle;
import 'kanji_screen.dart';
import 'tag_labels.dart';

/// One dictionary entry: how it's written and read, what it means (sense by
/// sense, with usage tags and notes), the kanji in it, and, the point of this
/// screen, other ways to say the same thing from formal to slang.
class EntryScreen extends StatefulWidget {
  final DictionaryDatabase db;
  final DictionaryActivity activity;
  final int entryId;

  const EntryScreen({
    super.key,
    required this.db,
    required this.activity,
    required this.entryId,
  });

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  late final DictionaryEntry? _entry;
  late final List<Alternative> _alternatives;
  late final List<ExampleSentence> _examples;

  @override
  void initState() {
    super.initState();
    _entry = widget.db.entry(widget.entryId);
    _alternatives = _entry == null ? const [] : widget.db.alternativesFor(_entry);
    _examples = _entry == null ? const [] : widget.db.examples(_entry.id);
    // Remember it for "Recent". Nothing waits on this, and a failure to save
    // history must never stop you reading the entry.
    if (_entry != null) unawaited(widget.activity.recordLookup(_entry).catchError((_) {}));
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    return Scaffold(
      appBar: AppBar(),
      body: entry == null
          ? const Center(child: Text('That entry is no longer available.'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
              children: [
                _Header(entry: entry),
                const SizedBox(height: 12),
                _StudyListControl(activity: widget.activity, entry: entry),
                _OtherForms(entry: entry),
                _KanjiRow(db: widget.db, activity: widget.activity, entry: entry),
                const SizedBox(height: 8),
                for (final s in entry.senses)
                  _SenseBlock(
                    sense: s,
                    previous: s.index == 0 ? null : entry.senses[s.index - 1],
                    descriptions: widget.db.tagDescriptions,
                  ),
                if (_examples.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _ExamplesSection(examples: _examples),
                ],
                if (_alternatives.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _AlternativesSection(
                    db: widget.db,
                    activity: widget.activity,
                    alternatives: _alternatives,
                  ),
                ],
                const SizedBox(height: 32),
                const _SourcesFooter(),
              ],
            ),
    );
  }
}

class _Header extends StatelessWidget {
  final DictionaryEntry entry;

  const _Header({required this.entry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final showReading = entry.reading != entry.headword;
    final romaji = PrefsScope.of(context).romaji ? toRomaji(entry.reading) : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(child: Text(entry.headword, style: theme.textTheme.displaySmall)),
            const SizedBox(width: 4),
            SpeakButton(text: entry.reading),
          ],
        ),
        if (showReading) ...[
          const SizedBox(height: 4),
          Text(entry.reading, style: theme.textTheme.titleLarge),
        ],
        if (romaji.isNotEmpty && romaji != entry.reading)
          Text(romaji, style: theme.textTheme.bodyLarge?.copyWith(color: muted)),
        if (entry.common) ...[
          const SizedBox(height: 8),
          Text('Common word', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary)),
        ],
      ],
    );
  }
}

enum _ListState { loading, bundled, off, on }

/// "Add to my study list": puts this word into your reviews as a new card
/// (ahead of the bundled N5/N4 words). Words already in the bundled deck say so
/// instead, since they'll come up on their own. Adding can be undone; once
/// you've started studying a word it stays, so its history isn't orphaned.
class _StudyListControl extends StatefulWidget {
  final DictionaryActivity activity;
  final DictionaryEntry entry;

  const _StudyListControl({required this.activity, required this.entry});

  @override
  State<_StudyListControl> createState() => _StudyListControlState();
}

class _StudyListControlState extends State<_StudyListControl> {
  _ListState _state = _ListState.loading;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final onList = await widget.activity.userWord(widget.entry.id) != null;
      final bundled = !onList && await widget.activity.isInBundledDeck(widget.entry);
      if (!mounted) return;
      setState(() => _state = onList ? _ListState.on : (bundled ? _ListState.bundled : _ListState.off));
    } catch (_) {
      // The control is a convenience; if its data can't be read, just hide it.
      if (mounted) setState(() => _state = _ListState.loading);
    }
  }

  void _say(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _add() async {
    try {
      await widget.activity.addToStudyList(widget.entry);
    } catch (_) {
      if (mounted) _say("Couldn't add it. Try again.");
      return;
    }
    if (!mounted) return;
    setState(() => _state = _ListState.on);
    _say(
      "Added. It'll come up as a new word in your next session.",
      action: SnackBarAction(label: 'Undo', onPressed: _remove),
    );
  }

  Future<void> _remove() async {
    final removed = await widget.activity.removeFromStudyList(widget.entry.id);
    if (!mounted) return;
    if (removed) {
      setState(() => _state = _ListState.off);
    } else {
      _say("You've already started studying this one, so it stays on your list.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    switch (_state) {
      case _ListState.loading:
        return const SizedBox.shrink();
      case _ListState.bundled:
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.check_circle_outline, size: 18, color: muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Already in your N5/N4 deck. It will come up on its own.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
              ),
            ],
          ),
        );
      case _ListState.off:
        return Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('Add to my study list'),
          ),
        );
      case _ListState.on:
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Icon(Icons.check_circle, size: 18, color: theme.colorScheme.primary),
            Text('On your study list', style: theme.textTheme.bodyMedium),
            TextButton(onPressed: _remove, child: const Text('Remove')),
          ],
        );
    }
  }
}

/// Other spellings and readings of the same word.
class _OtherForms extends StatelessWidget {
  final DictionaryEntry entry;

  const _OtherForms({required this.entry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final writings = [for (final f in entry.kanjiForms) if (f.text != entry.headword) f.text];
    final readings = [for (final f in entry.readingForms) if (f.text != entry.reading) f.text];
    if (writings.isEmpty && readings.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (writings.isNotEmpty)
            Text('Also written: ${writings.join('、')}', style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
          if (readings.isNotEmpty)
            Text('Also read: ${readings.join('、')}', style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
        ],
      ),
    );
  }
}

/// The kanji in the headword, each tappable for its own page.
class _KanjiRow extends StatelessWidget {
  final DictionaryDatabase db;
  final DictionaryActivity activity;
  final DictionaryEntry entry;

  const _KanjiRow({required this.db, required this.activity, required this.entry});

  @override
  Widget build(BuildContext context) {
    final chars = <String>[];
    for (final ch in entry.headword.split('')) {
      if (isKanjiChar(ch) && !chars.contains(ch)) chars.add(ch);
    }
    if (chars.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('KANJI IN THIS WORD', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final ch in chars)
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => KanjiScreen(db: db, activity: activity, character: ch),
                      ),
                    ),
                    child: Ink(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        border: Border.all(color: theme.colorScheme.outlineVariant),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(child: Text(ch, style: theme.textTheme.headlineSmall)),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SenseBlock extends StatelessWidget {
  final EntrySense sense;
  final EntrySense? previous;
  final Map<String, String> descriptions;

  const _SenseBlock({required this.sense, required this.previous, required this.descriptions});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    // Show the part of speech when it first appears or changes.
    final posChanged = previous == null || previous!.pos.join() != sense.pos.join();
    final usage = [
      for (final t in [...sense.misc, ...sense.field, ...sense.dialect])
        if (isUsageTag(t) || sense.field.contains(t) || sense.dialect.contains(t)) t,
    ];

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 28,
            child: Text('${sense.index + 1}.', style: theme.textTheme.titleMedium?.copyWith(color: muted)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (posChanged && sense.pos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      sense.pos.map((p) => descriptions[p] ?? p).join(', '),
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                Text(sense.glosses.join('; '), style: theme.textTheme.bodyLarge),
                if (usage.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in usage)
                        Tooltip(
                          message: descriptions[t] ?? t,
                          triggerMode: TooltipTriggerMode.tap,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: RegisterChipStyle.background(context, Register.classify([t])),
                              borderRadius: BorderRadius.circular(100),
                            ),
                            child: Text(tagLabel(t, descriptions), style: theme.textTheme.labelSmall),
                          ),
                        ),
                    ],
                  ),
                ],
                if (sense.note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(sense.note, style: theme.textTheme.bodyMedium?.copyWith(color: muted, fontStyle: FontStyle.italic)),
                  ),
                if (sense.onlyForms.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Only for: ${sense.onlyForms.join('、')}', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                  ),
                if (sense.seeAlso.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('See also: ${sense.seeAlso.join('、')}', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                  ),
                if (sense.antonyms.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Opposite: ${sense.antonyms.join('、')}', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Other ways to say it", grouped by register.
class _AlternativesSection extends StatelessWidget {
  final DictionaryDatabase db;
  final DictionaryActivity activity;
  final List<Alternative> alternatives;

  const _AlternativesSection({
    required this.db,
    required this.activity,
    required this.alternatives,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final byRegister = <Register, List<Alternative>>{};
    for (final a in alternatives) {
      (byRegister[a.register] ??= []).add(a);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Other ways to say it', style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          'Words with the same meaning, from formal to casual. Which one fits depends on who you are talking to.',
          style: theme.textTheme.bodyMedium?.copyWith(color: muted),
        ),
        for (final register in Register.values)
          if (byRegister.containsKey(register)) ...[
            const SizedBox(height: 16),
            Text(register.label.toUpperCase(), style: theme.textTheme.labelSmall?.copyWith(color: muted)),
            const SizedBox(height: 4),
            for (final a in byRegister[register]!)
              InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => EntryScreen(db: db, activity: activity, entryId: a.id),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: a.headword, style: theme.textTheme.titleMedium),
                                  if (a.reading != a.headword)
                                    TextSpan(
                                      text: '  ${a.reading}',
                                      style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                                    ),
                                ],
                              ),
                            ),
                            Text(a.sharedGloss, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: muted),
                    ],
                  ),
                ),
              ),
          ],
      ],
    );
  }
}

/// Real sentences using the word (Tatoeba), the word itself highlighted in
/// whatever form it takes. Three at first; the rest on request, so the page
/// doesn't become a wall of text.
class _ExamplesSection extends StatefulWidget {
  final List<ExampleSentence> examples;

  const _ExamplesSection({required this.examples});

  @override
  State<_ExamplesSection> createState() => _ExamplesSectionState();
}

class _ExamplesSectionState extends State<_ExamplesSection> {
  static const _initial = 3;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final shown = _all ? widget.examples : widget.examples.take(_initial).toList();
    final hidden = widget.examples.length - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Examples', style: theme.textTheme.titleLarge),
        for (final e in shown)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text.rich(
                        highlighted(e.japanese, e.surface,
                            TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w600)),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    SpeakButton(text: e.japanese, size: 20),
                  ],
                ),
                const SizedBox(height: 2),
                Text(e.english, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
              ],
            ),
          ),
        if (hidden > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: TextButton(
              onPressed: () => setState(() => _all = true),
              child: Text('Show $hidden more'),
            ),
          ),
      ],
    );
  }
}

/// [text] with the first occurrence of [word] in [style]; unchanged if [word]
/// isn't in it verbatim.
TextSpan highlighted(String text, String word, TextStyle style) {
  final at = word.isEmpty ? -1 : text.indexOf(word);
  if (at < 0) return TextSpan(text: text);
  return TextSpan(children: [
    TextSpan(text: text.substring(0, at)),
    TextSpan(text: word, style: style),
    TextSpan(text: text.substring(at + word.length)),
  ]);
}

/// Attribution the data licences ask for, on every entry, linking to the full
/// credits.
class _SourcesFooter extends StatelessWidget {
  const _SourcesFooter();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Text(
          'Dictionary: JMdict and KANJIDIC2 (EDRDG, CC BY-SA 4.0). '
          'Example sentences: Tatoeba (CC BY 2.0 FR). Stroke order: KanjiVG (CC BY-SA 3.0).',
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
        TextButton(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const CreditsScreen()),
          ),
          child: const Text('Credits & licences'),
        ),
      ],
    );
  }
}
