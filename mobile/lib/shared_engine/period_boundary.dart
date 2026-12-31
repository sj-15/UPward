import 'period_evaluation_engine.dart';

/// The boundaries and stable key for one evaluated period.
///
/// A [PeriodBoundary] is the output of [SchedulePeriodizer]: it describes one
/// calendar period (day, week, month or custom interval) normalised to UTC
/// epoch-millisecond instants.
///
/// The [periodKey] is a stable, human-readable string that uniquely identifies
/// the period for a given schedule rule.
class PeriodBoundary {
  const PeriodBoundary({
    required this.periodKey,
    required this.startEpochMillis,
    required this.endExclusiveEpochMillis,
    required this.schedule,
  }) : assert(periodKey != '',
            'periodKey must not be empty'),
       assert(endExclusiveEpochMillis > startEpochMillis,
            'period end must be after period start');

  /// Stable, human-readable identifier for this period.
  ///
  /// | Schedule kind                    | Example key               |
  /// |----------------------------------|---------------------------|
  /// | DAILY / SELECTED_WEEKDAYS        | `2026-12-31`              |
  /// | TIMES_PER_WEEK / WEEKLY_TOTAL    | `2026-W52-mon`            |
  /// | MONTHLY_PERIODIC                 | `2026-12`                 |
  /// | CUSTOM_INTERVAL                  | `2026-12-29+2026-12-29/2` |
  final String periodKey;

  /// UTC epoch-milliseconds of the first instant that belongs to this period.
  final int startEpochMillis;

  /// UTC epoch-milliseconds of the first instant that does NOT belong to this
  /// period (exclusive end).
  final int endExclusiveEpochMillis;

  /// The schedule that produced this boundary, for use by the evaluator and
  /// streak fold.
  final PeriodSchedule schedule;

  @override
  String toString() =>
      'PeriodBoundary(key=$periodKey, start=$startEpochMillis, end=$endExclusiveEpochMillis)';
}
