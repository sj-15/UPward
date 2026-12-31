import 'period_evaluation_engine_platform_stub.dart'
    if (dart.library.ui) 'period_evaluation_engine_platform_flutter.dart'
    as platform;

enum PeriodTargetKind { minimum, maximum, range }

enum PeriodDataAvailability { complete, unconfirmed, awaitingData }

enum PeriodState { open, met, missed, excused, unconfirmed, awaitingData }

enum PeriodEvaluationReason {
  periodNotStarted,
  periodOpen,
  targetReached,
  sourceDataPending,
  confirmationRequired,
  targetMetAtClose,
  targetNotMetAtClose,
  excusedByRule,
}

/// The schedule kind that generated the period boundaries in [PeriodEvaluationInput].
/// Boundary derivation belongs to issue #11; the evaluator carries the schedule
/// through so downstream streak and explanation consumers know which schedule
/// shaped this period.
enum PeriodScheduleKind {
  /// One session required per calendar day.
  daily,

  /// N sessions required within a rolling week window.
  timesPerWeek,
}

class PeriodSchedule {
  PeriodSchedule({required this.kind, required this.frequencyCount}) {
    if (frequencyCount < 1) {
      throw ArgumentError.value(
          frequencyCount, 'frequencyCount', 'must be at least 1');
    }
    if (kind == PeriodScheduleKind.timesPerWeek && frequencyCount > 7) {
      throw ArgumentError.value(
          frequencyCount, 'frequencyCount',
          'must not exceed 7 for TIMES_PER_WEEK');
    }
  }

  final PeriodScheduleKind kind;

  /// Number of qualifying sessions that constitute one complete period.
  /// Always 1 for [PeriodScheduleKind.daily]; 1–7 for
  /// [PeriodScheduleKind.timesPerWeek].
  final int frequencyCount;

  String get wireKind => switch (kind) {
    PeriodScheduleKind.daily => 'DAILY',
    PeriodScheduleKind.timesPerWeek => 'TIMES_PER_WEEK',
  };

  Map<String, Object?> toArguments() => {
    'scheduleKind': wireKind,
    'frequencyCount': frequencyCount,
  };
}

class PeriodTarget {
  PeriodTarget._(this.kind, this.lowerBound, this.upperBound);

  factory PeriodTarget.minimum(String target) {
    _requireNonNegative(target, 'minimum target');
    return PeriodTarget._(PeriodTargetKind.minimum, target, null);
  }

  factory PeriodTarget.maximum(String target) {
    _requireNonNegative(target, 'maximum target');
    return PeriodTarget._(PeriodTargetKind.maximum, null, target);
  }

  factory PeriodTarget.range(String lowerBound, String upperBound) {
    _requireNonNegative(lowerBound, 'range lower bound');
    _requireNonNegative(upperBound, 'range upper bound');
    if (_compareDecimal(lowerBound, upperBound) > 0) {
      throw ArgumentError('range lower bound must not exceed upper bound');
    }
    return PeriodTarget._(PeriodTargetKind.range, lowerBound, upperBound);
  }

  final PeriodTargetKind kind;
  final String? lowerBound;
  final String? upperBound;

  String get wireKind => switch (kind) {
    PeriodTargetKind.minimum => 'MINIMUM',
    PeriodTargetKind.maximum => 'MAXIMUM',
    PeriodTargetKind.range => 'RANGE',
  };

  Map<String, Object?> toArguments() => {
    'targetKind': wireKind,
    'lowerBound': lowerBound,
    'upperBound': upperBound,
  };
}

class PeriodEvaluationInput {
  const PeriodEvaluationInput({
    required this.periodKey,
    required this.effectiveRuleVersion,
    required this.periodStartEpochMillis,
    required this.periodEndExclusiveEpochMillis,
    required this.evaluationInstantEpochMillis,
    required this.excused,
    required this.target,
    required this.qualifyingTotal,
    required this.dataAvailability,
    required this.schedule,
  });

  final String periodKey;
  final String effectiveRuleVersion;
  final int periodStartEpochMillis;
  final int periodEndExclusiveEpochMillis;
  final int evaluationInstantEpochMillis;
  final bool excused;
  final PeriodTarget target;
  final String qualifyingTotal;
  final PeriodDataAvailability dataAvailability;
  final PeriodSchedule schedule;

  Map<String, Object?> toArguments() {
    if (periodKey.trim().isEmpty) {
      throw ArgumentError.value(periodKey, 'periodKey', 'must not be blank');
    }
    if (effectiveRuleVersion.trim().isEmpty) {
      throw ArgumentError.value(
        effectiveRuleVersion,
        'effectiveRuleVersion',
        'must not be blank',
      );
    }
    if (periodEndExclusiveEpochMillis <= periodStartEpochMillis) {
      throw ArgumentError('period end must be after period start');
    }
    _requireNonNegative(qualifyingTotal, 'qualifying total');

    return {
      'periodKey': periodKey,
      'effectiveRuleVersion': effectiveRuleVersion,
      'periodStartEpochMillis': periodStartEpochMillis,
      'periodEndExclusiveEpochMillis': periodEndExclusiveEpochMillis,
      'evaluationInstantEpochMillis': evaluationInstantEpochMillis,
      'excused': excused,
      ...target.toArguments(),
      'qualifyingTotal': qualifyingTotal,
      'dataAvailability': switch (dataAvailability) {
        PeriodDataAvailability.complete => 'COMPLETE',
        PeriodDataAvailability.unconfirmed => 'UNCONFIRMED',
        PeriodDataAvailability.awaitingData => 'AWAITING_DATA',
      },
      ...schedule.toArguments(),
    };
  }
}

class PeriodEvaluationResult {
  const PeriodEvaluationResult({
    required this.periodKey,
    required this.effectiveRuleVersion,
    required this.state,
    required this.reason,
    required this.schedule,
  });

  final String periodKey;
  final String effectiveRuleVersion;
  final PeriodState state;
  final PeriodEvaluationReason reason;

  /// The schedule that shaped this period's boundaries.
  final PeriodSchedule schedule;

  factory PeriodEvaluationResult.fromWire(
    Map<Object?, Object?> values,
    PeriodSchedule schedule,
  ) {
    final state = values['state'] as String?;
    final reason = values['reason'] as String?;
    return PeriodEvaluationResult(
      periodKey: values['periodKey'] as String? ?? '',
      effectiveRuleVersion: values['effectiveRuleVersion'] as String? ?? '',
      state: _stateFromWire(state),
      reason: _reasonFromWire(reason),
      schedule: schedule,
    );
  }
}

class PeriodEvaluationEngine {
  const PeriodEvaluationEngine();

  Future<PeriodEvaluationResult> evaluate(PeriodEvaluationInput input) async {
    final arguments = input.toArguments();
    if (platform.isAndroid) {
      final result = await platform.evaluate(arguments);
      if (result == null) {
        throw StateError('Android shared engine returned no evaluation.');
      }
      return PeriodEvaluationResult.fromWire(result, input.schedule);
    }
    return _evaluateInDart(input);
  }
}

PeriodEvaluationResult _evaluateInDart(PeriodEvaluationInput input) {
  PeriodState state;
  PeriodEvaluationReason reason;
  final total = input.qualifyingTotal;

  if (input.evaluationInstantEpochMillis < input.periodStartEpochMillis) {
    state = PeriodState.open;
    reason = PeriodEvaluationReason.periodNotStarted;
  } else if (input.excused) {
    state = PeriodState.excused;
    reason = PeriodEvaluationReason.excusedByRule;
  } else {
    final closed =
        input.evaluationInstantEpochMillis >=
        input.periodEndExclusiveEpochMillis;
    final target = input.target;
    if (target.kind == PeriodTargetKind.minimum &&
        _compareDecimal(total, target.lowerBound!) >= 0) {
      state = PeriodState.met;
      reason = PeriodEvaluationReason.targetReached;
    } else if (input.dataAvailability == PeriodDataAvailability.awaitingData) {
      state = PeriodState.awaitingData;
      reason = PeriodEvaluationReason.sourceDataPending;
    } else if (!closed) {
      state = PeriodState.open;
      reason = PeriodEvaluationReason.periodOpen;
    } else if (input.dataAvailability == PeriodDataAvailability.unconfirmed) {
      state = PeriodState.unconfirmed;
      reason = PeriodEvaluationReason.confirmationRequired;
    } else {
      final met = switch (target.kind) {
        PeriodTargetKind.minimum =>
          _compareDecimal(total, target.lowerBound!) >= 0,
        PeriodTargetKind.maximum =>
          _compareDecimal(total, target.upperBound!) <= 0,
        PeriodTargetKind.range =>
          _compareDecimal(total, target.lowerBound!) >= 0 &&
              _compareDecimal(total, target.upperBound!) <= 0,
      };
      state = met ? PeriodState.met : PeriodState.missed;
      reason = met
          ? PeriodEvaluationReason.targetMetAtClose
          : PeriodEvaluationReason.targetNotMetAtClose;
    }
  }

  return PeriodEvaluationResult(
    periodKey: input.periodKey,
    effectiveRuleVersion: input.effectiveRuleVersion,
    state: state,
    reason: reason,
    schedule: input.schedule,
  );
}

void _requireNonNegative(String value, String name) {
  if (_compareDecimal(value, '0') < 0) {
    throw ArgumentError.value(value, name, 'must not be negative');
  }
}

int _compareDecimal(String left, String right) {
  final a = _parseDecimal(left);
  final b = _parseDecimal(right);
  if (a.coefficient == BigInt.zero && b.coefficient == BigInt.zero) return 0;
  if (a.negative != b.negative) return a.negative ? -1 : 1;

  final scale = a.scale > b.scale ? a.scale : b.scale;
  final aValue = a.coefficient * BigInt.from(10).pow(scale - a.scale);
  final bValue = b.coefficient * BigInt.from(10).pow(scale - b.scale);
  final magnitude = aValue.compareTo(bValue);
  return a.negative ? -magnitude : magnitude;
}

_ParsedDecimal _parseDecimal(String value) {
  final match = RegExp(r'^([+-]?)(\d+)(?:\.(\d*))?$').firstMatch(value);
  if (match == null) {
    throw ArgumentError.value(
      value,
      'decimal',
      'must be a plain base-10 value',
    );
  }
  final fractional = match.group(3) ?? '';
  final digits = '${match.group(2)}$fractional';
  return _ParsedDecimal(
    negative: match.group(1) == '-',
    coefficient: BigInt.parse(digits),
    scale: fractional.length,
  );
}

PeriodState _stateFromWire(String? state) => switch (state) {
  'OPEN' => PeriodState.open,
  'MET' => PeriodState.met,
  'MISSED' => PeriodState.missed,
  'EXCUSED' => PeriodState.excused,
  'UNCONFIRMED' => PeriodState.unconfirmed,
  'AWAITING_DATA' => PeriodState.awaitingData,
  _ => throw StateError('Invalid shared-engine period state: $state'),
};

PeriodEvaluationReason _reasonFromWire(String? reason) => switch (reason) {
  'PERIOD_NOT_STARTED' => PeriodEvaluationReason.periodNotStarted,
  'PERIOD_OPEN' => PeriodEvaluationReason.periodOpen,
  'TARGET_REACHED' => PeriodEvaluationReason.targetReached,
  'SOURCE_DATA_PENDING' => PeriodEvaluationReason.sourceDataPending,
  'CONFIRMATION_REQUIRED' => PeriodEvaluationReason.confirmationRequired,
  'TARGET_MET_AT_CLOSE' => PeriodEvaluationReason.targetMetAtClose,
  'TARGET_NOT_MET_AT_CLOSE' => PeriodEvaluationReason.targetNotMetAtClose,
  'EXCUSED_BY_RULE' => PeriodEvaluationReason.excusedByRule,
  _ => throw StateError('Invalid shared-engine reason: $reason'),
};

class _ParsedDecimal {
  const _ParsedDecimal({
    required this.negative,
    required this.coefficient,
    required this.scale,
  });

  final bool negative;
  final BigInt coefficient;
  final int scale;
}
