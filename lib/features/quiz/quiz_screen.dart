import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/app_database.dart';
import '../../data/content_database.dart';
import '../../data/dictionary_database.dart';
import '../../data/miss_log.dart';
import '../../data/quiz.dart';
import '../../data/quiz_formats.dart';
import '../../data/quiz_hints.dart';
import '../../data/settings_store.dart';
import '../../data/study_session.dart';
import 'matching_view.dart';
import 'quiz_widgets.dart';
import 'typing_view.dart';

/// The Quiz tab: short rounds on words you've met, in the mode you pick
/// (mixed, multiple choice, fill the gap, formal or casual, matching, typing).
/// Low stakes on purpose: nothing is scored over time and right answers change
/// nothing. The one consequence is that a miss brings that word's review
/// forward (it's due now), so the quiz quietly feeds the reviews.
class QuizScreen extends StatefulWidget {
  final ContentDatabase contentDb;
  final AppDatabase appDb;

  /// The shared dictionary, for sentence and formal/casual questions. If it
  /// can't be opened the quiz still runs, without those.
  final DictionaryLoader dictionaryLoader;

  /// For tests: fixed question order and options.
  final Random? random;

  const QuizScreen({
    super.key,
    required this.contentDb,
    required this.appDb,
    required this.dictionaryLoader,
    this.random,
  });

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

enum _Phase { start, loading, empty, question, matching, typing, summary }

class _QuizScreenState extends State<QuizScreen> {
  late final StudySession _session = StudySession(content: widget.contentDb, app: widget.appDb);
  late final Random _random = widget.random ?? Random();
  late final SettingsStore _settings = SettingsStore(widget.appDb);
  late final MissLog _missLog = MissLog(widget.appDb);
  static const _modeKey = 'quiz.mode';

  _Phase _phase = _Phase.start;
  QuizMode _mode = QuizMode.mixed;

  // Multiple choice.
  List<QuizQuestion> _round = const [];
  int _index = 0;
  int? _chosen;

  /// Wrong options crossed out by hints on the current question.
  final Set<int> _eliminated = {};

  /// Hints may cross out at most this many options per question, so two are
  /// always left: a hint narrows it down, it never answers for you.
  static const _maxHintsPerQuestion = 2;

  // Matching and typing.
  List<MatchBoard> _boards = const [];
  List<TypingQuestion> _typing = const [];

  // Results, for every mode.
  int _total = 0;
  final List<String> _missed = [];
  bool _comingBack = false;

  late final QuizHints _hints = QuizHints(widget.appDb);
  HintStatus? _hintStatus;

  @override
  void initState() {
    super.initState();
    _refreshHints();
    _loadMode();
  }

  Future<void> _loadMode() async {
    try {
      final saved = await _settings.get(_modeKey);
      final mode = QuizMode.values.where((m) => m.name == saved).firstOrNull;
      if (mode != null && mounted) setState(() => _mode = mode);
    } catch (_) {}
  }

  void _pickMode(QuizMode mode) {
    setState(() => _mode = mode);
    unawaited(_settings.set(_modeKey, mode.name).catchError((_) {}));
  }

  Future<void> _refreshHints() async {
    try {
      final status = await _hints.status();
      if (mounted) setState(() => _hintStatus = status);
    } catch (_) {}
  }

  /// Spends a hint for any format; says when the next one comes if there are
  /// none left.
  Future<bool> _spendHint() async {
    final HintStatus? left;
    try {
      left = await _hints.spend();
    } catch (_) {
      return false;
    }
    if (!mounted) return false;
    if (left == null) {
      final status = await _hints.status();
      if (!mounted) return false;
      setState(() => _hintStatus = status);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('No hints left. ${nextHintText(status)}')));
      return false;
    }
    setState(() => _hintStatus = left);
    return true;
  }

  Future<void> _useChoiceHint() async {
    if (_phase != _Phase.question || _chosen != null || _eliminated.length >= _maxHintsPerQuestion) return;
    final q = _round[_index];
    if (!await _spendHint() || !mounted) return;
    final candidates = [
      for (var i = 0; i < q.options.length; i++)
        if (i != q.answer && !_eliminated.contains(i)) i,
    ];
    setState(() => _eliminated.add(candidates[_random.nextInt(candidates.length)]));
  }

  /// A word was missed: remember it for the summary and bring its review
  /// forward. Nothing waits on the database write.
  void _miss(StudyItem? item, String takeaway) {
    _missed.add(takeaway);
    if (item != null) {
      _comingBack = true;
      unawaited(_session.pullForward(item).catchError((_) {}));
      unawaited(_missLog.recordQuizMiss(item).catchError((_) {}));
    }
  }

  Future<void> _start() async {
    setState(() => _phase = _Phase.loading);
    DictionaryDatabase? dictionary;
    try {
      dictionary = await widget.dictionaryLoader();
    } catch (_) {
      // Fewer kinds of question, but still a quiz.
    }
    final builder = QuizBuilder(
      session: _session,
      content: widget.contentDb,
      dictionary: dictionary,
      random: _random,
    );
    final formats = QuizFormats(builder, random: _random);

    var phase = _Phase.empty;
    switch (_mode) {
      case QuizMode.matching:
        _boards = await formats.matchingRound();
        if (_boards.isNotEmpty) phase = _Phase.matching;
      case QuizMode.typing:
        _typing = await formats.typingRound();
        if (_typing.isNotEmpty) phase = _Phase.typing;
      default:
        final misses = _mode == QuizMode.misses ? await _missLog.recentMisses() : const <String>{};
        _round = await builder.buildRound(mode: _mode, misses: misses);
        if (_round.isNotEmpty) phase = _Phase.question;
    }
    if (!mounted) return;
    setState(() {
      _index = 0;
      _chosen = null;
      _eliminated.clear();
      _missed.clear();
      _comingBack = false;
      _total = 0;
      _phase = phase;
    });
  }

  void _answer(int option) {
    if (_chosen != null) return;
    final q = _round[_index];
    setState(() => _chosen = option);
    if (option != q.answer) _miss(q.item, q.takeaway);
  }

  void _next() {
    if (_index + 1 >= _round.length) {
      _finish(_round.length);
      return;
    }
    setState(() {
      _index++;
      _chosen = null;
      _eliminated.clear();
    });
    _refreshHints(); // one may have come back meanwhile
  }

  void _finish(int total) {
    setState(() {
      _total = total;
      _phase = _Phase.summary;
    });
    _refreshHints();
  }

  void _quit() {
    setState(() => _phase = _Phase.start);
    _refreshHints();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: switch (_phase) {
        _Phase.start => _StartView(mode: _mode, onMode: _pickMode, onStart: _start, hints: _hintStatus),
        _Phase.loading => const Center(child: CircularProgressIndicator()),
        _Phase.empty => _EmptyView(mode: _mode, onBack: _quit),
        _Phase.question => _QuestionView(
            question: _round[_index],
            number: _index + 1,
            total: _round.length,
            chosen: _chosen,
            eliminated: _eliminated,
            hints: _hintStatus,
            canHint: _chosen == null && _eliminated.length < _maxHintsPerQuestion,
            onHint: _useChoiceHint,
            onAnswer: _answer,
            onNext: _next,
            onQuit: _quit,
          ),
        _Phase.matching => MatchingView(
            boards: _boards,
            hints: _hintStatus,
            onMiss: _miss,
            onSpendHint: _spendHint,
            onFinished: _finish,
            onQuit: _quit,
          ),
        _Phase.typing => TypingView(
            questions: _typing,
            hints: _hintStatus,
            onMiss: _miss,
            onSpendHint: _spendHint,
            onFinished: _finish,
            onQuit: _quit,
          ),
        _Phase.summary => QuizSummary(
            total: _total,
            missed: _missed,
            comingBack: _comingBack,
            onAgain: _start,
            onDone: _quit,
          ),
      },
    );
  }
}

class _StartView extends StatelessWidget {
  final QuizMode mode;
  final ValueChanged<QuizMode> onMode;
  final VoidCallback onStart;
  final HintStatus? hints;

  const _StartView({required this.mode, required this.onMode, required this.onStart, required this.hints});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
            children: [
              Text('Quick quiz', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(
                "About two minutes on words you've met. Miss one and it comes back in your "
                "next review. That's all: no score to keep up.",
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
              if (hints != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.lightbulb_outline, size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${hints!.available} of ${QuizHints.max} hints. ${nextHintText(hints!)}',
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              Text('MODE', style: theme.textTheme.labelSmall?.copyWith(color: muted)),
              const SizedBox(height: 8),
              for (final m in QuizMode.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _ModeTile(mode: m, selected: m == mode, onTap: () => onMode(m)),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: onStart, child: const Text('Start')),
          ),
        ),
      ],
    );
  }
}

class _ModeTile extends StatelessWidget {
  final QuizMode mode;
  final bool selected;
  final VoidCallback onTap;

  const _ModeTile({required this.mode, required this.selected, required this.onTap});

  static const _icons = {
    QuizMode.mixed: Icons.shuffle,
    QuizMode.multipleChoice: Icons.checklist,
    QuizMode.fillGap: Icons.short_text,
    QuizMode.register: Icons.record_voice_over_outlined,
    QuizMode.misses: Icons.replay,
    QuizMode.added: Icons.bookmark_added_outlined,
    QuizMode.matching: Icons.compare_arrows,
    QuizMode.typing: Icons.keyboard_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? scheme.secondary : scheme.outlineVariant),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(_icons[mode], color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(mode.label, style: theme.textTheme.titleMedium),
                      Text(mode.description, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (selected) Icon(Icons.check_circle, color: scheme.secondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  final QuizMode mode;
  final VoidCallback onBack;

  const _EmptyView({required this.mode, required this.onBack});

  String get _detail => switch (mode) {
        QuizMode.matching => 'Matching needs at least ${QuizFormats.minPairs} words from your reviews. '
            'Do a session on Home, then come back.',
        QuizMode.typing => 'Typing uses words written with kanji from your reviews. '
            'Meet a few in a session on Home, then come back.',
        QuizMode.fillGap => "None of the words you've met has a suitable example sentence yet. "
            'Try another mode, or meet a few more words first.',
        QuizMode.register => "None of the words you've met has common formal or casual alternatives yet. "
            'Try another mode, or meet a few more words first.',
        QuizMode.misses => 'Nothing missed in the last two weeks. Nice. '
            'Words you get wrong in reviews or quizzes show up here.',
        QuizMode.added => "Words you add from the Dictionary show up here once you've reviewed them "
            'once. Open a word in the Dictionary and tap "Add to my study list".',
        _ => 'The quiz uses words from your reviews. Do a session on Home, then come back.',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Not enough words for this yet', style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              _detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            TextButton(onPressed: onBack, child: const Text('OK')),
          ],
        ),
      ),
    );
  }
}

class _QuestionView extends StatelessWidget {
  final QuizQuestion question;
  final int number;
  final int total;
  final int? chosen;
  final Set<int> eliminated;
  final HintStatus? hints;
  final bool canHint;
  final VoidCallback onHint;
  final ValueChanged<int> onAnswer;
  final VoidCallback onNext;
  final VoidCallback onQuit;

  const _QuestionView({
    required this.question,
    required this.number,
    required this.total,
    required this.chosen,
    required this.eliminated,
    required this.hints,
    required this.canHint,
    required this.onHint,
    required this.onAnswer,
    required this.onNext,
    required this.onQuit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final q = question;
    final answered = chosen != null;
    // Single words get big type; sentences and register questions are longer.
    final long = q.kind == QuestionKind.sentence || q.kind == QuestionKind.register || q.prompt.length > 12;

    return Column(
      children: [
        QuizHeader(
          progress: number / total,
          label: '$number / $total',
          hints: hints,
          canHint: canHint,
          onHint: onHint,
          onQuit: onQuit,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            children: [
              Text(q.instruction.toUpperCase(), style: theme.textTheme.labelMedium?.copyWith(color: muted)),
              const SizedBox(height: 12),
              Text(q.prompt, style: long ? theme.textTheme.titleLarge : theme.textTheme.displaySmall),
              if (q.hint != null) ...[
                const SizedBox(height: 6),
                Text(q.hint!, style: theme.textTheme.bodyLarge?.copyWith(color: muted)),
              ],
              const SizedBox(height: 24),
              for (var i = 0; i < q.options.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _OptionButton(
                    text: q.options[i],
                    note: answered || eliminated.contains(i) ? q.explanations[i] : null,
                    state: !answered
                        ? (eliminated.contains(i) ? _OptionState.eliminated : _OptionState.idle)
                        : i == q.answer
                            ? _OptionState.right
                            : i == chosen
                                ? _OptionState.wrong
                                : _OptionState.other,
                    onTap: () => onAnswer(i),
                  ),
                ),
              if (answered) ...[
                const SizedBox(height: 6),
                Text(
                  chosen == q.answer ? 'Right!' : 'Not quite. ${q.item != null ? 'This one will come back in your reviews.' : ''}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: chosen == q.answer ? theme.colorScheme.primary : theme.colorScheme.error,
                  ),
                ),
                const SizedBox(height: 4),
                Text(q.takeaway, style: theme.textTheme.bodyMedium),
              ],
            ],
          ),
        ),
        if (answered)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onNext,
                child: Text(number == total ? 'See results' : 'Next'),
              ),
            ),
          ),
      ],
    );
  }
}

enum _OptionState { idle, eliminated, right, wrong, other }

class _OptionButton extends StatelessWidget {
  final String text;
  final String? note;
  final _OptionState state;
  final VoidCallback onTap;

  const _OptionButton({required this.text, required this.note, required this.state, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color? bg, Color border, IconData? icon) = switch (state) {
      _OptionState.idle => (null, scheme.outline, null),
      _OptionState.right => (scheme.primaryContainer, scheme.primary, Icons.check_circle),
      _OptionState.wrong => (scheme.errorContainer, scheme.error, Icons.cancel),
      _OptionState.eliminated => (null, scheme.outlineVariant, Icons.lightbulb_outline),
      _OptionState.other => (null, scheme.outlineVariant, null),
    };
    final crossedOut = state == _OptionState.eliminated;
    return OutlinedButton(
      onPressed: state == _OptionState.idle ? onTap : (crossedOut ? null : () {}),
      style: OutlinedButton.styleFrom(
        backgroundColor: bg,
        side: BorderSide(color: border),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        alignment: Alignment.centerLeft,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        decoration: crossedOut ? TextDecoration.lineThrough : null,
                        color: crossedOut ? scheme.onSurface.withValues(alpha: 0.38) : null,
                      ),
                ),
                if (note != null)
                  Text(note!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          if (icon != null) Icon(icon, color: border),
        ],
      ),
    );
  }
}

