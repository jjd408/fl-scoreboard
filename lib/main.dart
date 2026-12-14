import 'package:material_ui/material_ui.dart';

import 'data/database.dart';
import 'platform/open_db.dart';
import 'ui/scorecard_page.dart';

/// Keeps a baseball scorecard at-bat by at-bat: a Flutter version of the Java
/// Scorecard app, using the same database tables.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ScoreDb db;
  try {
    db = await openAppDatabase();
  } catch (e) {
    runApp(_StartupError('Could not open $databaseLocation\n\n$e'));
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

class _StartupError extends StatelessWidget {
  final String message;
  const _StartupError(this.message);

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Scorecard',
        home: Scaffold(
          body: Center(child: Padding(padding: const EdgeInsets.all(24), child: SelectableText(message))),
        ),
      );
}
