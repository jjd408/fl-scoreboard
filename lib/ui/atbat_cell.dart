import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'names.dart';
import 'scorecard_model.dart';

const _line = Color(0xFF9AA4B0);
const _ink = Color(0xFF000000);
const _safe = Color(0xFF1E8E3E);
const _outColor = Color(0xFFD02121);
const _fill = Color(0xFFFFFFFF);

/// The background and border of the selected cell.
const _selectedFill = Color(0xFFFFF6D5);
const _selectedLine = Color(0xFF1F6FD0);

/// Where things go in a cell. Every cell is the same size and lays its
/// labels out the same way, so this is worked out once.
class CellGeometry {
  /// The width and height of a cell.
  static const size = 150.0;

  /// The font size of the values listed down the left side, and of the plays on the diamond.
  static const valueFontSize = 9.5;
  static const playFontSize = 8.5;

  /// The space between the cell's edge and the labels, and around the diamond.
  static const pad = 3.0;

  /// How far left of center the diamond is drawn.
  static const diamondShift = 5.0;

  /// Half the width of a base or home plate.
  static const base = 5.0;

  /// The radius of the circle around an out's number.
  static const outRadius = 6.0;

  /// How far inside the diamond a leg's label is, each way.
  static const labelInset = 7.0;

  /// The widest value the space left of the diamond is sized for.
  static const sampleValue = '0000';

  /// What an inactive at-bat lists, in order. Only Active is a button.
  static const inactiveFields = [Field.row, Field.column, Field.active];

  /// What an active at-bat lists, in order. They're all buttons.
  static const activeFields = [
    Field.batter, Field.pitcher, Field.pitches, Field.balls, Field.strikes, //
    Field.inning, Field.order, Field.rbis, Field.active,
  ];

  /// The labels' and values' style, in the app's font.
  late final TextStyle valueStyle;
  final String? fontFamily;

  late final double lineHeight;
  late final double labelWidth;
  late final double valueX;

  /// The right edge of the labels and values. It's sized for a sample value
  /// rather than the real ones, so the diamond is in the same place in every cell.
  late final double textRight;

  static final _byFont = <String?, CellGeometry>{};

  /// The geometry for cells drawn in [fontFamily].
  static CellGeometry of(String? fontFamily) => _byFont.putIfAbsent(fontFamily, () => CellGeometry._(fontFamily));

  CellGeometry._(this.fontFamily) {
    valueStyle = TextStyle(fontFamily: fontFamily, fontSize: valueFontSize, height: 1.25);
    double width(String s) => (TextPainter(text: TextSpan(text: s, style: valueStyle), textDirection: TextDirection.ltr)
          ..layout())
        .width;
    lineHeight = (TextPainter(text: TextSpan(text: 'Ag', style: valueStyle), textDirection: TextDirection.ltr)
          ..layout())
        .height;
    labelWidth = Field.values.map((f) => width(f.label)).reduce(math.max);
    valueX = pad + labelWidth + width(' ');
    textRight = pad + labelWidth + width(' $sampleValue');
  }

  static List<Field> fields(bool active) => active ? activeFields : inactiveFields;

  /// The diamond's center and radius: home at the bottom, then first, second
  /// and third counterclockwise, filling the space right of the values.
  ({Offset c, double r}) diamond() {
    final left = textRight + pad;
    final cx = left + (size - left) / 2 - diamondShift;
    final r = math.min(size - left - pad, size) / 2 - base;
    return (c: Offset(cx, size / 2), r: r);
  }

  /// Returns whether [p] is inside the diamond.
  bool inDiamond(Offset p) {
    final d = diamond();
    return (p.dx - d.c.dx).abs() + (p.dy - d.c.dy).abs() <= d.r;
  }

  /// Returns the field whose label is a button at [p], or null if there's none there.
  Field? fieldAt(Offset p, bool active) {
    if (p.dx < 0 || p.dy < pad) return null;
    final line = (p.dy - pad) ~/ lineHeight;
    final fields = CellGeometry.fields(active);
    if (line >= fields.length) return null;
    final field = fields[line];
    if (field == Field.row || field == Field.column) return null;
    // The names run the full width; the other lines stop short of the diamond.
    final name = field == Field.batter || field == Field.pitcher;
    return p.dx < (name ? size : textRight) ? field : null;
  }
}

/// One cell of the scorecard grid, drawn like a box on a paper scorecard:
/// the at-bat's labeled values listed down the left side and the base
/// diamond to their right. An inactive at-bat, or an empty cell, lists only
/// whether it's active and its row and column, in gray. An active one lists
/// the rest of its values instead, and its plays are drawn on the diamond:
/// the base paths and bases reached safely in green, and each out's number
/// circled in red beside the base it was made at.
///
/// Each label works as a button: a click or tap calls [onLabel] with a step
/// of 1, and a right-click or long press with -1. So does the diamond of an
/// active at-bat, which calls [onDiamond]. Resting the mouse on that diamond
/// (or long-pressing it) lists its plays.
///
/// A cell with [onOpen] is only a preview: any press on it calls [onOpen]
/// with where the cell is on screen, so it can be opened larger for editing.
class AtbatCell extends StatefulWidget {
  final int row;
  final int column;
  final Atbat? atbat;
  final String batterName;
  final String pitcherName;
  final List<Play> plays;
  final Map<int, Abbrev> abbrevs;
  final bool selected;

  /// Names the batter in a batting-order spot, for plays that say who moved the runner up.
  final String Function(int spot) spotName;
  final void Function(Field field, int step)? onLabel;
  final VoidCallback? onDiamond;

  /// Called instead of [onLabel] and [onDiamond] on any press, with the cell's global bounds.
  final void Function(Rect bounds)? onOpen;

  const AtbatCell({
    super.key,
    required this.row,
    required this.column,
    required this.atbat,
    required this.batterName,
    required this.pitcherName,
    required this.plays,
    required this.abbrevs,
    required this.selected,
    required this.spotName,
    this.onLabel,
    this.onDiamond,
    this.onOpen,
  });

  bool get active => atbat?.active ?? false;

  @override
  State<AtbatCell> createState() => _AtbatCellState();
}

class _AtbatCellState extends State<AtbatCell> {
  MouseCursor _cursor = MouseCursor.defer;

  CellGeometry get _g => CellGeometry.of(DefaultTextStyle.of(context).style.fontFamily);

  bool _isButton(Offset p) =>
      widget.onOpen != null || _g.fieldAt(p, widget.active) != null || widget.active && _g.inDiamond(p);

  void _press(Offset p, int step) {
    final open = widget.onOpen;
    if (open != null) {
      final box = context.findRenderObject() as RenderBox;
      open(box.localToGlobal(Offset.zero) & box.size);
      return;
    }
    final field = _g.fieldAt(p, widget.active);
    if (field != null) {
      widget.onLabel?.call(field, step);
    } else if (step > 0 && widget.active && _g.inDiamond(p)) {
      widget.onDiamond?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _g.diamond();
    return MouseRegion(
      cursor: _cursor,
      onHover: (e) {
        final cursor = _isButton(e.localPosition) ? SystemMouseCursors.click : MouseCursor.defer;
        if (cursor != _cursor) setState(() => _cursor = cursor);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (e) => _press(e.localPosition, 1),
        onSecondaryTapUp: (e) => _press(e.localPosition, -1),
        onLongPressStart: (e) {
          if (widget.onOpen != null || _g.fieldAt(e.localPosition, widget.active) != null) {
            _press(e.localPosition, -1);
          }
        },
        child: SizedBox.square(
          dimension: CellGeometry.size,
          child: Stack(children: [
            Positioned.fill(child: CustomPaint(painter: _CellPainter(widget, _g))),
            if (widget.active)
              Positioned(
                left: d.c.dx - d.r,
                top: d.c.dy - d.r,
                width: 2 * d.r,
                height: 2 * d.r,
                child: Tooltip(
                  richMessage: _playsTooltip(),
                  waitDuration: const Duration(milliseconds: 400),
                  showDuration: const Duration(days: 1),
                  child: const SizedBox.expand(),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  /// A sentence for each play, in order, such as "Joe Smith singled to left
  /// field." (see [PlaySummary]), with any comment after it. With no plays
  /// yet, says how to add one.
  InlineSpan _playsTooltip() {
    final w = widget;
    if (w.plays.isEmpty) return const TextSpan(text: 'No plays yet. Click to add one.');
    final spans = <InlineSpan>[];
    for (var i = 0; i < w.plays.length; i++) {
      final p = w.plays[i];
      if (i > 0) spans.add(const TextSpan(text: '\n'));
      spans.add(TextSpan(text: PlaySummary.sentence(w.batterName, i == 0, p, w.abbrevs[p.abbrevId], w.spotName)));
      final comment = p.comment?.trim() ?? '';
      if (comment.isNotEmpty) {
        spans.add(TextSpan(text: ' $comment', style: const TextStyle(color: Color(0xFFB8C0C8))));
      }
    }
    return TextSpan(children: spans);
  }
}

class _CellPainter extends CustomPainter {
  final AtbatCell w;
  final CellGeometry g;
  _CellPainter(this.w, this.g);
  Color get background => w.selected ? _selectedFill : _fill;

  @override
  void paint(Canvas canvas, Size size) {
    final s = CellGeometry.size;
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    if (w.selected) {
      canvas.drawRect(
          const Rect.fromLTWH(1.5, 1.5, CellGeometry.size - 3, CellGeometry.size - 3),
          Paint()
            ..color = _selectedLine
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3);
    } else {
      canvas.drawRect(
          Rect.fromLTWH(0.5, 0.5, s - 1, s - 1),
          Paint()
            ..color = _line
            ..style = PaintingStyle.stroke);
    }

    // The labels, one per line down the left side and right-justified, each followed by its value.
    final ink = w.active ? _ink : _line;
    final style = g.valueStyle.copyWith(color: ink);
    var y = CellGeometry.pad;
    for (final field in CellGeometry.fields(w.active)) {
      final label = _text(field.label, style);
      label.paint(canvas, Offset(CellGeometry.pad + g.labelWidth - label.width, y));
      _text(_value(field), style, maxWidth: s - CellGeometry.pad - g.valueX).paint(canvas, Offset(g.valueX, y));
      y += g.lineHeight;
    }

    // The diamond, with a base at each corner.
    final d = g.diamond();
    final diamond = Path()
      ..moveTo(d.c.dx, d.c.dy + d.r)
      ..lineTo(d.c.dx + d.r, d.c.dy)
      ..lineTo(d.c.dx, d.c.dy - d.r)
      ..lineTo(d.c.dx - d.r, d.c.dy)
      ..close();
    canvas.drawPath(
        diamond,
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke);
    if (w.active) {
      _drawPlays(canvas, d.c, d.r, ink);
    } else {
      _drawBases(canvas, d.c, d.r, ink, 0);
    }
  }

  /// Returns the at-bat's value for [field], as listed in the cell. Row and
  /// column count from 1, and are the cell's own, so an empty cell has them.
  String _value(Field field) {
    final a = w.atbat;
    return switch (field) {
      Field.active => w.active ? 'yes' : 'no',
      Field.row => '${w.row + 1}',
      Field.column => '${w.column + 1}',
      Field.batter => w.batterName,
      Field.pitcher => w.pitcherName,
      Field.pitches => '${a!.pitches}',
      Field.balls => '${a!.balls}',
      Field.strikes => '${a!.strikes}',
      Field.inning => '${a!.inning}',
      Field.order => '${a!.battingOrder}',
      Field.rbis => '${a!.rbis}',
    };
  }

  /// Draws the plays on the diamond, in order, the way a paper scorecard
  /// shows a runner's trip around the bases. Each leg run safely is green,
  /// and so is each base reached. An out is a red line halfway to the base
  /// it was made at, with the out's number circled beside that base. Each
  /// play's abbreviation, and the batting-order spot of the batter whose
  /// play moved the runner, is written inside the diamond beside the last
  /// leg it covered, or in the middle for a play that reached no base, like a K.
  void _drawPlays(Canvas canvas, Offset c, double r, Color ink) {
    // Where each label and circled out goes, drawn last so the lines don't cross them.
    final marks = <({Offset at, String text, Color color, bool circled})>[];
    var reached = 0;
    final pen = Paint()
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (final p in w.plays) {
      final base = p.base.clamp(0, 4);
      final label = _label(p);
      if (p.out > 0) {
        final safe = math.max(reached, base - 1);
        _drawLegs(canvas, c, r, reached, safe, pen);
        if (base > safe) {
          final from = _corner(c, r, safe);
          final to = _corner(c, r, base);
          canvas.drawLine(from, (from + to) / 2, pen..color = _outColor);
        }
        if (label.isNotEmpty) {
          marks.add((at: base == 0 ? c : _legLabel(c, r, base), text: label, color: _outColor, circled: false));
        }
        marks.add((at: _outMark(c, r, base), text: '${p.out}', color: _outColor, circled: true));
        reached = safe;
        break;
      }
      if (base > reached) {
        _drawLegs(canvas, c, r, reached, base, pen);
        if (label.isNotEmpty) marks.add((at: _legLabel(c, r, base), text: label, color: _safe, circled: false));
        reached = base;
      } else if (base == 0 && label.isNotEmpty) {
        marks.add((at: c, text: label, color: ink, circled: false));
      }
    }
    _drawBases(canvas, c, r, ink, reached);

    for (final m in marks) {
      if (m.circled) {
        canvas.drawCircle(m.at, CellGeometry.outRadius, Paint()..color = background);
        canvas.drawCircle(
            m.at,
            CellGeometry.outRadius,
            Paint()
              ..color = m.color
              ..style = PaintingStyle.stroke);
      }
      final t = _text(
          m.text,
          TextStyle(
              fontFamily: g.fontFamily,
              fontSize: CellGeometry.playFontSize,
              fontWeight: FontWeight.bold,
              color: m.color,
              height: 1));
      t.paint(canvas, m.at - Offset(t.width / 2, t.height / 2));
    }
  }

  /// Draws the legs run safely from base [from] to base [to], in green.
  static void _drawLegs(Canvas canvas, Offset c, double r, int from, int to, Paint pen) {
    pen.color = _safe;
    for (var b = from + 1; b <= to; b++) {
      canvas.drawLine(_corner(c, r, b - 1), _corner(c, r, b), pen);
    }
  }

  /// Draws home plate and the bases, filling the ones up to [reached] in green.
  void _drawBases(Canvas canvas, Offset c, double r, Color ink, int reached) {
    const b = CellGeometry.base;
    final home = c + Offset(0, r);
    _drawShape(
        canvas,
        Path()
          ..moveTo(home.dx - b, home.dy - b)
          ..lineTo(home.dx + b, home.dy - b)
          ..lineTo(home.dx + b, home.dy)
          ..lineTo(home.dx, home.dy + b)
          ..lineTo(home.dx - b, home.dy)
          ..close(),
        ink,
        reached >= 4 ? _safe : background);
    for (var i = 1; i <= 3; i++) {
      final at = _corner(c, r, i);
      _drawShape(
          canvas,
          Path()
            ..moveTo(at.dx, at.dy - b)
            ..lineTo(at.dx + b, at.dy)
            ..lineTo(at.dx, at.dy + b)
            ..lineTo(at.dx - b, at.dy)
            ..close(),
          ink,
          reached >= i ? _safe : background);
    }
  }

  /// Fills [shape], covering the base paths, then outlines it.
  static void _drawShape(Canvas canvas, Path shape, Color ink, Color fill) {
    canvas.drawPath(shape, Paint()..color = fill);
    canvas.drawPath(
        shape,
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke);
  }

  /// Returns what's written for a play: its abbreviation with the fielder,
  /// then the batter who moved the runner, if any.
  String _label(Play p) {
    final ab = w.abbrevs[p.abbrevId];
    final abbrev = Names.play(ab?.abbrev, p.field);
    if (p.advancedBy <= 0) return abbrev;
    return abbrev.isEmpty ? '${p.advancedBy}' : '$abbrev ${p.advancedBy}';
  }

  /// Returns where a label goes for the leg into [base]: inside the diamond, beside its middle.
  static Offset _legLabel(Offset c, double r, int base) {
    final m = (_corner(c, r, base - 1) + _corner(c, r, base)) / 2;
    return m +
        Offset((c.dx - m.dx).sign * CellGeometry.labelInset, (c.dy - m.dy).sign * CellGeometry.labelInset);
  }

  /// Returns where an out made at [base] is circled: just inside it, or home plate for 0.
  static Offset _outMark(Offset c, double r, int base) {
    final at = _corner(c, r, base);
    const inward = CellGeometry.base + CellGeometry.outRadius + 3;
    return at + Offset((c.dx - at.dx).sign * inward, (c.dy - at.dy).sign * inward);
  }

  /// Returns the diamond's corner for [base]: 1 first, 2 second, 3 third, and 0 or 4 home.
  static Offset _corner(Offset c, double r, int base) => switch (base % 4) {
        1 => c + Offset(r, 0),
        2 => c - Offset(0, r),
        3 => c - Offset(r, 0),
        _ => c + Offset(0, r),
      };

  static TextPainter _text(String s, TextStyle style, {double maxWidth = double.infinity}) =>
      TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')
        ..layout(maxWidth: maxWidth);

  @override
  bool shouldRepaint(_CellPainter old) => true;
}
