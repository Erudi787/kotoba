import 'package:flutter/material.dart';

import '../../data/quiz_formats.dart';
import '../../data/quiz_hints.dart';
import '../../data/study_session.dart';
import 'quiz_widgets.dart';

/// Matching: tap a word, then what it pairs with (or the other way round).
/// A wrong pair flashes and counts as a miss for that word (once). A hint
/// matches one pair for you and says why it goes together.
class MatchingView extends StatefulWidget {
  final List<MatchBoard> boards;
  final HintStatus? hints;
  final void Function(StudyItem item, String takeaway) onMiss;
  final Future<bool> Function() onSpendHint;

  /// Called after the last board with the number of pairs played.
  final ValueChanged<int> onFinished;
  final VoidCallback onQuit;

  const MatchingView({
    super.key,
    required this.boards,
    required this.hints,
    required this.onMiss,
    required this.onSpendHint,
    required this.onFinished,
    required this.onQuit,
  });

  @override
  State<MatchingView> createState() => _MatchingViewState();
}

class _MatchingViewState extends State<MatchingView> {
  int _board = 0;
  int? _left; // selected pair index on the left
  int? _right; // selected pair index on the right (by pair, not position)
  final Set<int> _matched = {};
  final Set<int> _revealed = {};
  final Set<int> _missed = {};
  (int, int)? _wrong; // the last wrong (left, right), shown red until the next tap
  final List<String> _hintNotes = [];

  MatchBoard get board => widget.boards[_board];
  bool get _done => _matched.length == board.pairs.length;

  void _tapLeft(int pair) {
    if (_matched.contains(pair)) return;
    setState(() {
      _wrong = null;
      _left = pair;
    });
    _check();
  }

  void _tapRight(int pair) {
    if (_matched.contains(pair)) return;
    setState(() {
      _wrong = null;
      _right = pair;
    });
    _check();
  }

  void _check() {
    final l = _left, r = _right;
    if (l == null || r == null) return;
    setState(() {
      if (l == r) {
        _matched.add(l);
      } else {
        _wrong = (l, r);
        if (_missed.add(l)) widget.onMiss(board.pairs[l].item, board.pairs[l].takeaway);
      }
      _left = null;
      _right = null;
    });
  }

  Future<void> _hint() async {
    final open = [for (var i = 0; i < board.pairs.length; i++) if (!_matched.contains(i)) i];
    if (open.isEmpty) return;
    if (!await widget.onSpendHint() || !mounted) return;
    // Prefer the word you've already picked, else the first one left.
    final pair = _left != null && open.contains(_left) ? _left! : open.first;
    setState(() {
      _matched.add(pair);
      _revealed.add(pair);
      _hintNotes.add(board.pairs[pair].takeaway);
      _left = null;
      _right = null;
      _wrong = null;
    });
  }

  void _next() {
    if (_board + 1 >= widget.boards.length) {
      widget.onFinished(widget.boards.fold(0, (n, b) => n + b.pairs.length));
      return;
    }
    setState(() {
      _board++;
      _matched.clear();
      _revealed.clear();
      _missed.clear();
      _hintNotes.clear();
      _left = _right = null;
      _wrong = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final b = board;
    return Column(
      children: [
        QuizHeader(
          progress: (_board + (_done ? 1 : 0)) / widget.boards.length,
          label: '${_board + 1} / ${widget.boards.length}',
          hints: widget.hints,
          canHint: !_done,
          onHint: _hint,
          onQuit: widget.onQuit,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            children: [
              Text(b.instruction.toUpperCase(), style: theme.textTheme.labelMedium?.copyWith(color: muted)),
              const SizedBox(height: 16),
              for (var row = 0; row < b.pairs.length; row++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _Tile(
                            text: b.pairs[row].left,
                            big: true,
                            state: _stateOf(row, left: true),
                            onTap: () => _tapLeft(row),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _Tile(
                            text: b.pairs[b.rightOrder[row]].right,
                            big: false,
                            state: _stateOf(b.rightOrder[row], left: false),
                            onTap: () => _tapRight(b.rightOrder[row]),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              for (final note in _hintNotes)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lightbulb_outline, size: 18, color: theme.colorScheme.primary),
                      const SizedBox(width: 6),
                      Expanded(child: Text(note, style: theme.textTheme.bodyMedium)),
                    ],
                  ),
                ),
              if (_wrong != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${b.pairs[_wrong!.$1].left} doesn\'t go with ${b.pairs[_wrong!.$2].right}.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
        if (_done)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _next,
                child: Text(_board + 1 >= widget.boards.length ? 'See results' : 'Next board'),
              ),
            ),
          ),
      ],
    );
  }

  _TileState _stateOf(int pair, {required bool left}) {
    if (_revealed.contains(pair)) return _TileState.revealed;
    if (_matched.contains(pair)) return _TileState.matched;
    final w = _wrong;
    if (w != null && (left ? w.$1 == pair : w.$2 == pair)) return _TileState.wrong;
    if (left ? _left == pair : _right == pair) return _TileState.selected;
    return _TileState.idle;
  }
}

enum _TileState { idle, selected, matched, revealed, wrong }

class _Tile extends StatelessWidget {
  final String text;
  final bool big;
  final _TileState state;
  final VoidCallback onTap;

  const _Tile({required this.text, required this.big, required this.state, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (Color? bg, Color border) = switch (state) {
      _TileState.idle => (null, scheme.outline),
      _TileState.selected => (scheme.secondaryContainer, scheme.secondary),
      _TileState.matched => (scheme.primaryContainer, scheme.primary),
      _TileState.revealed => (scheme.tertiaryContainer, scheme.tertiary),
      _TileState.wrong => (scheme.errorContainer, scheme.error),
    };
    final done = state == _TileState.matched || state == _TileState.revealed;
    return OutlinedButton(
      onPressed: done ? null : onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: bg,
        disabledBackgroundColor: bg,
        side: BorderSide(color: border, width: state == _TileState.selected ? 2 : 1),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: (big ? theme.textTheme.titleLarge : theme.textTheme.bodyLarge)?.copyWith(color: scheme.onSurface),
      ),
    );
  }
}
