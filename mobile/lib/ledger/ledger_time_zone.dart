import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;

class LedgerTimeZoneException implements Exception {
  const LedgerTimeZoneException(this.timeZoneId);

  final String timeZoneId;
}

class LedgerTimeZone {
  LedgerTimeZone._();

  static bool _initialized = false;

  static void _ensureInitialized() {
    if (_initialized) return;
    timezone_data.initializeTimeZones();
    _initialized = true;
  }

  static DateTime today(String timeZoneId, {DateTime? instant}) {
    _ensureInitialized();
    final location = _location(timeZoneId);
    final local = timezone.TZDateTime.from(instant ?? DateTime.now(), location);
    return DateTime(local.year, local.month, local.day);
  }

  static String dateForInstant(DateTime instant, String timeZoneId) {
    _ensureInitialized();
    final local = timezone.TZDateTime.from(instant, _location(timeZoneId));
    return _dateOnly(DateTime(local.year, local.month, local.day));
  }

  static DateTime occurrenceForDate({
    required DateTime date,
    required DateTime now,
    required String timeZoneId,
  }) {
    _ensureInitialized();
    final location = _location(timeZoneId);
    final localNow = timezone.TZDateTime.from(now, location);
    if (date.year == localNow.year &&
        date.month == localNow.month &&
        date.day == localNow.day) {
      return now.toUtc();
    }
    return timezone.TZDateTime(
      location,
      date.year,
      date.month,
      date.day,
      localNow.hour,
      localNow.minute,
      localNow.second,
      localNow.millisecond,
      localNow.microsecond,
    ).toUtc();
  }

  static bool isQualifying({
    required String activityDate,
    required String recordedInstant,
    required String timeZoneId,
  }) {
    final effectiveToday = today(
      timeZoneId,
      instant: DateTime.parse(recordedInstant),
    );
    final activityDay = DateTime.parse(activityDate);
    final elapsedDays =
        DateTime.utc(
              effectiveToday.year,
              effectiveToday.month,
              effectiveToday.day,
            )
            .difference(
              DateTime.utc(
                activityDay.year,
                activityDay.month,
                activityDay.day,
              ),
            )
            .inDays;
    return elapsedDays >= 0 && elapsedDays <= 7;
  }

  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  static timezone.Location _location(String timeZoneId) {
    try {
      return timezone.getLocation(timeZoneId);
    } on timezone.LocationNotFoundException {
      throw LedgerTimeZoneException(timeZoneId);
    }
  }
}
