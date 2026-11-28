import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/reminders.dart';
import '../../data/app_database.dart';
import '../../data/content_database.dart';
import '../../data/prefs.dart';
import '../../data/study_session.dart';
import '../review/review_screen.dart';
import '../settings/settings_screen.dart';
import '../stats/stats_screen.dart';

/// Where the app opens: today at a glance (what's due, what's new, the soft
/// streak) and one big button into the review session. One tap from launch to
/// a card, and nothing here nags: once you've studied today it says so and
/// the "keep going" option steps back to a quiet text button.
class HomeScreen extends StatefulWidget {
  final ContentDatabase contentDb;
  final AppDatabase appDb;

  /// Fires when Home is shown again after another tab, so the counts are
  /// re-read (other tabs can change them).
  final Listenable? shown;

  /// Where review sessions get example sentences from (null: none).
  final ExampleSource? exampleSource;

  const HomeScreen({super.key, required this.contentDb, required this.appDb, this.shown, this.exampleSource});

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
    widget.shown?.addListener(_refresh);
    // The first _refresh happens in didChangeDependencies, once the session
    // size is known.
  }

  int? _cap;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Re-count when the session size changes (Settings).
    final cap = PrefsScope.of(context).sessionSize;
    if (cap != _cap) {
      _cap = cap;
      _refresh();
    }
  }

  @override
  void dispose() {
    widget.shown?.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    final summary = await _session.todaySummary(cap: _cap ?? PrefsScope.read(context).sessionSize);
    if (!mounted) return;
    setState(() => _summary = summary);
    // Keep the daily reminder in step: once you've studied, today's is skipped.
    unawaited(syncReminder(widget.appDb, PrefsScope.read(context)));
  }

  Future<void> _startSession() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReviewScreen(
          contentDb: widget.contentDb,
          appDb: widget.appDb,
          sessionCap: PrefsScope.read(context).sessionSize,
          sessionTimeCap: PrefsScope.read(context).sessionTimeCap,
          exampleSource: widget.exampleSource,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  Future<void> _openStats() => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => StatsScreen(appDb: widget.appDb)),
      );

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => SettingsScreen(appDb: widget.appDb)),
    );
    // A restore replaces everything Home shows.
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return Scaffold(
      body: SafeArea(
        child: summary == null
            ? const Center(child: CircularProgressIndicator())
            // Scrollable so the extra sections can never overflow at large
            // font sizes; ConstrainedBox + IntrinsicHeight keep the middle
            // card vertically centred when everything fits.
            : LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
                    child: IntrinsicHeight(
                      child: Column(
                        children: [
                          _TopBar(streak: summary.streak, onStats: _openStats, onSettings: _openSettings),
                          const SizedBox(height: 20),
                          _WeekRow(recentDays: summary.recentDays, now: DateTime.now()),
                          Expanded(
                            child: Center(
                              child: _TodayCard(summary: summary, onStart: _startSession),
                            ),
                          ),
                          if (summary.metToday.isNotEmpty) ...[
                            _MetToday(words: summary.metToday),
                            const SizedBox(height: 16),
                          ],
                          if (summary.struggling.isNotEmpty) ...[
                            _MetToday(
                              words: summary.struggling,
                              title: 'TRICKY WORDS',
                              note: 'These get extra help (kanji and a sentence) when they come up.',
                            ),
                            const SizedBox(height: 16),
                          ],
                          _TodayStrip(summary: summary),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// The last week at a glance, today on the right. A day you studied is a
/// filled dot with a check; a day you didn't is just an empty ring. Misses
/// are never marked as failures: the streak dims, it never punishes.
class _WeekRow extends StatelessWidget {
  final List<bool> recentDays;
  final DateTime now;

  const _WeekRow({required this.recentDays, required this.now});

  static const _initials = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = recentDays.length;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < days; i++)
          _DayDot(
            studied: recentDays[i],
            isToday: i == days - 1,
            initial: _initials[
                DateTime(now.year, now.month, now.day - (days - 1 - i)).weekday - 1],
            theme: theme,
          ),
      ],
    );
  }
}

class _DayDot extends StatelessWidget {
  final bool studied;
  final bool isToday;
  final String initial;
  final ThemeData theme;

  const _DayDot({
    required this.studied,
    required this.isToday,
    required this.initial,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = theme.colorScheme;
    return Semantics(
      label: '${isToday ? 'Today' : initial}: ${studied ? 'studied' : 'not studied'}',
      excludeSemantics: true,
      child: Column(
        children: [
          Container(
            key: ValueKey(studied ? 'dot-studied' : 'dot-idle'),
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: studied ? scheme.primary : null,
              border: studied
                  ? null
                  : Border.all(
                      color: isToday ? scheme.primary : scheme.outlineVariant,
                      width: isToday ? 2 : 1.5,
                    ),
            ),
            child: studied ? Icon(Icons.check, size: 18, color: scheme.onPrimary) : null,
          ),
          const SizedBox(height: 4),
          Text(
            initial,
            style: theme.textTheme.labelSmall?.copyWith(
              color: isToday ? scheme.onSurface : scheme.onSurfaceVariant,
              fontWeight: isToday ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

/// New words and kanji you met for the first time today, as a quick recap.
class _MetToday extends StatelessWidget {
  final List<MetWord> words;
  final String title;
  final String? note;

  const _MetToday({required this.words, this.title = 'MET TODAY', this.note});

  static const _shown = 6;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final extra = words.length - _shown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.labelSmall?.copyWith(color: muted)),
        if (note != null) Text(note!, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final w in words.take(_shown))
              Container(
                constraints: const BoxConstraints(maxWidth: 220),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(w.headword, style: theme.textTheme.titleSmall),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        w.meaning,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                  ],
                ),
              ),
            if (extra > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text('+$extra more', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
              ),
          ],
        ),
      ],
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
  final VoidCallback onStats;
  final VoidCallback onSettings;

  const _TopBar({required this.streak, required this.onStats, required this.onSettings});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = streak.activeToday ? theme.colorScheme.primary : theme.colorScheme.outline;
    return Row(
      children: [
        // Shrinks rather than overflows at large system font sizes.
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('kotoba', style: theme.textTheme.titleLarge),
                  const SizedBox(width: 6),
                  Text(
                    '言葉',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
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
        IconButton(
          icon: const Icon(Icons.bar_chart),
          tooltip: 'Stats',
          onPressed: onStats,
        ),
        IconButton(
          icon: const Icon(Icons.settings_outlined),
          tooltip: 'Settings',
          onPressed: onSettings,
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
