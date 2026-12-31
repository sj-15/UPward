import 'dart:io';

import 'package:upward_mobile/shared_engine/period_evaluation_engine.dart';

Future<void> main(List<String> args) async {
  if (args.length != 13) {
    throw ArgumentError(
      'Usage: dart run bin/run_period_evaluation_vectors.dart <periodKey> '
      '<ruleVersion> <startMs> <endMs> <evaluationMs> <excused> <targetKind> '
      '<lowerBound|-> <upperBound|-> <qualifyingTotal> <dataAvailability> '
      '<scheduleKind> <frequencyCount>',
    );
  }

  final kind = switch (args[6]) {
    'MINIMUM' => PeriodTarget.minimum(args[7]),
    'MAXIMUM' => PeriodTarget.maximum(args[8]),
    'RANGE' => PeriodTarget.range(args[7], args[8]),
    _ => throw ArgumentError.value(args[6], 'targetKind'),
  };
  final availability = switch (args[10]) {
    'COMPLETE' => PeriodDataAvailability.complete,
    'UNCONFIRMED' => PeriodDataAvailability.unconfirmed,
    'AWAITING_DATA' => PeriodDataAvailability.awaitingData,
    _ => throw ArgumentError.value(args[10], 'dataAvailability'),
  };
  final scheduleKind = switch (args[11]) {
    'DAILY' => PeriodScheduleKind.daily,
    'TIMES_PER_WEEK' => PeriodScheduleKind.timesPerWeek,
    _ => throw ArgumentError.value(args[11], 'scheduleKind'),
  };
  final schedule = PeriodSchedule(
    kind: scheduleKind,
    frequencyCount: int.parse(args[12]),
  );
  final input = PeriodEvaluationInput(
    periodKey: args[0],
    effectiveRuleVersion: args[1],
    periodStartEpochMillis: int.parse(args[2]),
    periodEndExclusiveEpochMillis: int.parse(args[3]),
    evaluationInstantEpochMillis: int.parse(args[4]),
    excused: args[5].toLowerCase() == 'true',
    target: kind,
    qualifyingTotal: args[9],
    dataAvailability: availability,
    schedule: schedule,
  );
  final result = await const PeriodEvaluationEngine().evaluate(input);
  stdout.write('${_wireState(result.state)}|${_wireReason(result.reason)}');
}

String _wireState(PeriodState state) => switch (state) {
  PeriodState.open => 'OPEN',
  PeriodState.met => 'MET',
  PeriodState.missed => 'MISSED',
  PeriodState.excused => 'EXCUSED',
  PeriodState.unconfirmed => 'UNCONFIRMED',
  PeriodState.awaitingData => 'AWAITING_DATA',
};

String _wireReason(PeriodEvaluationReason reason) => switch (reason) {
  PeriodEvaluationReason.periodNotStarted => 'PERIOD_NOT_STARTED',
  PeriodEvaluationReason.periodOpen => 'PERIOD_OPEN',
  PeriodEvaluationReason.targetReached => 'TARGET_REACHED',
  PeriodEvaluationReason.sourceDataPending => 'SOURCE_DATA_PENDING',
  PeriodEvaluationReason.confirmationRequired => 'CONFIRMATION_REQUIRED',
  PeriodEvaluationReason.targetMetAtClose => 'TARGET_MET_AT_CLOSE',
  PeriodEvaluationReason.targetNotMetAtClose => 'TARGET_NOT_MET_AT_CLOSE',
  PeriodEvaluationReason.excusedByRule => 'EXCUSED_BY_RULE',
};
