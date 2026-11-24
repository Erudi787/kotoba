import 'package:flutter/material.dart';

import '../../data/app_database.dart';
import '../../data/content_database.dart';
import '../../data/study_session.dart';
import '../review/review_screen.dart';

/// Where the app opens: today at a glance (what's due, what's new, the soft
/// streak) and one big button into the review session. One tap from launch to
/// a card, and nothing here nags: once you've studied today it says so and
/// the "keep going" option steps back to a quiet text button.
class HomeScreen extends StatefulWidget {
  final ContentDatabase contentDb;
  final AppDatabase appDb;

  const HomeScreen({super.key, required this.contentDb, required this.appDb});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final StudySession _session;
  TodaySummary? _summary;

  @override
  void initState() {
    super.initState();
    _session = StudySession(content: widget.contentDb, app: widget.appDb);
    _refresh();
  }

  Future<void> _refresh() async {
    final summary = await _session.todaySummary();
    if (!mounted) return;
    setState(() => _summary = summary);
  }

  Future<void> _startSession() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReviewScreen(contentDb: widget.contentDb, appDb: widget.appDb),
      ),
    );
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return Scaffold(
      body: SafeArea(
        child: summary == null
            ? const Center(child: CircularProgressIndicator())
            : Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                child: Column(
                  children: [
                    _TopBar(streak: summary.streak),
                    Expanded(
                      child: Center(
                        child: _TodayCard(summary: summary, onStart: _startSession),
                      ),
                    ),
                    _TodayStrip(summary: summary),
                  ],
                ),
              ),
      ),
    );
  }
}

/// When the next review comes up, in words: "now" if cards are due, else
/// "later today" / "tomorrow" / "in 3 days", or "—" with nothing scheduled.
/// Compared by calendar day, since a card due 3 hours from now is still
/// "today", not "tomorrow".
String nextReviewLabel({
  required int dueNow,
  required DateTime? nextDue,
  required DateTime now,
}) {
  if (dueNow > 0) return 'now';
  if (nextDue == null) return '—';
  final today = DateTime(now.year, now.month, now.day);
  final dueDay = DateTime(nextDue.year, nextDue.month, nextDue.day);
  final days = dueDay.difference(today).inDays;
  if (days <= 0) return 'later today';
  return describeInterval(Duration(days: days));
}

/// A calm at-a-glance strip that's always on Home, whatever state the day is
/// in, so the screen reads as a home rather than a status message. Plain
/// facts only: no scores, levels or targets.
class _TodayStrip extends StatelessWidget {
  final TodaySummary summary;

  const _TodayStrip({required this.summary});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final next = nextReviewLabel(
      dueNow: summary.dueCount,
      nextDue: summary.nextDue,
      now: DateTime.now(),
    );
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(
          children: [
            _Fact(value: '${summary.reviewedToday}', label: 'Reviewed today'),
            _Fact(value: '${summary.totalCards}', label: 'In your deck'),
            _Fact(value: next, label: 'Next review'),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  final String value;
  final String label;

  const _Fact({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final StreakInfo streak;

  const _TopBar({required this.streak});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = streak.activeToday ? theme.colorScheme.primary : theme.colorScheme.outline;
    return Row(
      children: [
        Text('kotoba', style: theme.textTheme.titleLarge),
        const SizedBox(width: 6),
        Text(
          '言葉',
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const Spacer(),
        Semantics(
          label: 'Streak: ${streak.count} ${streak.count == 1 ? 'day' : 'days'}',
          excludeSemantics: true,
          child: Row(
            children: [
              Icon(Icons.local_fire_department, size: 20, color: color),
              const SizedBox(width: 2),
              Text('${streak.count}', style: theme.textTheme.titleMedium),
            ],
          ),
        ),
      ],
    );
  }
}

class _TodayCard extends StatelessWidget {
  final TodaySummary summary;
  final VoidCallback onStart;

  const _TodayCard({required this.summary, required this.onStart});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final studiedToday = summary.reviewedToday > 0;

    final String headline;
    final String detail;
    // Having studied today wins over "nothing left": finishing everything is
    // still, first of all, finishing today.
    if (studiedToday) {
      headline = 'Done for today';
      detail = summary.reviewedToday == 1
          ? '1 card reviewed.'
          : '${summary.reviewedToday} cards reviewed.';
    } else if (summary.isEmpty) {
      headline = 'All caught up';
      detail = 'Nothing due and nothing new right now.';
    } else {
      headline = 'Ready when you are';
      detail = [
        if (summary.dueCount > 0) '${summary.dueCount} to review',
        if (summary.newCount > 0) '${summary.newCount} new',
      ].join(' · ');
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (studiedToday || summary.isEmpty)
          CircleAvatar(
            radius: 28,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Icon(Icons.check, color: theme.colorScheme.primary, size: 28),
          ),
        if (studiedToday || summary.isEmpty) const SizedBox(height: 16),
        Text(headline, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: muted),
        ),
        const SizedBox(height: 32),
        if (!summary.isEmpty && !studiedToday)
          FilledButton(
            onPressed: onStart,
            style: FilledButton.styleFrom(minimumSize: const Size(240, 56)),
            child: const Text("Start today's session"),
          ),
        if (!summary.isEmpty && studiedToday)
          TextButton(onPressed: onStart, child: const Text('Study a bit more')),
      ],
    );
  }
}
