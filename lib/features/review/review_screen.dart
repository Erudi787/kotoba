import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/fsrs.dart';
import '../../core/kana.dart';
import '../../core/romaji.dart';
import '../../core/speech.dart';
import '../../data/app_database.dart';
import '../../data/content_database.dart';
import '../../data/dictionary_database.dart';
import '../../data/dictionary_models.dart';
import '../../data/prefs.dart';
import '../../data/study_session.dart';
import '../dictionary/entry_screen.dart' show highlighted;

const _againColor = Color(0xFFB5473A);
const _hardColor = Color(0xFFA5741E);
const _goodColor = Color(0xFF227A5B);
const _easyColor = Color(0xFF2B6BB8);

Color _colorForRating(Rating rating) {
  switch (rating) {
    case Rating.again:
      return _againColor;
    case Rating.hard:
      return _hardColor;
    case Rating.good:
      return _goodColor;
    case Rating.easy:
      return _easyColor;
  }
}

/// How long the flash feedback stays on screen before the next card
/// appears -- short enough to still feel immediate, long enough to
/// actually register as feedback rather than a jump-cut.
const _flashHold = Duration(milliseconds: 220);

/// The core review loop: a capped session (15 cards / 5 min, whichever
/// comes first) mixing due reviews with new words, one card at a time —
/// zero menus between app launch and the first card. New vocab words get
/// a short learn walkthrough (word -> each kanji -> its components)
/// before their first graded rep; everything else goes straight to
/// reveal/rate.
/// Where the learn flow gets example sentences: the dictionary if it's ready,
/// else null (no sentence, nothing waits).
typedef ExampleSource = Future<DictionaryDatabase?> Function();

class ReviewScreen extends StatefulWidget {
  final ContentDatabase contentDb;
  final AppDatabase appDb;
  final int sessionCap;

  /// Null for no time limit.
  final Duration? sessionTimeCap;
  final ExampleSource? exampleSource;

  const ReviewScreen({
    super.key,
    required this.contentDb,
    required this.appDb,
    this.sessionCap = 15,
    this.sessionTimeCap = const Duration(minutes: 5),
    this.exampleSource,
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

enum _Phase { loading, learning, reviewing, complete }

class _ReviewScreenState extends State<ReviewScreen> {
  late final StudySession _session;
  List<StudyItem> _queue = const [];
  int _index = 0;
  int _learnStep = 0;
  bool _revealed = false;
  int _againCount = 0;
  int _okCount = 0;
  DateTime? _sessionStart;
  StreakInfo _streak = const StreakInfo(count: 0, activeToday: false);
  _Phase _phase = _Phase.loading;
  Timer? _capTimer;
  Color? _flashColor;
  int _flashToken = 0;

  DictionaryDatabase? _dictionary;
  final Map<String, ExampleSentence?> _examples = {};

  @override
  void initState() {
    super.initState();
    _session = StudySession(content: widget.contentDb, app: widget.appDb);
    _load();
    _loadDictionary();
  }

  Future<void> _loadDictionary() async {
    try {
      final db = await widget.exampleSource?.call();
      if (db != null && mounted) setState(() => _dictionary = db);
    } catch (_) {
      // Sentences are extra; the session works without them.
    }
  }

  /// A real sentence using [item] for its learn step: the best-ranked one that
  /// contains the word as written, else the best one. Null for kanji cards,
  /// or when the dictionary isn't ready or has none.
  ExampleSentence? _exampleFor(StudyItem item) {
    final dict = _dictionary;
    if (dict == null || item.kind == ContentKind.kanji) return null;
    final key = '${item.contentTypeLabel}:${item.contentId}';
    return _examples.putIfAbsent(key, () {
      try {
        final id = dict.entryIdFor(item.headword, item.reading);
        if (id == null) return null;
        final all = dict.examples(id, limit: 5);
        return all.where((e) => e.japanese.contains(e.surface)).firstOrNull ?? all.firstOrNull;
      } catch (_) {
        return null;
      }
    });
  }

  @override
  void dispose() {
    _capTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final queue = await _session.buildQueue(cap: widget.sessionCap);
    final streak = await _session.streak();
    if (!mounted) return;
    setState(() {
      _queue = queue;
      _streak = streak;
      _sessionStart = DateTime.now();
      _index = 0;
      _learnStep = 0;
      _revealed = false;
      _phase = queue.isEmpty ? _Phase.complete : _startPhaseFor(queue.first);
    });
    _armCapTimer();
  }

  _Phase _startPhaseFor(StudyItem item) =>
      (item.isNew && item.kanjiBreakdown.isNotEmpty) ? _Phase.learning : _Phase.reviewing;

  void _armCapTimer() {
    _capTimer?.cancel();
    final start = _sessionStart;
    final cap = widget.sessionTimeCap;
    if (start == null || cap == null) return;
    final remaining = cap - DateTime.now().difference(start);
    if (remaining <= Duration.zero) {
      _finishSession();
      return;
    }
    _capTimer = Timer(remaining, _finishSession);
  }

  void _finishSession() {
    if (!mounted || _phase == _Phase.complete) return;
    _capTimer?.cancel();
    setState(() => _phase = _Phase.complete);
  }

  StudyItem get _current => _queue[_index];

  void _startReviewingCurrent() {
    setState(() {
      _phase = _Phase.reviewing;
      _revealed = false;
    });
  }

  void _learnNext() {
    final totalSteps = 1 + _current.kanjiBreakdown.length;
    if (_learnStep < totalSteps - 1) {
      setState(() => _learnStep++);
    } else {
      _startReviewingCurrent();
    }
  }

  void _learnBack() {
    if (_learnStep > 0) setState(() => _learnStep--);
  }

  void _reveal() {
    if (_revealed) return;
    setState(() => _revealed = true);
  }

  Future<void> _rate(Rating rating) async {
    if (!_revealed) return;

    // Feedback fires immediately on tap, independent of the (fast, but
    // still async) DB write below -- "immediate feedback, no delay" is a
    // stated design principle, not just a nice-to-have.
    SystemSound.play(SystemSoundType.click);
    setState(() {
      _flashColor = _colorForRating(rating);
      _flashToken++;
    });

    final graded = _session.grade(_current, rating);
    if (rating == Rating.again) {
      _againCount++;
    } else {
      _okCount++;
    }

    await Future.wait([graded, Future.delayed(_flashHold)]);
    if (!mounted) return;

    // The streak comes from review_logs, which this grade just wrote to --
    // recompute so the flame lights as soon as today's first review lands
    // (and the session-complete screen shows the right count), rather than
    // only after the next launch.
    final streak = await _session.streak();
    if (!mounted) return;
    _streak = streak;

    final start = _sessionStart;
    final elapsed = start == null ? Duration.zero : DateTime.now().difference(start);
    final nextIndex = _index + 1;
    final cap = widget.sessionTimeCap;
    if (nextIndex >= _queue.length || (cap != null && elapsed >= cap)) {
      _finishSession();
      return;
    }

    setState(() {
      _index = nextIndex;
      _learnStep = 0;
      _revealed = false;
      _phase = _startPhaseFor(_current);
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget content;
    switch (_phase) {
      case _Phase.loading:
        content = const Scaffold(body: Center(child: CircularProgressIndicator()));
      case _Phase.complete:
        content = _CompleteView(
          again: _againCount,
          ok: _okCount,
          streak: _streak,
          onDone: () => Navigator.of(context).maybePop(),
        );
      case _Phase.learning:
        final totalSteps = 1 + _current.kanjiBreakdown.length;
        content = _LearnView(
          item: _current,
          example: _exampleFor(_current),
          step: _learnStep,
          totalSteps: totalSteps,
          progress: _index + 1,
          total: _queue.length,
          streak: _streak,
          onNext: _learnNext,
          onBack: _learnBack,
        );
      case _Phase.reviewing:
        content = _StudyView(
          item: _current,
          example: _current.struggling ? _exampleFor(_current) : null,
          revealed: _revealed,
          progress: _index + 1,
          total: _queue.length,
          streak: _streak,
          onReveal: _reveal,
          onRate: _rate,
        );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        content,
        Positioned.fill(
          child: IgnorePointer(
            child: _FlashOverlay(key: ValueKey(_flashToken), color: _flashColor),
          ),
        ),
      ],
    );
  }
}

/// Full-screen color flash on rate — the color itself carries the
/// semantic feedback (which rating you picked), the sound carries the
/// "registered" feedback. Re-keyed on every rate so repeated same-color
/// ratings still restart the fade instead of no-op'ing.
class _FlashOverlay extends StatelessWidget {
  final Color? color;

  const _FlashOverlay({super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    final flashColor = color;
    if (flashColor == null) return const SizedBox.shrink();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.35, end: 0.0),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
      builder: (context, opacity, child) {
        return Container(color: flashColor.withValues(alpha: opacity));
      },
    );
  }
}

class _SessionHeader extends StatelessWidget {
  final int progress;
  final int total;
  final StreakInfo streak;

  const _SessionHeader({required this.progress, required this.total, required this.streak});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 20, 8),
      child: Row(
        children: [
          // A way out mid-session. Nothing is lost: each card is saved the
          // moment you rate it, and unrated cards simply come back next time.
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Back to Home',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(100),
              child: LinearProgressIndicator(
                value: total == 0 ? 0 : progress / total,
                minHeight: 5,
                backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$progress / $total',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
          const SizedBox(width: 10),
          Icon(
            Icons.local_fire_department,
            size: 16,
            color: streak.activeToday
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(width: 2),
          Text('${streak.count}', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _LearnView extends StatelessWidget {
  final StudyItem item;
  final ExampleSentence? example;
  final int step;
  final int totalSteps;
  final int progress;
  final int total;
  final StreakInfo streak;
  final VoidCallback onNext;
  final VoidCallback onBack;

  const _LearnView({
    required this.item,
    required this.example,
    required this.step,
    required this.totalSteps,
    required this.progress,
    required this.total,
    required this.streak,
    required this.onNext,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final isWordStep = step == 0;
    final kanji = isWordStep ? null : item.kanjiBreakdown[step - 1];
    final isLastStep = step == totalSteps - 1;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _SessionHeader(progress: progress, total: total, streak: streak),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Row(
                children: List.generate(totalSteps, (i) {
                  return Expanded(
                    child: Container(
                      height: 4,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        color: i <= step
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(100),
                      ),
                    ),
                  );
                }),
              ),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: isWordStep ? _wordStep(context) : _kanjiStep(context, kanji!),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Row(
                children: [
                  if (step > 0) TextButton(onPressed: onBack, child: const Text('Back')),
                  // Expanded + right-align + scaleDown: the button hugs the right
                  // edge at normal size, but can't overflow the row at large
                  // system font sizes. (Spacer + Flexible would split the free
                  // space and strand the button mid-row.)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: onNext,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(isLastStep ? 'Start reviewing' : 'Next'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wordStep(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('New word', style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 16),
        Text(
          item.headword,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                item.reading,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            // Kanji cards' reading is a list of on/kun readings: not speakable.
            if (item.kind != ContentKind.kanji) SpeakButton(text: item.reading, size: 22),
          ],
        ),
        _RomajiLine(item.reading),
        const SizedBox(height: 4),
        Text(
          item.meaning,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        if (example != null) ...[
          const SizedBox(height: 20),
          _ExampleCard(example: example!),
        ],
        const SizedBox(height: 24),
        Text(
          'This word is new — a quick look at its kanji before it joins your reviews.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _kanjiStep(BuildContext context, KanjiFact kanji) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Kanji $step of ${totalSteps - 1} in ${item.headword}',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 12),
        Text(kanji.character, style: const TextStyle(fontSize: 68, fontWeight: FontWeight.w500)),
        const SizedBox(height: 8),
        Text(
          kanji.meanings,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          combineReadings(kanji.onyomi, kanji.kunyomi),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        _RomajiLine(combineReadings(kanji.onyomi, kanji.kunyomi)),
        const SizedBox(height: 20),
        if (kanji.components.isEmpty)
          Text(
            "A building-block character — it doesn't break down further.",
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          )
        else ...[
          Text('MADE OF', style: Theme.of(context).textTheme.labelSmall),
          const SizedBox(height: 2),
          Text(
            'Tap one to see how it reads',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: kanji.components.map((c) {
              return Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _showComponentSheet(context, c),
                  child: Ink(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        Text(c.character, style: const TextStyle(fontSize: 22)),
                        const SizedBox(height: 2),
                        Text(c.meaning, style: Theme.of(context).textTheme.labelSmall),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

class _StudyView extends StatelessWidget {
  final StudyItem item;

  /// For a struggling card: a sentence to show once revealed.
  final ExampleSentence? example;
  final bool revealed;
  final int progress;
  final int total;
  final StreakInfo streak;
  final VoidCallback onReveal;
  final ValueChanged<Rating> onRate;

  const _StudyView({
    required this.item,
    required this.example,
    required this.revealed,
    required this.progress,
    required this.total,
    required this.streak,
    required this.onReveal,
    required this.onRate,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _SessionHeader(progress: progress, total: total, streak: streak),
            Expanded(
              child: Center(
                // Scrolls when a tricky card's extra help is taller than the screen.
                child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.kind == ContentKind.kanji ? 'KANJI' : 'VOCAB',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    if (item.struggling) ...[
                      const SizedBox(height: 6),
                      const _TrickyBadge(),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      item.headword,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 10),
                    // Kanji glosses/readings can be long (e.g. 安: "relax, cheap,
                    // low, quiet, rested, contented, peaceful"), so this must wrap
                    // within the screen, not sit in a fixed one-line box. minHeight
                    // reserves space so revealing doesn't shove the headword up.
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 128),
                      child: revealed
                          ? Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          item.reading,
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context).textTheme.titleMedium,
                                        ),
                                      ),
                                      // Kanji cards' reading is a list of on/kun readings: not speakable.
                                      if (item.kind != ContentKind.kanji) SpeakButton(text: item.reading, size: 22),
                                    ],
                                  ),
                                  _RomajiLine(item.reading),
                                  const SizedBox(height: 6),
                                  Text(
                                    item.meaning,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context).textTheme.bodyLarge,
                                  ),
                                  if (item.struggling) ...[
                                    if (item.kanjiBreakdown.isNotEmpty) ...[
                                      const SizedBox(height: 16),
                                      _KanjiHelp(kanji: item.kanjiBreakdown),
                                    ],
                                    if (example != null) ...[
                                      const SizedBox(height: 12),
                                      _ExampleCard(example: example!),
                                    ],
                                  ],
                                ],
                              ),
                            )
                          : null,
                    ),
                    if (!revealed) ...[
                      const SizedBox(height: 22),
                      OutlinedButton(onPressed: onReveal, child: const Text('Show answer')),
                    ],
                    const SizedBox(height: 8),
                  ],
                ),
                ),
              ),
            ),
            // maintainSize keeps the rating row's space reserved before the
            // reveal, so tapping "Show answer" doesn't shove anything around.
            Visibility(
              visible: revealed,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: _RateRow(item: item, onRate: onRate),
            ),
          ],
        ),
      ),
    );
  }
}

/// The romaji for a kana reading, small and muted, shown under the reading
/// itself on both the review card and the new-word walkthrough. Renders
/// nothing when there's no kana to convert (so the output would just repeat
/// the input).
/// "Tricky word": shown on cards you keep missing, so the extra help on the
/// back makes sense.
class _TrickyBadge extends StatelessWidget {
  const _TrickyBadge();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: scheme.tertiaryContainer, borderRadius: BorderRadius.circular(100)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lightbulb_outline, size: 14, color: scheme.onTertiaryContainer),
          const SizedBox(width: 4),
          Text('Tricky word',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: scheme.onTertiaryContainer)),
        ],
      ),
    );
  }
}

/// The kanji in a tricky word with their meanings, as a reminder of how the
/// word is built.
class _KanjiHelp extends StatelessWidget {
  final List<KanjiFact> kanji;

  const _KanjiHelp({required this.kanji});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      children: [
        Text('BUILT FROM', style: theme.textTheme.labelSmall?.copyWith(color: muted)),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final k in kanji)
              Container(
                constraints: const BoxConstraints(maxWidth: 240),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(k.character, style: theme.textTheme.titleMedium),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        k.meanings.split(',').take(2).map((m) => m.trim()).join(', '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// One real sentence using the new word, the word highlighted, with its
/// translation and a speaker.
class _ExampleCard extends StatelessWidget {
  final ExampleSentence example;

  const _ExampleCard({required this.example});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('IN A SENTENCE', style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                const SizedBox(height: 6),
                Text.rich(
                  highlighted(example.japanese, example.surface,
                      TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(example.english, style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          SpeakButton(text: example.japanese, size: 20),
        ],
      ),
    );
  }
}

class _RomajiLine extends StatelessWidget {
  final String reading;

  const _RomajiLine(this.reading);

  @override
  Widget build(BuildContext context) {
    if (!PrefsScope.of(context).romaji) return const SizedBox.shrink();
    final romaji = toRomaji(reading);
    if (romaji.isEmpty || romaji == reading) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        romaji,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }
}

/// Tapping a component in the walkthrough's "MADE OF" row opens this: the
/// component's meaning and its readings in hiragana, katakana and romaji.
/// It's a bottom sheet over the walkthrough, so closing it (Close button,
/// swipe down, or tap outside) drops you back on the same step -- nothing
/// about the session changes.
void _showComponentSheet(BuildContext context, KanjiComponent component) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _ComponentSheet(component),
  );
}

class _ComponentSheet extends StatelessWidget {
  final KanjiComponent component;

  const _ComponentSheet(this.component);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final readings = component.readings;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              component.character,
              style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 4),
            Text(
              component.meaning,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 20),
            if (component.hasReading) ...[
              _ScriptRow(label: 'Hiragana', value: toHiragana(readings)),
              _ScriptRow(label: 'Katakana', value: toKatakana(readings)),
              if (PrefsScope.of(context).romaji) _ScriptRow(label: 'Romaji', value: toRomaji(readings)),
            ] else
              Text(
                "A building-block shape rather than a character on its own, "
                "so it has no reading.",
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScriptRow extends StatelessWidget {
  final String label;
  final String value;

  const _ScriptRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        children: [
          Text(
            label.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(value, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
        ],
      ),
    );
  }
}

/// "tomorrow" / "in 3 days" / "in 2 weeks" -- plain words instead of "3d",
/// which nothing on screen explained. Intervals here are always >= 1 day
/// (no sub-day relearning steps, see lib/core/fsrs.dart).
String describeInterval(Duration d) {
  final days = d.inDays;
  if (days <= 1) return 'tomorrow';
  if (days < 14) return 'in $days days';
  if (days < 60) return 'in ${(days / 7).round()} weeks';
  if (days < 365) return 'in ${(days / 30).round()} months';
  final years = (days / 365).round();
  return years <= 1 ? 'in 1 year' : 'in $years years';
}

/// Rating buttons, labelled by what happened in your head rather than by
/// scheduler jargon. Based on how other SRS apps handle this and where their
/// users get confused (Anki's Hard-read-as-failure problem especially):
/// - a prompt so you're judging memory, not scheduling;
/// - Missed is the only fail (X); the other three are all passes (checks),
///   so "Struggled" doesn't read as a failure and colour isn't the only cue;
/// - intervals in plain words, small and muted so they inform but don't
///   tempt you into pressing Easy just to push a card out.
class _RateRow extends StatelessWidget {
  final StudyItem item;
  final ValueChanged<Rating> onRate;

  const _RateRow({required this.item, required this.onRate});

  @override
  Widget build(BuildContext context) {
    final fsrs = Fsrs();
    final now = DateTime.now();

    Widget button({
      required Rating rating,
      required String label,
      required String hint,
      required IconData icon,
      required Color color,
    }) {
      final preview = fsrs.review(item.state, rating, now: now);
      final interval = describeInterval(preview.due.difference(now));
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Tooltip(
            message: hint,
            child: Material(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onRate(rating),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 20, color: color),
                        const SizedBox(height: 2),
                        Text(
                          label,
                          style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          interval,
                          style: TextStyle(
                            color: color.withValues(alpha: 0.75),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'How well did you remember?',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
          Row(
            children: [
              button(
                rating: Rating.again,
                label: 'Missed',
                hint: "You couldn't recall it",
                icon: Icons.close,
                color: _againColor,
              ),
              button(
                rating: Rating.hard,
                label: 'Struggled',
                hint: 'You got it, but it took real effort',
                icon: Icons.check,
                color: _hardColor,
              ),
              button(
                rating: Rating.good,
                label: 'Got it',
                hint: 'You recalled it with normal effort',
                icon: Icons.check,
                color: _goodColor,
              ),
              button(
                rating: Rating.easy,
                label: 'Easy',
                hint: 'You recalled it instantly',
                icon: Icons.done_all,
                color: _easyColor,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CompleteView extends StatelessWidget {
  final int again;
  final int ok;
  final StreakInfo streak;
  final VoidCallback onDone;

  const _CompleteView({
    required this.again,
    required this.ok,
    required this.streak,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Icon(Icons.check, color: Theme.of(context).colorScheme.primary),
            ),
            const SizedBox(height: 16),
            Text('Session done', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Back tomorrow keeps the streak lit.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Stat(value: '$again', label: 'Missed'),
                const SizedBox(width: 28),
                _Stat(value: '$ok', label: 'Remembered'),
                const SizedBox(width: 28),
                _Stat(value: '${streak.count}', label: 'Day streak'),
              ],
            ),
            const SizedBox(height: 32),
            FilledButton(onPressed: onDone, child: const Text('Done')),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;

  const _Stat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value, style: Theme.of(context).textTheme.headlineSmall),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}
