import 'package:material_ui/material_ui.dart';

import '../data/bundled.dart';
import '../data/database.dart';
import '../data/day.dart';
import '../data/models.dart';
import '../data/stats.dart';
import 'common.dart';
import 'forms.dart';
import 'help.dart';
import 'list_dialog.dart';
import 'names.dart';

Future<void> _show(BuildContext context, Widget dialog) => showDialog<void>(context: context, builder: (_) => dialog);

/// Lists all teams with their current names and cities, with buttons to add,
/// delete and edit them, and to add the MLB teams. A team that moves or is
/// renamed keeps its old name and city for earlier games.
Future<void> showTeams(BuildContext context, ScoreDb db) => _show(
      context,
      ListDialog<Team>(
        title: 'Teams',
        help: HelpTopic.teams,
        columns: const ['Name', 'City'],
        flex: const [1, 1],
        load: () => db.teams.findAll(),
        cells: (t) => [t.name, t.city],
        idOf: (t) => t.id,
        onNew: (context) async {
          final team = Team();
          if (await editTeam(context, 'New Team', team, const []) == null || !context.mounted) return null;
          await attempt(context, 'New Team', 'Could not save the team.', () => db.teams.insert(team));
          return team.id;
        },
        onEdit: (context, team) async {
          await attempt(context, 'Edit Team', 'Could not save the team.', () async {
            final history = await db.teams.history(team.id);
            if (!context.mounted) return;
            final edit = await editTeam(context, 'Edit Team', team, history);
            if (edit == null) return;
            if (edit.correction) {
              await db.teams.correct(team);
            } else {
              await db.teams.update(team, edit.effective!);
            }
          });
        },
        onDelete: (context, team) async {
          if (!await confirm(context, 'Delete Team', 'Delete the team "${team.name}"?', yes: 'Yes', no: 'No') ||
              !context.mounted) {
            return;
          }
          await attempt(context, 'Delete Team', 'Could not delete the team.', () async {
            if (await db.players.hasPlayedFor(team.id) || (await db.games.findByTeam(team.id)).isNotEmpty) {
              throw RuleError('"${team.name}" has players or games, so it can\'t be deleted.');
            }
            await db.teams.delete(team.id);
          });
        },
        actions: [
          ListAction('Add MLB Teams', (context, _) async {
            if (!await confirm(context, 'Add MLB Teams', 'Add all 30 MLB teams? Teams already in the list are skipped.') ||
                !context.mounted) {
              return null;
            }
            await attempt(context, 'Add MLB Teams', 'Could not add the MLB teams.', () async {
              final added = await addMissingMlbTeams(db);
              if (!context.mounted) return;
              await showInfo(
                  context,
                  'Add MLB Teams',
                  switch (added) {
                    0 => 'All MLB teams are already in the list.',
                    1 => 'Added 1 team.',
                    _ => 'Added $added teams.',
                  });
            });
            return null;
          }),
        ],
      ),
    );

/// Lists the current players, with buttons to add, remove and edit them.
/// Players are never erased: Delete removes them as of a date, so they still
/// appear in games played before then.
Future<void> showPlayers(BuildContext context, ScoreDb db) {
  var teams = <Team>[];
  final teamNames = <int, String>{};
  return _show(
    context,
    ListDialog<Player>(
      title: 'Players',
      help: HelpTopic.players,
      columns: const ['Name', 'Number', 'Team'],
      flex: const [3, 1, 2],
      load: () async {
        teams = await db.teams.findAll();
        teamNames
          ..clear()
          ..addAll({for (final t in teams) t.id: t.name});
        return db.players.findCurrent();
      },
      cells: (p) => [p.name, p.number, teamNames[p.teamId] ?? ''],
      idOf: (p) => p.id,
      onNew: (context) async {
        final player = Player();
        final from = await editPlayer(context, 'New Player', player, teams, isNew: true);
        if (from == null || !context.mounted) return null;
        await attempt(context, 'New Player', 'Could not save the player.', () => db.players.insert(player, from));
        return player.id;
      },
      onEdit: (context, player) async {
        final from = await editPlayer(context, 'Edit Player', player, teams, isNew: false);
        if (from == null || !context.mounted) return;
        await attempt(context, 'Edit Player', 'Could not save the player.', () => db.players.update(player, from));
      },
      onDelete: (context, player) async {
        final date = TextEditingController(text: showDay(today()));
        final ok = await confirm(context, 'Delete Player',
            'Remove "${player.name}"?\nThey will still appear in games played before this date.',
            extra: Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('Remove as of: '),
              DateField(controller: date),
            ]));
        if (!ok || !context.mounted) return;
        final on = await readDate(context, date, 'Delete Player');
        if (on == null || !context.mounted) return;
        await attempt(context, 'Delete Player', 'Could not remove the player.', () => db.players.remove(player.id, on));
      },
    ),
  );
}

/// Lists all games, newest first, with buttons to add, delete, edit and open
/// them. A newly entered game is opened right away. Teams are shown with the
/// names and cities they had on the game date. [open] opens a game in the
/// main window.
Future<void> showGames(BuildContext context, ScoreDb db, Future<void> Function(Game game) open) {
  // Each team's name and city history, for showing teams as of a game's date.
  final teamHistory = <int, List<TeamEra>>{};
  String teamName(int teamId, DateTime? date) {
    final era = Period.pick(teamHistory[teamId] ?? const <TeamEra>[], date);
    return era == null ? '' : Names.team(era.city, era.name);
  }

  Future<void> openAndClose(BuildContext context, Game game) async {
    Navigator.pop(context);
    await open(game);
  }

  return _show(
    context,
    ListDialog<Game>(
      title: 'Games',
      help: HelpTopic.games,
      columns: const ['Date', 'Game', 'Away', 'Home'],
      flex: const [2, 1, 4, 4],
      size: const Size(760, 420),
      load: () async {
        teamHistory.clear();
        for (final t in await db.teams.findAll()) {
          teamHistory[t.id] = await db.teams.history(t.id);
        }
        final games = await db.games.findAll();
        games.sort((a, b) {
          if (a.date != b.date) {
            if (a.date == null) return 1;
            if (b.date == null) return -1;
            return b.date!.compareTo(a.date!);
          }
          return a.gameNumber - b.gameNumber;
        });
        return games;
      },
      cells: (g) => [g.date, g.gameNumber, teamName(g.awayTeamId, g.date), teamName(g.homeTeamId, g.date)],
      idOf: (g) => g.id,
      onNew: (context) async {
        final game = Game(date: today(), gameNumber: 1);
        if (!await editGame(context, 'New Game', game, db) || !context.mounted) return null;
        if (await attempt(context, 'New Game', 'Could not save the game.', () => db.games.insert(game)) &&
            context.mounted) {
          await openAndClose(context, game);
        }
        return null;
      },
      onEdit: (context, game) async {
        if (!await editGame(context, 'Edit Game', game, db) || !context.mounted) return;
        await attempt(context, 'Edit Game', 'Could not save the game.', () => db.games.update(game));
      },
      onDelete: (context, game) async {
        var description =
            Names.game(teamName(game.awayTeamId, game.date), teamName(game.homeTeamId, game.date), game.date, game.gameNumber);
        int atbats;
        try {
          atbats = await db.games.countAtbats(game.id);
        } catch (e) {
          if (context.mounted) await showError(context, "Could not check the game's at-bats.", e);
          return;
        }
        if (atbats > 0) {
          description += '\nThis also deletes its $atbats ${atbats == 1 ? 'at-bat' : 'at-bats'} and their plays.';
        }
        if (!context.mounted ||
            !await confirm(context, 'Delete Game', 'Delete the game $description?', yes: 'Yes', no: 'No') ||
            !context.mounted) {
          return;
        }
        await attempt(context, 'Delete Game', 'Could not delete the game.', () => db.games.delete(game.id));
      },
      actions: [
        ListAction('Open', needsSelection: true, (context, game) async {
          if (game != null) await openAndClose(context, game);
          return null;
        }),
      ],
    ),
  );
}

/// Lists the scoring abbreviations, with buttons to add, delete and edit
/// them, and to add the standard ones.
Future<void> showAbbrevs(BuildContext context, ScoreDb db) {
  Future<int?> save(BuildContext context, Abbrev abbrev) async {
    await attempt(context, 'Abbrev', 'Could not save the abbreviation.', () => db.abbrevs.save(abbrev));
    return abbrev.id;
  }

  return _show(
    context,
    ListDialog<Abbrev>(
      title: 'Abbrevs',
      help: HelpTopic.abbrevs,
      columns: const ['Abbrev', 'Description'],
      flex: const [1, 4],
      size: const Size(620, 440),
      load: () => db.abbrevs.findAll(),
      cells: (a) => [a.abbrev, a.description],
      idOf: (a) => a.id,
      onNew: (context) async {
        final abbrev = Abbrev();
        if (!await editAbbrev(context, 'New Abbrev', abbrev, db) || !context.mounted) return null;
        return save(context, abbrev);
      },
      onEdit: (context, abbrev) async {
        if (await editAbbrev(context, 'Edit Abbrev', abbrev, db) && context.mounted) await save(context, abbrev);
      },
      onDelete: (context, abbrev) async {
        int plays;
        try {
          plays = await db.abbrevs.countPlays(abbrev.id);
        } catch (e) {
          if (context.mounted) await showError(context, 'Could not check where the abbreviation is used.', e);
          return;
        }
        if (!context.mounted) return;
        if (plays > 0) {
          await showInfo(context, 'Delete Abbrev',
              '"${abbrev.abbrev}" is used by $plays ${plays == 1 ? 'play' : 'plays'}, so it can\'t be deleted.');
          return;
        }
        if (!await confirm(context, 'Delete Abbrev', 'Delete the abbreviation "${abbrev.abbrev}"?',
                yes: 'Yes', no: 'No') ||
            !context.mounted) {
          return;
        }
        await attempt(context, 'Delete Abbrev', 'Could not delete the abbreviation.', () => db.abbrevs.delete(abbrev.id));
      },
      actions: [
        ListAction('Add Standard Abbrevs', (context, _) async {
          if (!await confirm(context, 'Add Standard Abbrevs',
                  'Add the standard scoring abbreviations? Ones already in the list are skipped.') ||
              !context.mounted) {
            return null;
          }
          await attempt(context, 'Add Standard Abbrevs', 'Could not add the standard abbreviations.', () async {
            final added = await addMissingStandardAbbrevs(db);
            if (!context.mounted) return;
            await showInfo(
                context,
                'Add Standard Abbrevs',
                switch (added) {
                  0 => 'All the standard abbreviations are already in the list.',
                  1 => 'Added 1 abbreviation.',
                  _ => 'Added $added abbreviations.',
                });
          });
          return null;
        }),
      ],
    ),
  );
}

/// Lists an at-bat's plays in the order they happened, with buttons to add,
/// delete and edit them. The first is usually the batter's own result; the
/// rest move the batter around the bases as a runner, such as a stolen base
/// or being forced out at second. [lineup] names the batter in each
/// batting-order spot, as [editPlay] takes it.
Future<void> showPlays(BuildContext context, ScoreDb db, Atbat atbat, List<String> lineup) {
  const bases = ['', '1st', '2nd', '3rd', 'Home'];
  var abbrevs = <Abbrev>[];
  final abbrevsById = <int, Abbrev>{};
  var plays = <Play>[];

  /// The play as scored, with the fielder it was hit to, and its abbreviation's description: "F 8 – Flyout".
  String playText(Play p) {
    final ab = abbrevsById[p.abbrevId];
    var text = Names.play(ab?.abbrev, p.field);
    if (ab != null && ab.description.trim().isNotEmpty) text += ' – ${ab.description}';
    return text;
  }

  return _show(
    context,
    ListDialog<Play>(
      title: 'Plays',
      help: HelpTopic.plays,
      columns: const ['#', 'Play', 'Base', 'Out', 'By #', 'Comment'],
      flex: const [1, 6, 2, 1, 2, 7],
      size: const Size(760, 340),
      load: () async {
        abbrevs = await db.abbrevs.findAll();
        abbrevsById
          ..clear()
          ..addAll({for (final a in abbrevs) a.id: a});
        plays = await db.plays.findByAtbat(atbat.id);
        return [...plays];
      },
      cells: (p) => [
        plays.indexWhere((x) => x.id == p.id) + 1,
        playText(p),
        bases[p.base.clamp(0, 4)],
        p.out == 0 ? '' : '${p.out}',
        p.advancedBy == 0 ? '' : '${p.advancedBy}',
        p.comment ?? '',
      ],
      idOf: (p) => p.id,
      // A new play moves the runner from the furthest base they've reached to the next.
      onNew: (context) async {
        final play = Play()
          ..atbatId = atbat.id
          ..base = (Stats.basesReached(plays) + 1).clamp(0, 4);
        if (!await editPlay(context, 'New Play', play, abbrevs, lineup) || !context.mounted) return null;
        await attempt(context, 'New Play', 'Could not save the play.', () => db.plays.insert(play));
        return play.id;
      },
      onEdit: (context, play) async {
        if (!await editPlay(context, 'Edit Play', play, abbrevs, lineup) || !context.mounted) return;
        await attempt(context, 'Edit Play', 'Could not save the play.', () => db.plays.update(play));
      },
      onDelete: (context, play) async {
        final n = plays.indexWhere((x) => x.id == play.id) + 1;
        if (!await confirm(context, 'Delete Play', 'Delete play #$n?') || !context.mounted) return;
        await attempt(context, 'Delete Play', 'Could not delete the play.', () => db.plays.delete(play.id));
      },
    ),
  );
}
