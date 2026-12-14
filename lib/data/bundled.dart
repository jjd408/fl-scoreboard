/// Data that comes with the app: the MLB teams and the standard scoring
/// abbreviations, which the Teams and Abbrevs dialogs can add in one step.
library;

import 'database.dart';
import 'day.dart';
import 'models.dart';

/// The MLB teams. Rows with the same key are one team's history, oldest
/// first. An empty "from" means the name and city go back to the beginning;
/// a date is when that name and city took effect.
const mlbTeamsCsv = '''
# key,name,city,from
# American League East
BAL,Orioles,Baltimore,
BOS,Red Sox,Boston,
NYY,Yankees,New York,
TB,Devil Rays,Tampa Bay,
TB,Rays,Tampa Bay,2007-11-08
TOR,Blue Jays,Toronto,
# American League Central
CWS,White Sox,Chicago,
CLE,Indians,Cleveland,
CLE,Guardians,Cleveland,2021-11-19
DET,Tigers,Detroit,
KC,Royals,Kansas City,
MIN,Twins,Minnesota,
# American League West
HOU,Astros,Houston,
LAA,Angels,Los Angeles,
ATH,Athletics,Oakland,
ATH,Athletics,Sacramento,2025-01-01
SEA,Mariners,Seattle,
TEX,Rangers,Texas,
# National League East
ATL,Braves,Atlanta,
MIA,Marlins,Florida,
MIA,Marlins,Miami,2011-11-11
NYM,Mets,New York,
PHI,Phillies,Philadelphia,
WSH,Nationals,Washington,
# National League Central
CHC,Cubs,Chicago,
CIN,Reds,Cincinnati,
MIL,Brewers,Milwaukee,
PIT,Pirates,Pittsburgh,
STL,Cardinals,St. Louis,
# National League West
ARI,Diamondbacks,Arizona,
COL,Rockies,Colorado,
LAD,Dodgers,Los Angeles,
SD,Padres,San Diego,
SF,Giants,San Francisco,
''';

/// The standard scoring abbreviations: abbrev,description (everything after
/// the first comma is the description).
const standardAbbrevsCsv = '''
# Hits
1B,Single
2B,Double
3B,Triple
HR,Home run
# Reaching base without a hit
BB,Walk
IBB,Intentional walk
HBP,Hit by pitch
E,Error
FC,Fielder's choice
CI,Catcher's interference
# Outs
K,Strikeout swinging
KL,Strikeout looking
G,Groundout
F,Flyout
L,Lineout
P,Popout
U,Unassisted out
FO,Force out
IF,Infield fly
SAC,Sacrifice bunt
SF,Sacrifice fly
DP,Double play
TP,Triple play
# Baserunning
SB,Stolen base
CS,Caught stealing
PO,Pickoff
WP,Wild pitch
PB,Passed ball
BK,Balk
DI,Defensive indifference
''';

/// Returns the text's lines, trimmed, skipping blank lines and # comments.
List<String> _lines(String text) =>
    [for (final l in text.split('\n')) if (l.trim().isNotEmpty && !l.trim().startsWith('#')) l.trim()];

/// One MLB team's name and city, and when they took effect.
typedef MlbEra = ({String name, String city, DateTime? from});

/// Reads the MLB teams into each team's history, oldest first, keyed by team.
Map<String, List<MlbEra>> loadMlbTeams() {
  final teams = <String, List<MlbEra>>{};
  for (final line in _lines(mlbTeamsCsv)) {
    final f = line.split(',');
    final from = f[3].trim().isEmpty ? null : parseDay(f[3]);
    teams.putIfAbsent(f[0].trim(), () => []).add((name: f[1].trim(), city: f[2].trim(), from: from));
  }
  return teams;
}

/// Adds every MLB team that isn't already in the database, with its history
/// of names and cities. A team counts as already there if a current team has
/// its current name. Returns the number of teams added.
Future<int> addMissingMlbTeams(ScoreDb db) async {
  final existing = {for (final t in await db.teams.findAll()) t.name.toLowerCase()};
  return db.inTransaction((tx) async {
    var added = 0;
    for (final history in loadMlbTeams().values) {
      if (existing.contains(history.last.name.toLowerCase())) continue;
      final first = history.first;
      final team = Team(name: first.name, city: first.city);
      await tx.teams.insert(team, first.from);
      for (final era in history.skip(1)) {
        team
          ..name = era.name
          ..city = era.city;
        await tx.teams.update(team, era.from!);
      }
      added++;
    }
    return added;
  });
}

/// Reads the standard abbreviations.
List<Abbrev> loadStandardAbbrevs() => [
      for (final line in _lines(standardAbbrevsCsv))
        if (line.indexOf(',') case final comma)
          comma < 0
              ? Abbrev(abbrev: line)
              : Abbrev(abbrev: line.substring(0, comma).trim(), description: line.substring(comma + 1).trim())
    ];

/// Adds every standard abbreviation that isn't already in the database. An
/// abbreviation counts as already there if one with exactly the same text
/// exists. Returns the number added.
Future<int> addMissingStandardAbbrevs(ScoreDb db) async {
  final existing = {for (final a in await db.abbrevs.findAll()) a.abbrev};
  return db.inTransaction((tx) async {
    var added = 0;
    for (final a in loadStandardAbbrevs()) {
      if (existing.add(a.abbrev)) {
        await tx.abbrevs.insert(a);
        added++;
      }
    }
    return added;
  });
}
