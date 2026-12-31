import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upward_mobile/shared_engine/period_evaluation_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.upward/shared_engine');

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('matches every shared period evaluation vector', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final vectors = jsonDecode(
      File('../shared_engine/vectors/period_evaluation_vectors.json')
          .readAsStringSync(),
    ) as List<Object?>;

    for (final value in vectors) {
      final vector = value! as Map<String, Object?>;
      final target = switch (vector['targetKind']) {
        'MINIMUM' => PeriodTarget.minimum(vector['lowerBound']! as String),
        'MAXIMUM' => PeriodTarget.maximum(vector['upperBound']! as String),
        'RANGE' => PeriodTarget.range(
          vector['lowerBound']! as String,
          vector['upperBound']! as String,
        ),
        _ => throw StateError('Unknown target kind in vector ${vector['id']}'),
      };
      final availability = switch (vector['dataAvailability']) {
        'COMPLETE' => PeriodDataAvailability.complete,
        'UNCONFIRMED' => PeriodDataAvailability.unconfirmed,
        'AWAITING_DATA' => PeriodDataAvailability.awaitingData,
        _ => throw StateError(
          'Unknown data availability in vector ${vector['id']}',
        ),
      };
      final scheduleKind = switch (vector['scheduleKind']) {
        'DAILY' => PeriodScheduleKind.daily,
        'TIMES_PER_WEEK' => PeriodScheduleKind.timesPerWeek,
        _ => throw StateError(
          'Unknown schedule kind in vector ${vector['id']}',
        ),
      };
      final schedule = PeriodSchedule(
        kind: scheduleKind,
        frequencyCount: vector['frequencyCount']! as int,
      );
      final result = await const PeriodEvaluationEngine().evaluate(
        PeriodEvaluationInput(
          periodKey: vector['periodKey']! as String,
          effectiveRuleVersion: vector['ruleVersion']! as String,
          periodStartEpochMillis: vector['periodStartMs']! as int,
          periodEndExclusiveEpochMillis: vector['periodEndExclusiveMs']! as int,
          evaluationInstantEpochMillis: vector['evaluationInstantMs']! as int,
          excused: vector['excused']! as bool,
          target: target,
          qualifyingTotal: vector['qualifyingTotal']! as String,
          dataAvailability: availability,
          schedule: schedule,
        ),
      );

      expect(
        _wireState(result.state),
        vector['expectedState'],
        reason: 'vector ${vector['id']}',
      );
      expect(
        _wireReason(result.reason),
        vector['expectedReason'],
        reason: 'vector ${vector['id']}',
      );
    }
  });

  test(
    'Android delegates the normalized period snapshot to the JVM engine',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      MethodCall? receivedCall;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            receivedCall = call;
            return {
              'periodKey': '2026-12-30',
              'effectiveRuleVersion': 'v1',
              'state': 'MET',
              'reason': 'TARGET_REACHED',
            };
          });

      final result = await const PeriodEvaluationEngine().evaluate(_input());

      expect(result.state, PeriodState.met);
      expect(receivedCall?.method, 'evaluatePeriod');
      expect(receivedCall?.arguments, {
        'periodKey': '2026-12-30',
        'effectiveRuleVersion': 'v1',
        'periodStartEpochMillis': 0,
        'periodEndExclusiveEpochMillis': 1000,
        'evaluationInstantEpochMillis': 500,
        'excused': false,
        'targetKind': 'MINIMUM',
        'lowerBound': '10',
        'upperBound': null,
        'qualifyingTotal': '10',
        'dataAvailability': 'COMPLETE',
        'scheduleKind': 'DAILY',
        'frequencyCount': 1,
      });
    },
  );

  test('decimal comparisons stay exact and reject invalid targets', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final result = await const PeriodEvaluationEngine().evaluate(
      _input(target: PeriodTarget.minimum('0.30'), total: '0.3'),
    );
    expect(result.state, PeriodState.met);

    expect(() => PeriodTarget.range('11', '10'), throwsArgumentError);
    expect(() => PeriodTarget.maximum(' 1'), throwsArgumentError);
    expect(
      () => PeriodEvaluationInput(
        periodKey: '2026-12-30',
        effectiveRuleVersion: 'v1',
        periodStartEpochMillis: 0,
        periodEndExclusiveEpochMillis: 1000,
        evaluationInstantEpochMillis: 500,
        excused: false,
        target: PeriodTarget.minimum('1'),
        qualifyingTotal: '-0.1',
        dataAvailability: PeriodDataAvailability.complete,
        schedule: PeriodSchedule(kind: PeriodScheduleKind.daily, frequencyCount: 1),
      ).toArguments(),
      throwsArgumentError,
    );
  });
}

PeriodEvaluationInput _input({PeriodTarget? target, String total = '10'}) =>
    PeriodEvaluationInput(
      periodKey: '2026-12-30',
      effectiveRuleVersion: 'v1',
      periodStartEpochMillis: 0,
      periodEndExclusiveEpochMillis: 1000,
      evaluationInstantEpochMillis: 500,
      excused: false,
      target: target ?? PeriodTarget.minimum('10'),
      qualifyingTotal: total,
      dataAvailability: PeriodDataAvailability.complete,
      schedule: PeriodSchedule(kind: PeriodScheduleKind.daily, frequencyCount: 1),
    );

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

String _wireState(PeriodState state) => switch (state) {
  PeriodState.open => 'OPEN',
  PeriodState.met => 'MET',
  PeriodState.missed => 'MISSED',
  PeriodState.excused => 'EXCUSED',
  PeriodState.unconfirmed => 'UNCONFIRMED',
  PeriodState.awaitingData => 'AWAITING_DATA',
};
