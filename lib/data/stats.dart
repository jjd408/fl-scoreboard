import 'models.dart';

/// Batting and pitching stats worked out from at-bats and their plays. An
/// at-bat's first play is the batter's own result, read from its scoring
/// abbreviation; the rest move the batter around the bases as a runner.
class Stats {
  Stats._();

  static const _hits = {'1B', '2B', '3B', 'HR'};
  static const _walks = {'BB', 'IBB'};
  static const _strikeouts = {'K', 'KL'};

  /// Results that are a plate appearance but not an at-bat.
  static const _notAtBats = {'BB', 'IBB', 'HBP', 'SAC', 'SF', 'CI'};

  /// Returns the batter's stats for at-bat [a], whose plays are [plays], in
  /// order. [abbrevs] is each abbreviation's text by id.
  static Batting batting(Atbat a, List<Play> plays, Map<int, String> abbrevs) {
    final b = Batting()..plateAppearances = 1;
    final result = plays.isEmpty ? '' : _abbrev(plays.first, abbrevs);
    b.atBats = _notAtBats.contains(result) ? 0 : 1;
    if (_hits.contains(result)) {
      b.hits = 1;
      b.doubles = result == '2B' ? 1 : 0;
      b.triples = result == '3B' ? 1 : 0;
      b.homeRuns = result == 'HR' ? 1 : 0;
    }
    b.walks = _walks.contains(result) ? 1 : 0;
    b.strikeouts = _strikeouts.contains(result) ? 1 : 0;
    b.runs = basesReached(plays) == 4 ? 1 : 0;
    b.rbis = a.rbis;
    b.stolenBases = plays.where((p) => _abbrev(p, abbrevs) == 'SB').length;
    return b;
  }

  /// Returns the stats charged to at-bat [a]'s pitcher: the batter faced, the
  /// pitches thrown, the result, and the outs made and run scored by the
  /// batter, even on later plays.
  static Pitching pitching(Atbat a, List<Play> plays, Map<int, String> abbrevs) {
    final b = batting(a, plays, abbrevs);
    return Pitching()
      ..battersFaced = 1
      ..hits = b.hits
      ..homeRuns = b.homeRuns
      ..walks = b.walks
      ..strikeouts = b.strikeouts
      ..runs = b.runs
      ..pitches = a.pitches
      ..outs = plays.any((p) => p.out > 0) ? 1 : 0;
  }

  /// Returns how far [plays], taken in order, got the runner safely: 0 not
  /// at all, 1 to 3 that base, 4 home. Being out at a base means they got
  /// safely to the one before it. Plays after an out don't count.
  static int basesReached(List<Play> plays) {
    var reached = 0;
    for (final p in plays) {
      final base = p.base.clamp(0, 4);
      if (p.out > 0) return reached > base - 1 ? reached : base - 1;
      if (base > reached) reached = base;
    }
    return reached;
  }

  /// Returns the errors made by the fielding team in [plays]: each play
  /// scored E, whether it put the batter on or moved them up later.
  static int errors(List<Play> plays, Map<int, String> abbrevs) =>
      plays.where((p) => _abbrev(p, abbrevs) == 'E').length;

  static String _abbrev(Play p, Map<int, String> abbrevs) => (abbrevs[p.abbrevId] ?? '').trim().toUpperCase();
}

/// A batter's totals.
class Batting {
  int plateAppearances = 0;
  int atBats = 0;
  int runs = 0;
  int hits = 0;
  int doubles = 0;
  int triples = 0;
  int homeRuns = 0;
  int rbis = 0;
  int walks = 0;
  int strikeouts = 0;
  int stolenBases = 0;

  void add(Batting o) {
    plateAppearances += o.plateAppearances;
    atBats += o.atBats;
    runs += o.runs;
    hits += o.hits;
    doubles += o.doubles;
    triples += o.triples;
    homeRuns += o.homeRuns;
    rbis += o.rbis;
    walks += o.walks;
    strikeouts += o.strikeouts;
    stolenBases += o.stolenBases;
  }

  /// The values in the order the batting table lists them.
  List<Object> get columns =>
      [plateAppearances, atBats, runs, hits, doubles, triples, homeRuns, rbis, walks, strikeouts, stolenBases];
}

/// A pitcher's totals.
class Pitching {
  int outs = 0;
  int battersFaced = 0;
  int hits = 0;
  int runs = 0;
  int walks = 0;
  int strikeouts = 0;
  int homeRuns = 0;
  int pitches = 0;

  void add(Pitching o) {
    outs += o.outs;
    battersFaced += o.battersFaced;
    hits += o.hits;
    runs += o.runs;
    walks += o.walks;
    strikeouts += o.strikeouts;
    homeRuns += o.homeRuns;
    pitches += o.pitches;
  }

  /// Returns innings pitched the usual way, with thirds after the point: 5.2 is 5 2/3.
  String innings() => '${outs ~/ 3}.${outs % 3}';

  /// The values in the order the pitching table lists them.
  List<Object> get columns => [innings(), battersFaced, hits, runs, walks, strikeouts, homeRuns, pitches];
}
