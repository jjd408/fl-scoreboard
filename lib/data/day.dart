/// Calendar dates without a time of day, like Java's LocalDate.
///
/// A date is a [DateTime] at midnight UTC, so comparing two of them compares
/// days. In the database and on screen they are ISO text, such as 2026-10-24,
/// which sorts by date.
library;

final _iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// Returns the date for year [y], month [m] and day [d].
DateTime day(int y, int m, int d) => DateTime.utc(y, m, d);

/// Today's date, where the user is.
DateTime today() {
  final now = DateTime.now();
  return day(now.year, now.month, now.day);
}

/// Returns the date written as YYYY-MM-DD, or null if [text] is null or isn't one.
/// Rejects dates that don't exist, such as 2026-02-30.
DateTime? parseDay(String? text) {
  if (text == null) return null;
  final m = _iso.firstMatch(text.trim());
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  final date = day(y, mo, d);
  return date.year == y && date.month == mo && date.day == d ? date : null;
}

/// Returns [date] as YYYY-MM-DD, or null for null.
String? dayText(DateTime? date) {
  if (date == null) return null;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-${two(date.month)}-${two(date.day)}';
}

/// [dayText] for a date that's known not to be null.
String showDay(DateTime date) => dayText(date)!;
