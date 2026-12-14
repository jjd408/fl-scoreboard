import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'data/database.dart';
import 'platform/open_db.dart';
import 'ui/scorecard_page.dart';

/// Keeps a baseball scorecard at-bat by at-bat: a Flutter version of the Java
/// Scorecard app, using the same database tables.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    // Right-click takes one away from a count, so the browser's own menu mustn't open.
    await BrowserContextMenu.disableContextMenu();
  }
  await waitForOtherTabs(
    onWaiting: () => runApp(
      const _Notice(
        'Scorecard is open in another tab',
        "Close it there and Scorecard will open here. Only one tab can use the data at a time, so that neither "
            "overwrites the other's changes.",
      ),
    ),
  );
  if (keepsDataInBrowser) unawaited(keepData());
  ScoreDb db;
  try {
    db = await openAppDatabase();
  } catch (e) {
    runApp(_Notice('Scorecard could not start', 'Could not open $databaseLocation\n\n$e'));
    return;
  }
  runApp(ScorecardApp(db: db));
}

class ScorecardApp extends StatelessWidget {
  final ScoreDb db;
  const ScorecardApp({super.key, required this.db});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Scorecard',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1F6FD0)),
          visualDensity: VisualDensity.compact,
        ),
        home: ScorecardPage(db: db),
      );
}

/// A message shown in place of the app when it can't open (yet).
class _Notice extends StatelessWidget {
  final String title;
  final String message;
  const _Notice(this.title, this.message);

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Scorecard',
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 12),
                SelectableText(message),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
