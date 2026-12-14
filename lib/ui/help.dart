import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../platform/open_db.dart';

/// The manual's sections, by anchor. Every window has a Help button that
/// opens the manual at its own section, and F1 does the same.
enum HelpTopic {
  contents,
  mainWindow,
  teams,
  players,
  abbrevs,
  games,
  scoring,
  pickingPlayers,
  plays,
  playForm,
  stats,
  data,
}

/// Returns a Help button that shows [topic].
Widget helpButton(BuildContext context, HelpTopic topic) => TextButton.icon(
      icon: const Icon(Icons.help_outline, size: 18),
      label: const Text('Help'),
      onPressed: () => showHelp(context, topic),
    );

/// Makes F1 show [topic] while focus is inside [child].
class HelpKey extends StatelessWidget {
  final HelpTopic topic;
  final Widget child;
  const HelpKey({super.key, required this.topic, required this.child});

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.f1): () => showHelp(context, topic)},
        child: Focus(autofocus: true, child: child),
      );
}

/// Opens the manual at [topic], on top of whatever is showing.
void showHelp(BuildContext context, HelpTopic topic) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => HelpPage(topic: topic)));
}

/// The user manual, scrolled to one of its sections.
class HelpPage extends StatefulWidget {
  final HelpTopic topic;
  const HelpPage({super.key, required this.topic});

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> {
  final _keys = <String, GlobalKey>{};

  GlobalKey _key(String anchor) => _keys.putIfAbsent(anchor, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(_anchors[widget.topic]!));
  }

  void _scrollTo(String anchor) {
    final ctx = _keys[anchor]?.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250));
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (final block in _manual()) {
      final anchor = block.anchor;
      final w = _render(context, block);
      children.add(anchor == null ? w : KeyedSubtree(key: _key(anchor), child: w));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Scorecard Help')),
      body: Scrollbar(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 48),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: SelectionArea(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _render(BuildContext context, _Block b) {
    final theme = Theme.of(context).textTheme;
    switch (b) {
      case _Heading(:final level, :final text):
        final style = switch (level) { 1 => theme.headlineMedium, 2 => theme.titleLarge, _ => theme.titleMedium };
        return Padding(
          padding: EdgeInsets.only(top: level == 1 ? 8 : 20, bottom: 6),
          child: Text(text, style: style?.copyWith(fontWeight: FontWeight.bold)),
        );
      case _Para(:final text, :final note):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: _rich(context, text, note ? TextStyle(color: Theme.of(context).hintColor) : null),
        );
      case _List(:final items, :final numbered):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < items.length; i++)
              Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 22, child: Text(numbered ? '${i + 1}.' : '•')),
                  Expanded(child: _rich(context, items[i], null)),
                ]),
              ),
          ]),
        );
      case _Table(:final rows):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Table(
            border: TableBorder.all(color: Theme.of(context).dividerColor),
            defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
            children: [
              for (var r = 0; r < rows.length; r++)
                TableRow(
                  decoration: r == 0 ? BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHigh) : null,
                  children: [
                    for (final cell in rows[r])
                      Padding(
                        padding: const EdgeInsets.all(6),
                        child: _rich(context, r == 0 ? '**$cell**' : cell, null),
                      ),
                  ],
                ),
            ],
          ),
        );
    }
  }

  static final _inline = RegExp(r'\*\*(.+?)\*\*|`(.+?)`|\[(.+?)\]\(#(.+?)\)');

  /// Text with **bold**, `code` and [links](#anchor) to other sections.
  Widget _rich(BuildContext context, String text, TextStyle? style) {
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in _inline.allMatches(text)) {
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
      if (m[1] != null) {
        spans.add(TextSpan(text: m[1], style: const TextStyle(fontWeight: FontWeight.bold)));
      } else if (m[2] != null) {
        spans.add(TextSpan(text: m[2], style: const TextStyle(fontFamily: 'monospace')));
      } else {
        final anchor = m[4]!;
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: InkWell(
            onTap: () => _scrollTo(anchor),
            child: Text(m[3]!,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.primary, decoration: TextDecoration.underline)),
          ),
        ));
      }
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(children: spans, style: style));
  }
}

const _anchors = {
  HelpTopic.contents: 'contents',
  HelpTopic.mainWindow: 'main-window',
  HelpTopic.teams: 'teams',
  HelpTopic.players: 'players',
  HelpTopic.abbrevs: 'abbrevs',
  HelpTopic.games: 'games',
  HelpTopic.scoring: 'scoring',
  HelpTopic.pickingPlayers: 'picking-players',
  HelpTopic.plays: 'plays',
  HelpTopic.playForm: 'play-form',
  HelpTopic.stats: 'stats',
  HelpTopic.data: 'your-data',
};

sealed class _Block {
  final String? anchor;
  const _Block([this.anchor]);
}

class _Heading extends _Block {
  final int level;
  final String text;
  const _Heading(this.level, this.text, [super.anchor]);
}

class _Para extends _Block {
  final String text;
  final bool note;
  const _Para(this.text, {this.note = false});
}

class _List extends _Block {
  final List<String> items;
  final bool numbered;
  const _List(this.items, {this.numbered = false});
}

class _Table extends _Block {
  /// The first row is the heading.
  final List<List<String>> rows;
  const _Table(this.rows);
}

List<_Block> _manual() => [
      const _Heading(1, 'Scorecard Help', 'contents'),
      const _Para('Scorecard keeps a baseball scorecard at-bat by at-bat. It draws each at-bat like a box on a paper '
          'card, keeps the score, and works out batting and pitching stats as you go.'),
      const _Para('Every window has a **Help** button that opens this manual at the part about that window. **F1** '
          'does the same.',
          note: true),
      const _Para('**Contents**'),
      const _List([
        '[Getting started](#getting-started)',
        '[The main window](#main-window)',
        '[Setting up](#setting-up): [Teams](#teams), [Players](#players), [Abbrevs](#abbrevs)',
        '[Games](#games)',
        '[Scoring at-bats](#scoring)',
        '[Recording plays](#plays)',
        '[Stats and the scoreline](#stats)',
        '[Your data](#your-data)',
        '[Quick reference and troubleshooting](#reference)',
      ]),
      const _Heading(2, 'Getting started', 'getting-started'),
      _List([
        keepsDataInBrowser
            ? '**Your data:** everything is saved as you go, in this browser. There is no Save button. Use '
                '**Data** to back it up; see [Your data](#your-data).'
            : '**Your data:** everything is saved as you go, in `$databaseLocation`. There is no Save button. Back '
                'up that file to keep a copy of your games; see [Your data](#your-data).',
        keepsDataInBrowser
            ? '**Coming from the Java Scorecard app:** click **Data**, then **Import**, and pick its '
                '`~/.scorecard/scorecard.db` file. The teams, players and games you already have carry over.'
            : '**Coming from the Java Scorecard app:** on a computer, the first time this app starts it copies '
                '`~/.scorecard/scorecard.db`, so the teams, players and games you already have carry over. The Java '
                "app's file is left as it was; after that the two apps keep separate copies.",
        '**First run:** add teams and players, then create a game (see [Setting up](#setting-up) and '
            '[Games](#games)). After that, the app reopens the last game you had open each time it starts.',
      ]),
      const _Heading(2, 'The main window', 'main-window'),
      const _Para('The window has four parts: the buttons and scoreline along the top, a grid of at-bats for each '
          'team, and the stats underneath.'),
      const _List([
        '**Buttons (top left):** Teams, Players, Games and Abbrevs open the lists you set up the app with. Help '
            'opens this manual.',
        "**Scoreline (top right):** each team's runs (R), hits (H) and errors (E), with the away team first.",
        '**Team tabs:** one grid for the home team and one for the away team. The bar along the top names the open '
            'game.',
        '**The grid:** 9 rows, one per batting-order spot, and a column per time through the order. Each cell is '
            'one at-bat. A new column appears whenever every column has an at-bat in it.',
        '**Stats (bottom):** batting and pitching tables for the team on the selected tab. The stats follow the '
            'grid tab.',
        '**Divider:** drag the bar between the grid and the stats to give either more room.',
      ]),
      const _Heading(2, 'Setting up', 'setting-up'),
      const _Para('Set up teams, players and scoring abbreviations once; every game uses them. Each list has '
          '**New**, **Delete**, **Edit** and **Close** buttons, and double-clicking a row edits it. Click a column '
          'heading to sort by it.'),
      const _Heading(3, 'Teams', 'teams'),
      const _List([
        '**Add MLB Teams** adds all 30 Major League teams in one step, skipping any already there.',
        '**New** asks for a name and city.',
        '**Edit** asks whether you are correcting a mistake or recording a real change, such as a move to a new '
            'city. **Correct a mistake** changes the team on every date. **Change effective** keeps the old name '
            'and city for games before that date, so old games still show the team as it was.',
      ]),
      const _Heading(3, 'Players', 'players'),
      const _List([
        "**New** asks for the player's name, uniform number, team, and the date they joined.",
        "**Edit** changes a player's team or number from a date you choose, such as a trade. Earlier games keep the "
            'old team and number.',
        '**Delete** removes a player as of a date. They still appear in games played before it; nothing is erased.',
        'You can also add a player while scoring: the **Add** button in the batter and pitcher picker makes a new '
            'player for that team.',
      ]),
      const _Heading(3, 'Abbrevs', 'abbrevs'),
      const _Para('Abbreviations are the codes you score plays with, such as 1B, K or E.'),
      const _List([
        '**Add Standard Abbrevs** adds the usual set: hits (1B, 2B, 3B, HR), reaching base (BB, IBB, HBP, E, FC, '
            'CI), outs (K, KL, G, F, L, P, U, FO, IF, SAC, SF, DP, TP) and baserunning (SB, CS, PO, WP, PB, BK, DI).',
        '**New** adds your own, with a description.',
        'The stats rely on the standard codes: hits are 1B, 2B, 3B and HR; walks BB and IBB; strikeouts K and KL; '
            'stolen bases SB; errors E. A play scored with another code still counts as a plate appearance, but '
            'not as a hit, walk or strikeout.',
      ]),
      const _Heading(2, 'Games', 'games'),
      const _Para('Click **Games** to list every game, newest first, with its date, game number, away team and home '
          'team.'),
      const _List([
        '**New** asks for the date, the away team, the home team and the game number. Type dates as YYYY-MM-DD, for '
            'example 2026-07-04, or pick one with the calendar button. Use game number 2 for the second game of a '
            'doubleheader. A new game opens straight away.',
        '**Open** opens the selected game in the main window. The top bar then shows it, for example "Oakland '
            'Athletics at San Francisco Giants, 2024-08-17".',
        "**Edit** changes a game's details. Once a game has at-bats, only its date and game number can change.",
        '**Delete** removes a game and everything scored in it.',
      ]),
      const _Para("The team lists show each team's name and city as of the game's date. The app remembers the open "
          'game and reopens it the next time it starts.'),
      const _Heading(2, 'Scoring at-bats', 'scoring'),
      const _Para('Click (or tap) a cell to pop it out into a larger box for editing. In the box, every label is a '
          'button: click to pick or add one; right-click (or press and hold) to take one away. Click the diamond to '
          'record plays. The box follows every change as you make it; close it with **Esc**, its **×** button, or a '
          'click outside it.'),
      const _Heading(3, 'Starting an at-bat'),
      const _Para('An empty cell is gray and lists only its row, column and "Active no". Click it, then click '
          '**Active** in the box to start an at-bat there. The cell turns black and lists the batter, pitcher and '
          'count.'),
      const _Para('A new at-bat fills itself in:'),
      const _List([
        "**Inning and order** start as the cell's column and row. Change them when a team bats around, so the extra "
            'at-bats in the next column still count for the right inning.',
        '**Batter** is the last batter in the same batting-order spot. Pick the lineup once in the first inning and '
            'it carries through the game. A substitute you pick carries forward in that spot.',
        "**Pitcher** is the pitcher from the team's previous at-bat. After a pitching change, pick the new pitcher "
            'once and the next at-bats follow.',
      ]),
      const _Para('Autofill only fills a blank batter or pitcher; it never replaces someone you picked. In the first '
          'inning there is nothing to copy, so pick them yourself.'),
      const _Heading(3, "The cell's buttons"),
      const _Table([
        ['Label', 'Click or tap', 'Right-click or press and hold'],
        ['Batter', 'Pick the batter', '—'],
        ['Pitcher', 'Pick the pitcher', '—'],
        ['Pitches', 'Add a pitch (up to 99)', 'Take one away'],
        ['Balls', 'Add a ball (up to 4); also adds a pitch', 'Take one away, and a pitch'],
        ['Strikes', 'Add a strike (up to 3); also adds a pitch', 'Take one away, and a pitch'],
        ['Inning', 'Next inning', 'Previous inning'],
        ['Order', 'Next batting-order spot (up to 9)', 'Previous spot'],
        ['RBIs', 'Add a run batted in (up to 4)', 'Take one away'],
        ['Active', 'Turn the at-bat on or off', '—'],
      ]),
      const _Para('Turning an at-bat off greys it out and leaves it out of the stats and the scoreline, but keeps '
          'what you entered. Turn it back on to restore it.'),
      const _Heading(3, 'Picking the batter and pitcher', 'picking-players'),
      const _Para("Clicking **Batter** or **Pitcher** opens a list of the team's players as of the game date. "
          'Double-click a name, or select it and click **OK**. **Add** makes a new player for the team, even when it '
          'has none yet. **Cancel** leaves the at-bat as it was.'),
      const _Heading(3, 'The selected at-bat'),
      const _Para('The last at-bat you opened is highlighted with a pale yellow background and a blue border, so '
          'you can keep your place. It stays highlighted when dialogs open and close, until you click another cell '
          'or open a different game.'),
      const _Heading(2, 'Recording plays', 'plays'),
      const _Para("Click the diamond of an active at-bat to record what happened. The first play is the batter's own "
          'result; any later plays move the batter around the bases as a runner.'),
      const _List([
        '**No plays yet:** the New Play form opens straight away, with the pitches, balls and strikes copied from '
            'the at-bat.',
        '**Plays already entered:** the Plays list opens instead. **New** adds the next play, starting at the base '
            'after the furthest one reached. **Edit** (or double-click) changes one; **Delete** removes one.',
      ]),
      const _Heading(3, 'The play form', 'play-form'),
      const _Table([
        ['Field', 'What to enter'],
        ['Play', 'The abbreviation, such as 1B, K or SB. The list shows each with its description.'],
        ['Pitches, Balls, Strikes', 'The count when the play happened.'],
        [
          'Played to',
          'The fielder the ball went to, by scoring number: 1 pitcher, 2 catcher, 3 first base, 4 second base, '
              '5 third base, 6 shortstop, 7 left field, 8 center field, 9 right field.'
        ],
        [
          'Base',
          'The base reached safely: None, First, Second, Third or Home. For an out, the base the runner was out at.'
        ],
        ['Out', 'Which out of the inning it made (1, 2 or 3), or None.'],
        [
          'By batter',
          "For a runner, the batter whose play moved them up. The list shows each batting-order spot with that "
              "player's name."
        ],
        ['Comment', 'Anything else worth remembering.'],
      ]),
      const _Para("Example: Batter 1 singles to center, then scores on Batter 3's double. Enter two plays on Batter "
          "1's at-bat: Play 1B, Played to 8, Base First; then Base Home, By batter 3."),
      const _Heading(3, 'How plays are drawn'),
      const _List([
        '**Safe:** each base path run is a green line, and each base reached is filled green. Reaching home fills '
            'home plate.',
        "**Out:** a red line runs halfway toward the base, with the out's number circled in red beside it. Plays "
            'after an out are not drawn.',
        '**Labels:** each play is written inside the diamond beside its base path, as the abbreviation and fielder '
            'number with a space between, such as "1B 8" or "E 6", then the By batter spot. A play that reaches no '
            'base, like a strikeout, is written in the middle.',
      ]),
      const _Heading(3, 'Reading the plays'),
      const _Para('Rest the mouse on a diamond (or press and hold it) to read its plays as sentences, such as "Joe '
          'Smith singled to left field." and "Joe Smith scored on Mike Jones\'s play.", each followed by its '
          'comment. An at-bat with no plays says "No plays yet. Click to add one."'),
      const _Heading(2, 'Stats and the scoreline', 'stats'),
      const _Para("The stats and scoreline update as you score, counting only active at-bats. Each team's tab shows "
          'its batters and the pitchers who faced the other team, each with a Total row. Rest the mouse on a column '
          'heading to see what it means.'),
      const _Heading(3, 'Batting'),
      const _Para('Batters are listed in batting order; one who hasn\'t been picked yet shows as "(not picked)".'),
      const _Table([
        ['Column', 'Meaning', 'Counted from'],
        ['PA', 'Plate appearances', 'Every active at-bat'],
        ['AB', 'At-bats', 'Plate appearances except BB, IBB, HBP, SAC, SF and CI'],
        ['R', 'Runs scored', 'The batter reached home'],
        ['H', 'Hits', 'First play 1B, 2B, 3B or HR'],
        ['2B, 3B, HR', 'Doubles, triples, home runs', 'First play 2B, 3B or HR'],
        ['RBI', 'Runs batted in', "The at-bat's RBIs count"],
        ['BB', 'Walks', 'First play BB or IBB'],
        ['SO', 'Strikeouts', 'First play K or KL'],
        ['SB', 'Stolen bases', 'Each SB play'],
      ]),
      const _Heading(3, 'Pitching'),
      const _Para('Pitchers are listed in the order they appeared.'),
      const _Table([
        ['Column', 'Meaning', 'Counted from'],
        ['IP', 'Innings pitched (.1 and .2 are thirds)', 'Batters put out'],
        ['BF', 'Batters faced', 'Every active at-bat'],
        ['H, BB, SO, HR', 'Hits, walks, strikeouts, home runs allowed', 'As for batting'],
        ['R', 'Runs allowed', 'Batters faced who later scored'],
        ['NP', 'Number of pitches', "The at-bat's pitch count"],
      ]),
      const _Para('A pitcher is charged with every batter they faced, including runs those batters score later off '
          'another pitcher.'),
      const _Heading(3, 'The scoreline'),
      const _Para('The top-right corner shows R, H and E for each team, away first, as in a box score. Runs and hits '
          'match the batting Totals. Errors count every play scored E against the team in the field, both reaching '
          'base on an error and moving up on one later.'),
      const _Heading(2, 'Your data', 'your-data'),
      ...keepsDataInBrowser
          ? [
              const _Para('In a web browser, Scorecard keeps its data in the browser, on that device only: nothing '
                  'is sent anywhere. Each browser, and each device, has its own separate data. Only one tab can '
                  'use it at a time; a second tab waits until the first is closed.'),
              const _Para('The browser keeps the data until you clear its data for this site, and Scorecard asks it '
                  'not to clear it to free up space. Some browsers clear it anyway, or after weeks without a visit '
                  '(Safari, unless the app is on the Home Screen), so export a copy now and then.'),
              const _Para('Click **Data** for:'),
              const _List([
                '**Export:** downloads everything as one file, `scorecard-YYYY-MM-DD.db`. It is your backup, and '
                    'the way to move the data to another browser or computer.',
                '**Import:** replaces the data in this browser with a file. It takes a file exported here, or the '
                    '`scorecard.db` of the Java app or `scorecard-flutter.db` of the desktop app, from their '
                    '`~/.scorecard` folders. It says what the file holds before replacing anything.',
              ]),
              const _Para('To use your web data in the desktop app, export it and save the file as '
                  '`~/.scorecard/scorecard-flutter.db` while the app is closed.'),
            ]
          : [
              _Para('Everything is kept in one file, `$databaseLocation`. Copy it to back it up or to move to '
                  'another computer; it holds all teams, players and games.'),
              const _Para('It uses the same tables as the Java Scorecard app, and the same file works in the web '
                  "version's **Data** window: export there and import here by copying the file, or the other way "
                  'round.'),
            ],
      const _Heading(2, 'Quick reference and troubleshooting', 'reference'),
      const _Heading(3, 'Mouse, touch and keys'),
      const _Table([
        ['To', 'Do this'],
        ['Open an at-bat for editing', 'Click its cell; **Esc** closes it'],
        ['Start or stop an at-bat', 'Click **Active** in the box'],
        ['Pick the batter or pitcher', 'Click **Batter** or **Pitcher** in the box'],
        ['Add a pitch, ball, strike, inning, spot or RBI', 'Click its label in the box'],
        ['Take one away', 'Right-click its label in the box, or press and hold it'],
        ['Record or see the plays', 'Click the diamond in the box'],
        ['Read the plays without opening them', 'Rest the mouse on the diamond, or press and hold it'],
        ['Edit a row in any list', 'Double-click it'],
        ['Open help for the current window', 'Click **Help**, or press **F1**'],
      ]),
      const _Heading(3, 'Scoring a half-inning, step by step'),
      const _List([
        'Click the team\'s tab (the team at bat).',
        'Click the next cell down the column, then **Active** in the box. The batter and pitcher fill in.',
        'Click **Balls** and **Strikes** as pitches are thrown.',
        "When the at-bat ends, click the diamond and enter the batter's result.",
        'When a runner moves up later, click their diamond again and add a play with the new base and **By batter**.',
        'Set **RBIs** on the at-bat of the batter who drove in runs.',
      ], numbered: true),
      const _Heading(3, 'Troubleshooting'),
      _List([
        '**Nothing happens when I click a cell:** no game is open. Click **Games**, then open or create one.',
        "**The batter didn't fill in:** nobody has batted in that spot earlier in the game, or the spot's earlier "
            'at-bat has no batter picked. Pick the batter once.',
        '**A player is missing from the picker:** the picker shows players on the team as of the game date. Check '
            'their team and the date they joined under **Players**, or use **Add**.',
        "**A stat looks wrong:** check the first play's abbreviation. Stats only recognize the standard codes listed "
            'under [Abbrevs](#abbrevs), and turned-off at-bats are not counted.',
        keepsDataInBrowser
            ? '**Moving to another computer or browser:** click **Data**, **Export** here, then **Import** there.'
            : '**Moving to another computer:** copy `$databaseLocation`; it holds all teams, players and games.',
        if (keepsDataInBrowser)
          '**"Scorecard is open in another tab":** close the other tab, and this one opens by itself.',
      ]),
      const _Para('[Back to the top](#contents)'),
    ];
