import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import '../data/database.dart';

/// Where the data is kept, for showing to the user.
String databaseLocation = "this browser's storage for the site";

/// Opens the scorecard database, kept in the browser's storage for this site.
/// SQLite runs in the page itself (from web/sqlite3.wasm) rather than in a
/// shared worker: the app is used in one tab at a time.
Future<ScoreDb> openAppDatabase() => ScoreDb.open(databaseFactoryFfiWebNoWebWorker, 'scorecard.db');
