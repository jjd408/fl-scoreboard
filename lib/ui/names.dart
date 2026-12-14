import '../data/day.dart';
import '../data/models.dart';

/// Formats team, game and play names for display.
class Names {
  Names._();

  /// Returns "City Name", such as "San Francisco Giants", or just the name if there's no city.
  static String team(String? city, String? name) {
    name ??= '';
    return city == null || city.trim().isEmpty ? name : '$city $name';
  }

  static String ofTeam(Team t) => team(t.city, t.name);

  /// Returns a play as scored: its abbreviation followed by the number of the
  /// fielder it was hit to, such as "F 8" or "E 6". Either part may be
  /// missing; a field outside 1 to 9 is none.
  static String play(String? abbrev, int field) {
    final s = abbrev ?? '';
    if (field < 1 || field > 9) return s;
    return s.isEmpty ? '$field' : '$s $field';
  }

  /// Describes a game, such as "Oakland Athletics at San Francisco Giants,
  /// 2024-08-17", adding ", game 2" for the second game of a doubleheader.
  static String game(String away, String home, DateTime? date, int gameNumber) {
    final s = '$away at $home, ${dayText(date) ?? ''}';
    return gameNumber > 1 ? '$s, game $gameNumber' : s;
  }
}

/// Describes a play in a sentence, as a broadcaster would: "Joe Smith
/// singled to left field." or "Joe Smith scored on Mike Jones's play." The
/// first play of an at-bat is the batter's own result; later plays move the
/// batter around the bases as a runner. Standard abbreviations get their own
/// wording; any other uses its description.
class PlaySummary {
  PlaySummary._();

  /// Where a ball went, by fielder number: "to left field", "to the shortstop".
  static const _to = [
    '', 'to the pitcher', 'to the catcher', 'to first base', 'to second base', 'to third base', //
    'to the shortstop', 'to left field', 'to center field', 'to right field',
  ];

  /// Who made an error, by fielder number.
  static const _fielder = [
    '', 'the pitcher', 'the catcher', 'the first baseman', 'the second baseman', 'the third baseman', //
    'the shortstop', 'the left fielder', 'the center fielder', 'the right fielder',
  ];

  static const _base = ['', '1st', '2nd', '3rd', 'home'];

  /// Bases as words, as said of a steal: "stole second".
  static const _baseWord = ['', 'first', 'second', 'third', 'home'];
  static const _out = ['', '1st', '2nd', '3rd'];

  /// Describes the play.
  ///
  /// [batter] is the batter's name, or blank if not picked; [first] whether
  /// it's the at-bat's first play, the batter's own result; [ab] the play's
  /// abbreviation, or null for none; [spotName] names the batter in a
  /// batting-order spot (1 to 9), or blank if unknown.
  static String sentence(String? batter, bool first, Play p, Abbrev? ab, String Function(int spot)? spotName) {
    final who = batter == null || batter.trim().isEmpty ? 'The batter' : batter;
    final code = ab == null ? '' : ab.abbrev.trim().toUpperCase();
    final base = p.base.clamp(0, 4);
    final field = p.field >= 1 && p.field <= 9 ? p.field : 0;
    final to = field == 0 ? '' : ' ${_to[field]}';
    final by = field == 0 ? '' : ' by ${_fielder[field]}';

    var what = first ? _batterResult(code, base, to, by) : _runnerResult(code, base, p.out > 0, by);
    if (what == null) {
      // An abbreviation of the user's own, or none: say what's known.
      final description = ab == null || ab.description.trim().isEmpty ? code : ab.description.toLowerCase();
      var w = description.isEmpty ? '' : description + to;
      if (p.out == 0 && base > 0) {
        w += (w.isEmpty ? '' : ' and ') + (base == 4 ? 'scored' : 'reached ${_base[base]}');
      } else if (p.out > 0 && w.isEmpty) {
        w = base > 0 && base < 4
            ? 'was out at ${_base[base]}'
            : base == 4
                ? 'was out at home'
                : 'was out';
      }
      what = w.isEmpty ? 'made a play' : w;
    }
    final s = StringBuffer('$who $what');
    if (p.advancedBy > 0) {
      final mover = spotName?.call(p.advancedBy) ?? '';
      final known = mover.trim().isNotEmpty;
      if (!first && code == 'SB') {
        // For a steal, By batter is whoever was at the plate.
        s.write(' during ${known ? "$mover's" : "the #${p.advancedBy} batter's"} at-bat');
      } else {
        s.write(' on ${known ? "$mover's play" : 'the play by the #${p.advancedBy} batter'}');
      }
    }
    if (p.out >= 1 && p.out <= 3) s.write(' (${_out[p.out]} out)');
    s.write('.');
    return s.toString();
  }

  /// The batter's own result, or null for an abbreviation without its own wording.
  static String? _batterResult(String code, int base, String to, String by) {
    var reached = switch (code) {
      '1B' => 'singled$to',
      '2B' => 'doubled$to',
      '3B' => 'tripled$to',
      'HR' => 'homered$to',
      'BB' => 'walked',
      'IBB' => 'was intentionally walked',
      'HBP' => 'was hit by a pitch',
      'E' => 'reached on an error$by',
      'FC' => "reached on a fielder's choice",
      'CI' => "reached on catcher's interference",
      _ => null,
    };
    if (reached != null) {
      // Going past the base the hit or walk gave, such as a single and a throw to the wrong base.
      final usual = switch (code) { '2B' => 2, '3B' => 3, 'HR' => 4, _ => 1 };
      if (base > usual) reached += base == 4 ? ' and scored' : ' and went to ${_base[base]}';
      return reached;
    }
    return switch (code) {
      'K' => 'struck out swinging',
      'KL' => 'struck out looking',
      'G' => 'grounded out$to',
      'F' => 'flied out$to',
      'L' => 'lined out$to',
      'P' => 'popped out$to',
      'U' => 'was put out unassisted$by',
      'FO' => 'was forced out${base > 0 && base < 4 ? ' at ${_base[base]}' : ''}',
      'IF' => 'was out on an infield fly',
      'SAC' => 'laid down a sacrifice bunt$to',
      'SF' => 'hit a sacrifice fly$to',
      'DP' => 'hit into a double play',
      'TP' => 'hit into a triple play',
      _ => null,
    };
  }

  /// A later play, moving the batter as a runner, or null for one without its
  /// own wording. For an out, [base] is where the out was made.
  static String? _runnerResult(String code, int base, bool out, String by) {
    final where = base == 4
        ? 'scored'
        : base > 0
            ? 'went to ${_base[base]}'
            : null;
    return switch (code) {
      'SB' => base > 0 ? 'stole ${_baseWord[base]}' : 'stole a base',
      'CS' => 'was caught stealing${base > 0 ? ' ${_base[base]}' : ''}',
      'PO' => 'was picked off${base > 0 && base < 4 ? ' at ${_base[base]}' : ''}',
      'WP' => where == null ? null : '$where on a wild pitch',
      'PB' => where == null ? null : '$where on a passed ball',
      'BK' => where == null ? null : '$where on a balk',
      'DI' => base > 0 && base < 4 ? 'took ${_base[base]} on defensive indifference' : null,
      'E' => where == null ? null : '$where on an error$by',
      '' => out ? (base > 0 ? 'was out at ${_base[base]}' : 'was out') : where,
      _ => null,
    };
  }
}
