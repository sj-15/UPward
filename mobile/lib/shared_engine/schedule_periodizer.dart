import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz_data;

import 'period_boundary.dart';
import 'period_evaluation_engine.dart';
import 'schedule_rule.dart';

/// Derives the [PeriodBoundary] that contains a given evaluation instant for
/// a habit described by a [ScheduleRule].
///
/// ## Design contract
/// - All calculations use the IANA time zone supplied to the constructor.
/// - Week-start is configurable; the period key embeds a short tag so keys
///   from different week-start configurations do not collide.
/// - Monthly periods span from the first instant of a calendar month to the
///   first instant of the next month in the user's time zone.
/// - Custom-interval periods start at the anchor date and repeat every
///   [ScheduleRule.intervalDays] days.
/// - [ScheduleKind.selectedWeekdays]: rest days return `null` from [periodFor].
///
/// ## Thread safety
/// Instances are stateless and may be reused.
class SchedulePeriodizer {
  SchedulePeriodizer(this._rule, this._timeZoneId) {
    _ensureTzInitialized();
    _location = tz.getLocation(_timeZoneId);
  }

  final ScheduleRule _rule;
  final String _timeZoneId;
  late final tz.Location _location;

  static bool _tzInitialized = false;
  static void _ensureTzInitialized() {
    if (_tzInitialized) return;
    tz_data.initializeTimeZones();
    _tzInitialized = true;
  }

  /// Returns the [PeriodBoundary] that contains [evaluationInstantMs] (a UTC
  /// epoch-milliseconds value), or `null` when the schedule has no obligation
  /// on the local calendar date of the instant (rest day for
  /// [ScheduleKind.selectedWeekdays]).
  PeriodBoundary? periodFor(int evaluationInstantMs) {
    final localDt = tz.TZDateTime.fromMillisecondsSinceEpoch(
        _location, evaluationInstantMs);
    return switch (_rule.kind) {
      ScheduleKind.daily => _daily(localDt),
      ScheduleKind.timesPerWeek =>
        _week(localDt, _rule.frequencyCount, PeriodScheduleKind.timesPerWeek),
      ScheduleKind.selectedWeekdays => _selectedWeekday(localDt),
      ScheduleKind.weeklyTotal =>
        _week(localDt, _rule.frequencyCount, PeriodScheduleKind.timesPerWeek),
      ScheduleKind.monthlyPeriodic => _monthly(localDt),
      ScheduleKind.customInterval => _customInterval(localDt),
    };
  }

  // ---------------------------------------------------------------------------
  // DAILY
  // ---------------------------------------------------------------------------

  PeriodBoundary _daily(tz.TZDateTime local) {
    final date = _localDate(local);
    final startMs = _dayStartMs(date);
    final endMs = _dayStartMs(_addDays(date, 1));
    final key = _fmtDate(date);
    return PeriodBoundary(
      periodKey: key,
      startEpochMillis: startMs,
      endExclusiveEpochMillis: endMs,
      schedule:
          PeriodSchedule(kind: PeriodScheduleKind.daily, frequencyCount: 1),
    );
  }

  // ---------------------------------------------------------------------------
  // TIMES_PER_WEEK / WEEKLY_TOTAL
  // ---------------------------------------------------------------------------

  PeriodBoundary _week(
      tz.TZDateTime local, int frequencyCount, PeriodScheduleKind scheduleKind) {
    final date = _localDate(local);
    final weekStartDate = _weekStartDate(date, _rule.weekStart);
    final weekEndDate = _addDays(weekStartDate, 7);

    final startMs = _dayStartMs(weekStartDate);
    final endMs = _dayStartMs(weekEndDate);

    // Derive ISO week number from weekStartDate
    final isoWeekFields = _isoWeekAndYear(weekStartDate);
    final weekTag = _weekStartTag(_rule.weekStart);
    final key =
        '${_pad4(isoWeekFields.$2)}-W${_pad2(isoWeekFields.$1)}-$weekTag';

    return PeriodBoundary(
      periodKey: key,
      startEpochMillis: startMs,
      endExclusiveEpochMillis: endMs,
      schedule: PeriodSchedule(kind: scheduleKind, frequencyCount: frequencyCount),
    );
  }

  // ---------------------------------------------------------------------------
  // SELECTED_WEEKDAYS
  // ---------------------------------------------------------------------------

  PeriodBoundary? _selectedWeekday(tz.TZDateTime local) {
    final date = _localDate(local);
    final dow = ScheduleWeekday.fromIso(date.weekday); // DateTime.weekday: 1=Mon
    if (!_rule.activeDays.contains(dow)) return null; // rest day

    final startMs = _dayStartMs(date);
    final endMs = _dayStartMs(_addDays(date, 1));
    return PeriodBoundary(
      periodKey: _fmtDate(date),
      startEpochMillis: startMs,
      endExclusiveEpochMillis: endMs,
      schedule:
          PeriodSchedule(kind: PeriodScheduleKind.daily, frequencyCount: 1),
    );
  }

  // ---------------------------------------------------------------------------
  // MONTHLY_PERIODIC
  // ---------------------------------------------------------------------------

  PeriodBoundary _monthly(tz.TZDateTime local) {
    final date = _localDate(local);
    final monthStart = DateTime.utc(date.year, date.month, 1);
    final monthEnd = DateTime.utc(date.year, date.month + 1, 1);

    final startMs = _dayStartMs(monthStart);
    final endMs = _dayStartMs(monthEnd);
    final key =
        '${_pad4(date.year)}-${_pad2(date.month)}';

    return PeriodBoundary(
      periodKey: key,
      startEpochMillis: startMs,
      endExclusiveEpochMillis: endMs,
      // Monthly uses TIMES_PER_WEEK(1) as passthrough until issue #12 adds
      // a MONTHLY_PERIODIC ScheduleKind to the shared evaluator enum.
      schedule:
          PeriodSchedule(kind: PeriodScheduleKind.timesPerWeek, frequencyCount: 1),
    );
  }

  // ---------------------------------------------------------------------------
  // CUSTOM_INTERVAL
  // ---------------------------------------------------------------------------

  PeriodBoundary _customInterval(tz.TZDateTime local) {
    final date = _localDate(local);
    final epochDay = _toEpochDay(date);
    final anchorDay = _rule.anchorEpochDay;
    final intervalDays = _rule.intervalDays;

    var delta = epochDay - anchorDay;
    if (delta < 0) delta = 0; // before anchor → clamp to first period

    final periodIndex = delta ~/ intervalDays;
    final periodStartDay = anchorDay + periodIndex * intervalDays;
    final periodEndDay = periodStartDay + intervalDays;

    final startDate = _fromEpochDay(periodStartDay);
    final endDate = _fromEpochDay(periodEndDay);

    final startMs = _dayStartMs(startDate);
    final endMs = _dayStartMs(endDate);

    final anchorStr = _fmtDate(_fromEpochDay(anchorDay));
    final key =
        '${_fmtDate(startDate)}+$anchorStr/$intervalDays';

    return PeriodBoundary(
      periodKey: key,
      startEpochMillis: startMs,
      endExclusiveEpochMillis: endMs,
      schedule:
          PeriodSchedule(kind: PeriodScheduleKind.daily, frequencyCount: 1),
    );
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// UTC epoch-milliseconds of midnight (00:00:00.000) in [_location] for
  /// [date] (year/month/day only; time-of-day fields are ignored).
  int _dayStartMs(DateTime date) {
    final localMidnight = tz.TZDateTime(
        _location, date.year, date.month, date.day);
    return localMidnight.millisecondsSinceEpoch;
  }

  /// Extracts only the year/month/day from a [tz.TZDateTime] as a plain
  /// [DateTime] (UTC, so it is safe to use with [DateTime.year] etc.).
  static DateTime _localDate(tz.TZDateTime local) =>
      DateTime.utc(local.year, local.month, local.day);

  /// Returns the date that is [n] days after [date].
  static DateTime _addDays(DateTime date, int n) =>
      DateTime.utc(date.year, date.month, date.day + n);

  /// Monday on or before [date] (or the configured week-start weekday).
  static DateTime _weekStartDate(DateTime date, ScheduleWeekday weekStart) {
    // DateTime.weekday: 1=Mon … 7=Sun, same as ScheduleWeekday.isoValue.
    final targetDow = weekStart.isoValue;
    final currentDow = date.weekday;
    final daysSinceStart = (currentDow - targetDow + 7) % 7;
    return _addDays(date, -daysSinceStart);
  }

  /// ISO week number and week-based year for [date].
  /// Returns (weekNumber, weekBasedYear).
  static (int, int) _isoWeekAndYear(DateTime date) {
    // Algorithm: Thursday of the same ISO week determines the year.
    // ISO week 1 is the week containing the first Thursday of the year.
    final thursday = date.add(Duration(days: (4 - date.weekday + 7) % 7));
    final jan1 = DateTime.utc(thursday.year, 1, 1);
    final week = ((thursday.difference(jan1).inDays) ~/ 7) + 1;
    return (week, thursday.year);
  }

  static int _toEpochDay(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day)
              .millisecondsSinceEpoch ~/
          86400000;

  static DateTime _fromEpochDay(int epochDay) =>
      DateTime.utc(1970, 1, 1).add(Duration(days: epochDay));

  static String _fmtDate(DateTime d) =>
      '${_pad4(d.year)}-${_pad2(d.month)}-${_pad2(d.day)}';

  static String _pad2(int v) => v.toString().padLeft(2, '0');
  static String _pad4(int v) => v.toString().padLeft(4, '0');

  static String _weekStartTag(ScheduleWeekday dow) => switch (dow) {
        ScheduleWeekday.monday => 'mon',
        ScheduleWeekday.tuesday => 'tue',
        ScheduleWeekday.wednesday => 'wed',
        ScheduleWeekday.thursday => 'thu',
        ScheduleWeekday.friday => 'fri',
        ScheduleWeekday.saturday => 'sat',
        ScheduleWeekday.sunday => 'sun',
      };
}
