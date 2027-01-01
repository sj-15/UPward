import 'period_evaluation_engine.dart';

/// The boundaries, stable key and partial-period flag for one evaluated period.
class PeriodBoundary {
  const PeriodBoundary({
    required this.periodKey,
    required this.startEpochMillis,
    required this.endExclusiveEpochMillis,
    required this.schedule,
    this.isPartial = false,
  }) : assert(periodKey != '', 'periodKey must not be empty'),
       assert(endExclusiveEpochMillis > startEpochMillis,
           'period end must be after period start');

  final String periodKey;
  final int startEpochMillis;
  final int endExclusiveEpochMillis;
  final PeriodSchedule schedule;

  /// True when the habit became active after this period started (FR-STK-07).
  final bool isPartial;

  @override
  String toString() =>
      'PeriodBoundary(key=$periodKey, start=$startEpochMillis, '
      'end=$endExclusiveEpochMillis${isPartial ? ", PARTIAL" : ""})';
}
