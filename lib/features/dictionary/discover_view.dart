import 'package:flutter/material.dart';

import '../../core/speech.dart';
import '../../data/app_database.dart' show RecentLookup;
import '../../data/dictionary_models.dart';
import 'entry_screen.dart' show highlighted;

/// What the Dictionary shows before you type: a word, a phrase, a sentence and
/// a kanji to explore today (tap any to open it; "Show me others" for a new
/// set), ways to browse the whole dictionary (by kind of word, kanji by grade,
/// sentences), then your recent lookups, then credits. It's a dictionary in a
/// learning app, so there's always something to discover, not just a box.
class DiscoverView extends StatelessWidget {
  final DailyPicks picks;
  final List<RecentLookup> recents;
  final ValueChanged<int> onOpenEntry;
  final ValueChanged<String> onOpenKanji;
  final VoidCallback onShuffle;
  final VoidCallback onClearRecents;
  final VoidCallback onCredits;
  final ValueChanged<BrowseCategory> onBrowse;
  final VoidCallback onBrowseKanji;
  final VoidCallback onBrowseSentences;

  const DiscoverView({
    super.key,
    required this.picks,
    required this.recents,
    required this.onOpenEntry,
    required this.onOpenKanji,
    required this.onShuffle,
    required this.onClearRecents,
    required this.onCredits,
    required this.onBrowse,
    required this.onBrowseKanji,
    required this.onBrowseSentences,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final label = theme.textTheme.labelSmall?.copyWith(color: muted);
    final p = picks;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        if (!p.isEmpty)
          Column(
            key: const ValueKey('discover-today'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          // A Wrap, not a Row: at large text the button can't fit beside the
          // label, so it moves underneath instead of overflowing.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('TODAY', style: label),
              TextButton.icon(
                onPressed: onShuffle,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Show me others'),
              ),
            ],
          ),
          if (p.word case final w?)
            _HitCard(kind: 'Word', hit: w, onTap: () => onOpenEntry(w.id)),
          if (p.phrase case final ph?)
            _HitCard(kind: 'Phrase', hit: ph, onTap: () => onOpenEntry(ph.id)),
          if (p.sentence case final s?) _SentenceCard(sentence: s, onTap: () => onOpenEntry(s.entryId)),
          if (p.kanji case final k?) _KanjiCard(kanji: k, onTap: () => onOpenKanji(k.character)),
            ],
          ),
        Column(
          key: const ValueKey('discover-browse'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Text('BROWSE', style: label),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final c in BrowseCategory.values)
                  ActionChip(label: Text(c.label), onPressed: () => onBrowse(c)),
                ActionChip(
                  avatar: const Icon(Icons.grid_view, size: 18),
                  label: const Text('Kanji by grade'),
                  onPressed: onBrowseKanji,
                ),
                ActionChip(
                  avatar: const Icon(Icons.format_quote, size: 18),
                  label: const Text('Sentences'),
                  onPressed: onBrowseSentences,
                ),
              ],
            ),
          ],
        ),
        if (recents.isNotEmpty)
          Column(
            key: const ValueKey('discover-recent'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: Text('RECENT', style: label)),
                  TextButton(onPressed: onClearRecents, child: const Text('Clear')),
                ],
              ),
              for (final r in recents) _RecentRow(recent: r, onTap: () => onOpenEntry(r.entryId)),
            ],
          ),
        const SizedBox(height: 16),
        Center(child: TextButton(onPressed: onCredits, child: const Text('Credits & licences'))),
      ],
    );
  }
}

/// A tappable card with a small label ("WORD", "PHRASE"...) and a speaker.
class _Card extends StatelessWidget {
  final String kind;
  final VoidCallback onTap;
  final Widget child;
  final String? speak;

  const _Card({required this.kind, required this.onTap, required this.child, this.speak});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(kind.toUpperCase(), style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary)),
                      const SizedBox(height: 4),
                      child,
                    ],
                  ),
                ),
                if (speak != null) SpeakButton(text: speak!, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HitCard extends StatelessWidget {
  final String kind;
  final SearchHit hit;
  final VoidCallback onTap;

  const _HitCard({required this.kind, required this.hit, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return _Card(
      kind: kind,
      onTap: onTap,
      speak: hit.reading,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(hit.headword, style: theme.textTheme.headlineSmall),
          if (hit.reading != hit.headword)
            Text(hit.reading, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
          const SizedBox(height: 4),
          Text(hit.preview, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}

class _SentenceCard extends StatelessWidget {
  final DailySentence sentence;
  final VoidCallback onTap;

  const _SentenceCard({required this.sentence, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = sentence.sentence;
    return _Card(
      kind: 'Sentence',
      onTap: onTap,
      speak: s.japanese,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            highlighted(s.japanese, s.surface, TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 2),
          Text(s.english, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text('Uses ${sentence.headword}', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _KanjiCard extends StatelessWidget {
  final KanjiDetail kanji;
  final VoidCallback onTap;

  const _KanjiCard({required this.kanji, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final readings = [kanji.onyomi, kanji.kunyomi].where((r) => r.isNotEmpty).join(' / ');
    return _Card(
      kind: 'Kanji',
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(kanji.character, style: theme.textTheme.displaySmall),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kanji.meanings, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
                if (readings.isNotEmpty)
                  Text(readings, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                if (kanji.grade != null)
                  Text('Taught in grade ${kanji.grade} · stroke order inside',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentRow extends StatelessWidget {
  final RecentLookup recent;
  final VoidCallback onTap;

  const _RecentRow({required this.recent, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final r = recent;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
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
              child: Text(r.meaning, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
            ),
          ],
        ),
      ),
    );
  }
}
