import 'package:flutter/material.dart';

import '../../data/app_database.dart';
import '../../data/stats.dart';

/// How your studying is going: what you know, how well it's sticking, what
/// you've done lately and what's coming up. Informational only: no goals, no
/// "you're behind".
class StatsScreen extends StatefulWidget {
  final AppDatabase appDb;

  /// For tests: a fixed "now".
  final DateTime? now;

  const StatsScreen({super.key, required this.appDb, this.now});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  StudyStats? _stats;

  @override
  void initState() {
    super.initState();
    computeStats(widget.appDb, now: widget.now).then((s) {
      if (mounted) setState(() => _stats = s);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _stats;
    return Scaffold(
      appBar: AppBar(title: const Text('Stats')),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : s.empty
              ? const _Empty()
              : _Body(stats: s, now: widget.now ?? DateTime.now()),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Text(
          'Stats start after your first session.',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  final StudyStats stats;
  final DateTime now;

  const _Body({required this.stats, required this.now});

  static String _pct(double v) => '${(v * 100).round()}%';

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final today = DateTime(now.year, now.month, now.day);
    final s = stats;

    final history = [
      for (var i = 0; i < s.reviewsPerDay.length; i++)
        _Bar(
          value: s.reviewsPerDay[i],
          label: _weekdays[today.subtract(Duration(days: s.reviewsPerDay.length - 1 - i)).weekday - 1],
          describe: (n) {
            final ago = s.reviewsPerDay.length - 1 - i;
            final when = ago == 0 ? 'Today' : ago == 1 ? 'Yesterday' : '$ago days ago';
            return '$when: $n ${n == 1 ? 'review' : 'reviews'}';
          },
          emphasise: i == s.reviewsPerDay.length - 1,
        ),
    ];
    final forecast = [
      for (var i = 0; i < s.forecast.length; i++)
        _Bar(
          value: s.forecast[i],
          label: i == 0 ? 'Today' : _weekdays[today.add(Duration(days: i)).weekday - 1],
          describe: (n) {
            final when = i == 0 ? 'Today' : i == 1 ? 'Tomorrow' : 'In $i days';
            return '$when: $n due';
          },
          emphasise: i == 0,
        ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Tile(value: '${s.words}', label: 'Words'),
            _Tile(value: '${s.kanji}', label: 'Kanji'),
            _Tile(value: '${s.wellKnown}', label: 'Well known', hint: 'Expected to stick for 3+ weeks'),
            _Tile(value: '${s.daysStudied}', label: 'Days studied'),
          ],
        ),
        const SizedBox(height: 24),
        if (s.memoryNow != null)
          _Line(
            big: _pct(s.memoryNow!),
            text: 'of your deck you\'d likely remember right now',
            detail: 'FSRS\'s estimate from your review history. Reviews keep it high.',
          ),
        if (s.retention30 != null)
          _Line(
            big: _pct(s.retention30!),
            text: 'of reviews remembered in the last 30 days',
            detail: 'Around 90% is the sweet spot the scheduler aims for.',
          ),
        const SizedBox(height: 16),
        Text('Reviews, last ${s.reviewsPerDay.length} days', style: theme.textTheme.titleMedium),
        Text('${s.totalReviews} reviews in all', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
        const SizedBox(height: 12),
        _BarChart(bars: history),
        const SizedBox(height: 28),
        Text('Coming up', style: theme.textTheme.titleMedium),
        Text('Cards due each day, if you keep up', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
        const SizedBox(height: 12),
        _BarChart(bars: forecast),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  final String value;
  final String label;
  final String? hint;

  const _Tile({required this.value, required this.label, this.hint});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tile = Container(
      constraints: const BoxConstraints(minWidth: 140),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: theme.textTheme.headlineMedium),
          Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
    return hint == null ? tile : Tooltip(message: hint!, child: tile);
  }
}

class _Line extends StatelessWidget {
  final String big;
  final String text;
  final String detail;

  const _Line({required this.big, required this.text, required this.detail});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: big, style: theme.textTheme.headlineSmall),
            TextSpan(text: '  $text', style: theme.textTheme.bodyLarge),
          ])),
          Text(detail, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _Bar {
  final int value;
  final String label;
  final String Function(int) describe;

  /// Today: its value is labelled on the chart; the rest show on tap.
  final bool emphasise;

  const _Bar({required this.value, required this.label, required this.describe, this.emphasise = false});
}

/// A single-series bar chart: one hue, thin bars with rounded tops on a quiet
/// baseline, today's value labelled, every bar tappable (and readable by a
/// screen reader) for its exact number.
class _BarChart extends StatelessWidget {
  final List<_Bar> bars;

  const _BarChart({required this.bars});

  static const _height = 96.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final peak = bars.fold<int>(0, (m, b) => b.value > m ? b.value : m);
    return Column(
      children: [
        SizedBox(
          // Room for the bars plus today's label, which grows with text size.
          height: _height + MediaQuery.textScalerOf(context).scale(22),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final b in bars)
                Expanded(
                  child: Semantics(
                    label: b.describe(b.value),
                    excludeSemantics: true,
                    child: Tooltip(
                      message: b.describe(b.value),
                      triggerMode: TooltipTriggerMode.tap,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (b.emphasise)
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('${b.value}', style: theme.textTheme.labelMedium),
                              ),
                            const SizedBox(height: 2),
                            Container(
                              // A zero still shows a sliver, so "nothing" reads as data.
                              height: peak == 0 ? 2 : (b.value / peak * _height).clamp(2, _height),
                              decoration: BoxDecoration(
                                color: b.value == 0 ? scheme.outlineVariant : scheme.primary,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Container(height: 1, color: scheme.outlineVariant),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final b in bars)
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(b.label, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
