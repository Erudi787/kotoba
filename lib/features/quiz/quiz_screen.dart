import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../data/app_database.dart';
import '../../data/content_database.dart';
import '../../data/dictionary_database.dart';
import '../../data/quiz.dart';
import '../../data/study_session.dart';

/// The Quiz tab: 10 quick multiple-choice questions on words you've met.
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

enum _Phase { start, loading, empty, question, summary }

class _QuizScreenState extends State<QuizScreen> {
  late final StudySession _session = StudySession(content: widget.contentDb, app: widget.appDb);
  late final Random _random = widget.random ?? Random();

  _Phase _phase = _Phase.start;
  List<QuizQuestion> _round = const [];
  int _index = 0;
  int? _chosen;
  final List<QuizQuestion> _missed = [];

  Future<void> _start() async {
    setState(() => _phase = _Phase.loading);
    DictionaryDatabase? dictionary;
    try {
      dictionary = await widget.dictionaryLoader();
    } catch (_) {
      // Fewer kinds of question, but still a quiz.
    }
    final round = await QuizBuilder(
      session: _session,
      content: widget.contentDb,
      dictionary: dictionary,
      random: _random,
    ).buildRound();
    if (!mounted) return;
    setState(() {
      _round = round;
      _index = 0;
      _chosen = null;
      _missed.clear();
      _phase = round.isEmpty ? _Phase.empty : _Phase.question;
    });
  }

  void _answer(int option) {
    if (_chosen != null) return;
    final q = _round[_index];
    setState(() => _chosen = option);
    if (option != q.answer) {
      _missed.add(q);
      final item = q.item;
      // Bring it back into reviews. Nothing waits on this.
      if (item != null) unawaited(_session.pullForward(item).catchError((_) {}));
    }
  }

  void _next() {
    setState(() {
      if (_index + 1 >= _round.length) {
        _phase = _Phase.summary;
      } else {
        _index++;
        _chosen = null;
      }
    });
  }

  void _quit() => setState(() => _phase = _Phase.start);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: switch (_phase) {
        _Phase.start => _StartView(onStart: _start),
        _Phase.loading => const Center(child: CircularProgressIndicator()),
        _Phase.empty => _EmptyView(onBack: _quit),
        _Phase.question => _QuestionView(
            question: _round[_index],
            number: _index + 1,
            total: _round.length,
            chosen: _chosen,
            onAnswer: _answer,
            onNext: _next,
            onQuit: _quit,
          ),
        _Phase.summary => _SummaryView(
            total: _round.length,
            missed: _missed,
            onAgain: _start,
            onDone: _quit,
          ),
      },
    );
  }
}

class _StartView extends StatelessWidget {
  final VoidCallback onStart;

  const _StartView({required this.onStart});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.quiz_outlined, size: 48, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Quick quiz', style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              '10 questions on words you\'ve met: meanings, readings, real sentences, '
              'and formal vs casual. About two minutes.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
            const SizedBox(height: 8),
            Text(
              'Miss one and that word comes back in your next review. That\'s all: no score to keep up.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: onStart, child: const Text('Start')),
          ],
        ),
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  final VoidCallback onBack;

  const _EmptyView({required this.onBack});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Meet a few words first', style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'The quiz uses words from your reviews. Do a session on Home, then come back.',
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
  final ValueChanged<int> onAnswer;
  final VoidCallback onNext;
  final VoidCallback onQuit;

  const _QuestionView({
    required this.question,
    required this.number,
    required this.total,
    required this.chosen,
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
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
          child: Row(
            children: [
              IconButton(icon: const Icon(Icons.close), tooltip: 'End quiz', onPressed: onQuit),
              Expanded(child: LinearProgressIndicator(value: number / total)),
              const SizedBox(width: 12),
              Text('$number / $total', style: theme.textTheme.labelLarge),
            ],
          ),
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
                    note: answered ? q.optionNotes[i] : null,
                    state: !answered
                        ? _OptionState.idle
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

enum _OptionState { idle, right, wrong, other }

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
      _OptionState.other => (null, scheme.outlineVariant, null),
    };
    return OutlinedButton(
      onPressed: state == _OptionState.idle ? onTap : () {},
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
                Text(text, style: Theme.of(context).textTheme.titleMedium),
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

class _SummaryView extends StatelessWidget {
  final int total;
  final List<QuizQuestion> missed;
  final VoidCallback onAgain;
  final VoidCallback onDone;

  const _SummaryView({required this.total, required this.missed, required this.onAgain, required this.onDone});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final right = total - missed.length;
    final comingBack = missed.any((q) => q.item != null);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
      children: [
        Text('$right / $total', style: theme.textTheme.displayMedium, textAlign: TextAlign.center),
        const SizedBox(height: 4),
        Text(
          missed.isEmpty ? 'All right. Nice.' : 'Good practice.',
          style: theme.textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        if (missed.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('TO LOOK AT AGAIN', style: theme.textTheme.labelSmall?.copyWith(color: muted)),
          if (comingBack)
            Text('These come back in your next review.', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 8),
          for (final q in missed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(q.takeaway, style: theme.textTheme.bodyLarge),
            ),
        ],
        const SizedBox(height: 28),
        FilledButton(onPressed: onAgain, child: const Text('Another round')),
        const SizedBox(height: 8),
        TextButton(onPressed: onDone, child: const Text('Done')),
      ],
    );
  }
}
