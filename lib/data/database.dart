import 'package:sqflite_common/sqlite_api.dart';

import 'day.dart';
import 'models.dart';

/// What a database holds, in brief.
typedef DataSummary = ({int games, int teams, int players});

/// A rule the data must keep was broken, such as changing a game's teams
/// after at-bats were recorded. The message is meant for the user.
class RuleError implements Exception {
  final String message;
  RuleError(this.message);

  @override
  String toString() => message;
}

/// A SQLite database holding the scorecard data. Opening it creates any
/// missing tables. Use the DAO accessors, such as [teams], to read and write
/// each data object.
///
/// The tables are the same as the Java Scorecard app's, so the two can read
/// each other's files.
class ScoreDb {
  static const _schema = [
    '''CREATE TABLE IF NOT EXISTS team (
        id INTEGER PRIMARY KEY AUTOINCREMENT
    )''',
    '''CREATE TABLE IF NOT EXISTS team_era (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        team_id    INTEGER NOT NULL REFERENCES team(id),
        name       TEXT,
        city       TEXT,
        start_date TEXT,
        end_date   TEXT
    )''',
    '''CREATE TABLE IF NOT EXISTS player (
        id      INTEGER PRIMARY KEY AUTOINCREMENT,
        name    TEXT,
        removed TEXT
    )''',
    '''CREATE TABLE IF NOT EXISTS player_stint (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        player_id  INTEGER NOT NULL REFERENCES player(id),
        team_id    INTEGER REFERENCES team(id),
        number     INTEGER NOT NULL DEFAULT 0,
        start_date TEXT,
        end_date   TEXT
    )''',
    '''CREATE TABLE IF NOT EXISTS game (
        id           INTEGER PRIMARY KEY AUTOINCREMENT,
        home_team_id INTEGER REFERENCES team(id),
        away_team_id INTEGER REFERENCES team(id),
        date         TEXT,
        game_number  INTEGER NOT NULL DEFAULT 0
    )''',
    '''CREATE TABLE IF NOT EXISTS atbat (
        id            INTEGER PRIMARY KEY AUTOINCREMENT,
        game_id       INTEGER REFERENCES game(id),
        batter_id     INTEGER REFERENCES player(id),
        pitcher_id    INTEGER REFERENCES player(id),
        pitches       INTEGER NOT NULL DEFAULT 0,
        balls         INTEGER NOT NULL DEFAULT 0,
        strikes       INTEGER NOT NULL DEFAULT 0,
        inning        INTEGER NOT NULL DEFAULT 0,
        batting_order INTEGER NOT NULL DEFAULT 0,
        rbis          INTEGER NOT NULL DEFAULT 0,
        active        INTEGER NOT NULL DEFAULT 0,
        card_row      INTEGER NOT NULL DEFAULT 0,
        card_column   INTEGER NOT NULL DEFAULT 0,
        team_id       INTEGER REFERENCES team(id)
    )''',
    '''CREATE TABLE IF NOT EXISTS abbrev (
        id          INTEGER PRIMARY KEY AUTOINCREMENT,
        abbrev      TEXT,
        description TEXT
    )''',
    '''CREATE TABLE IF NOT EXISTS play (
        id        INTEGER PRIMARY KEY AUTOINCREMENT,
        atbat_id  INTEGER REFERENCES atbat(id),
        pitches   INTEGER NOT NULL DEFAULT 0,
        balls     INTEGER NOT NULL DEFAULT 0,
        strikes   INTEGER NOT NULL DEFAULT 0,
        abbrev_id INTEGER REFERENCES abbrev(id),
        base      INTEGER NOT NULL DEFAULT 0,
        out       INTEGER NOT NULL DEFAULT 0,
        comment   TEXT,
        field     INTEGER NOT NULL DEFAULT 0,
        advanced_by INTEGER NOT NULL DEFAULT 0
    )''',
    '''CREATE TABLE IF NOT EXISTS setting (
        key   TEXT PRIMARY KEY,
        value TEXT
    )''',
    'DROP INDEX IF EXISTS player_team',
    'CREATE INDEX IF NOT EXISTS era_team ON team_era(team_id)',
    'CREATE INDEX IF NOT EXISTS stint_player ON player_stint(player_id)',
    'CREATE INDEX IF NOT EXISTS stint_team ON player_stint(team_id)',
    'CREATE INDEX IF NOT EXISTS atbat_game ON atbat(game_id)',
    'CREATE INDEX IF NOT EXISTS play_atbat ON play(atbat_id)',
  ];

  /// Stored in the database file's user_version; raise it when the schema changes.
  static const schemaVersion = 7;

  final Database _db;

  /// Runs the SQL: the database itself, or the open transaction.
  final DatabaseExecutor exec;

  late final teams = TeamDao(this);
  late final players = PlayerDao(this);
  late final games = GameDao(this);
  late final atbats = AtbatDao(this);
  late final plays = PlayDao(this);
  late final abbrevs = AbbrevDao(this);
  late final settings = SettingDao(this);

  ScoreDb._(this._db, this.exec);

  /// Opens (creating if needed) the database file at [path] with [factory].
  static Future<ScoreDb> open(DatabaseFactory factory, String path) async {
    final db = await factory.openDatabase(path);
    try {
      final version = (await db.rawQuery('PRAGMA user_version')).first.values.first as int;
      if (version < schemaVersion) {
        await _upgrade(db);
      }
      await db.execute('PRAGMA foreign_keys = ON');
    } catch (_) {
      await db.close();
      rethrow;
    }
    return ScoreDb._(db, db);
  }

  /// Checks that the file at [path] is a Scorecard database, from this app
  /// or the Java one, that this version can use, and brings it up to date.
  /// Says what it holds. Throws [RuleError] if it can't be used.
  static Future<DataSummary> prepareImport(DatabaseFactory factory, String path) async {
    const notScorecard = "That file isn't a Scorecard database.";
    Database raw;
    try {
      raw = await factory.openDatabase(path, options: OpenDatabaseOptions(readOnly: true));
    } catch (_) {
      throw RuleError(notScorecard);
    }
    try {
      final tables = (await raw.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'"))
          .map((r) => r['name'] as String)
          .toSet();
      if (!tables.containsAll(['team', 'player', 'game'])) throw RuleError(notScorecard);
      final version = (await raw.rawQuery('PRAGMA user_version')).first.values.first as int;
      if (version > schemaVersion) {
        throw RuleError('That file was made by a newer version of Scorecard. Update this app to use it.');
      }
    } on RuleError {
      rethrow;
    } catch (_) {
      throw RuleError(notScorecard);
    } finally {
      await raw.close();
    }
    final db = await open(factory, path);
    try {
      return await db.summary();
    } finally {
      await db.close();
    }
  }

  /// How many games, teams and players there are.
  Future<DataSummary> summary() async {
    Future<int> count(String table) async =>
        (await exec.rawQuery('SELECT COUNT(*) FROM $table')).first.values.first as int;
    return (games: await count('game'), teams: await count('team'), players: await count('player'));
  }

  /// Opens a new empty database that lives only in memory, for testing.
  static Future<ScoreDb> openInMemory(DatabaseFactory factory) => open(factory, inMemoryDatabasePath);

  /// Creates missing tables and converts tables from older versions of the
  /// app. Must run before foreign keys are turned on.
  static Future<void> _upgrade(Database db) async {
    // Keeps a table rename from also repointing other tables' foreign keys
    // at the renamed table; they should keep referring to the new one.
    await db.execute('PRAGMA legacy_alter_table = ON');
    try {
      await db.transaction((st) async {
        // Before version 1, team and number were kept on the player; before
        // version 2, name and city were kept on the team. Move them into
        // their history tables, going back to the beginning.
        final oldPlayer = await _hasColumn(st, 'player', 'team_id');
        final oldTeam = await _hasColumn(st, 'team', 'name');
        if (oldPlayer) await st.execute('ALTER TABLE player RENAME TO player_v0');
        if (oldTeam) await st.execute('ALTER TABLE team RENAME TO team_v1');
        for (final sql in _schema) {
          await st.execute(sql);
        }
        if (oldTeam) {
          await st.execute('INSERT INTO team (id) SELECT id FROM team_v1');
          await st.execute('INSERT INTO team_era (team_id, name, city) SELECT id, name, city FROM team_v1');
        }
        if (oldPlayer) {
          await st.execute('INSERT INTO player (id, name) SELECT id, name FROM player_v0');
          await st.execute(
              'INSERT INTO player_stint (player_id, team_id, number) SELECT id, team_id, number FROM player_v0');
          await st.execute('DROP TABLE player_v0');
        }
        if (oldTeam) await st.execute('DROP TABLE team_v1');
        // Version 4 added the at-bat's row and column on the scorecard.
        if (!await _hasColumn(st, 'atbat', 'card_row')) {
          await st.execute('ALTER TABLE atbat ADD COLUMN card_row INTEGER NOT NULL DEFAULT 0');
          await st.execute('ALTER TABLE atbat ADD COLUMN card_column INTEGER NOT NULL DEFAULT 0');
        }
        // Version 5 added the batting team.
        if (!await _hasColumn(st, 'atbat', 'team_id')) {
          await st.execute('ALTER TABLE atbat ADD COLUMN team_id INTEGER REFERENCES team(id)');
        }
        // Version 6 added the fielding position the ball was played to.
        if (!await _hasColumn(st, 'play', 'field')) {
          await st.execute('ALTER TABLE play ADD COLUMN field INTEGER NOT NULL DEFAULT 0');
        }
        // Version 7 added the batter whose play moved a runner up.
        if (!await _hasColumn(st, 'play', 'advanced_by')) {
          await st.execute('ALTER TABLE play ADD COLUMN advanced_by INTEGER NOT NULL DEFAULT 0');
        }
        await st.execute('PRAGMA user_version = $schemaVersion');
      });
    } finally {
      await db.execute('PRAGMA legacy_alter_table = OFF');
    }
  }

  static Future<bool> _hasColumn(DatabaseExecutor st, String table, String column) async {
    final rows = await st.rawQuery('PRAGMA table_info($table)');
    return rows.any((r) => r['name'] == column);
  }

  /// Runs [work] in a single transaction: every change is saved if it
  /// finishes, and none are if it throws. Inside one already, it joins it.
  /// [work] must use the [ScoreDb] it is given, not this one.
  Future<T> inTransaction<T>(Future<T> Function(ScoreDb tx) work) {
    if (exec is Transaction) return work(this);
    return _db.transaction((txn) => work(ScoreDb._(_db, txn)));
  }

  Future<void> close() => _db.close();
}

int _int(Object? v) => v == null ? 0 : (v as num).toInt();
String _text(Object? v) => v == null ? '' : v as String;

/// A foreign key of 0 means "not set" and is stored as NULL.
Object? _fk(int id) => id == 0 ? null : id;

/// Reads and writes one data object type in its table. Subclasses list the
/// table's columns (other than id) and map objects to and from rows.
abstract class Dao<T> {
  final ScoreDb s;
  final String table;
  final List<String> columns;

  Dao(this.s, this.table, this.columns);

  DatabaseExecutor get _x => s.exec;

  /// The object's values, in column order.
  List<Object?> bind(T obj);

  /// Builds an object from a row, reading columns by name.
  T read(Map<String, Object?> row);

  int idOf(T obj);
  void setId(T obj, int id);

  /// Saves a new object and sets its id to the one the database assigned.
  Future<void> insert(T obj) async {
    final sql = 'INSERT INTO $table (${columns.join(', ')}) VALUES (${List.filled(columns.length, '?').join(', ')})';
    setId(obj, await _x.rawInsert(sql, bind(obj)));
  }

  /// Saves changes to an existing object. Returns false if its id isn't in the table.
  Future<bool> update(T obj) async {
    final sql = 'UPDATE $table SET ${columns.map((c) => '$c = ?').join(', ')} WHERE id = ?';
    return await _x.rawUpdate(sql, [...bind(obj), idOf(obj)]) > 0;
  }

  /// Inserts the object if its id is 0, otherwise updates it.
  Future<void> save(T obj) async {
    if (idOf(obj) == 0) {
      await insert(obj);
    } else {
      await update(obj);
    }
  }

  /// Deletes the row with this id. Returns false if there was none.
  Future<bool> delete(int id) async => await _x.rawDelete('DELETE FROM $table WHERE id = ?', [id]) > 0;

  Future<T?> findById(int id) async {
    final found = await findWhere('id = ?', [id]);
    return found.isEmpty ? null : found.first;
  }

  Future<List<T>> findAll() => findWhere('1 = 1');

  /// Returns the rows matching an SQL where clause, ordered by id.
  Future<List<T>> findWhere(String where, [List<Object?> params = const []]) async {
    final rows = await _x.rawQuery('SELECT id, ${columns.join(', ')} FROM $table WHERE $where ORDER BY id', params);
    return rows.map(read).toList();
  }
}

/// Reads and writes [Team]s, keeping a history of each team's name and city
/// as [TeamEra]s, so a team that moves or is renamed still shows its old name
/// and city in earlier games.
///
/// Methods that take a date return each team with the name and city it had
/// on that date. Methods without one use the current name and city.
class TeamDao {
  final ScoreDb s;
  TeamDao(this.s);

  /// Saves a new team with its name and city from [from] onward (or from
  /// the beginning if null), and sets its id.
  Future<void> insert(Team t, [DateTime? from]) => s.inTransaction((tx) async {
        t.id = await tx.exec.rawInsert('INSERT INTO team DEFAULT VALUES');
        await tx.teams._insertEra(t, from);
      });

  /// Changes the team's name and city from [from] onward. Games before then
  /// keep the old ones. Throws a [RuleError] if [from] is before the current
  /// name and city started.
  Future<void> update(Team t, DateTime from) => s.inTransaction((tx) async {
        final current = await tx.teams._currentEra(t.id);
        if (current.name == t.name && current.city == t.city) return;
        if (current.startDate != null && from.isBefore(current.startDate!)) {
          throw RuleError("The change can't take effect before ${dayText(current.startDate)}.");
        }
        if (from == current.startDate) {
          await tx.teams._setEra(current.id, t);
        } else {
          await tx.exec.rawUpdate('UPDATE team_era SET end_date = ? WHERE id = ?', [dayText(from), current.id]);
          await tx.teams._insertEra(t, from);
        }
      });

  /// Fixes a mistake in the team's current name and city. Unlike [update],
  /// this changes them for every date the current ones cover, including
  /// earlier games.
  Future<void> correct(Team t) async => _setEra((await _currentEra(t.id)).id, t);

  /// Erases a team and its history. Returns false if there was no such team.
  /// Fails if any player or game refers to the team.
  Future<bool> delete(int id) => s.inTransaction((tx) async {
        await tx.exec.rawDelete('DELETE FROM team_era WHERE team_id = ?', [id]);
        return await tx.exec.rawDelete('DELETE FROM team WHERE id = ?', [id]) > 0;
      });

  /// Returns the team with the name and city it had on [date], or its
  /// current ones if null. Before its first name and city, uses those.
  Future<Team?> findById(int id, [DateTime? date]) async {
    final era = Period.pick(await history(id), date);
    return era == null ? null : _toTeam(era);
  }

  /// Returns all teams with the names and cities they had on [date], or
  /// their current ones if null.
  Future<List<Team>> findAll([DateTime? date]) async {
    final byTeam = <int, List<TeamEra>>{};
    for (final era in await _eras('1 = 1')) {
      byTeam.putIfAbsent(era.teamId, () => []).add(era);
    }
    return [for (final history in byTeam.values) _toTeam(Period.pick(history, date)!)];
  }

  /// Returns every name and city the team has had, oldest first.
  Future<List<TeamEra>> history(int teamId) => _eras('team_id = ?', [teamId]);

  /// Returns matching eras grouped by team, each team's oldest first.
  Future<List<TeamEra>> _eras(String where, [List<Object?> params = const []]) async {
    // A null start date sorts before any date.
    final rows = await s.exec.rawQuery(
        'SELECT id, team_id, name, city, start_date, end_date FROM team_era WHERE $where'
        ' ORDER BY team_id, start_date IS NOT NULL, start_date, id',
        params);
    return [
      for (final r in rows)
        TeamEra()
          ..id = _int(r['id'])
          ..teamId = _int(r['team_id'])
          ..name = _text(r['name'])
          ..city = _text(r['city'])
          ..startDate = parseDay(r['start_date'] as String?)
          ..endDate = parseDay(r['end_date'] as String?)
    ];
  }

  Future<TeamEra> _currentEra(int teamId) async {
    final current = Period.pick(await history(teamId), null);
    if (current == null) throw RuleError('There is no team with id $teamId.');
    return current;
  }

  Future<void> _insertEra(Team t, DateTime? start) => s.exec.rawInsert(
      'INSERT INTO team_era (team_id, name, city, start_date) VALUES (?, ?, ?, ?)', [t.id, t.name, t.city, dayText(start)]);

  Future<void> _setEra(int eraId, Team t) =>
      s.exec.rawUpdate('UPDATE team_era SET name = ?, city = ? WHERE id = ?', [t.name, t.city, eraId]);

  static Team _toTeam(TeamEra era) => Team(id: era.teamId, name: era.name, city: era.city);
}

/// Reads and writes [Player]s, keeping a history of each player's team and
/// number as [PlayerStint]s. Players are never erased: removing one ends
/// their last stint, so earlier games still show them correctly.
///
/// Methods that take a date return each player with the team and number they
/// had on that date. Methods without one use the current team and number.
class PlayerDao {
  final ScoreDb s;
  PlayerDao(this.s);

  static const _select = '''SELECT p.id, p.name, p.removed, s.team_id, s.number
      FROM player p JOIN player_stint s ON s.player_id = p.id''';

  static const _covers = '''(s.start_date IS NULL OR s.start_date <= ?)
      AND (s.end_date IS NULL OR s.end_date > ?)''';

  /// Saves a new player, on their team and number from [from] onward, and
  /// sets the player's id.
  Future<void> insert(Player p, DateTime from) => s.inTransaction((tx) async {
        p.id = await tx.exec.rawInsert('INSERT INTO player (name, removed) VALUES (?, ?)', [p.name, dayText(p.removed)]);
        await tx.players._insertStint(p.id, p.teamId, p.number, from);
      });

  /// Saves changes to a player. A new team or number takes effect on [from];
  /// games before then keep the old ones. Throws a [RuleError] if the team
  /// or number changed and [from] is before the current one started, or the
  /// player has been removed.
  Future<void> update(Player p, DateTime from) => s.inTransaction((tx) async {
        await tx.exec.rawUpdate('UPDATE player SET name = ? WHERE id = ?', [p.name, p.id]);
        final current = await tx.players._currentStint(p.id);
        if (current != null && current.teamId == p.teamId && current.number == p.number) return;
        if (current == null) throw RuleError("A removed player's team and number can't be changed.");
        if (current.startDate != null && from.isBefore(current.startDate!)) {
          throw RuleError("The change can't take effect before ${dayText(current.startDate)}.");
        }
        if (from == current.startDate) {
          await tx.exec.rawUpdate(
              'UPDATE player_stint SET team_id = ?, number = ? WHERE id = ?', [_fk(p.teamId), p.number, current.id]);
        } else {
          await tx.players._endStint(current.id, from);
          await tx.players._insertStint(p.id, p.teamId, p.number, from);
        }
      });

  /// Removes a player as of [on]. They no longer appear in current lists, but
  /// still appear for dates before [on]. Throws a [RuleError] if [on] is
  /// before the player's current team and number started, or they were
  /// already removed.
  Future<void> remove(int playerId, DateTime on) => s.inTransaction((tx) async {
        final current = await tx.players._currentStint(playerId);
        if (current == null) throw RuleError('That player has already been removed.');
        if (current.startDate != null && on.isBefore(current.startDate!)) {
          throw RuleError("The player can't be removed before ${dayText(current.startDate)}.");
        }
        await tx.players._endStint(current.id, on);
        await tx.exec.rawUpdate('UPDATE player SET removed = ? WHERE id = ?', [dayText(on), playerId]);
      });

  /// Returns the player with the team and number they had on [date], or
  /// their current (or last) ones if null. If they weren't on a team that
  /// day, uses their nearest stint instead, so a player always shows up in a
  /// game they played in.
  Future<Player?> findById(int id, [DateTime? date]) async {
    final rows = await s.exec.rawQuery('SELECT name, removed FROM player WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    final p = Player(id: id, name: _text(rows.first['name']), removed: parseDay(rows.first['removed'] as String?));
    final stint = Period.pick(await history(id), date);
    if (stint != null) {
      p.teamId = stint.teamId;
      p.number = stint.number;
    }
    return p;
  }

  /// Returns all players who haven't been removed.
  Future<List<Player>> findCurrent() => _query('$_select WHERE p.removed IS NULL AND s.end_date IS NULL ORDER BY p.id');

  /// Returns the players who were on the team on [date], or are on it now if null.
  Future<List<Player>> findByTeam(int teamId, [DateTime? date]) {
    if (date == null) return _query('$_select WHERE s.end_date IS NULL AND s.team_id = ? ORDER BY p.id', [teamId]);
    final d = dayText(date);
    return _query('$_select WHERE $_covers AND s.team_id = ? ORDER BY p.id', [d, d, teamId]);
  }

  /// Returns every team and number the player has had, oldest first.
  Future<List<PlayerStint>> history(int playerId) async {
    final rows = await s.exec.rawQuery(
        'SELECT id, player_id, team_id, number, start_date, end_date FROM player_stint'
        ' WHERE player_id = ? ORDER BY start_date IS NOT NULL, start_date, id',
        [playerId]);
    return [
      for (final r in rows)
        PlayerStint()
          ..id = _int(r['id'])
          ..playerId = _int(r['player_id'])
          ..teamId = _int(r['team_id'])
          ..number = _int(r['number'])
          ..startDate = parseDay(r['start_date'] as String?)
          ..endDate = parseDay(r['end_date'] as String?)
    ];
  }

  /// Returns true if any player, current or past, has been on the team.
  Future<bool> hasPlayedFor(int teamId) async =>
      (await s.exec.rawQuery('SELECT 1 FROM player_stint WHERE team_id = ? LIMIT 1', [teamId])).isNotEmpty;

  Future<PlayerStint?> _currentStint(int playerId) async {
    for (final st in await history(playerId)) {
      if (st.endDate == null) return st;
    }
    return null;
  }

  Future<void> _insertStint(int playerId, int teamId, int number, DateTime? start) => s.exec.rawInsert(
      'INSERT INTO player_stint (player_id, team_id, number, start_date) VALUES (?, ?, ?, ?)',
      [playerId, _fk(teamId), number, dayText(start)]);

  Future<void> _endStint(int stintId, DateTime end) =>
      s.exec.rawUpdate('UPDATE player_stint SET end_date = ? WHERE id = ?', [dayText(end), stintId]);

  Future<List<Player>> _query(String sql, [List<Object?> params = const []]) async {
    final rows = await s.exec.rawQuery(sql, params);
    return [
      for (final r in rows)
        Player(
          id: _int(r['id']),
          name: _text(r['name']),
          removed: parseDay(r['removed'] as String?),
          teamId: _int(r['team_id']),
          number: _int(r['number']),
        )
    ];
  }
}

/// Reads and writes [Game]s.
class GameDao extends Dao<Game> {
  GameDao(ScoreDb s) : super(s, 'game', ['home_team_id', 'away_team_id', 'date', 'game_number']);

  /// Returns the games where the team played at home or away.
  Future<List<Game>> findByTeam(int teamId) => findWhere('home_team_id = ? OR away_team_id = ?', [teamId, teamId]);

  /// Returns the games played on [date].
  Future<List<Game>> findByDate(DateTime date) => findWhere('date = ?', [dayText(date)]);

  /// Returns the number of at-bats recorded for the game.
  Future<int> countAtbats(int gameId) async =>
      _int((await s.exec.rawQuery('SELECT COUNT(*) AS n FROM atbat WHERE game_id = ?', [gameId])).first['n']);

  /// Saves changes to a game. Throws a [RuleError] if the game has at-bats
  /// and its teams were changed.
  @override
  Future<bool> update(Game g) async {
    final stored = await findById(g.id);
    if (stored != null &&
        await countAtbats(g.id) > 0 &&
        (stored.homeTeamId != g.homeTeamId || stored.awayTeamId != g.awayTeamId)) {
      throw RuleError("The teams can't be changed once at-bats are recorded.");
    }
    return super.update(g);
  }

  /// Deletes the game along with its at-bats and their plays.
  @override
  Future<bool> delete(int id) => s.inTransaction((tx) async {
        await tx.exec.rawDelete('DELETE FROM play WHERE atbat_id IN (SELECT id FROM atbat WHERE game_id = ?)', [id]);
        await tx.exec.rawDelete('DELETE FROM atbat WHERE game_id = ?', [id]);
        return await tx.exec.rawDelete('DELETE FROM game WHERE id = ?', [id]) > 0;
      });

  @override
  List<Object?> bind(Game g) => [_fk(g.homeTeamId), _fk(g.awayTeamId), dayText(g.date), g.gameNumber];

  @override
  Game read(Map<String, Object?> r) => Game(
        id: _int(r['id']),
        homeTeamId: _int(r['home_team_id']),
        awayTeamId: _int(r['away_team_id']),
        date: parseDay(r['date'] as String?),
        gameNumber: _int(r['game_number']),
      );

  @override
  int idOf(Game g) => g.id;

  @override
  void setId(Game g, int id) => g.id = id;
}

/// Reads and writes [Atbat]s.
class AtbatDao extends Dao<Atbat> {
  AtbatDao(ScoreDb s)
      : super(s, 'atbat', [
          'game_id', 'batter_id', 'pitcher_id', 'pitches', 'balls', 'strikes', 'inning', //
          'batting_order', 'rbis', 'active', 'card_row', 'card_column', 'team_id',
        ]);

  Future<List<Atbat>> findByGame(int gameId) => findWhere('game_id = ?', [gameId]);

  Future<List<Atbat>> findByBatter(int playerId) => findWhere('batter_id = ?', [playerId]);

  Future<List<Atbat>> findByPitcher(int playerId) => findWhere('pitcher_id = ?', [playerId]);

  @override
  List<Object?> bind(Atbat a) => [
        _fk(a.gameId), _fk(a.batterId), _fk(a.pitcherId), a.pitches, a.balls, a.strikes, a.inning, //
        a.battingOrder, a.rbis, a.active ? 1 : 0, a.row, a.column, _fk(a.teamId),
      ];

  @override
  Atbat read(Map<String, Object?> r) => Atbat()
    ..id = _int(r['id'])
    ..gameId = _int(r['game_id'])
    ..batterId = _int(r['batter_id'])
    ..pitcherId = _int(r['pitcher_id'])
    ..pitches = _int(r['pitches'])
    ..balls = _int(r['balls'])
    ..strikes = _int(r['strikes'])
    ..inning = _int(r['inning'])
    ..battingOrder = _int(r['batting_order'])
    ..rbis = _int(r['rbis'])
    ..active = _int(r['active']) != 0
    ..row = _int(r['card_row'])
    ..column = _int(r['card_column'])
    ..teamId = _int(r['team_id']);

  @override
  int idOf(Atbat a) => a.id;

  @override
  void setId(Atbat a, int id) => a.id = id;
}

/// Reads and writes [Play]s.
class PlayDao extends Dao<Play> {
  PlayDao(ScoreDb s)
      : super(s, 'play',
            ['atbat_id', 'pitches', 'balls', 'strikes', 'abbrev_id', 'base', 'out', 'comment', 'field', 'advanced_by']);

  Future<List<Play>> findByAtbat(int atbatId) => findWhere('atbat_id = ?', [atbatId]);

  /// Returns the plays of every at-bat in the game, by at-bat id, each in order.
  Future<Map<int, List<Play>>> findByGame(int gameId) async {
    final plays = await findWhere('atbat_id IN (SELECT id FROM atbat WHERE game_id = ?)', [gameId]);
    final byAtbat = <int, List<Play>>{};
    for (final p in plays) {
      byAtbat.putIfAbsent(p.atbatId, () => []).add(p);
    }
    return byAtbat;
  }

  @override
  List<Object?> bind(Play p) =>
      [_fk(p.atbatId), p.pitches, p.balls, p.strikes, _fk(p.abbrevId), p.base, p.out, p.comment, p.field, p.advancedBy];

  @override
  Play read(Map<String, Object?> r) => Play()
    ..id = _int(r['id'])
    ..atbatId = _int(r['atbat_id'])
    ..pitches = _int(r['pitches'])
    ..balls = _int(r['balls'])
    ..strikes = _int(r['strikes'])
    ..abbrevId = _int(r['abbrev_id'])
    ..base = _int(r['base'])
    ..out = _int(r['out'])
    ..comment = r['comment'] as String?
    ..field = _int(r['field'])
    ..advancedBy = _int(r['advanced_by']);

  @override
  int idOf(Play p) => p.id;

  @override
  void setId(Play p, int id) => p.id = id;
}

/// Reads and writes [Abbrev]s.
class AbbrevDao extends Dao<Abbrev> {
  AbbrevDao(ScoreDb s) : super(s, 'abbrev', ['abbrev', 'description']);

  /// Looks up an abbreviation by its text, such as "K".
  Future<Abbrev?> findByAbbrev(String abbrev) async {
    final found = await findWhere('abbrev = ?', [abbrev]);
    return found.isEmpty ? null : found.first;
  }

  /// Returns the number of plays that use the abbreviation.
  Future<int> countPlays(int abbrevId) async =>
      _int((await s.exec.rawQuery('SELECT COUNT(*) AS n FROM play WHERE abbrev_id = ?', [abbrevId])).first['n']);

  @override
  List<Object?> bind(Abbrev a) => [a.abbrev, a.description];

  @override
  Abbrev read(Map<String, Object?> r) =>
      Abbrev(id: _int(r['id']), abbrev: _text(r['abbrev']), description: _text(r['description']));

  @override
  int idOf(Abbrev a) => a.id;

  @override
  void setId(Abbrev a, int id) => a.id = id;
}

/// Reads and writes app settings stored in the database, such as the last open game.
class SettingDao {
  /// The id of the game that was open when the app last ran.
  static const lastGameId = 'last_game_id';

  final ScoreDb s;
  SettingDao(this.s);

  Future<String?> get(String key) async {
    final rows = await s.exec.rawQuery('SELECT value FROM setting WHERE key = ?', [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> set(String key, String value) => s.exec.rawInsert(
      'INSERT INTO setting (key, value) VALUES (?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value',
      [key, value]);

  Future<void> remove(String key) => s.exec.rawDelete('DELETE FROM setting WHERE key = ?', [key]);
}
