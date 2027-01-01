import 'period_boundary.dart';

/// Typed result of [SchedulePeriodizer.outcomeFor].
///
/// Distinguishes four cases so the streak fold can persist the correct
/// Excused reason without re-querying skip/pause history.
enum PeriodOutcomeKind {
  /// Concrete period with boundaries.
  period,

  /// SELECTED_WEEKDAYS schedule has no obligation on this date (rest day).
  restDay,

  /// Date is covered by a one-off skip.
  skipped,

  /// Date falls inside a pause range.
  paused,
}

/// Typed outcome of [SchedulePeriodizer.outcomeFor].
class PeriodOutcome {
  const PeriodOutcome._({required this.kind, this.boundary});

  final PeriodOutcomeKind kind;

  /// Non-null only when [kind] is [PeriodOutcomeKind.period].
  final PeriodBoundary? boundary;

  static PeriodOutcome period(PeriodBoundary b) =>
      PeriodOutcome._(kind: PeriodOutcomeKind.period, boundary: b);

  static const PeriodOutcome restDay =
      PeriodOutcome._(kind: PeriodOutcomeKind.restDay);
  static const PeriodOutcome skipped =
      PeriodOutcome._(kind: PeriodOutcomeKind.skipped);
  static const PeriodOutcome paused =
      PeriodOutcome._(kind: PeriodOutcomeKind.paused);

  /// True for all non-period outcomes.
  bool get isExcused => kind != PeriodOutcomeKind.period;

  @override
  String toString() => kind == PeriodOutcomeKind.period
      ? 'PeriodOutcome{period, $boundary}'
      : 'PeriodOutcome{$kind}';
}
