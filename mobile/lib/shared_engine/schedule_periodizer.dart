import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest.dart' as tz_data;

import 'period_boundary.dart';
import 'period_evaluation_engine.dart';
import 'period_outcome.dart';
import 'periodization_context.dart';
import 'schedule_rule.dart';

/// Active skips and pauses for a given evaluation.
class SkipContext {
  static const int _absent = -9223372036854775808;

  const SkipContext._({
    required this.skipEpochDay,
    required this.pauseStartEpochDay,
    required this.pauseEndEpochDay,
  });

  static const SkipContext none = SkipContext._(
    skipEpochDay: _absent,
    pauseStartEpochDay: _absent,
    pauseEndEpochDay: _absent,
  );

  factory SkipContext.skip(int epochDay) => SkipContext._(
        skipEpochDay: epochDay,
        pauseStartEpochDay: _absent,
        pauseEndEpochDay: _absent,
      );

  factory SkipContext.pause(int startDay, int endDay) {
    if (endDay < startDay) {
      throw ArgumentError('pause endDay must be >= startDay');
    }
    return SkipContext._(
      skipEpochDay: _absent,
      pauseStartEpochDay: startDay,
      pauseEndEpochDay: endDay,
    );
  }

  final int skipEpochDay;
  final int pauseStartEpochDay;
  final int pauseEndEpochDay;

  /// Returns the [PeriodOutcomeKind] this context implies for [epochDay],
  /// or `null` if the date is not covered by any skip or pause.
  PeriodOutcomeKind? excusedKind(int epochDay) {
    if (skipEpochDay != _absent && epochDay == skipEpochDay) {
      return PeriodOutcomeKind.skipped;
    }
    if (pauseStartEpochDay != _absent &&
        epochDay >= pauseStartEpochDay &&
        epochDay <= pauseEndEpochDay) {
      return PeriodOutcomeKind.paused;
    }
    return null;
  }

  bool isExcused(int epochDay) => excusedKind(epochDay) != null;
}

/// Derives the [PeriodOutcome] for a habit's [ScheduleRule] and optional
/// [SkipContext].
///
/// ## Gap 1 — Effective-dated rule and timezone history
/// Prefer the [SchedulePeriodizer.withContext] constructor. It pins the
/// effective rule version and the timezone in force when that version became
/// effective. The caller selects the correct [PeriodizationContext] for each
/// historical date by walking the ordered version history.
///
/// ## Gap 2 — Typed outcome
/// [outcomeFor] returns a [PeriodOutcome] with a distinct [PeriodOutcomeKind]
/// for PERIOD, REST_DAY, SKIPPED and PAUSED. The legacy [periodFor] and
/// [periodForLocalDate] methods return null for all three non-period cases
/// and are kept only for backward compatibility.
///
/// ## B1 — Thursday rule for week keys
/// The ISO week number in the period key is derived from the Thursday in the
/// configured week. Both Java and Dart use this rule.
///
/// ## B3/B5 — Partial periods (FR-STK-07)
/// When [ScheduleRule.effectiveStartEpochDay] falls inside a period (not at
/// its start), [PeriodBoundary.isPartial] is true.
class SchedulePeriodizer {
  /// Preferred constructor. The [context] pins the effective rule version
  /// and the timezone that was active when this rule version became effective.
  SchedulePeriodizer.withContext(this._rule, PeriodizationContext context)
      : _timeZoneId = context.timeZoneId {
    _ensureTzInitialized();
    _location = tz.getLocation(_timeZoneId);
  }

  /// Legacy / test constructor. The [effectiveRuleVersion] in produced
  /// boundaries will be absent from [PeriodBoundary] (not tracked here).
  SchedulePeriodizer(this._rule, this._timeZoneId) {
    _ensureTzInitialized();
    _location = tz.getLocation(_timeZoneId);
  }

  final ScheduleRule _rule;
  final String _timeZoneId;
  late final tz.Location _location;

  static bool _tzInitialized = false;
  static void _ensureTzInitialized() {
    if (_tzInitialized) { return; }
    tz_data.initializeTimeZones();
    _tzInitialized = true;
  }

  // ---------------------------------------------------------------------------
  // Primary typed API — Gap 2
  // ---------------------------------------------------------------------------

  /// Returns a [PeriodOutcome] with a distinct [PeriodOutcomeKind] for each
  /// case: PERIOD, REST_DAY, SKIPPED, PAUSED.
  PeriodOutcome outcomeFor(
    int localEpochDay, [
    SkipContext skipContext = SkipContext.none,
  ]) {
    final excused = skipContext.excusedKind(localEpochDay);
    if (excused != null) {
      return excused == PeriodOutcomeKind.skipped
          ? PeriodOutcome.skipped
          : PeriodOutcome.paused;
    }
    final date = _fromEpochDay(localEpochDay);
    final b = _computeBoundary(date);
    return b == null ? PeriodOutcome.restDay : PeriodOutcome.period(b);
  }

  /// Derives the local date from [evaluationInstantMs] using the effective
  /// zone, then delegates to [outcomeFor].
  PeriodOutcome outcomeForInstant(
    int evaluationInstantMs, [
    SkipContext skipContext = SkipContext.none,
  ]) {
    final localDt = tz.TZDateTime.fromMillisecondsSinceEpoch(
        _location, evaluationInstantMs);
    final localDate = _localDate(localDt);
    return outcomeFor(
        _dateToEpochDay(localDate.year, localDate.month, localDate.day),
        skipContext);
  }

  // ---------------------------------------------------------------------------
  // Historical API — for ingested local-date epoch-days (B2)
  // ---------------------------------------------------------------------------

  /// Derives the period boundary for an already-stored local date represented
  /// as an epoch-day. Does NOT convert through a timezone, so a later timezone
  /// change cannot move historical records to a different period.
  ///
  /// Deprecated: prefer [outcomeFor].
  PeriodBoundary? periodForLocalDate(
    int localEpochDay, [
    SkipContext skipContext = SkipContext.none,
  ]) {
    final o = outcomeFor(localEpochDay, skipContext);
    return o.kind == PeriodOutcomeKind.period ? o.boundary : null;
  }

  // ---------------------------------------------------------------------------
  // Legacy instant API
  // ---------------------------------------------------------------------------

  /// Deprecated: prefer [outcomeForInstant].
  PeriodBoundary? periodFor(
    int evaluationInstantMs, [
    SkipContext skipContext = SkipContext.none,
  ]) {
    final o = outcomeForInstant(evaluationInstantMs, skipContext);
    return o.kind == PeriodOutcomeKind.period ? o.boundary : null;
  }

  // ---------------------------------------------------------------------------
  // Core boundary computation
  // ---------------------------------------------------------------------------

  PeriodBoundary? _computeBoundary(DateTime date) {
    return switch (_rule.kind) {
      ScheduleKind.daily => _daily(date),
      ScheduleKind.timesPerWeek =>
        _week(date, _rule.frequencyCount, PeriodScheduleKind.timesPerWeek),
      ScheduleKind.selectedWeekdays => _selectedWeekday(date),
      ScheduleKind.weeklyTotal =>
        _week(date, _rule.frequencyCount, PeriodScheduleKind.timesPerWeek),
      ScheduleKind.monthlyPeriodic => _monthly(date),
      ScheduleKind.customInterval => _customInterval(date),
    };
  }

  // ---------------------------------------------------------------------------
  // DAILY
  // ---------------------------------------------------------------------------

  PeriodBoundary _daily(DateTime date) {
    final startMs = _dayStartMs(date);
    final endMs = _dayStartMs(_addDays(date, 1));
    final partial = _isPartial(_toEpochDay(date), _toEpochDay(date));
    return PeriodBoundary(
      periodKey: _fmtDate(date),
      startEpochMillis: startMs,
      endExclusiveEpochMillis: endMs,
      schedule: PeriodSchedule(kind: PeriodScheduleKind.daily, frequencyCount: 1),
      isPartial: partial,
    );
  }

  // ---------------------------------------------------------------------------
  // TIMES_PER_WEEK / WEEKLY_TOTAL
  // ---------------------------------------------------------------------------

  PeriodBoundary _week(
      DateTime date, int frequencyCount, PeriodScheduleKind scheduleKind) {
    final wStart = _weekStartDate(date, _rule.weekStart);
    final wEnd = _addDays(wStart, 7);

    final startMs = _dayStartMs(wStart);
    final endMs = _dayStartMs(wEnd);

    // B1 fix: Thursday rule.
    final daysToThursday =
        (ScheduleWeekday.thursday.isoValue - _rule.weekStart.isoValue + 7) % 7;
    final thursday = _addDays(wStart, daysToThursday);
    final isoFields = _isoWeekAndYear(thursday);
    final weekTag = _weekStartTag(_rule.weekStart);
    final key =
        '${_pad4(isoFields.$2)}-W${_pad2(isoFields.$1)}-$weekTag';

    final partial = _isPartial(_toEpochDay(wStart), _toEpochDay(wEnd) - 1);
    return PeriodBoundary(
      periodKey: key,
      startEpochMillis: startMs,
      endExclusiveEpochMillis: endMs,
      schedule: PeriodSchedule(kind: scheduleKind, frequencyCount: frequencyCount),
      isPartial: partial,
    );
  }

  // ---------------------------------------------------------------------------
  // SELECTED_WEEKDAYS
  // ---------------------------------------------------------------------------

  PeriodBoundary? _selectedWeekday(DateTime date) {
    final dow = ScheduleWeekday.fromIso(date.weekday);
    if (!_rule.activeDays.contains(dow)) { return null; }

    final startMs = _dayStartMs(date);
    final endMs = _dayStartMs(_addDays(date, 1));
    final partial = _isPartial(_toEpochDay(date), _toEpochDay(date));
    return PeriodBoundary(
      periodKey: _fmtDate(date),
      startEpochMillis: startMs,
      endExclusiveEpochMillis: endMs,
      schedule: PeriodSchedule(kind: PeriodScheduleKind.daily, frequencyCount: 1),
      isPartial: partial,
    );
  }

  // ---------------------------------------------------------------------------
  // MONTHLY_PERIODIC
  // ---------------------------------------------------------------------------

  PeriodBoundary _monthly(DateTime date) {
    final monthStart = DateTime.utc(date.year, date.month, 1);
    final monthEnd = DateTime.utc(date.year, date.month + 1, 1);

    final startMs = _dayStartMs(monthStart);
    final endMs = _dayStartMs(monthEnd);
    final key = '${_pad4(date.year)}-${_pad2(date.month)}';
    final partial = _isPartial(_toEpochDay(monthStart), _toEpochDay(monthEnd) - 1);
    return PeriodBoundary(
      periodKey: key,
      startEpochMillis: startMs,
      endExclusiveEpochMillis: endMs,
      schedule:
          PeriodSchedule(kind: PeriodScheduleKind.timesPerWeek, frequencyCount: 1),
      isPartial: partial,
    );
  }

  // ---------------------------------------------------------------------------
  // CUSTOM_INTERVAL
  // ---------------------------------------------------------------------------

  PeriodBoundary _customInterval(DateTime date) {
    final epochDay = _toEpochDay(date);
    final anchorDay = _rule.anchorEpochDay;
    final intervalDays = _rule.intervalDays;

    var delta = epochDay - anchorDay;
    if (delta < 0) { delta = 0; }

    final periodIndex = delta ~/ intervalDays;
    final periodStartDay = anchorDay + periodIndex * intervalDays;
    final periodEndDay = periodStartDay + intervalDays;

    final startDate = _fromEpochDay(periodStartDay);
    final endDate = _fromEpochDay(periodEndDay);

    final startMs = _dayStartMs(startDate);
    final endMs = _dayStartMs(endDate);
    final anchorStr = _fmtDate(_fromEpochDay(anchorDay));
    final key = '${_fmtDate(startDate)}+$anchorStr/$intervalDays';
    final partial = _isPartial(periodStartDay, periodEndDay - 1);
    return PeriodBoundary(
      periodKey: key,
      startEpochMillis: startMs,
      endExclusiveEpochMillis: endMs,
      schedule: PeriodSchedule(kind: PeriodScheduleKind.daily, frequencyCount: 1),
      isPartial: partial,
    );
  }

  // ---------------------------------------------------------------------------
  // Partial-period detection
  // ---------------------------------------------------------------------------

  bool _isPartial(int periodFirstDay, int periodLastDay) {
    if (!_rule.hasEffectiveStart) { return false; }
    final eff = _rule.effectiveStartEpochDay;
    return eff > periodFirstDay && eff <= periodLastDay;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  int _dayStartMs(DateTime date) {
    final localMidnight =
        tz.TZDateTime(_location, date.year, date.month, date.day);
    return localMidnight.millisecondsSinceEpoch;
  }

  static DateTime _localDate(tz.TZDateTime local) =>
      DateTime.utc(local.year, local.month, local.day);

  static DateTime _addDays(DateTime date, int n) =>
      DateTime.utc(date.year, date.month, date.day + n);

  static DateTime _weekStartDate(DateTime date, ScheduleWeekday weekStart) {
    final targetDow = weekStart.isoValue;
    final currentDow = date.weekday;
    final daysSince = (currentDow - targetDow + 7) % 7;
    return _addDays(date, -daysSince);
  }

  static (int, int) _isoWeekAndYear(DateTime thursday) {
    final jan1 = DateTime.utc(thursday.year, 1, 1);
    final week = ((thursday.difference(jan1).inDays) ~/ 7) + 1;
    return (week, thursday.year);
  }

  static int _toEpochDay(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day)
              .millisecondsSinceEpoch ~/
          86400000;

  static int _dateToEpochDay(int year, int month, int day) =>
      DateTime.utc(year, month, day).millisecondsSinceEpoch ~/ 86400000;

  static DateTime _fromEpochDay(int epochDay) =>
      DateTime.utc(1970).add(Duration(days: epochDay));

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
