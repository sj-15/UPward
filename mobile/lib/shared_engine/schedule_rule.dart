/// Immutable description of a habit's scheduling rule.
///
/// A [ScheduleRule] describes the kind of schedule and any parameters needed
/// to derive period boundaries.  It does not evaluate whether an obligation
/// was met; that is the job of [PeriodEvaluationEngine].
library;

/// The kind of schedule that governs when a habit has an obligation.
enum ScheduleKind {
  /// One obligation every calendar day.
  daily,

  /// N obligations within a Monday-to-Sunday (or configured week-start) window.
  timesPerWeek,

  /// Obligations on specific weekdays only; each active day is its own period.
  selectedWeekdays,

  /// A single accumulated value target over a full week; the week is one period.
  weeklyTotal,

  /// One obligation per calendar month; the month is one period.
  monthlyPeriodic,

  /// An obligation every N days starting from a known anchor date.
  customInterval,
}

/// ISO-compatible day-of-week (1 = Monday … 7 = Sunday).
enum ScheduleWeekday {
  monday(1),
  tuesday(2),
  wednesday(3),
  thursday(4),
  friday(5),
  saturday(6),
  sunday(7);

  const ScheduleWeekday(this.isoValue);

  /// ISO 8601 value: 1 = Monday, 7 = Sunday.
  final int isoValue;

  /// Returns the enum constant whose [isoValue] matches [value].
  static ScheduleWeekday fromIso(int value) {
    for (final d in ScheduleWeekday.values) {
      if (d.isoValue == value) return d;
    }
    throw ArgumentError.value(value, 'isoValue', 'No ScheduleWeekday with that ISO value');
  }
}

/// Immutable scheduling rule.
class ScheduleRule {
  const ScheduleRule._({
    required this.kind,
    this.frequencyCount = 1,
    this.weekStart = ScheduleWeekday.monday,
    this.activeDays = const [],
    this.intervalDays = 1,
    this.anchorEpochDay = 0,
  });

  final ScheduleKind kind;

  /// Sessions per period (TIMES_PER_WEEK, WEEKLY_TOTAL: 1–7; others: 1).
  final int frequencyCount;

  /// Start of the week (TIMES_PER_WEEK, WEEKLY_TOTAL, SELECTED_WEEKDAYS).
  final ScheduleWeekday weekStart;

  /// Active weekdays (SELECTED_WEEKDAYS only).
  final List<ScheduleWeekday> activeDays;

  /// Length of each interval in days (CUSTOM_INTERVAL only).
  final int intervalDays;

  /// Any date that is the start of a known interval, as a Dart epoch-day
  /// (days since 1970-01-01; use [DateTime.utc(y,m,d).millisecondsSinceEpoch ~/ 86400000]).
  final int anchorEpochDay;

  // ---------------------------------------------------------------------------
  // Factory helpers
  // ---------------------------------------------------------------------------

  factory ScheduleRule.daily() => const ScheduleRule._(kind: ScheduleKind.daily);

  factory ScheduleRule.timesPerWeek(
    int sessionsPerWeek, {
    ScheduleWeekday weekStart = ScheduleWeekday.monday,
  }) {
    _checkFrequency(sessionsPerWeek, 'TIMES_PER_WEEK');
    return ScheduleRule._(
      kind: ScheduleKind.timesPerWeek,
      frequencyCount: sessionsPerWeek,
      weekStart: weekStart,
    );
  }

  factory ScheduleRule.selectedWeekdays(
    List<ScheduleWeekday> activeDays, {
    ScheduleWeekday weekStart = ScheduleWeekday.monday,
  }) {
    if (activeDays.isEmpty) {
      throw ArgumentError('selectedWeekdays requires at least one active day');
    }
    return ScheduleRule._(
      kind: ScheduleKind.selectedWeekdays,
      activeDays: List.unmodifiable(activeDays),
      weekStart: weekStart,
    );
  }

  factory ScheduleRule.weeklyTotal(
    int sessionsPerWeek, {
    ScheduleWeekday weekStart = ScheduleWeekday.monday,
  }) {
    _checkFrequency(sessionsPerWeek, 'WEEKLY_TOTAL');
    return ScheduleRule._(
      kind: ScheduleKind.weeklyTotal,
      frequencyCount: sessionsPerWeek,
      weekStart: weekStart,
    );
  }

  factory ScheduleRule.monthlyPeriodic() =>
      const ScheduleRule._(kind: ScheduleKind.monthlyPeriodic);

  factory ScheduleRule.customInterval(int intervalDays, int anchorEpochDay) {
    if (intervalDays < 1) {
      throw ArgumentError.value(
          intervalDays, 'intervalDays', 'must be >= 1');
    }
    return ScheduleRule._(
      kind: ScheduleKind.customInterval,
      intervalDays: intervalDays,
      anchorEpochDay: anchorEpochDay,
    );
  }

  static void _checkFrequency(int v, String label) {
    if (v < 1 || v > 7) {
      throw ArgumentError.value(v, 'frequencyCount', '$label must be 1–7');
    }
  }
}
