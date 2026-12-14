/// Opens the app's database in the right place for the platform it runs on.
library;

export 'open_db_io.dart' if (dart.library.js_interop) 'open_db_web.dart';
