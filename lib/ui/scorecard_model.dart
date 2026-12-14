import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../data/models.dart';
import '../data/stats.dart';
import 'names.dart';

/// The values a cell can list down its left side.
enum Field {
  row('Row'),
  column('Column'),
  batter('Batter'),
  pitcher('Pitcher'),
  pitches('Pitches'),
  balls('Balls'),
  strikes('Strikes'),
  inning('Inning'),
  order('Order'),
  rbis('RBIs'),
  active('Active');

  final String label;
  const Field(this.label);
}

/// Where a cell is: which team's grid, and its row and column.
typedef CellRef = ({bool home, int row, int column});

/// One team's grid of at-bat cells, with [rows] rows. It has at least
/// [minColumns] columns, and enough for every at-bat saved in it. Whenever
/// every column has an active at-bat, it gets another column.
class TeamGrid {
  static const rows = 9;
  static const minColumns = 12;

  /// Whether this is the home team's grid, rather than the away team's.
  final bool home;
  int columnCount = minColumns;
  final _cells = <(int, int), Atbat>{};

  TeamGrid(this.home);

  /// The at-bat in the cell, or null if it's empty.
  Atbat? at(int row, int column) => _cells[(row, column)];

  void put(Atbat a) => _cells[(a.row, a.column)] = a;

  /// Empties every cell and goes back to [count] columns.
  void reset([int count = minColumns]) {
    _cells.clear();
    columnCount = count;
  }

  /// The active at-bats, a column at a time from the left, top to bottom: the order they happened.
  List<Atbat> activeAtbats() {
    final list = _cells.values.where((a) => a.active).toList();
    list.sort((a, b) => a.column != b.column ? a.column - b.column : a.row - b.row);
    return list;
  }

  /// The active at-bats in cells before ([row], [column]), in the order they happened.
  List<Atbat> activeAtbatsBefore(int row, int column) =>
      activeAtbats().where((a) => a.isBefore(row, column)).toList();

  /// Adds a column if every column has an active at-bat.
  void growIfFull() {
    final used = {for (final a in _cells.values) if (a.active) a.column};
    for (var c = 0; c < columnCount; c++) {
      if (!used.contains(c)) return;
    }
    columnCount++;
  }
}

/// A row of a stats table: a player's name and totals.
typedef StatsRow<T> = ({String name, T stats});

/// A team's runs, hits and errors. Its errors are the ones it made in the field.
typedef Line = ({int runs, int hits, int errors});

/// The game being scored and everything shown about it: each team's grid of
/// at-bats, their plays, and the names of the players in them. It reads them
/// from the database when a game is opened or [reload]ed, saves each change
/// as it's made, and works out the stats from what it holds.
class ScorecardModel extends ChangeNotifier {
  /// The most pitches and innings an at-bat can have, enough for any real game.
  static const maxPitches = 99;
  static const maxInning = 99;

  final ScoreDb db;
  ScorecardModel(this.db);

  /// The game being scored, or null if none is open.
  Game? game;
  String homeName = 'Home';
  String awayName = 'Away';
  final homeGrid = TeamGrid(true);
  final awayGrid = TeamGrid(false);

  /// Each at-bat's plays, in order, by at-bat id.
  var _plays = <int, List<Play>>{};

  /// The scoring abbreviations, by id.
  var abbrevs = <int, Abbrev>{};

  /// Player names as of the open game's date, by id.
  final _names = <int, String>{};

  /// The cell last pressed, shaded on its grid, or null if none is.
  CellRef? selection;

  TeamGrid grid(bool home) => home ? homeGrid : awayGrid;

  /// The id of the team batting on the grid, and of the team pitching to it.
  int battingTeamId(bool home) => home ? game!.homeTeamId : game!.awayTeamId;
  int pitchingTeamId(bool home) => home ? game!.awayTeamId : game!.homeTeamId;
  String teamName(bool home) => home ? homeName : awayName;

  /// The game's description, such as "Oakland Athletics at San Francisco Giants, 2024-08-17", or null if none is open.
  String? get gameTitle => game == null ? null : Names.game(awayName, homeName, game!.date, game!.gameNumber);

  List<Play> playsOf(Atbat a) => _plays[a.id] ?? const [];

  /// Returns the player's name, or blank if there's no such player.
  String playerName(int id) => _names[id] ?? '';

  /// Opens the game that was open when the app last ran, if it still exists.
  Future<void> reopenLastGame() async {
    final id = int.tryParse(await db.settings.get(SettingDao.lastGameId) ?? '');
    if (id != null) {
      game = Game(id: id);
      await reload();
    }
  }

  /// Opens [g] for scoring, and remembers it for the next time the app starts.
  Future<void> openGame(Game g) async {
    game = g;
    selection = null;
    await db.settings.set(SettingDao.lastGameId, '${g.id}');
    await reload();
  }

  /// Re-reads the open game, its teams, at-bats, plays and players from the
  /// database: a dialog may have changed or deleted any of them. If the game
  /// has been deleted, closes it.
  Future<void> reload() async {
    abbrevs = {for (final a in await db.abbrevs.findAll()) a.id: a};
    homeGrid.reset();
    awayGrid.reset();
    _plays = {};
    _names.clear();
    homeName = 'Home';
    awayName = 'Away';
    final g = game == null ? null : await db.games.findById(game!.id);
    game = g;
    if (g == null) {
      await db.settings.remove(SettingDao.lastGameId);
      notifyListeners();
      return;
    }
    homeName = await _teamName(g.homeTeamId);
    awayName = await _teamName(g.awayTeamId);
    final atbats = await db.atbats.findByGame(g.id);
    final placed = {homeGrid: <Atbat>[], awayGrid: <Atbat>[]};
    for (final a in atbats) {
      // At-bats saved before the batting team was kept go by the batter's team on the game date.
      final teamId = a.teamId != 0 ? a.teamId : (await db.players.findById(a.batterId, g.date))?.teamId ?? 0;
      final grid = teamId == g.homeTeamId
          ? homeGrid
          : teamId == g.awayTeamId
              ? awayGrid
              : null;
      if (grid != null && a.row >= 0 && a.row < TeamGrid.rows && a.column >= 0) placed[grid]!.add(a);
    }
    for (final MapEntry(key: grid, value: list) in placed.entries) {
      var count = TeamGrid.minColumns;
      for (final a in list) {
        if (a.column + 1 > count) count = a.column + 1;
      }
      grid.reset(count);
      list.forEach(grid.put);
      grid.growIfFull();
    }
    _plays = await db.plays.findByGame(g.id);
    await _loadNames([for (final a in atbats) ...[a.batterId, a.pitcherId]]);
    notifyListeners();
  }

  Future<String> _teamName(int teamId) async {
    final t = await db.teams.findById(teamId, game!.date);
    return t == null ? '' : Names.ofTeam(t);
  }

  /// Reads the names of any of [ids] not already known.
  Future<void> _loadNames(Iterable<int> ids) async {
    for (final id in ids) {
      if (id != 0 && !_names.containsKey(id)) {
        _names[id] = (await db.players.findById(id, game!.date))?.name ?? '';
      }
    }
  }

  /// Shades the cell at [ref]. Null selects none.
  void select(CellRef? ref) {
    selection = ref;
    notifyListeners();
  }

  /// Switches the at-bat in a cell between active and inactive, filling in
  /// its batter and pitcher when it becomes active; see [autofill].
  /// Activating an empty cell makes a new at-bat for the team whose grid it's on.
  Future<void> toggleActive(bool home, int row, int column) async {
    final grid = this.grid(home);
    final a = grid.at(row, column) ??
        (Atbat()
          ..gameId = game!.id
          ..teamId = battingTeamId(home)
          ..row = row
          ..column = column
          // Usually the cell's own inning and spot in the order.
          ..inning = column + 1
          ..battingOrder = row + 1);
    a.active = !a.active;
    if (a.active) autofill(grid.activeAtbatsBefore(row, column), a);
    await _save(grid, a);
  }

  /// Adds [step] (1 or -1) to one of the at-bat's numbers, within its limits.
  Future<void> step(bool home, int row, int column, Field field, int step) async {
    final grid = this.grid(home);
    final a = grid.at(row, column);
    if (a == null) return;
    switch (field) {
      case Field.pitches:
        a.pitches = (a.pitches + step).clamp(0, maxPitches);
      // Each ball or strike is also a pitch, so adding or taking one away
      // does the same to the pitch count. A walk takes four balls and a
      // strikeout three strikes.
      case Field.balls:
        final balls = (a.balls + step).clamp(0, 4);
        a.pitches = (a.pitches + balls - a.balls).clamp(0, maxPitches);
        a.balls = balls;
      case Field.strikes:
        final strikes = (a.strikes + step).clamp(0, 3);
        a.pitches = (a.pitches + strikes - a.strikes).clamp(0, maxPitches);
        a.strikes = strikes;
      case Field.inning:
        a.inning = (a.inning + step).clamp(1, maxInning);
      case Field.order:
        a.battingOrder = (a.battingOrder + step).clamp(1, TeamGrid.rows);
      // Four runners at most can score on one play.
      case Field.rbis:
        a.rbis = (a.rbis + step).clamp(0, 4);
      default:
        return;
    }
    await _save(grid, a);
  }

  /// Makes [player] the at-bat's batter, or its pitcher if not [batter].
  Future<void> setPlayer(bool home, int row, int column, {required bool batter, required Player player}) async {
    final grid = this.grid(home);
    final a = grid.at(row, column);
    if (a == null) return;
    if (batter) {
      a.batterId = player.id;
    } else {
      a.pitcherId = player.id;
    }
    _names[player.id] = player.name;
    await _save(grid, a);
  }

  Future<void> _save(TeamGrid grid, Atbat a) async {
    await db.atbats.save(a);
    grid.put(a);
    grid.growIfFull();
    await _loadNames([a.batterId, a.pitcherId]);
    notifyListeners();
  }

  /// Re-reads the at-bat's plays and the abbreviations, after they were edited.
  Future<void> reloadPlays(Atbat a) async {
    abbrevs = {for (final ab in await db.abbrevs.findAll()) ab.id: ab};
    _plays[a.id] = await db.plays.findByAtbat(a.id);
    notifyListeners();
  }

  /// Fills in a newly active at-bat's batter and pitcher, if they aren't
  /// picked yet. The batter is the last one in the same spot in the batting
  /// order, and the pitcher the one who faced the team's last batter, both
  /// from [before]: the team's active at-bats before it, in the order they
  /// happened.
  static void autofill(List<Atbat> before, Atbat a) {
    for (var i = before.length - 1; i >= 0 && (a.batterId == 0 || a.pitcherId == 0); i--) {
      final prior = before[i];
      if (a.batterId == 0 && prior.battingOrder == a.battingOrder) a.batterId = prior.batterId;
      if (a.pitcherId == 0) a.pitcherId = prior.pitcherId;
    }
  }

  /// Returns the batter in each spot of the batting order, by spot (1 to 9;
  /// index 0 is unused), as a runner on at-bat [a] would see them: the next
  /// batter in the spot after [a], since that's who moves a runner up, or if
  /// none has batted yet, the last one before it. [atbats] are the team's
  /// active at-bats, in the order they happened. 0 is a spot with no batter
  /// picked.
  static List<int> lineup(List<Atbat> atbats, Atbat a) {
    final ids = List.filled(TeamGrid.rows + 1, 0);
    final next = List.filled(TeamGrid.rows + 1, false);
    for (final x in atbats) {
      final spot = x.battingOrder;
      if (spot < 1 || spot > TeamGrid.rows || x.batterId == 0 || next[spot]) continue;
      ids[spot] = x.batterId;
      next[spot] = !x.isBefore(a.row, a.column) && !(x.row == a.row && x.column == a.column);
    }
    return ids;
  }

  /// The names of the batters in each spot, as [lineup] finds them, blank for none.
  List<String> lineupNames(bool home, Atbat a) =>
      [for (final id in lineup(grid(home).activeAtbats(), a)) playerName(id)];

  /// Returns the name of the batter in batting-order [spot], as a runner on
  /// [a] would see the lineup (see [lineup]), or blank if there's none.
  String spotName(bool home, Atbat a, int spot) {
    if (spot < 1 || spot > TeamGrid.rows) return '';
    return playerName(lineup(grid(home).activeAtbats(), a)[spot]);
  }

  Map<int, String> get _abbrevText => {for (final a in abbrevs.values) a.id: a.abbrev};

  /// The batting stats of the batters on the grid, in batting order.
  List<StatsRow<Batting>> batting(bool home) {
    if (game == null) return const [];
    final text = _abbrevText;
    final atbats = grid(home).activeAtbats();
    // A stable sort, so a spot's batters stay in the order they batted.
    mergeSort(atbats, compare: (a, b) => a.battingOrder - b.battingOrder);
    final byBatter = <int, Batting>{};
    for (final a in atbats) {
      byBatter.putIfAbsent(a.batterId, Batting.new).add(Stats.batting(a, playsOf(a), text));
    }
    return [for (final e in byBatter.entries) (name: _statsName(e.key), stats: e.value)];
  }

  /// The pitching stats of the pitchers who faced the batters on the grid, in
  /// order of appearance: these are the other team's pitchers.
  List<StatsRow<Pitching>> pitching(bool battersHome) {
    if (game == null) return const [];
    final text = _abbrevText;
    final byPitcher = <int, Pitching>{};
    for (final a in grid(battersHome).activeAtbats()) {
      byPitcher.putIfAbsent(a.pitcherId, Pitching.new).add(Stats.pitching(a, playsOf(a), text));
    }
    return [for (final e in byPitcher.entries) (name: _statsName(e.key), stats: e.value)];
  }

  /// Returns a team's runs and hits, from its own at-bats, and its errors,
  /// made in the field during the other team's at-bats. Null if no game is open.
  Line? line(bool home) {
    if (game == null) return null;
    final text = _abbrevText;
    final total = Batting();
    for (final a in grid(home).activeAtbats()) {
      total.add(Stats.batting(a, playsOf(a), text));
    }
    var errors = 0;
    for (final a in grid(!home).activeAtbats()) {
      errors += Stats.errors(playsOf(a), text);
    }
    return (runs: total.runs, hits: total.hits, errors: errors);
  }

  String _statsName(int playerId) {
    final name = playerName(playerId);
    return name.isEmpty ? '(not picked)' : name;
  }
}
