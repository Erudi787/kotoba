import 'package:flutter/material.dart';

/// Where the dictionary, kanji and example-sentence data come from, and the
/// licences they're used under. Both licences require this attribution.
class CreditsScreen extends StatelessWidget {
  const CreditsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Credits & licences')),
      body: SelectionArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text(
              'kotoba is built on freely licensed data from these projects. Thank you to everyone who made them.',
              style: theme.textTheme.bodyLarge,
            ),
            const _Source(
              title: 'JMdict, KANJIDIC2 and KRADFILE',
              body: 'The dictionary, kanji details and kanji components come from the JMdict, '
                  'KANJIDIC2 and KRADFILE files of the Electronic Dictionary Research and '
                  'Development Group (EDRDG), used in conformance with the Group\'s licence '
                  '(Creative Commons Attribution-ShareAlike 4.0).',
              links: ['https://www.edrdg.org/edrdg/licence.html'],
            ),
            const _Source(
              title: 'Tatoeba',
              body: 'Example sentences and their English translations come from Tatoeba, written '
                  'and translated by its contributors, licensed under Creative Commons '
                  'Attribution 2.0 France (CC BY 2.0 FR). Sentences are linked to dictionary '
                  'words using the word index of the Tanaka Corpus (compiled by Professor '
                  'Yasuhito Tanaka), maintained as part of Tatoeba.',
              links: ['https://tatoeba.org', 'https://creativecommons.org/licenses/by/2.0/fr/'],
            ),
            const _Source(
              title: 'KanjiVG',
              body: 'Stroke order diagrams are drawn from KanjiVG, copyright Ulrich Apel and '
                  'contributors, licensed under Creative Commons Attribution-ShareAlike 3.0 '
                  '(CC BY-SA 3.0).',
              links: ['https://kanjivg.tagaini.net', 'https://creativecommons.org/licenses/by-sa/3.0/'],
            ),
          ],
        ),
      ),
    );
  }
}

class _Source extends StatelessWidget {
  final String title;
  final String body;
  final List<String> links;

  const _Source({required this.title, required this.body, required this.links});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(body, style: theme.textTheme.bodyMedium),
          for (final link in links) ...[
            const SizedBox(height: 4),
            Text(link, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary)),
          ],
        ],
      ),
    );
  }
}
