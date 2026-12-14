import 'dart:io';
import 'dart:typed_data';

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

/// Whether the data is kept out of reach of the user's files, so the app
/// offers Export and Import instead: true only on the web.
const bool keepsDataInBrowser = false;

/// Waits until no other copy of the app has the database open. On a
/// desktop or phone there is only ever one, so it returns at once.
Future<void> waitForOtherTabs({required void Function() onWaiting}) async {}

/// Asks the browser to keep the data rather than clear it to free space.
/// Returns whether it will. Files are always kept.
Future<bool> keepData() async => true;

/// Downloads a copy of the database. Web only.
Future<void> exportData() => throw UnsupportedError('Export is for the web version');

/// Lets the user pick a database file. Web only.
Future<Uint8List?> pickDataFile() => throw UnsupportedError('Import is for the web version');

/// Checks a picked database file and says what it holds. Web only.
Future<DataSummary> checkImport(Uint8List bytes) => throw UnsupportedError('Import is for the web version');

/// Replaces the data with the file last checked. Web only.
Future<void> replaceData(ScoreDb current) => throw UnsupportedError('Import is for the web version');
