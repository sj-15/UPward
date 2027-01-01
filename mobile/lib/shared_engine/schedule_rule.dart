/// Immutable description of a habit's scheduling rule.
library;

/// The kind of schedule that governs when a habit has an obligation.
enum ScheduleKind {
  daily,
  timesPerWeek,
  selectedWeekdays,
  weeklyTotal,
  monthlyPeriodic,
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

  final int isoValue;

  static ScheduleWeekday fromIso(int value) {
    for (final d in ScheduleWeekday.values) {
      if (d.isoValue == value) return d;
    }
    throw ArgumentError.value(value, 'isoValue', 'No ScheduleWeekday with that ISO value');
  }
}

/// Immutable scheduling rule.
///
/// [effectiveStartEpochDay] records the first local calendar day this rule
/// version was active.  The periodizer uses it to classify the first
/// (potentially partial) period as partial (FR-STK-07).
/// A value of [_noEffectiveStart] means "no constraint".
class ScheduleRule {
  static const int _noEffectiveStart = -9223372036854775808; // int.minValue in Dart

  const ScheduleRule._({
    required this.kind,
    this.frequencyCount = 1,
    this.weekStart = ScheduleWeekday.monday,
    this.activeDays = const [],
    this.intervalDays = 1,
    this.anchorEpochDay = 0,
    this.effectiveStartEpochDay = _noEffectiveStart,
  });

  final ScheduleKind kind;
  final int frequencyCount;
  final ScheduleWeekday weekStart;
  final List<ScheduleWeekday> activeDays;
  final int intervalDays;
  final int anchorEpochDay;

  /// Epoch-day of first active day for this rule version.
  /// Equal to [_noEffectiveStart] when there is no constraint.
  final int effectiveStartEpochDay;

  bool get hasEffectiveStart => effectiveStartEpochDay != _noEffectiveStart;

  // ---------------------------------------------------------------------------
  // Factory helpers
  // ---------------------------------------------------------------------------

  factory ScheduleRule.daily({int? effectiveStartEpochDay}) =>
      ScheduleRule._(
        kind: ScheduleKind.daily,
        effectiveStartEpochDay: effectiveStartEpochDay ?? _noEffectiveStart,
      );

  factory ScheduleRule.timesPerWeek(
    int sessionsPerWeek, {
    ScheduleWeekday weekStart = ScheduleWeekday.monday,
    int? effectiveStartEpochDay,
  }) {
    _checkFrequency(sessionsPerWeek, 'TIMES_PER_WEEK');
    return ScheduleRule._(
      kind: ScheduleKind.timesPerWeek,
      frequencyCount: sessionsPerWeek,
      weekStart: weekStart,
      effectiveStartEpochDay: effectiveStartEpochDay ?? _noEffectiveStart,
    );
  }

  factory ScheduleRule.selectedWeekdays(
    List<ScheduleWeekday> activeDays, {
    ScheduleWeekday weekStart = ScheduleWeekday.monday,
    int? effectiveStartEpochDay,
  }) {
    if (activeDays.isEmpty) {
      throw ArgumentError('selectedWeekdays requires at least one active day');
    }
    return ScheduleRule._(
      kind: ScheduleKind.selectedWeekdays,
      activeDays: List.unmodifiable(activeDays),
      weekStart: weekStart,
      effectiveStartEpochDay: effectiveStartEpochDay ?? _noEffectiveStart,
    );
  }

  factory ScheduleRule.weeklyTotal(
    int sessionsPerWeek, {
    ScheduleWeekday weekStart = ScheduleWeekday.monday,
    int? effectiveStartEpochDay,
  }) {
    _checkFrequency(sessionsPerWeek, 'WEEKLY_TOTAL');
    return ScheduleRule._(
      kind: ScheduleKind.weeklyTotal,
      frequencyCount: sessionsPerWeek,
      weekStart: weekStart,
      effectiveStartEpochDay: effectiveStartEpochDay ?? _noEffectiveStart,
    );
  }

  factory ScheduleRule.monthlyPeriodic({int? effectiveStartEpochDay}) =>
      ScheduleRule._(
        kind: ScheduleKind.monthlyPeriodic,
        effectiveStartEpochDay: effectiveStartEpochDay ?? _noEffectiveStart,
      );

  factory ScheduleRule.customInterval(
    int intervalDays,
    int anchorEpochDay, {
    int? effectiveStartEpochDay,
  }) {
    if (intervalDays < 1) {
      throw ArgumentError.value(intervalDays, 'intervalDays', 'must be >= 1');
    }
    return ScheduleRule._(
      kind: ScheduleKind.customInterval,
      intervalDays: intervalDays,
      anchorEpochDay: anchorEpochDay,
      effectiveStartEpochDay: effectiveStartEpochDay ?? _noEffectiveStart,
    );
  }

  static void _checkFrequency(int v, String label) {
    if (v < 1 || v > 7) {
      throw ArgumentError.value(v, 'frequencyCount', '$label must be 1–7');
    }
  }
}
