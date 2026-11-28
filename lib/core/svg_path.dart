import 'dart:ui';

/// Parses SVG path data (the `d` attribute) into a [Path]. Covers what
/// KanjiVG stroke data uses: moveto, cubic and smooth-cubic curves, plus
/// lines and closepath for safety, each absolute or relative, with implicit
/// repeats ("c1,2,3,4,5,6 7,8,9,10,11,12"). Numbers may run together as SVG
/// allows ("1.5-2", ".5.5").
///
/// Returns the path and the point it starts at (where a stroke number goes).
(Path, Offset) parseSvgPath(String d) {
  final tokens = _token.allMatches(d).map((m) => m.group(0)!).toList();
  final path = Path();
  var i = 0;
  var cmd = '';
  var cur = Offset.zero;
  var start = Offset.zero;
  Offset? first;
  Offset? lastControl; // second control point of the previous cubic, for S/s

  bool isLetter(String t) => t.length == 1 && RegExp('[A-Za-z]').hasMatch(t);
  double next() {
    // Running out of numbers, or meeting a command where one was expected, is
    // malformed data: say so cleanly rather than fail with a range error.
    if (i >= tokens.length || isLetter(tokens[i])) throw FormatException('Missing number in path', d);
    return double.parse(tokens[i++]);
  }
  Offset point(bool rel) {
    final x = next(), y = next();
    return rel ? cur + Offset(x, y) : Offset(x, y);
  }

  while (i < tokens.length) {
    if (isLetter(tokens[i])) {
      if (!_commands.contains(tokens[i])) throw FormatException('Unsupported path command ${tokens[i]}', d);
      cmd = tokens[i++];
    }
    if (cmd.isEmpty) throw FormatException('Path data must start with a command', d);
    final rel = cmd == cmd.toLowerCase();
    switch (cmd.toUpperCase()) {
      case 'M':
        cur = point(rel);
        start = cur;
        first ??= cur;
        path.moveTo(cur.dx, cur.dy);
        lastControl = null;
        // Further pairs after a moveto are linetos.
        cmd = rel ? 'l' : 'L';
      case 'L':
        cur = point(rel);
        path.lineTo(cur.dx, cur.dy);
        lastControl = null;
      case 'H':
        final x = next();
        cur = Offset(rel ? cur.dx + x : x, cur.dy);
        path.lineTo(cur.dx, cur.dy);
        lastControl = null;
      case 'V':
        final y = next();
        cur = Offset(cur.dx, rel ? cur.dy + y : y);
        path.lineTo(cur.dx, cur.dy);
        lastControl = null;
      case 'C':
        final c1 = point(rel), c2 = point(rel), end = point(rel);
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
        lastControl = c2;
        cur = end;
      case 'S':
        // First control point: the previous one reflected about the current
        // point (or the current point itself if there wasn't a cubic).
        final c1 = lastControl == null ? cur : cur * 2 - lastControl;
        final c2 = point(rel), end = point(rel);
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
        lastControl = c2;
        cur = end;
      case 'Z':
        path.close();
        cur = start;
        lastControl = null;
        // Z takes no numbers; anything after needs a new command.
        cmd = '';
      default:
        throw FormatException('Unsupported path command $cmd', d);
    }
  }
  return (path, first ?? Offset.zero);
}

const _commands = 'MmLlHhVvCcSsZz';
// Any letter is a token, so unsupported commands are caught, not misread as
// arguments to the previous one.
final _token = RegExp(r'[A-DF-Za-df-z]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?');
