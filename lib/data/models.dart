/// The data objects kept in the database. A foreign key of 0 means "not set".
library;

/// A baseball team, with the name and city it had on some date.
class Team {
  int id;
  String name;
  String city;

  Team({this.id = 0, this.name = '', this.city = ''});
}

/// A stretch of time during which some details of a team or player held. It
/// runs from [startDate] up to, but not including, [endDate].
abstract class Period {
  int id = 0;

  /// The first day of the period, or null if it goes back to the beginning.
  DateTime? startDate;

  /// The day the period ended, or null if it is current.
  DateTime? endDate;

  /// Returns true if [date] falls within this period.
  bool covers(DateTime date) =>
      (startDate == null || !startDate!.isAfter(date)) && (endDate == null || endDate!.isAfter(date));

  /// Picks the period to use for [date] from a history sorted oldest first:
  /// the one covering it, else the last one before it, else the first one. A
  /// null date picks the latest. Returns null for an empty history.
  static P? pick<P extends Period>(List<P> history, DateTime? date) {
    if (history.isEmpty) return null;
    if (date == null) return history.last;
    var before = history.first;
    for (final p in history) {
      if (p.covers(date)) return p;
      if (p.startDate == null || !p.startDate!.isAfter(date)) before = p;
    }
    return before;
  }
}

/// A period during which a team had one name and city.
class TeamEra extends Period {
  int teamId = 0;
  String name = '';
  String city = '';
}

/// A player. A player's team and number can change over time (see
/// [PlayerStint]); the PlayerDao fills in the ones in effect on the date the
/// player was loaded for.
class Player {
  int id;
  String name;
  int number;
  int teamId;

  /// The date the player was removed, or null if they are current.
  DateTime? removed;

  Player({this.id = 0, this.name = '', this.number = 0, this.teamId = 0, this.removed});
}

/// A period during which a player had one team and number.
class PlayerStint extends Period {
  int playerId = 0;
  int teamId = 0;
  int number = 0;
}

/// A game between two teams.
class Game {
  int id;
  int homeTeamId;
  int awayTeamId;
  DateTime? date;
  int gameNumber;

  Game({this.id = 0, this.homeTeamId = 0, this.awayTeamId = 0, this.date, this.gameNumber = 0});
}

/// A single plate appearance by a batter.
class Atbat {
  int id = 0;
  int gameId = 0;

  /// The team at bat. It decides which team's grid the at-bat is drawn on,
  /// even before the batter is picked.
  int teamId = 0;
  int batterId = 0;
  int pitcherId = 0;
  int pitches = 0;
  int balls = 0;
  int strikes = 0;
  int inning = 0;
  int battingOrder = 0;
  int rbis = 0;

  /// The row of the scorecard grid cell the at-bat is drawn in. Row and
  /// column are only its position on the card; they are separate from
  /// [inning] and [battingOrder], which the user sets. That way, when a team
  /// bats around, the extra at-bats can go in the next column while still
  /// counting toward the same inning.
  int row = 0;

  /// The column of the scorecard grid cell the at-bat is drawn in. See [row].
  int column = 0;
  bool active = false;

  Atbat();

  /// Whether this at-bat's cell comes before ([row], [column]) on the card:
  /// an earlier column, or higher up the same one.
  bool isBefore(int row, int column) => this.column < column || this.column == column && this.row < row;
}

/// A play that occurs during an at-bat. An at-bat's plays happen in id
/// order: the first is usually the batter's own result, and the rest are the
/// batter moving around the bases as a runner afterward.
class Play {
  int id = 0;
  int atbatId = 0;
  int pitches = 0;
  int balls = 0;
  int strikes = 0;
  int abbrevId = 0;

  /// The base reached safely, 1 to 3 or 4 for home; for an out, the base the
  /// runner was out at. 0 if none.
  int base = 0;

  /// Which out of the inning the play made, 1 to 3, or 0 for none.
  int out = 0;
  String? comment;

  /// Where the ball was played, by the standard scoring number of the
  /// fielder's position: 1 pitcher, 2 catcher, 3 first base, 4 second base,
  /// 5 third base, 6 shortstop, 7 left field, 8 center field, 9 right field.
  /// 0 if none.
  int field = 0;

  /// The batting-order spot (1 to 9) of the batter whose play moved this
  /// runner up, such as the batter who hit the single that sent them to
  /// third. 0 if none, such as for a stolen base or the batter's own play.
  int advancedBy = 0;

  Play();
}

/// A scorekeeping abbreviation, such as K or 6-3.
class Abbrev {
  int id;
  String abbrev;
  String description;

  Abbrev({this.id = 0, this.abbrev = '', this.description = ''});
}
