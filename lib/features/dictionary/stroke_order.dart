import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../../core/svg_path.dart';

/// A kanji's strokes drawn one at a time in writing order, numbered where
/// each starts, on practice-paper guides. Strokes still to come show faintly,
/// so you can see where it's heading. Tap to replay. With "remove
/// animations" on, it just shows the finished, numbered diagram.
class StrokeOrderView extends StatefulWidget {
  /// SVG path data per stroke, in order, on KanjiVG's 109x109 grid.
  final List<String> strokes;
  final double size;

  const StrokeOrderView({super.key, required this.strokes, this.size = 200});

  @override
  State<StrokeOrderView> createState() => _StrokeOrderViewState();
}

class _StrokeOrderViewState extends State<StrokeOrderView> with SingleTickerProviderStateMixin {
  static const _perStroke = Duration(milliseconds: 550);

  late final List<(Path, Offset)> _parsed = [
    for (final d in widget.strokes)
      if (_tryParse(d) case final p?) p,
  ];
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _perStroke * (_parsed.isEmpty ? 1 : _parsed.length),
  );

  static (Path, Offset)? _tryParse(String d) {
    try {
      return parseSvgPath(d);
    } on FormatException {
      return null; // a malformed stroke is skipped, not a crash
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (!_controller.isAnimating && _controller.value == 0) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _replay() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.labelSmall!;
    return Semantics(
      label: 'Stroke order, ${_parsed.length} strokes. Tap to replay.',
      button: true,
      child: GestureDetector(
        onTap: _replay,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            size: Size.square(widget.size),
            painter: _StrokePainter(
              strokes: _parsed,
              progress: _controller.value * _parsed.length,
              ink: scheme.onSurface,
              current: scheme.primary,
              ghost: scheme.outlineVariant,
              guide: scheme.outlineVariant.withValues(alpha: 0.5),
              numberStyle: textStyle.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
    );
  }
}

class _StrokePainter extends CustomPainter {
  final List<(Path, Offset)> strokes;

  /// Strokes done so far: 2.5 = two finished and the third half drawn.
  final double progress;
  final Color ink, current, ghost, guide;
  final TextStyle numberStyle;

  _StrokePainter({
    required this.strokes,
    required this.progress,
    required this.ink,
    required this.current,
    required this.ghost,
    required this.guide,
    required this.numberStyle,
  });

  static const _grid = 109.0;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / _grid;

    // Practice-paper guides: a box with dashed centre lines.
    final guidePaint = Paint()
      ..color = guide
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRect(Offset.zero & size, guidePaint);
    _dashed(canvas, Offset(size.width / 2, 0), Offset(size.width / 2, size.height), guidePaint);
    _dashed(canvas, Offset(0, size.height / 2), Offset(size.width, size.height / 2), guidePaint);

    canvas.save();
    canvas.scale(scale);
    Paint pen(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final done = progress.floor();
    for (var i = 0; i < strokes.length; i++) {
      final path = strokes[i].$1;
      if (i < done) {
        canvas.drawPath(path, pen(ink, 3.2));
      } else {
        canvas.drawPath(path, pen(ghost, 3.2));
        if (i == done) {
          final partial = Path();
          final t = progress - done;
          for (final PathMetric m in path.computeMetrics()) {
            partial.addPath(m.extractPath(0, m.length * t), Offset.zero);
          }
          canvas.drawPath(partial, pen(current, 3.6));
        }
      }
    }
    canvas.restore();

    // Numbers at the start of each stroke drawn (or being drawn).
    for (var i = 0; i < strokes.length && i <= done; i++) {
      if (i == done && progress - done <= 0) break;
      final at = strokes[i].$2 * scale;
      final tp = TextPainter(
        text: TextSpan(text: '${i + 1}', style: numberStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, at + Offset(-tp.width - 2, -tp.height - 1));
    }
  }

  static void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 4.0, gap = 4.0;
    final total = (b - a).distance;
    final dir = (b - a) / total;
    for (var d = 0.0; d < total; d += dash + gap) {
      canvas.drawLine(a + dir * d, a + dir * (d + dash).clamp(0, total), paint);
    }
  }

  @override
  bool shouldRepaint(_StrokePainter old) =>
      old.progress != progress || old.ink != ink || old.current != current || old.strokes != strokes;
}
