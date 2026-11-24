import 'package:flutter/material.dart';

import '../../core/romaji.dart';
import '../../data/dictionary_database.dart';
import '../../data/dictionary_models.dart';
import '../../data/study_session.dart' show isKanjiChar;
import 'dictionary_screen.dart' show RegisterChipStyle;
import 'kanji_screen.dart';
import 'tag_labels.dart';

/// One dictionary entry: how it's written and read, what it means (sense by
/// sense, with usage tags and notes), the kanji in it, and, the point of this
/// screen, other ways to say the same thing from formal to slang.
class EntryScreen extends StatefulWidget {
  final DictionaryDatabase db;
  final int entryId;

  const EntryScreen({super.key, required this.db, required this.entryId});

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  late final DictionaryEntry? _entry;
  late final List<Alternative> _alternatives;

  @override
  void initState() {
    super.initState();
    _entry = widget.db.entry(widget.entryId);
    _alternatives = _entry == null ? const [] : widget.db.alternativesFor(_entry);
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
                _OtherForms(entry: entry),
                _KanjiRow(db: widget.db, entry: entry),
                const SizedBox(height: 8),
                for (final s in entry.senses)
                  _SenseBlock(
                    sense: s,
                    previous: s.index == 0 ? null : entry.senses[s.index - 1],
                    descriptions: widget.db.tagDescriptions,
                  ),
                if (_alternatives.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _AlternativesSection(db: widget.db, alternatives: _alternatives),
                ],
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
    final romaji = toRomaji(entry.reading);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(entry.headword, style: theme.textTheme.displaySmall),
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
  final DictionaryEntry entry;

  const _KanjiRow({required this.db, required this.entry});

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
                      MaterialPageRoute<void>(builder: (_) => KanjiScreen(db: db, character: ch)),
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
  final List<Alternative> alternatives;

  const _AlternativesSection({required this.db, required this.alternatives});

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
                  MaterialPageRoute<void>(builder: (_) => EntryScreen(db: db, entryId: a.id)),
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
