import 'package:flutter/material.dart';

import '../../data/quiz_hints.dart';

/// "Next one in 12 min.", or nothing to say when you're full.
String nextHintText(HintStatus status, {DateTime? now}) {
  final next = status.nextAt;
  if (next == null) return '';
  final minutes = (next.difference(now ?? DateTime.now()).inSeconds / 60).ceil();
  return minutes <= 1 ? 'Next one in a minute.' : 'Next one in $minutes min.';
}

/// The bar across the top of every quiz format: end, progress, hint.
class QuizHeader extends StatelessWidget {
  final double progress;
  final String label;
  final HintStatus? hints;
  final bool canHint;
  final VoidCallback onHint;
  final VoidCallback onQuit;

  const QuizHeader({
    super.key,
    required this.progress,
    required this.label,
    required this.hints,
    required this.canHint,
    required this.onHint,
    required this.onQuit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
      child: Row(
        children: [
          IconButton(icon: const Icon(Icons.close), tooltip: 'End quiz', onPressed: onQuit),
          Expanded(child: LinearProgressIndicator(value: progress)),
          const SizedBox(width: 12),
          Text(label, style: theme.textTheme.labelLarge),
          const SizedBox(width: 4),
          TextButton.icon(
            key: const ValueKey('quiz-hint'),
            onPressed: canHint ? onHint : null,
            icon: const Icon(Icons.lightbulb_outline, size: 20),
            label: Text('${hints?.available ?? '-'}'),
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
          ),
        ],
      ),
    );
  }
}

/// End of any round: the score, and what to look at again.
class QuizSummary extends StatelessWidget {
  final int total;
  final List<String> missed;

  /// Whether any missed word is one of your cards (so it comes back in
  /// reviews).
  final bool comingBack;
  final VoidCallback onAgain;
  final VoidCallback onDone;

  const QuizSummary({
    super.key,
    required this.total,
    required this.missed,
    required this.comingBack,
    required this.onAgain,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final right = total - missed.length;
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
          for (final m in missed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(m, style: theme.textTheme.bodyLarge),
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
