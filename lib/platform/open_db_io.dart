import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as mobile;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/database.dart';

/// Where the data is kept, for showing to the user.
String databaseLocation = '';

/// Opens the scorecard database.
///
/// On a desktop it is `~/.scorecard/scorecard-flutter.db`, or the file named
/// by the SCORECARD_DB environment variable. The first time, if the Java
/// Scorecard app's `~/.scorecard/scorecard.db` exists, it starts as a copy of
/// that, so the games already scored carry over; the Java app's own file is
/// never changed. On a phone or tablet it is in the app's documents folder.
Future<ScoreDb> openAppDatabase() async {
  if (Platform.isAndroid || Platform.isIOS) {
    final dir = await getApplicationDocumentsDirectory();
    databaseLocation = p.join(dir.path, 'scorecard.db');
    return ScoreDb.open(mobile.databaseFactory, databaseLocation);
  }
  sqfliteFfiInit();
  final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';
  final folder = p.join(home, '.scorecard');
  final override = Platform.environment['SCORECARD_DB'];
  databaseLocation = override != null && override.isNotEmpty ? override : p.join(folder, 'scorecard-flutter.db');
  final file = File(databaseLocation);
  if (override == null && !file.existsSync()) {
    await Directory(folder).create(recursive: true);
    final javaDb = File(p.join(folder, 'scorecard.db'));
    if (javaDb.existsSync()) {
      await javaDb.copy(databaseLocation);
    }
  }
  return ScoreDb.open(databaseFactoryFfi, databaseLocation);
}
