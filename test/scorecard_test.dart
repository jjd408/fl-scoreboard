import 'package:flutter_test/flutter_test.dart';
import 'dart:ui' show Size;
import 'package:scorecard/data/bundled.dart';
import 'package:scorecard/data/database.dart';
import 'package:scorecard/data/day.dart';
import 'package:scorecard/data/models.dart';
import 'package:scorecard/main.dart';
import 'package:scorecard/ui/atbat_cell.dart';
import 'package:scorecard/ui/scorecard_model.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A database with two teams, a player on each, the standard abbrevs and a game.
Future<(ScoreDb, Game, Player, Player)> setUp() async {
  final db = await ScoreDb.openInMemory(databaseFactoryFfi);
  final home = Team(name: 'Giants', city: 'San Francisco'), away = Team(name: 'Athletics', city: 'Oakland');
  await db.teams.insert(home);
  await db.teams.insert(away);
  final batter = Player(name: 'Joe Smith', number: 7, teamId: home.id);
  final pitcher = Player(name: 'Pat Arm', number: 40, teamId: away.id);
  await db.players.insert(batter, day(2024, 1, 1));
  await db.players.insert(pitcher, day(2024, 1, 1));
  await addMissingStandardAbbrevs(db);
  final game = Game(homeTeamId: home.id, awayTeamId: away.id, date: day(2024, 8, 17), gameNumber: 1);
  await db.games.insert(game);
  return (db, game, batter, pitcher);
}

void main() {
  sqfliteFfiInit();

  test('scoring an at-bat saves it, autofills the next one, and counts the stats', () async {
    final (db, game, batter, pitcher) = await setUp();
    final model = ScorecardModel(db);
    await model.openGame(game);
    expect(model.gameTitle, 'Oakland Athletics at San Francisco Giants, 2024-08-17');

    await model.toggleActive(true, 0, 0);
    await model.setPlayer(true, 0, 0, batter: true, player: batter);
    await model.setPlayer(true, 0, 0, batter: false, player: pitcher);
    await model.step(true, 0, 0, Field.balls, 1);
    await model.step(true, 0, 0, Field.strikes, 1);
    await model.step(true, 0, 0, Field.strikes, -1);
    final a = model.homeGrid.at(0, 0)!;
    expect([a.balls, a.strikes, a.pitches, a.inning, a.battingOrder], [1, 0, 1, 1, 1]);

    final hr = (await db.abbrevs.findByAbbrev('HR'))!;
    await db.plays.insert(Play()
      ..atbatId = a.id
      ..abbrevId = hr.id
      ..base = 4
      ..field = 8);
    await model.step(true, 0, 0, Field.rbis, 1);
    await model.reloadPlays(a);

    // Spot 1 comes up again next inning: the batter and pitcher carry over.
    await model.toggleActive(true, 0, 1);
    final next = model.homeGrid.at(0, 1)!;
    expect([next.batterId, next.pitcherId, next.inning], [batter.id, pitcher.id, 2]);

    final b = model.batting(true);
    expect(b.single.name, 'Joe Smith');
    expect([b.single.stats.plateAppearances, b.single.stats.hits, b.single.stats.homeRuns, b.single.stats.rbis],
        [2, 1, 1, 1]);
    expect(model.pitching(true).single.name, 'Pat Arm');
    expect(model.line(true), (runs: 1, hits: 1, errors: 0));

    // Everything was saved: a fresh model reopens the game as it was.
    final again = ScorecardModel(db);
    await again.reopenLastGame();
    expect(again.homeGrid.activeAtbats().length, 2);
    expect(again.line(true)!.runs, 1);
    await db.close();
  });

  testWidgets('the main window shows the open game and its grid', (tester) async {
    final (db, game, _, _) = await tester.runAsync(setUp) as (ScoreDb, Game, Player, Player);
    await tester.runAsync(() => db.settings.set(SettingDao.lastGameId, '${game.id}'));
    // An active at-bat in row 1, column 2.
    await tester.runAsync(() async {
      final model = ScorecardModel(db);
      await model.openGame(game);
      await model.toggleActive(true, 0, 1);
    });
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    await tester.pumpWidget(ScorecardApp(db: db));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(find.text('Oakland Athletics at San Francisco Giants, 2024-08-17'), findsOneWidget);
    expect(find.text('Teams'), findsOneWidget);
    expect(find.text('Batting – San Francisco Giants'), findsOneWidget);

    // Clicking a cell pops it out for editing, without changing it.
    await tester.tap(find.byType(AtbatCell).first);
    await tester.pumpAndSettle();
    expect(find.text('San Francisco Giants – row 1, column 1'), findsOneWidget);
    expect((await tester.runAsync(() => db.atbats.findAll()))!.length, 1);
    await tester.tap(find.byTooltip('Close (Esc)'));
    await tester.pumpAndSettle();
    expect(find.text('San Francisco Giants – row 1, column 1'), findsNothing);

    // So does clicking the diamond of an active at-bat, where its plays' tooltip is.
    final active = find.byWidgetPredicate((w) => w is AtbatCell && w.active);
    await tester.tapAt(tester.getTopLeft(active) + CellGeometry.of(null).diamond().c);
    await tester.pumpAndSettle();
    expect(find.text('San Francisco Giants – row 1, column 2'), findsOneWidget);
    await tester.runAsync(db.close);
  });
}
