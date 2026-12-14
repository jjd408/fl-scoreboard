import 'package:flutter_test/flutter_test.dart';
import 'package:scorecard/data/models.dart';
import 'package:scorecard/ui/names.dart';
import 'package:scorecard/ui/scorecard_model.dart';

Abbrev abbrev(String code, String description) => Abbrev(abbrev: code, description: description);

Play play(int base, int out, int field, int advancedBy) => Play()
  ..base = base
  ..out = out
  ..field = field
  ..advancedBy = advancedBy;

String lineup(int spot) => spot == 3 ? 'Mike Jones' : '';
String first(String? code, Play p) =>
    PlaySummary.sentence('Joe Smith', true, p, code == null ? null : abbrev(code, 'x'), lineup);
String later(String? code, Play p) =>
    PlaySummary.sentence('Joe Smith', false, p, code == null ? null : abbrev(code, 'x'), lineup);

Atbat atbat({int column = 0, int row = 0, int order = 0, int batter = 0, int pitcher = 0}) => Atbat()
  ..column = column
  ..row = row
  ..battingOrder = order
  ..batterId = batter
  ..pitcherId = pitcher
  ..active = true;

void main() {
  group('PlaySummary', () {
    test("the batter's own results", () {
      expect(first('1B', play(1, 0, 7, 0)), 'Joe Smith singled to left field.');
      expect(first('2B', play(3, 0, 8, 0)), 'Joe Smith doubled to center field and went to 3rd.');
      expect(first('HR', play(4, 0, 9, 0)), 'Joe Smith homered to right field.');
      expect(first('BB', play(1, 0, 0, 0)), 'Joe Smith walked.');
      expect(first('E', play(1, 0, 6, 0)), 'Joe Smith reached on an error by the shortstop.');
      expect(first('KL', play(0, 1, 0, 0)), 'Joe Smith struck out looking (1st out).');
      expect(first('G', play(1, 2, 6, 0)), 'Joe Smith grounded out to the shortstop (2nd out).');
      expect(first('F', play(0, 3, 8, 0)), 'Joe Smith flied out to center field (3rd out).');
      expect(first('SF', play(0, 1, 9, 0)), 'Joe Smith hit a sacrifice fly to right field (1st out).');
    });

    test('runner plays later', () {
      expect(later('SB', play(2, 0, 0, 0)), 'Joe Smith stole second.');
      expect(later('SB', play(2, 0, 0, 3)), "Joe Smith stole second during Mike Jones's at-bat.");
      expect(later('SB', play(4, 0, 0, 5)), "Joe Smith stole home during the #5 batter's at-bat.");
      expect(later('CS', play(3, 2, 0, 0)), 'Joe Smith was caught stealing 3rd (2nd out).');
      expect(later('WP', play(3, 0, 0, 0)), 'Joe Smith went to 3rd on a wild pitch.');
      expect(later(null, play(4, 0, 0, 3)), "Joe Smith scored on Mike Jones's play.");
      expect(later(null, play(2, 0, 0, 5)), 'Joe Smith went to 2nd on the play by the #5 batter.');
      expect(later(null, play(2, 1, 0, 0)), 'Joe Smith was out at 2nd (1st out).');
    });

    test('unknown abbreviations use their description', () {
      final p = play(1, 0, 0, 0);
      expect(PlaySummary.sentence('Joe Smith', true, p, abbrev('K3', 'Dropped third strike'), lineup),
          'Joe Smith dropped third strike and reached 1st.');
      expect(PlaySummary.sentence('', true, p, abbrev('BB', 'Walk'), lineup), 'The batter walked.');
    });
  });

  group('Names', () {
    test('teams, plays and games', () {
      expect(Names.team('San Francisco', 'Giants'), 'San Francisco Giants');
      expect(Names.team('', 'Giants'), 'Giants');
      expect(Names.play('F', 8), 'F 8');
      expect(Names.play(null, 6), '6');
      expect(Names.play('K', 0), 'K');
      expect(Names.game('A', 'B', DateTime.utc(2024, 8, 17), 2), 'A at B, 2024-08-17, game 2');
    });
  });

  group('lineup', () {
    test('uses the next batter in each spot after the at-bat', () {
      final first = atbat(column: 0, row: 0, order: 1, batter: 101);
      final second = atbat(column: 0, row: 1, order: 2, batter: 102);
      // Spot 1 came up again next inning, with a pinch hitter.
      final pinch = atbat(column: 1, row: 0, order: 1, batter: 111);
      final later = atbat(column: 2, row: 0, order: 1, batter: 121);
      final ids = ScorecardModel.lineup([first, second, pinch, later], second);
      expect(ids[1], 111);
      expect(ids[2], 102);
    });

    test('falls back to the last batter before it', () {
      final a = atbat(column: 0, row: 0, order: 1, batter: 101);
      final b = atbat(column: 1, row: 0, order: 1, batter: 111);
      final runner = atbat(column: 1, row: 1, order: 2, batter: 102);
      final ids = ScorecardModel.lineup([a, b, runner], runner);
      expect([ids[1], ids[2], ids[3]], [111, 102, 0]);
    });

    test('skips at-bats with no batter picked', () {
      final runner = atbat(column: 0, row: 0, order: 1, batter: 101);
      final blank = atbat(column: 0, row: 1, order: 2);
      final picked = atbat(column: 1, row: 1, order: 2, batter: 202);
      expect(ScorecardModel.lineup([runner, blank, picked], runner)[2], 202);
    });
  });

  group('autofill', () {
    test('fills the batter from the same spot and the pitcher from the last at-bat', () {
      final a = atbat(order: 2);
      ScorecardModel.autofill(
          [atbat(order: 1, batter: 101, pitcher: 900), atbat(order: 2, batter: 102, pitcher: 900), atbat(order: 3, batter: 103, pitcher: 901)],
          a);
      expect([a.batterId, a.pitcherId], [102, 901]);
    });

    test('uses the latest batter in the spot, and keeps players already picked', () {
      final a = atbat(order: 1);
      ScorecardModel.autofill([atbat(order: 1, batter: 101, pitcher: 900), atbat(order: 1, batter: 111, pitcher: 900)], a);
      expect(a.batterId, 111);
      final b = atbat(order: 1, batter: 555, pitcher: 777);
      ScorecardModel.autofill([atbat(order: 1, batter: 101, pitcher: 900)], b);
      expect([b.batterId, b.pitcherId], [555, 777]);
    });

    test('skips at-bats with no pitcher picked; leaves blank with nothing before', () {
      final a = atbat(order: 3);
      ScorecardModel.autofill([atbat(order: 1, batter: 101, pitcher: 900), atbat(order: 2, batter: 102)], a);
      expect([a.batterId, a.pitcherId], [0, 900]);
      final b = atbat(order: 1);
      ScorecardModel.autofill([], b);
      expect([b.batterId, b.pitcherId], [0, 0]);
    });
  });

  test('a grid grows a column when every column has an active at-bat', () {
    final grid = TeamGrid(true)..reset(2);
    grid.put(atbat(column: 0));
    grid.growIfFull();
    expect(grid.columnCount, 2);
    grid.put(atbat(column: 1, row: 4));
    grid.growIfFull();
    expect(grid.columnCount, 3);
    expect(grid.activeAtbats().map((a) => a.column), [0, 1]);
  });
}
