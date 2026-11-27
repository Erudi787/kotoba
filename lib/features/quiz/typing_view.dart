import 'package:flutter/material.dart';

import '../../core/romaji_input.dart';
import '../../data/quiz_formats.dart';
import '../../data/quiz_hints.dart';
import '../../data/study_session.dart';
import 'quiz_widgets.dart';

/// Typing: see a word written in kanji, type how it's read, in kana or in
/// romaji on an English keyboard (gakkou -> がっこう, shown as you type). A
/// hint gives away the next sound, and says which it is.
class TypingView extends StatefulWidget {
  final List<TypingQuestion> questions;
  final HintStatus? hints;
  final void Function(StudyItem item, String takeaway) onMiss;
  final Future<bool> Function() onSpendHint;
  final ValueChanged<int> onFinished;
  final VoidCallback onQuit;

  const TypingView({
    super.key,
    required this.questions,
    required this.hints,
    required this.onMiss,
    required this.onSpendHint,
    required this.onFinished,
    required this.onQuit,
  });

  @override
  State<TypingView> createState() => _TypingViewState();
}

class _TypingViewState extends State<TypingView> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  int _index = 0;

  /// Sounds given away by hints (a prefix of the answer).
  int _revealed = 0;

  /// Null until checked; then whether it was right.
  bool? _right;
  String? _why;

  /// Hints may give away at most this many sounds, and never the last one.
  static const _maxHintsPerWord = 2;

  TypingQuestion get q => widget.questions[_index];

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _canHint => _right == null && _revealed < _maxHintsPerWord && _revealed < q.answer.length - 1;

  Future<void> _hint() async {
    if (!_canHint) return;
    if (!await widget.onSpendHint() || !mounted) return;
    setState(() => _revealed++);
  }

  void _check() {
    if (_right != null || _controller.text.trim().isEmpty) return;
    final typed = _controller.text;
    final right = q.accepts(typed);
    setState(() {
      _right = right;
      _why = right ? null : q.whyWrong(typed);
    });
    if (!right) widget.onMiss(q.item, q.takeaway);
  }

  void _next() {
    if (_index + 1 >= widget.questions.length) {
      widget.onFinished(widget.questions.length);
      return;
    }
    setState(() {
      _index++;
      _revealed = 0;
      _right = null;
      _why = null;
      _controller.clear();
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final preview = kanaFromRomaji(_controller.text);
    final checked = _right != null;
    return Column(
      children: [
        QuizHeader(
          progress: (_index + 1) / widget.questions.length,
          label: '${_index + 1} / ${widget.questions.length}',
          hints: widget.hints,
          canHint: _canHint,
          onHint: _hint,
          onQuit: widget.onQuit,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            children: [
              Text('HOW IS THIS READ?', style: theme.textTheme.labelMedium?.copyWith(color: muted)),
              const SizedBox(height: 12),
              Text(q.prompt, style: theme.textTheme.displaySmall),
              const SizedBox(height: 6),
              Text(q.meaning, style: theme.textTheme.bodyLarge?.copyWith(color: muted)),
              if (_revealed > 0) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lightbulb_outline, size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Starts with ${q.answer.substring(0, _revealed)}…',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              TextField(
                controller: _controller,
                focusNode: _focus,
                autofocus: true,
                enabled: !checked,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _check(),
                decoration: const InputDecoration(
                  hintText: 'kana or romaji',
                  border: OutlineInputBorder(),
                ),
              ),
              if (preview != null && !checked)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(preview, style: theme.textTheme.titleMedium?.copyWith(color: muted)),
                ),
              if (checked) ...[
                const SizedBox(height: 16),
                Text(
                  _right! ? 'Right!' : 'Not quite. It\'s ${q.answer}. This one will come back in your reviews.',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: _right! ? theme.colorScheme.primary : theme.colorScheme.error,
                  ),
                ),
                if (_why != null) ...[
                  const SizedBox(height: 4),
                  Text(_why!, style: theme.textTheme.bodyMedium),
                ],
                const SizedBox(height: 4),
                Text(q.takeaway, style: theme.textTheme.bodyMedium),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: SizedBox(
            width: double.infinity,
            child: checked
                ? FilledButton(
                    onPressed: _next,
                    child: Text(_index + 1 >= widget.questions.length ? 'See results' : 'Next'),
                  )
                : FilledButton(
                    onPressed: _controller.text.trim().isEmpty ? null : _check,
                    child: const Text('Check'),
                  ),
          ),
        ),
      ],
    );
  }
}
