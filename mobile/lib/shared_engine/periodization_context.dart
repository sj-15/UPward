/// Immutable context pinning an effective rule version and the timezone
/// that was active when that rule version became effective.
///
/// ## Problem it solves (Gap 1)
/// A user may change timezone or schedule parameters over time. Each change
/// produces a new rule version with its own effective date. A historical period
/// must be periodized with the rule version and timezone in force when those
/// records were ingested.
///
/// ## Ownership contract
/// - Each [PeriodizationContext] is valid from [effectiveFromEpochDay]
///   (inclusive) until the next version's [effectiveFromEpochDay] (exclusive).
///   The caller (ledger service, issue #12) owns the selection.
/// - [timeZoneId] is the zone **as it was when this rule version became
///   effective**. Do not update it when the user later changes their profile
///   timezone; create a new [PeriodizationContext] for that change.
/// - [effectiveRuleVersion] is opaque to the periodizer and is available for
///   downstream consumers.
library;

class PeriodizationContext {
  const PeriodizationContext({
    required this.effectiveRuleVersion,
    required this.effectiveFromEpochDay,
    required this.timeZoneId,
  }) : assert(effectiveRuleVersion != '',
            'effectiveRuleVersion must not be empty');

  /// Opaque version identifier.
  final String effectiveRuleVersion;

  /// First local epoch-day for which this context is valid (inclusive).
  final int effectiveFromEpochDay;

  /// IANA timezone ID active when this rule version became effective.
  final String timeZoneId;

  @override
  String toString() =>
      'PeriodizationContext(version=$effectiveRuleVersion, '
      'from=$effectiveFromEpochDay, zone=$timeZoneId)';
}
