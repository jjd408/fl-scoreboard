# Scorecard (Flutter)

A Flutter port of the Java Swing Scorecard app in `~/projects/scorecard`: keep a baseball scorecard at-bat by
at-bat, with each at-bat drawn like a box on a paper card, plus the line score and each team's batting and pitching
stats.

Everything the Java app does is here: teams and players with history (moves, renames, trades, removals), one-click
scoring (click to add, right-click or long-press to take away), batter/pitcher autofill, plays with abbreviations,
fielders and "by batter", the plays drawn on the diamond, play sentences on hover, stats, the scoreline, "Add MLB
Teams", "Add Standard Abbrevs", and the built-in manual (Help button or F1).

## Data

The database uses the same SQLite tables as the Java app (schema version 7), so each app can read the other's files.

- **Desktop:** `~/.scorecard/scorecard-flutter.db`. The first time it runs, if the Java app's
  `~/.scorecard/scorecard.db` exists, it starts as a copy of it. The Java app's file is never written to. Set
  `SCORECARD_DB=/path/to/file.db` to use a different file. To share one file with the Java app, point
  `SCORECARD_DB` at `~/.scorecard/scorecard.db`.
- **Android/iOS:** the app's documents folder.
- **Web:** the browser's storage for the site (SQLite via `web/sqlite3.wasm`), on that device only. The **Data**
  button exports it to a `.db` file and imports one (an export, or the Java or desktop app's file, which is
  upgraded if it is older). Only one tab uses it at a time; a second tab waits until the first is closed.

## Web version

It is published on GitHub Pages at https://jjd408.github.io/fl-scoreboard/. Every push to `main` runs
`.github/workflows/pages.yml`, which analyzes, tests, builds and publishes it. To build the same thing locally:

```
flutter build web --release --web-content-hash --base-href /fl-scoreboard/
```

`build/web` is a set of static files that any web server can host; it must serve `sqlite3.wasm` as
`application/wasm`. Use `--base-href /` to host it at the root of a site.

## Layout

- `lib/data/`: models, `database.dart` (schema, upgrades, DAOs), `stats.dart`, and `bundled.dart` (the MLB teams
  and standard abbreviations).
- `lib/ui/`: `scorecard_page.dart` (main window), `atbat_cell.dart` (the drawn cell), `scorecard_model.dart` (game
  state, autofill, lineup, stats), `lists.dart`, `forms.dart` and `data_dialog.dart` (dialogs), and `help.dart`
  (the manual).
- `lib/platform/`: opens the database for desktop, mobile or web, plus the web version's export, import and
  one-tab lock.

## Running

```
flutter test
flutter run -d linux      # needs clang and libgtk-3-dev: sudo apt install clang libgtk-3-dev
flutter run -d chrome
```

On Linux the desktop build uses the system `libsqlite3`.
