import 'package:flutter/material.dart';

import '../../core/kana.dart';
import '../../core/romaji.dart';
import '../../data/dictionary_activity.dart';
import '../../data/dictionary_database.dart';
import '../../data/dictionary_models.dart';
import '../../data/prefs.dart';
import '../../data/study_session.dart' show KanjiComponent, combineReadings;
import 'entry_screen.dart';
import 'stroke_order.dart';

/// A kanji's page: meaning, readings (with romaji), a few facts, what it's
/// made of (each tappable if it's a kanji in its own right), and common words
/// that use it.
class KanjiScreen extends StatefulWidget {
  final DictionaryDatabase db;
  final DictionaryActivity activity;
  final String character;

  const KanjiScreen({
    super.key,
    required this.db,
    required this.activity,
    required this.character,
  });

  @override
  State<KanjiScreen> createState() => _KanjiScreenState();
}

class _KanjiScreenState extends State<KanjiScreen> {
  late final KanjiDetail? _kanji;
  late final List<SearchHit> _words;
  late final List<String> _strokes;

  @override
  void initState() {
    super.initState();
    _kanji = widget.db.kanji(widget.character);
    _words = _kanji == null ? const [] : widget.db.wordsWithKanji(widget.character);
    _strokes = widget.db.strokes(widget.character);
  }

  /// "Grade 3" etc. KANJIDIC2: 1-6 elementary, 8 the rest of the everyday set,
  /// 9-10 mainly used in names.
  static String? _gradeLabel(int? g) {
    if (g == null) return null;
    if (g >= 1 && g <= 6) return 'Taught in grade $g';
    if (g == 8) return 'Everyday kanji';
    if (g == 9 || g == 10) return 'Used in names';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final k = _kanji;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    return Scaffold(
      appBar: AppBar(),
      body: k == null
          ? Center(child: Text('No details for ${widget.character}.'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
              children: [
                Center(child: Text(k.character, style: const TextStyle(fontSize: 96, fontWeight: FontWeight.w500))),
                Center(child: Text(k.meanings, textAlign: TextAlign.center, style: theme.textTheme.titleLarge)),
                const SizedBox(height: 8),
                _Facts(
                  facts: [
                    if (k.strokes != null) '${k.strokes} strokes',
                    if (_gradeLabel(k.grade) != null) _gradeLabel(k.grade)!,
                    if (k.frequency != null) 'Frequency #${k.frequency}',
                  ],
                ),
                const SizedBox(height: 20),
                _Readings(label: "On'yomi (Chinese-derived)", readings: k.onyomi),
                _Readings(label: "Kun'yomi (native Japanese)", readings: k.kunyomi),
                if (_strokes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('STROKE ORDER', style: theme.textTheme.labelSmall?.copyWith(color: muted)),
                  const SizedBox(height: 8),
                  Center(child: StrokeOrderView(strokes: _strokes)),
                  const SizedBox(height: 4),
                  Center(
                    child: Text('Tap to replay', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                  ),
                ],
                if (k.components.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('MADE OF', style: theme.textTheme.labelSmall?.copyWith(color: muted)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final c in k.components)
                        _ComponentChip(db: widget.db, activity: widget.activity, component: c),
                    ],
                  ),
                ],
                if (_words.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Text('Words with ${k.character}', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  for (final w in _words)
                    InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => EntryScreen(db: widget.db, activity: widget.activity, entryId: w.id),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 110,
                              child: Text(w.headword, style: theme.textTheme.titleMedium),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(w.reading, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                                  Text(w.preview, maxLines: 2, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}

class _Facts extends StatelessWidget {
  final List<String> facts;

  const _Facts({required this.facts});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Text(
        facts.join('  ·  '),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}

/// A reading list in the three scripts: the original, then romaji.
class _Readings extends StatelessWidget {
  final String label;
  final String readings;

  const _Readings({required this.label, required this.readings});

  @override
  Widget build(BuildContext context) {
    if (readings.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: theme.textTheme.labelSmall?.copyWith(color: muted)),
          const SizedBox(height: 2),
          Text(readings, style: theme.textTheme.titleMedium),
          if (PrefsScope.of(context).romaji)
            Text(toRomaji(readings), style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
        ],
      ),
    );
  }
}

class _ComponentChip extends StatelessWidget {
  final DictionaryDatabase db;
  final DictionaryActivity activity;
  final KanjiComponent component;

  const _ComponentChip({required this.db, required this.activity, required this.component});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Only real kanji have a page of their own; bare radical shapes don't.
    final tappable = component.hasReading && db.kanji(component.character) != null;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: tappable
            ? () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => KanjiScreen(db: db, activity: activity, character: component.character),
                  ),
                )
            : null,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Text(component.character, style: const TextStyle(fontSize: 22)),
              const SizedBox(height: 2),
              Text(component.meaning, style: theme.textTheme.labelSmall),
              if (component.hasReading)
                Text(
                  toHiragana(combineReadings(component.onyomi, component.kunyomi)).split(' / ').first,
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
