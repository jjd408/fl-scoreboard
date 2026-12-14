import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/models.dart';
import '../data/stats.dart';
import '../platform/open_db.dart';
import 'atbat_cell.dart';
import 'common.dart';
import 'data_dialog.dart';
import 'forms.dart';
import 'help.dart';
import 'lists.dart';
import 'scorecard_model.dart';

/// The main scorecard window: a row of buttons along the top with the
/// game's runs, hits and errors at the right, then a tab for each team with
/// its grid of at-bat cells, and below a draggable divider, that team's
/// batting and pitching stats. Pressing a cell's labels edits its at-bat, and
/// pressing its diamond records the at-bat's plays.
class ScorecardPage extends StatefulWidget {
  final ScoreDb db;
  const ScorecardPage({super.key, required this.db});

  @override
  State<ScorecardPage> createState() => _ScorecardPageState();
}

class _ScorecardPageState extends State<ScorecardPage> with SingleTickerProviderStateMixin {
  late final model = ScorecardModel(widget.db);
  late final _tabs = TabController(length: 2, vsync: this)..addListener(() => setState(() {}));

  /// How much of the height, below the buttons, the grid gets; the stats get the rest.
  double _split = 0.66;

  ScoreDb get db => widget.db;

  @override
  void initState() {
    super.initState();
    model.addListener(() => setState(() {}));
    model.reopenLastGame().catchError((Object e) {
      // Start with no game open.
      model.game = null;
    });
  }

  @override
  void dispose() {
    model.dispose();
    _tabs.dispose();
    super.dispose();
  }

  /// Re-reads the open game after a dialog that may have changed or deleted it, its teams or its plays.
  Future<void> _reload() async {
    try {
      await model.reload();
    } catch (e) {
      if (mounted) await showError(context, 'Could not load the game.', e);
    }
  }

  Future<void> _openGame(Game game) async {
    try {
      await model.openGame(game);
    } catch (e) {
      if (mounted) await showError(context, 'Could not open the game.', e);
    }
  }

  /// Edits the at-bat in a cell when one of its labels is pressed, and
  /// selects the cell. A press on Active switches the at-bat between active
  /// and inactive. On an active at-bat, a press picks the batter or pitcher,
  /// or adds one to a number; a right-click or long press ([step] -1) takes
  /// one away.
  Future<void> _labelPressed(bool home, int row, int column, Field field, int step) async {
    final game = model.game;
    if (game == null) return;
    model.select((home: home, row: row, column: column));
    try {
      switch (field) {
        case Field.row || Field.column:
          return;
        case Field.active:
          if (step > 0) await model.toggleActive(home, row, column);
        case Field.batter || Field.pitcher:
          final a = model.grid(home).at(row, column);
          if (step < 0 || a == null) return;
          final batter = field == Field.batter;
          final teamId = batter ? model.battingTeamId(home) : model.pitchingTeamId(home);
          final player = await choosePlayer(
            context,
            '${batter ? 'Batter' : 'Pitcher'} – ${model.teamName(batter ? home : !home)}',
            db,
            teamId,
            game.date!,
            batter ? a.batterId : a.pitcherId,
          );
          if (player != null) await model.setPlayer(home, row, column, batter: batter, player: player);
        default:
          await model.step(home, row, column, field, step);
      }
    } catch (e) {
      if (mounted) await showError(context, 'Could not save the at-bat.', e);
      await _reload();
    }
  }

  /// Opens the at-bat's plays when its diamond is pressed. The first time, it
  /// goes straight to entering the batter's own play, starting from the
  /// at-bat's count. After that it lists the plays, where more can be added
  /// as the batter moves around the bases. It also selects the cell.
  Future<void> _diamondPressed(bool home, int row, int column) async {
    final a = model.grid(home).at(row, column);
    if (a == null) return;
    model.select((home: home, row: row, column: column));
    final lineup = model.lineupNames(home, a);
    try {
      if (model.playsOf(a).isEmpty) {
        final play = Play()
          ..atbatId = a.id
          ..pitches = a.pitches
          ..balls = a.balls
          ..strikes = a.strikes;
        final abbrevs = await db.abbrevs.findAll();
        if (!mounted) return;
        if (await editPlay(context, 'New Play', play, abbrevs, lineup)) await db.plays.insert(play);
      } else {
        await showPlays(context, db, a, lineup);
      }
      await model.reloadPlays(a);
    } catch (e) {
      if (mounted) await showError(context, 'Could not save the play.', e);
    }
  }

  /// How much bigger the popped-out at-bat is than a cell in the grid.
  static const _popScale = 2.2;

  /// The at-bat cell at ([row], [column]) on a team's grid, as it is now.
  /// With [onOpen] it's the grid's preview, which only opens the cell;
  /// without, it's the popped-out one, whose labels and diamond edit the at-bat.
  /// [afterEdit] runs once each edit is done, such as to take back the focus from a dialog it opened.
  Widget _cell(bool home, int row, int column, {void Function(Rect bounds)? onOpen, VoidCallback? afterEdit}) {
    final a = model.grid(home).at(row, column);
    final sel = model.selection;
    return AtbatCell(
      row: row,
      column: column,
      atbat: a,
      batterName: a == null ? '' : model.playerName(a.batterId),
      pitcherName: a == null ? '' : model.playerName(a.pitcherId),
      plays: a == null ? const [] : model.playsOf(a),
      abbrevs: model.abbrevs,
      selected: onOpen != null && sel != null && sel.home == home && sel.row == row && sel.column == column,
      spotName: (spot) => a == null ? '' : model.spotName(home, a, spot),
      onOpen: onOpen,
      onLabel: (field, step) => _labelPressed(home, row, column, field, step).whenComplete(afterEdit ?? () {}),
      onDiamond: () => _diamondPressed(home, row, column).whenComplete(afterEdit ?? () {}),
    );
  }

  /// Selects the cell and pops it out, larger, over the grid at [bounds]
  /// for editing. It stays open, following every change, until a click
  /// outside it, Escape or its close button.
  Future<void> _openCell(bool home, int row, int column, Rect bounds) async {
    if (model.game == null) return;
    model.select((home: home, row: row, column: column));
    const side = CellGeometry.size * _popScale;
    const header = 34.0;
    // Kept on the pop-out, so Escape closes it even after a dialog opened from it has closed.
    final focus = FocusNode(debugLabel: 'at-bat pop-out');
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close the at-bat',
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 120),
      transitionBuilder: (context, animation, _, child) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(
            begin: 1 / _popScale,
            end: 1.0,
          ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
          alignment: Alignment.center,
          child: child,
        ),
      ),
      pageBuilder: (context, _, _) {
        final screen = MediaQuery.sizeOf(context);
        // Centered on the cell it came from, kept on the screen.
        final left = (bounds.center.dx - side / 2).clamp(8.0, math.max(8.0, screen.width - side - 8)).toDouble();
        final top = (bounds.center.dy - (side + header) / 2)
            .clamp(8.0, math.max(8.0, screen.height - side - header - 8))
            .toDouble();
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: side,
              child: HelpKey(
                topic: HelpTopic.scoring,
                child: Focus(
                  focusNode: focus,
                  autofocus: true,
                  child: Material(
                    elevation: 12,
                    borderRadius: BorderRadius.circular(6),
                    clipBehavior: Clip.antiAlias,
                    child: ListenableBuilder(
                      listenable: model,
                      builder: (context, _) => Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            height: header,
                            color: Theme.of(context).colorScheme.primaryContainer,
                            padding: const EdgeInsets.only(left: 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${model.teamName(home)} – row ${row + 1}, column ${column + 1}',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  tooltip: 'Close (Esc)',
                                  onPressed: () => Navigator.pop(context),
                                ),
                              ],
                            ),
                          ),
                          SizedBox.square(
                            dimension: side,
                            child: FittedBox(child: _cell(home, row, column, afterEdit: focus.requestFocus)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    focus.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = model.gameTitle;
    return Title(
      title: title == null ? 'Scorecard' : 'Scorecard – $title',
      color: Theme.of(context).colorScheme.primary,
      child: HelpKey(
        topic: HelpTopic.contents,
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                _topBar(title),
                const Divider(height: 1),
                Expanded(child: LayoutBuilder(builder: (context, box) => _splitView(box.maxHeight))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(String? title) {
    // A dialog may have changed or deleted the open game or its teams; plays are labeled with abbreviations.
    Future<void> then(Future<void> dialog) async {
      await dialog;
      await _reload();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(onPressed: () => then(showTeams(context, db)), child: const Text('Teams')),
                OutlinedButton(onPressed: () => then(showPlayers(context, db)), child: const Text('Players')),
                OutlinedButton(onPressed: () => then(showGames(context, db, _openGame)), child: const Text('Games')),
                OutlinedButton(onPressed: () => then(showAbbrevs(context, db)), child: const Text('Abbrevs')),
                if (keepsDataInBrowser)
                  OutlinedButton(onPressed: () => showData(context, db), child: const Text('Data')),
                helpButton(context, HelpTopic.contents),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    title ?? 'No game open: click Games to open or create one.',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: title == null ? Theme.of(context).hintColor : null,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          _Scoreline(
            away: model.awayName,
            awayLine: model.line(false),
            home: model.homeName,
            homeLine: model.line(true),
          ),
        ],
      ),
    );
  }

  Widget _splitView(double height) {
    const handle = 8.0;
    final top = ((height - handle) * _split).clamp(80.0, height - handle - 60).toDouble();
    final home = _tabs.index == 0;
    return Column(
      children: [
        SizedBox(
          height: top,
          child: Column(
            children: [
              TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: model.homeName),
                  Tab(text: model.awayName),
                ],
              ),
              Expanded(
                child: TabBarView(controller: _tabs, children: [_TeamGridView(this, true), _TeamGridView(this, false)]),
              ),
            ],
          ),
        ),
        MouseRegion(
          cursor: SystemMouseCursors.resizeRow,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: (d) =>
                setState(() => _split = ((top + d.delta.dy) / (height - handle)).clamp(0.1, 0.95)),
            child: SizedBox(
              height: handle,
              child: Center(child: Container(height: 3, width: 48, color: Theme.of(context).dividerColor)),
            ),
          ),
        ),
        Expanded(
          // The stats show the same team as the grid above them; a team's pitchers faced the other team's batters.
          child: _StatsView(team: model.teamName(home), batting: model.batting(home), pitching: model.pitching(!home)),
        ),
      ],
    );
  }
}

/// One team's grid of at-bat cells, scrolling both ways.
class _TeamGridView extends StatefulWidget {
  final _ScorecardPageState page;
  final bool home;
  const _TeamGridView(this.page, this.home);

  @override
  State<_TeamGridView> createState() => _TeamGridViewState();
}

class _TeamGridViewState extends State<_TeamGridView> {
  final _vertical = ScrollController();
  final _horizontal = ScrollController();

  @override
  void dispose() {
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final home = widget.home;
    final grid = page.model.grid(home);
    return Scrollbar(
      controller: _vertical,
      thumbVisibility: true,
      child: SingleChildScrollView(
        controller: _vertical,
        child: Scrollbar(
          controller: _horizontal,
          thumbVisibility: true,
          notificationPredicate: (n) => n.depth == 0,
          child: SingleChildScrollView(
            controller: _horizontal,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: 12, right: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var r = 0; r < TeamGrid.rows; r++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var c = 0; c < grid.columnCount; c++)
                        page._cell(home, r, c, onOpen: (bounds) => page._openCell(home, r, c, bounds)),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The game's line score, cut down to the totals: each team's runs, hits and
/// errors, the away team above the home team as in a box score. Dashes when
/// no game is open.
class _Scoreline extends StatelessWidget {
  final String away;
  final Line? awayLine;
  final String home;
  final Line? homeLine;
  const _Scoreline({required this.away, required this.awayLine, required this.home, required this.homeLine});

  @override
  Widget build(BuildContext context) {
    const bold = TextStyle(fontWeight: FontWeight.bold);
    Widget cell(String s, {TextStyle? style, bool right = true}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Text(s, style: style, textAlign: right ? TextAlign.end : TextAlign.start),
    );
    TableRow row(String team, Line? line) => TableRow(
      children: [
        cell(team, style: bold, right: false),
        for (final v in line == null ? const ['–', '–', '–'] : ['${line.runs}', '${line.hits}', '${line.errors}'])
          cell(v),
      ],
    );
    return Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      children: [
        TableRow(
          children: [
            cell(''),
            cell('R', style: bold),
            cell('H', style: bold),
            cell('E', style: bold),
          ],
        ),
        row(away, awayLine),
        row(home, homeLine),
      ],
    );
  }
}

/// A team's batting and pitching stats for the open game, side by side, with
/// a total for each. Resting the mouse on a heading says what it means.
class _StatsView extends StatelessWidget {
  final String team;
  final List<StatsRow<Batting>> batting;
  final List<StatsRow<Pitching>> pitching;
  const _StatsView({required this.team, required this.batting, required this.pitching});

  static const _battingColumns = ['Batter', 'PA', 'AB', 'R', 'H', '2B', '3B', 'HR', 'RBI', 'BB', 'SO', 'SB'];
  static const _battingHints = [
    'Batter', 'Plate appearances', //
    "At-bats (not counting walks, hit by pitch, sacrifices and catcher's interference)", 'Runs scored', 'Hits',
    'Doubles', 'Triples', 'Home runs', 'Runs batted in', 'Walks (bases on balls)', 'Strikeouts', 'Stolen bases',
  ];
  static const _pitchingColumns = ['Pitcher', 'IP', 'BF', 'H', 'R', 'BB', 'SO', 'HR', 'NP'];
  static const _pitchingHints = [
    'Pitcher', 'Innings pitched (.1 and .2 are thirds of an inning)', 'Batters faced', 'Hits allowed', //
    'Runs allowed', 'Walks (bases on balls)', 'Strikeouts', 'Home runs allowed', 'Number of pitches',
  ];

  @override
  Widget build(BuildContext context) {
    final battingTotal = Batting();
    for (final r in batting) {
      battingTotal.add(r.stats);
    }
    final pitchingTotal = Pitching();
    for (final r in pitching) {
      pitchingTotal.add(r.stats);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final sections = [
          _section(context, 'Batting', _battingColumns, _battingHints, [
            for (final r in batting) [r.name, ...r.stats.columns],
            if (batting.isNotEmpty) ['Total', ...battingTotal.columns],
          ]),
          _section(context, 'Pitching', _pitchingColumns, _pitchingHints, [
            for (final r in pitching) [r.name, ...r.stats.columns],
            if (pitching.isNotEmpty) ['Total', ...pitchingTotal.columns],
          ]),
        ];
        // Side by side when there's room, otherwise one above the other.
        final wide = box.maxWidth >= 900;
        return Scrollbar(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 4, child: sections[0]),
                      const SizedBox(width: 16),
                      Expanded(flex: 3, child: sections[1]),
                    ],
                  )
                : Column(children: [sections[0], const SizedBox(height: 12), sections[1]]),
          ),
        );
      },
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    List<String> columns,
    List<String> hints,
    List<List<Object>> rows,
  ) {
    final theme = Theme.of(context);
    Widget cell(Object v, {bool bold = false, String? hint, bool first = false}) {
      Widget w = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: Text(
          '$v',
          overflow: TextOverflow.ellipsis,
          textAlign: first ? TextAlign.start : TextAlign.end,
          style: bold ? const TextStyle(fontWeight: FontWeight.bold) : null,
        ),
      );
      if (hint != null) w = Tooltip(message: hint, child: w);
      return w;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 4),
          child: Text('$title – $team', style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
        Table(
          border: TableBorder.all(color: theme.dividerColor),
          columnWidths: const {0: FlexColumnWidth(4)},
          defaultColumnWidth: const FlexColumnWidth(1),
          children: [
            TableRow(
              decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHigh),
              children: [
                for (var c = 0; c < columns.length; c++) cell(columns[c], bold: true, hint: hints[c], first: c == 0),
              ],
            ),
            for (var r = 0; r < rows.length; r++)
              TableRow(
                children: [
                  for (var c = 0; c < rows[r].length; c++)
                    cell(rows[r][c], bold: r == rows.length - 1 && rows[r][0] == 'Total', first: c == 0),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
