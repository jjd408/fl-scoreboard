import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:scorecard/data/bundled.dart';
import 'package:scorecard/data/database.dart';
import 'package:scorecard/data/day.dart';
import 'package:scorecard/data/models.dart';
import 'package:scorecard/data/stats.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<ScoreDb> memDb() => ScoreDb.openInMemory(databaseFactoryFfi);

void main() {
  sqfliteFfiInit();

  group('dates', () {
    test('parse and format', () {
      expect(parseDay('2026-10-24'), day(2026, 10, 24));
      expect(dayText(day(2026, 1, 5)), '2026-01-05');
      expect(parseDay('2026-02-30'), isNull);
      expect(parseDay('26-1-5'), isNull);
      expect(parseDay(null), isNull);
    });
  });

  group('Period.pick', () {
    TeamEra era(DateTime? from, DateTime? to) => TeamEra()
      ..startDate = from
      ..endDate = to;
    final a = era(null, day(2020, 1, 1));
    final b = era(day(2020, 1, 1), null);

    test('picks the covering period, or the latest for null', () {
      expect(Period.pick([a, b], day(2019, 6, 1)), same(a));
      expect(Period.pick([a, b], day(2020, 1, 1)), same(b));
      expect(Period.pick([a, b], null), same(b));
      expect(Period.pick(<TeamEra>[], null), isNull);
    });

    test('falls back to the last before, else the first', () {
      final x = era(day(2010, 1, 1), day(2011, 1, 1));
      final y = era(day(2015, 1, 1), day(2016, 1, 1));
      expect(Period.pick([x, y], day(2012, 1, 1)), same(x));
      expect(Period.pick([x, y], day(2000, 1, 1)), same(x));
      expect(Period.pick([x, y], day(2020, 1, 1)), same(y));
    });
  });

  group('Stats', () {
    const abbrevs = {1: '1B', 2: '2B', 3: 'HR', 4: 'BB', 5: 'K', 6: 'SB', 7: 'SAC', 8: 'G', 9: 'FC'};
    List<Play> plays(List<List<int>> specs) => [
          for (final s in specs)
            Play()
              ..abbrevId = s[0]
              ..base = s[1]
              ..out = s[2]
        ];
    Atbat atbat(int pitches, int rbis) => Atbat()
      ..pitches = pitches
      ..rbis = rbis;

    test('single, steal and score', () {
      final ps = plays([
        [1, 1, 0],
        [6, 2, 0],
        [0, 4, 0]
      ]);
      final b = Stats.batting(atbat(4, 0), ps, abbrevs);
      expect([b.atBats, b.hits, b.doubles, b.stolenBases, b.runs], [1, 1, 0, 1, 1]);
      final p = Stats.pitching(atbat(4, 0), ps, abbrevs);
      expect([p.hits, p.runs, p.outs, p.pitches], [1, 1, 0, 4]);
    });

    test('errors count every play scored E', () {
      expect(
          Stats.errors(
              plays([
                [10, 1, 0],
                [10, 2, 0]
              ]),
              {1: '1B', 10: 'e'}),
          2);
      expect(Stats.errors([], abbrevs), 0);
    });

    test('walks and sacrifices are not at-bats', () {
      expect(
          Stats.batting(
                  atbat(5, 0),
                  plays([
                    [4, 1, 0]
                  ]),
                  abbrevs)
              .atBats,
          0);
      expect(
          Stats.batting(
                  atbat(2, 1),
                  plays([
                    [7, 0, 1]
                  ]),
                  abbrevs)
              .atBats,
          0);
    });

    test('walked then forced out is an out and no run', () {
      final fc = Stats.pitching(
          atbat(5, 0),
          plays([
            [4, 1, 0],
            [9, 2, 2]
          ]),
          abbrevs);
      expect([fc.walks, fc.outs, fc.runs], [1, 1, 0]);
    });

    test('innings show thirds; out at second means safe at first', () {
      expect((Pitching()..outs = 17).innings(), '5.2');
      expect(
          Stats.basesReached(plays([
            [1, 2, 1]
          ])),
          1);
      expect(
          Stats.basesReached(plays([
            [8, 1, 1]
          ])),
          0);
      expect(
          Stats.basesReached(plays([
            [3, 4, 0]
          ])),
          4);
    });
  });

  group('TeamDao', () {
    test('a move keeps the old name for earlier dates', () async {
      final db = await memDb();
      final t = Team(name: 'Athletics', city: 'Oakland');
      await db.teams.insert(t);
      t.city = 'Sacramento';
      await db.teams.update(t, day(2025, 1, 1));
      expect((await db.teams.findById(t.id, day(2024, 8, 17)))!.city, 'Oakland');
      expect((await db.teams.findById(t.id))!.city, 'Sacramento');
      expect((await db.teams.findAll()).single.city, 'Sacramento');
      expect((await db.teams.findAll(day(2020, 1, 1))).single.city, 'Oakland');
      await expectLater(db.teams.update(t..city = 'Las Vegas', day(2024, 1, 1)), throwsA(isA<RuleError>()));
      await db.close();
    });

    test('correct changes every date', () async {
      final db = await memDb();
      final t = Team(name: 'Gaints', city: 'San Francisco');
      await db.teams.insert(t);
      await db.teams.correct(t..name = 'Giants');
      expect((await db.teams.findById(t.id, day(1990, 1, 1)))!.name, 'Giants');
      expect((await db.teams.history(t.id)).length, 1);
      await db.close();
    });

    test('MLB teams are added once', () async {
      final db = await memDb();
      expect(await addMissingMlbTeams(db), 30);
      expect(await addMissingMlbTeams(db), 0);
      final guardians = (await db.teams.findAll()).firstWhere((t) => t.name == 'Guardians');
      expect((await db.teams.findById(guardians.id, day(2020, 1, 1)))!.name, 'Indians');
      await db.close();
    });
  });

  group('PlayerDao', () {
    test('a trade keeps the old team for earlier games', () async {
      final db = await memDb();
      final a = Team(name: 'A'), b = Team(name: 'B');
      await db.teams.insert(a);
      await db.teams.insert(b);
      final p = Player(name: 'Joe Smith', number: 7, teamId: a.id);
      await db.players.insert(p, day(2024, 1, 1));
      await db.players.update(p..teamId = b.id, day(2025, 6, 1));
      expect((await db.players.findById(p.id, day(2025, 1, 1)))!.teamId, a.id);
      expect((await db.players.findById(p.id))!.teamId, b.id);
      expect((await db.players.findByTeam(a.id, day(2025, 1, 1))).single.id, p.id);
      expect(await db.players.findByTeam(a.id), isEmpty);
      expect(await db.players.hasPlayedFor(a.id), isTrue);

      await db.players.remove(p.id, day(2026, 1, 1));
      expect(await db.players.findCurrent(), isEmpty);
      expect((await db.players.findById(p.id, day(2025, 7, 1)))!.teamId, b.id);
      await expectLater(db.players.remove(p.id, day(2026, 2, 1)), throwsA(isA<RuleError>()));
      await db.close();
    });
  });

  group('GameDao', () {
    test('teams lock once at-bats exist; delete removes at-bats and plays', () async {
      final db = await memDb();
      final a = Team(name: 'A'), b = Team(name: 'B'), c = Team(name: 'C');
      for (final t in [a, b, c]) {
        await db.teams.insert(t);
      }
      final g = Game(homeTeamId: a.id, awayTeamId: b.id, date: day(2026, 7, 4), gameNumber: 1);
      await db.games.insert(g);
      final ab = Atbat()
        ..gameId = g.id
        ..teamId = a.id
        ..active = true;
      await db.atbats.insert(ab);
      await db.plays.insert(Play()
        ..atbatId = ab.id
        ..base = 1);
      expect(await db.games.countAtbats(g.id), 1);
      expect((await db.plays.findByGame(g.id))[ab.id]!.single.base, 1);
      await expectLater(db.games.update(g..homeTeamId = c.id), throwsA(isA<RuleError>()));
      g.homeTeamId = a.id;
      expect(await db.games.update(g..gameNumber = 2), isTrue);

      expect(await db.games.delete(g.id), isTrue);
      expect(await db.atbats.findAll(), isEmpty);
      expect(await db.plays.findAll(), isEmpty);
      await db.close();
    });
  });

  test('settings and abbrevs', () async {
    final db = await memDb();
    await db.settings.set(SettingDao.lastGameId, '3');
    await db.settings.set(SettingDao.lastGameId, '4');
    expect(await db.settings.get(SettingDao.lastGameId), '4');
    await db.settings.remove(SettingDao.lastGameId);
    expect(await db.settings.get(SettingDao.lastGameId), isNull);

    expect(await addMissingStandardAbbrevs(db), 30);
    expect(await addMissingStandardAbbrevs(db), 0);
    expect((await db.abbrevs.findByAbbrev('FC'))!.description, "Fielder's choice");
    await db.close();
  });

  test('upgrades a version 0 database, moving team and number into history', () async {
    final dir = await Directory.systemTemp.createTemp('scorecard_test');
    final path = '${dir.path}/old.db';
    final raw = await databaseFactoryFfi.openDatabase(path);
    await raw.execute('CREATE TABLE team (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, city TEXT)');
    await raw.execute(
        'CREATE TABLE player (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, team_id INTEGER, number INTEGER)');
    await raw.execute("INSERT INTO team (name, city) VALUES ('Giants', 'San Francisco')");
    await raw.execute("INSERT INTO player (name, team_id, number) VALUES ('Willie', 1, 24)");
    await raw.close();
    final db = await ScoreDb.open(databaseFactoryFfi, path);
    expect((await db.teams.findById(1))!.city, 'San Francisco');
    final p = (await db.players.findById(1))!;
    expect([p.name, p.teamId, p.number], ['Willie', 1, 24]);
    await db.close();
    await dir.delete(recursive: true);
  });

  group('checking a file to import', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('scorecard_import'));
    tearDown(() => dir.delete(recursive: true));

    Future<Object?> problem(String path) async {
      try {
        await ScoreDb.prepareImport(databaseFactoryFfi, path);
        return null;
      } on RuleError catch (e) {
        return e.message;
      }
    }

    test('says what a Scorecard database holds', () async {
      final path = '${dir.path}/good.db';
      final db = await ScoreDb.open(databaseFactoryFfi, path);
      await addMissingMlbTeams(db);
      await db.close();
      final s = await ScoreDb.prepareImport(databaseFactoryFfi, path);
      expect([s.games, s.players], [0, 0]);
      expect(s.teams, greaterThan(25));
    });

    test('brings an old Java database up to date', () async {
      final path = '${dir.path}/old.db';
      final raw = await databaseFactoryFfi.openDatabase(path);
      await raw.execute('CREATE TABLE team (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, city TEXT)');
      await raw.execute(
          'CREATE TABLE player (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, team_id INTEGER, number INTEGER)');
      await raw.execute('CREATE TABLE game (id INTEGER PRIMARY KEY AUTOINCREMENT, game_date TEXT, '
          'home_team_id INTEGER, away_team_id INTEGER)');
      await raw.execute("INSERT INTO player (name, team_id, number) VALUES ('Willie', NULL, 24)");
      await raw.close();
      final s = await ScoreDb.prepareImport(databaseFactoryFfi, path);
      expect([s.games, s.teams, s.players], [0, 0, 1]);
      final raw2 = await databaseFactoryFfi.openDatabase(path);
      expect((await raw2.rawQuery('PRAGMA user_version')).first.values.first, ScoreDb.schemaVersion);
      await raw2.close();
    });

    test('turns away other files', () async {
      final text = File('${dir.path}/notes.db')..writeAsStringSync('not a database at all, just some text ' * 50);
      expect(await problem(text.path), "That file isn't a Scorecard database.");

      final other = '${dir.path}/other.db';
      final raw = await databaseFactoryFfi.openDatabase(other);
      await raw.execute('CREATE TABLE recipe (id INTEGER PRIMARY KEY, name TEXT)');
      await raw.close();
      expect(await problem(other), "That file isn't a Scorecard database.");

      final newer = '${dir.path}/newer.db';
      final db = await ScoreDb.open(databaseFactoryFfi, newer);
      await db.close();
      final raw2 = await databaseFactoryFfi.openDatabase(newer);
      await raw2.execute('PRAGMA user_version = ${ScoreDb.schemaVersion + 1}');
      await raw2.close();
      expect(await problem(newer), contains('newer version'));
    });
  });
}
