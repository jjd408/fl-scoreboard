import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/day.dart';
import '../data/models.dart';
import 'common.dart';
import 'help.dart';
import 'names.dart';

// ---------------------------------------------------------------- Teams

/// What the user chose when editing a team: a correction to the current name
/// and city, or a change that takes effect on [effective].
typedef TeamEdit = ({bool correction, DateTime? effective});

/// Shows a form for a team's name and city. When editing, it also asks
/// whether the edit corrects a mistake or is a real change, such as a move to
/// a new city, that takes effect on a date. If the user clicks OK, copies the
/// values into [team] and returns what they chose; returns null if they
/// cancel. [history] is the team's past names and cities, or empty for a new team.
Future<TeamEdit?> editTeam(BuildContext context, String title, Team team, List<TeamEra> history) async {
  final result = await showDialog<(String, String, TeamEdit)>(
      context: context, builder: (_) => _TeamForm(title: title, team: team, history: history));
  if (result == null) return null;
  team
    ..name = result.$1
    ..city = result.$2;
  return result.$3;
}

class _TeamForm extends StatefulWidget {
  final String title;
  final Team team;
  final List<TeamEra> history;
  const _TeamForm({required this.title, required this.team, required this.history});

  @override
  State<_TeamForm> createState() => _TeamFormState();
}

class _TeamFormState extends State<_TeamForm> {
  late final _name = TextEditingController(text: widget.team.name);
  late final _city = TextEditingController(text: widget.team.city);
  final _date = TextEditingController(text: showDay(today()));
  bool _correction = true;

  bool get _isNew => widget.team.id == 0;

  /// Lists past names and cities, one per line, such as "Athletics, Oakland until 2025-01-01".
  String _historyText() => [
        for (final era in widget.history)
          [
            era.name,
            if (era.city.isNotEmpty) ', ${era.city}',
            if (era.startDate != null) ' from ${dayText(era.startDate)}',
            if (era.endDate != null) ' until ${dayText(era.endDate)}',
          ].join()
      ].join('\n');

  Future<void> _ok() async {
    if (_name.text.trim().isEmpty) {
      await showInfo(context, widget.title, 'Please enter a team name.');
      return;
    }
    TeamEdit edit = (correction: true, effective: null);
    if (!_isNew && !_correction) {
      final date = await readDate(context, _date, widget.title);
      if (date == null) return;
      edit = (correction: false, effective: date);
    }
    if (mounted) Navigator.pop(context, (_name.text.trim(), _city.text.trim(), edit));
  }

  @override
  Widget build(BuildContext context) => FormDialog(
        title: widget.title,
        help: HelpTopic.teams,
        onOk: _ok,
        rows: [
          ('Name:', SizedBox(width: 260, child: TextField(controller: _name, autofocus: true, onSubmitted: (_) => _ok()))),
          ('City:', SizedBox(width: 260, child: TextField(controller: _city, onSubmitted: (_) => _ok()))),
        ],
        below: _isNew
            ? const []
            : [
                const SizedBox(height: 8),
                RadioGroup<bool>(
                  groupValue: _correction,
                  onChanged: (v) => setState(() => _correction = v ?? true),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const RadioListTile<bool>(
                        value: true, dense: true, title: Text('Correct a mistake (changes every date)')),
                    RadioListTile<bool>(
                      value: false,
                      dense: true,
                      title: Row(children: [
                        const Text('Change effective: '),
                        DateField(controller: _date, enabled: !_correction),
                      ]),
                    ),
                  ]),
                ),
                if (widget.history.length > 1)
                  InputDecorator(
                    decoration: const InputDecoration(labelText: 'History', border: OutlineInputBorder()),
                    child: Text(_historyText()),
                  ),
              ],
      );
}

// ---------------------------------------------------------------- Players

/// Shows a form for a player's name, number and team, plus the date the
/// player joins (for a new player) or a team or number change takes effect,
/// starting at [date] (today if null). If the user clicks OK, copies the
/// values into [player] and returns the date; returns null if they cancel.
Future<DateTime?> editPlayer(BuildContext context, String title, Player player, List<Team> teams,
    {required bool isNew, DateTime? date}) async {
  final result = await showDialog<(String, int, int, DateTime)>(
    context: context,
    builder: (_) => _PlayerForm(title: title, player: player, teams: teams, isNew: isNew, date: date ?? today()),
  );
  if (result == null) return null;
  player
    ..name = result.$1
    ..number = result.$2
    ..teamId = result.$3;
  return result.$4;
}

class _PlayerForm extends StatefulWidget {
  final String title;
  final Player player;
  final List<Team> teams;
  final bool isNew;
  final DateTime date;
  const _PlayerForm(
      {required this.title, required this.player, required this.teams, required this.isNew, required this.date});

  @override
  State<_PlayerForm> createState() => _PlayerFormState();
}

class _PlayerFormState extends State<_PlayerForm> {
  late final _name = TextEditingController(text: widget.player.name);
  late final _number = TextEditingController(text: '${widget.player.number}');
  late final _date = TextEditingController(text: showDay(widget.date));
  late int _teamId = widget.player.teamId;

  Future<void> _ok() async {
    if (_name.text.trim().isEmpty) {
      await showInfo(context, widget.title, "Please enter the player's name.");
      return;
    }
    final number = int.tryParse(_number.text.trim().isEmpty ? '0' : _number.text.trim());
    if (number == null || number < 0 || number > 99) {
      await showInfo(context, widget.title, 'Please enter a number from 0 to 99.');
      return;
    }
    final date = await readDate(context, _date, widget.title);
    if (date == null || !mounted) return;
    Navigator.pop(context, (_name.text.trim(), number, _teamId, date));
  }

  @override
  Widget build(BuildContext context) => FormDialog(
        title: widget.title,
        help: HelpTopic.players,
        onOk: _ok,
        rows: [
          ('Name:', SizedBox(width: 260, child: TextField(controller: _name, autofocus: true, onSubmitted: (_) => _ok()))),
          (
            'Number:',
            SizedBox(
              width: 80,
              child: TextField(
                controller: _number,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
                onSubmitted: (_) => _ok(),
              ),
            )
          ),
          (
            'Team:',
            choiceField<int>([(0, '(none)'), for (final t in widget.teams) (t.id, t.name)], _teamId,
                (v) => setState(() => _teamId = v))
          ),
          (widget.isNew ? 'Joined on:' : 'Team/number change effective:', DateField(controller: _date)),
        ],
      );
}

// ---------------------------------------------------------------- Games

/// Shows a form for a game's date, teams and game number. The team lists show
/// each team's name and city as of the date entered. Once a game has at-bats,
/// only its date and game number can be changed. If the user clicks OK,
/// copies the values into [game] and returns true.
Future<bool> editGame(BuildContext context, String title, Game game, ScoreDb db) async =>
    await showDialog<bool>(context: context, builder: (_) => _GameForm(title: title, game: game, db: db)) ?? false;

class _GameForm extends StatefulWidget {
  final String title;
  final Game game;
  final ScoreDb db;
  const _GameForm({required this.title, required this.game, required this.db});

  @override
  State<_GameForm> createState() => _GameFormState();
}

class _GameFormState extends State<_GameForm> {
  late final _date = TextEditingController(text: showDay(widget.game.date ?? today()));
  late int _awayId = widget.game.awayTeamId;
  late int _homeId = widget.game.homeTeamId;
  late int _number = widget.game.gameNumber < 1 ? 1 : widget.game.gameNumber;
  List<Team> _teams = [];
  DateTime? _teamsDate;
  bool _teamsLocked = false;

  ScoreDb get db => widget.db;

  @override
  void initState() {
    super.initState();
    _loadTeams(widget.game.date ?? today());
    if (widget.game.id != 0) {
      db.games.countAtbats(widget.game.id).then((n) {
        if (mounted) setState(() => _teamsLocked = n > 0);
      }, onError: (Object e) {
        if (mounted) setState(() => _teamsLocked = true);
      });
    }
  }

  /// Fills both team lists with the teams as of [date].
  Future<void> _loadTeams(DateTime date) async {
    try {
      final teams = await db.teams.findAll(date);
      teams.sort((a, b) => Names.ofTeam(a).toLowerCase().compareTo(Names.ofTeam(b).toLowerCase()));
      if (mounted) {
        setState(() {
          _teams = teams;
          _teamsDate = date;
        });
      }
    } catch (e) {
      if (mounted) await showError(context, 'Could not load the teams.', e);
    }
  }

  /// When a full date is typed, shows the teams' names as of that date.
  void _dateChanged(String text) {
    final date = parseDay(text);
    if (date != null && date != _teamsDate) _loadTeams(date);
  }

  Future<void> _ok() async {
    final date = await readDate(context, _date, widget.title);
    if (date == null || !mounted) return;
    String? problem;
    if (_awayId == 0 || _homeId == 0) {
      problem = 'Please choose both teams.';
    } else if (_awayId == _homeId) {
      problem = 'The away and home teams must be different.';
    } else {
      try {
        final others = await db.games.findByDate(date);
        if (others.any((o) =>
            o.id != widget.game.id && o.gameNumber == _number && o.awayTeamId == _awayId && o.homeTeamId == _homeId)) {
          problem = 'That game is already entered. For a doubleheader, use game number 2.';
        }
      } catch (e) {
        if (mounted) await showError(context, 'Could not check for a duplicate game.', e);
      }
    }
    if (!mounted) return;
    if (problem != null) {
      await showInfo(context, widget.title, problem);
      return;
    }
    widget.game
      ..date = date
      ..awayTeamId = _awayId
      ..homeTeamId = _homeId
      ..gameNumber = _number;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final choices = [(0, ''), for (final t in _teams) (t.id, Names.ofTeam(t))];
    return FormDialog(
      title: widget.title,
      help: HelpTopic.games,
      onOk: _ok,
      rows: [
        ('Date:', DateField(controller: _date, onChanged: _dateChanged)),
        ('Away:', choiceField<int>(choices, _awayId, (v) => setState(() => _awayId = v), enabled: !_teamsLocked)),
        ('Home:', choiceField<int>(choices, _homeId, (v) => setState(() => _homeId = v), enabled: !_teamsLocked)),
        (
          'Game number:',
          Row(mainAxisSize: MainAxisSize.min, children: [
            NumberField(value: _number, min: 1, max: 9, onChanged: (v) => setState(() => _number = v)),
            const SizedBox(width: 8),
            Text('2 for the second game of a doubleheader', style: Theme.of(context).textTheme.bodySmall),
          ])
        ),
      ],
      below: [
        if (_teamsLocked)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text("The teams can't be changed once at-bats are recorded."),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Plays

const _bases = ['None', 'First', 'Second', 'Third', 'Home'];
const _outs = ['None', '1', '2', '3'];

/// The fielding positions, at their scoring numbers.
const _fields = [
  'None', '1 – Pitcher', '2 – Catcher', '3 – First base', '4 – Second base', '5 – Third base', //
  '6 – Shortstop', '7 – Left field', '8 – Center field', '9 – Right field',
];

/// Shows a form for a play: what happened (a scoring abbreviation), the count
/// when it happened, where the ball was played, the base the batter reached
/// and the out it made, and for a runner, which batter's play moved them up.
/// It offers [abbrevs] to pick from, and the batting-order spots with the
/// batters in [lineup]: its index is the spot, 1 to 9, and a blank name is a
/// spot with no batter picked. If the user clicks OK, copies the values into
/// [play] and returns true.
Future<bool> editPlay(BuildContext context, String title, Play play, List<Abbrev> abbrevs, List<String> lineup) async =>
    await showDialog<bool>(
        context: context, builder: (_) => _PlayForm(title: title, play: play, abbrevs: abbrevs, lineup: lineup)) ??
    false;

class _PlayForm extends StatefulWidget {
  final String title;
  final Play play;
  final List<Abbrev> abbrevs;
  final List<String> lineup;
  const _PlayForm({required this.title, required this.play, required this.abbrevs, required this.lineup});

  @override
  State<_PlayForm> createState() => _PlayFormState();
}

class _PlayFormState extends State<_PlayForm> {
  late final Play p = widget.play;
  late int _abbrevId = p.abbrevId;
  // The same limits as the at-bat's own count.
  late int _pitches = p.pitches.clamp(0, 99);
  late int _balls = p.balls.clamp(0, 4);
  late int _strikes = p.strikes.clamp(0, 3);
  late int _field = p.field.clamp(0, _fields.length - 1);
  late int _base = p.base.clamp(0, _bases.length - 1);
  late int _out = p.out.clamp(0, _outs.length - 1);
  late int _advancedBy = p.advancedBy.clamp(0, 9);
  late final _comment = TextEditingController(text: p.comment ?? '');

  void _ok() {
    final comment = _comment.text.trim();
    p
      ..abbrevId = _abbrevId
      ..pitches = _pitches
      ..balls = _balls
      ..strikes = _strikes
      ..field = _field
      ..advancedBy = _advancedBy
      ..base = _base
      ..out = _out
      ..comment = comment.isEmpty ? null : comment;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    List<(int, String)> indexed(List<String> labels) => [for (var i = 0; i < labels.length; i++) (i, labels[i])];
    final spots = [
      (0, 'None'),
      for (var spot = 1; spot <= 9; spot++)
        if (spot < widget.lineup.length ? widget.lineup[spot] : '' case final name)
          (spot, name.trim().isEmpty ? '$spot' : '$spot – $name'),
    ];
    return FormDialog(
      title: widget.title,
      help: HelpTopic.playForm,
      onOk: _ok,
      rows: [
        (
          'Play:',
          choiceField<int>([(0, ''), for (final a in widget.abbrevs) (a.id, '${a.abbrev} – ${a.description}')], _abbrevId,
              (v) => setState(() => _abbrevId = v))
        ),
        ('Pitches:', NumberField(value: _pitches, min: 0, max: 99, onChanged: (v) => setState(() => _pitches = v))),
        ('Balls:', NumberField(value: _balls, min: 0, max: 4, onChanged: (v) => setState(() => _balls = v))),
        ('Strikes:', NumberField(value: _strikes, min: 0, max: 3, onChanged: (v) => setState(() => _strikes = v))),
        ('Played to:', choiceField<int>(indexed(_fields), _field, (v) => setState(() => _field = v))),
        ('Base:', choiceField<int>(indexed(_bases), _base, (v) => setState(() => _base = v))),
        ('Out:', choiceField<int>(indexed(_outs), _out, (v) => setState(() => _out = v))),
        (
          'By batter:',
          Tooltip(
            message: 'The batter whose play moved this runner up, by spot in the batting order',
            child: choiceField<int>(spots, _advancedBy, (v) => setState(() => _advancedBy = v)),
          )
        ),
        (
          'Comment:',
          SizedBox(
            width: 260,
            child: TextField(
              controller: _comment,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
            ),
          )
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Abbrevs

/// Shows a small form for a scoring abbreviation and its description. If the
/// user clicks OK, copies the values into [abbrev] and returns true.
Future<bool> editAbbrev(BuildContext context, String title, Abbrev abbrev, ScoreDb db) async =>
    await showDialog<bool>(context: context, builder: (_) => _AbbrevForm(title: title, abbrev: abbrev, db: db)) ??
    false;

class _AbbrevForm extends StatefulWidget {
  final String title;
  final Abbrev abbrev;
  final ScoreDb db;
  const _AbbrevForm({required this.title, required this.abbrev, required this.db});

  @override
  State<_AbbrevForm> createState() => _AbbrevFormState();
}

class _AbbrevFormState extends State<_AbbrevForm> {
  late final _abbrev = TextEditingController(text: widget.abbrev.abbrev);
  late final _description = TextEditingController(text: widget.abbrev.description);

  Future<void> _ok() async {
    final text = _abbrev.text.trim();
    String? problem;
    if (text.isEmpty) {
      problem = 'Please enter the abbreviation.';
    } else {
      try {
        final existing = await widget.db.abbrevs.findByAbbrev(text);
        if (existing != null && existing.id != widget.abbrev.id) problem = '"$text" is already entered.';
      } catch (e) {
        if (mounted) await showError(context, 'Could not check for a duplicate abbreviation.', e);
        return;
      }
    }
    if (!mounted) return;
    if (problem != null) {
      await showInfo(context, widget.title, problem);
      return;
    }
    widget.abbrev
      ..abbrev = text
      ..description = _description.text.trim();
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => FormDialog(
        title: widget.title,
        help: HelpTopic.abbrevs,
        onOk: _ok,
        rows: [
          ('Abbrev:', SizedBox(width: 100, child: TextField(controller: _abbrev, autofocus: true, onSubmitted: (_) => _ok()))),
          ('Description:', SizedBox(width: 320, child: TextField(controller: _description, onSubmitted: (_) => _ok()))),
        ],
      );
}

// ---------------------------------------------------------------- Picking a player

/// Shows a dialog listing the players who were on team [teamId] on [date], and
/// returns the player picked, or null if none was. Double-clicking a player
/// or pressing OK picks them. Add makes a new player for the team, even when
/// it has none yet. The player with [selectedId] starts out selected.
Future<Player?> choosePlayer(BuildContext context, String title, ScoreDb db, int teamId, DateTime date, int selectedId) =>
    showDialog<Player>(
      context: context,
      builder: (_) => _PlayerChooser(title: title, db: db, teamId: teamId, date: date, selectedId: selectedId),
    );

class _PlayerChooser extends StatefulWidget {
  final String title;
  final ScoreDb db;
  final int teamId;
  final DateTime date;
  final int selectedId;
  const _PlayerChooser(
      {required this.title, required this.db, required this.teamId, required this.date, required this.selectedId});

  @override
  State<_PlayerChooser> createState() => _PlayerChooserState();
}

class _PlayerChooserState extends State<_PlayerChooser> {
  List<Player> _players = [];
  late int _selectedId = widget.selectedId;
  bool _byNumber = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final players = await widget.db.players.findByTeam(widget.teamId, widget.date);
      if (mounted) setState(() => _players = players);
    } catch (e) {
      if (mounted) await showError(context, 'Could not load the players.', e);
    }
  }

  Player? get _selected => _players.where((p) => p.id == _selectedId).firstOrNull;

  /// Makes a new player, starting out on this team as of this date, and selects them.
  Future<void> _add() async {
    final player = Player(teamId: widget.teamId);
    final ok = await attempt(context, 'New Player', 'Could not save the player.', () async {
      final teams = await widget.db.teams.findAll();
      if (!mounted) return;
      final from = await editPlayer(context, 'New Player', player, teams, isNew: true, date: widget.date);
      if (from == null) return;
      await widget.db.players.insert(player, from);
    });
    if (!ok || player.id == 0 || !mounted) return;
    await _reload();
    if (!mounted) return;
    if (_players.any((p) => p.id == player.id)) {
      setState(() => _selectedId = player.id);
    } else {
      // The user moved them to another team, or joined them after this date.
      await showInfo(context, widget.title,
          "${player.name} was added, but wasn't on this team on ${showDay(widget.date)}, so isn't listed here.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final players = [..._players]
      ..sort((a, b) => _byNumber ? a.number - b.number : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final selected = _selected;
    return HelpKey(
      topic: HelpTopic.pickingPlayers,
      child: AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 320,
          height: 360,
          child: DecoratedBox(
            decoration: BoxDecoration(border: Border.all(color: theme.dividerColor)),
            child: Column(children: [
              Material(
                color: theme.colorScheme.surfaceContainerHigh,
                child: Row(children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _byNumber = false),
                      child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Text('Name', style: TextStyle(fontWeight: FontWeight.bold))),
                    ),
                  ),
                  SizedBox(
                    width: 70,
                    child: InkWell(
                      onTap: () => setState(() => _byNumber = true),
                      child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Text('Number',
                              textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.bold))),
                    ),
                  ),
                ]),
              ),
              Expanded(
                child: ListView(children: [
                  for (final p in players)
                    Material(
                      color: p.id == _selectedId ? theme.colorScheme.primaryContainer : Colors.transparent,
                      child: InkWell(
                        onTap: () => setState(() => _selectedId = p.id),
                        onDoubleTap: () => Navigator.pop(context, p),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Row(children: [
                            Expanded(child: Text(p.name, overflow: TextOverflow.ellipsis)),
                            SizedBox(width: 58, child: Text('${p.number}', textAlign: TextAlign.end)),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: _add, child: const Text('Add')),
          helpButton(context, HelpTopic.pickingPlayers),
          TextButton(onPressed: selected == null ? null : () => Navigator.pop(context, selected), child: const Text('OK')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ],
      ),
    );
  }
}
