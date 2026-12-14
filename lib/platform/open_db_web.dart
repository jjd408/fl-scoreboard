import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'package:web/web.dart' as web;

import '../data/database.dart';
import '../data/day.dart';

/// Where the data is kept, for showing to the user.
String databaseLocation = "this browser's storage for the site";

const _path = 'scorecard.db';
const _importPath = 'scorecard-import.db';

DatabaseFactory get _factory => databaseFactoryFfiWebNoWebWorker;

/// Opens the scorecard database, kept in the browser's storage for this site.
/// SQLite runs in the page itself (from web/sqlite3.wasm) rather than in a
/// shared worker: [waitForOtherTabs] makes sure only one tab has it open.
Future<ScoreDb> openAppDatabase() => ScoreDb.open(_factory, _path);

/// Whether the data is kept out of reach of the user's files, so the app
/// offers Export and Import instead: true only on the web.
const bool keepsDataInBrowser = true;

/// Waits until no other tab has the app open, then holds on to it for as
/// long as this page is open. Each tab keeps its own working copy of the
/// database, so two at once would overwrite each other's changes. If another
/// tab has it, calls [onWaiting] first; this tab then opens by itself as soon
/// as that one is closed.
Future<void> waitForOtherTabs({required void Function() onWaiting}) async {
  const name = 'scorecard-database';
  final locks = web.window.navigator.locks;
  final granted = Completer<bool>();
  // Holds the lock, if granted, until the promise this returns settles: never.
  JSPromise<JSAny?> hold(web.Lock? lock) {
    granted.complete(lock != null);
    return lock == null ? Future<JSAny?>.value().toJS : Completer<JSAny?>().future.toJS;
  }

  unawaited(locks.request(name, web.LockOptions(ifAvailable: true), hold.toJS).toDart);
  if (await granted.future) return;

  onWaiting();
  final released = Completer<void>();
  JSPromise<JSAny?> wait(web.Lock? lock) {
    released.complete();
    return Completer<JSAny?>().future.toJS;
  }

  unawaited(locks.request(name, wait.toJS).toDart);
  await released.future;
}

/// Asks the browser to keep the data rather than clear it to free space.
/// Returns whether it will.
Future<bool> keepData() async {
  try {
    final storage = web.window.navigator.storage;
    if ((await storage.persisted().toDart).toDart) return true;
    return (await storage.persist().toDart).toDart;
  } catch (_) {
    return false;
  }
}

/// Downloads a copy of the database as scorecard-YYYY-MM-DD.db.
Future<void> exportData() async {
  final bytes = await _factory.readDatabaseBytes(_path);
  final blob = web.Blob(<JSAny>[bytes.toJS].toJS, web.BlobPropertyBag(type: 'application/vnd.sqlite3'));
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = 'scorecard-${showDay(today())}.db';
  web.document.body!.append(link);
  link.click();
  link.remove();
  // Give the download time to start before letting go of the data.
  Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
}

/// Lets the user pick a database file. Returns its bytes, or null if they cancel.
Future<Uint8List?> pickDataFile() async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.db,.sqlite,.sqlite3,application/vnd.sqlite3,application/x-sqlite3';
  final picked = Completer<web.File?>();
  input.addEventListener(
    'change',
    ((web.Event _) {
      if (!picked.isCompleted) picked.complete(input.files?.item(0));
    }).toJS,
  );
  input.addEventListener(
    'cancel',
    ((web.Event _) {
      if (!picked.isCompleted) picked.complete(null);
    }).toJS,
  );
  input.click();
  final file = await picked.future;
  if (file == null) return null;
  return (await file.arrayBuffer().toDart).toDart.asUint8List();
}

/// Checks a picked database file and brings it up to date, keeping it
/// aside for [replaceData]. Says what it holds; throws [RuleError] if it
/// isn't a Scorecard database this version can use.
Future<DataSummary> checkImport(Uint8List bytes) async {
  await _factory.writeDatabaseBytes(_importPath, bytes);
  try {
    return await ScoreDb.prepareImport(_factory, _importPath);
  } catch (_) {
    await _factory.deleteDatabase(_importPath);
    rethrow;
  }
}

/// Replaces the data with the file [checkImport] last checked, then
/// reloads the page to open it.
Future<void> replaceData(ScoreDb current) async {
  final bytes = await _factory.readDatabaseBytes(_importPath);
  await current.close();
  await _factory.writeDatabaseBytes(_path, bytes);
  await _factory.deleteDatabase(_importPath);
  web.window.location.reload();
}
