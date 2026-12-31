import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upward_mobile/shared_engine/period_aggregator.dart';
import 'package:upward_mobile/shared_engine/period_evaluation_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const period = '2026-12-30';

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  // ── VALUE mode (COUNT, DURATION, QUANTITY, CURRENCY) ───────────────────────

  test('empty value aggregator totals zero', () {
    expect(PeriodAggregator(period, MeasurementKind.value).total(), '0');
  });

  test('two value records are added together', () {
    final agg = PeriodAggregator(period, MeasurementKind.value)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '6'));
    expect(agg.total(), '10');
    expect(agg.distinctCount, 2);
  });

  test('4 + 6 pages reaches a minimum target of 10', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final agg = PeriodAggregator(period, MeasurementKind.value)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '6'));
    final result = await const PeriodEvaluationEngine().evaluate(
      _input(total: agg.total()),
    );
    expect(result.state, PeriodState.met);
    expect(result.reason, PeriodEvaluationReason.targetReached);
  });

  test('multiple value records below target remain Open', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final agg = PeriodAggregator(period, MeasurementKind.value)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '3'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '3'))
      ..add(QualifyingRecord(recordId: 'r3', periodKey: period, value: '3'));
    expect(agg.total(), '9');
    final result = await const PeriodEvaluationEngine().evaluate(
      _input(total: agg.total(), evaluationInstant: 500),
    );
    expect(result.state, PeriodState.open);
  });

  test('value duplicate id is counted once -- exact duplicate', () {
    final agg = PeriodAggregator(period, MeasurementKind.value)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'))
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'));
    expect(agg.total(), '4');
    expect(agg.distinctCount, 1);
  });

  test('value duplicate id with different value -- first seen wins', () {
    final agg = PeriodAggregator(period, MeasurementKind.value)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'))
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '9'));
    expect(agg.total(), '4');
    expect(agg.distinctCount, 1);
  });

  test('value duplicates do not make a period Met', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final agg = PeriodAggregator(period, MeasurementKind.value)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'))
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'));
    final result = await const PeriodEvaluationEngine().evaluate(
      _input(total: agg.total(), evaluationInstant: 500),
    );
    expect(result.state, PeriodState.open);
  });

  test('value addAll respects insertion-order deduplication', () {
    final records = [
      QualifyingRecord(recordId: 'a', periodKey: period, value: '2'),
      QualifyingRecord(recordId: 'b', periodKey: period, value: '3'),
      QualifyingRecord(recordId: 'a', periodKey: period, value: '9'), // dup
    ];
    final agg = PeriodAggregator(period, MeasurementKind.value)..addAll(records);
    expect(agg.total(), '5');
    expect(agg.distinctCount, 2);
  });

  test('value decimal totals remain exact', () {
    final agg = PeriodAggregator(period, MeasurementKind.value)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '0.1'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '0.2'));
    expect(agg.total(), '0.3');
  });

  // ── OCCURRENCE mode (BOOLEAN) ───────────────────────────────────────────────

  test('empty occurrence aggregator totals zero', () {
    expect(PeriodAggregator(period, MeasurementKind.occurrence).total(), '0');
  });

  test('each distinct occurrence record contributes 1', () {
    final agg = PeriodAggregator(period, MeasurementKind.occurrence)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '0'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '0'));
    expect(agg.total(), '2');
    expect(agg.distinctCount, 2);
  });

  test('occurrence duplicate id is counted once', () {
    final agg = PeriodAggregator(period, MeasurementKind.occurrence)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '0'))
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '0'));
    expect(agg.total(), '1');
    expect(agg.distinctCount, 1);
  });

  test('occurrence high stored value still counts as 1', () {
    final agg = PeriodAggregator(period, MeasurementKind.occurrence)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '999'));
    expect(agg.total(), '1');
  });

  test('occurrence meets minimum target by count', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final agg = PeriodAggregator(period, MeasurementKind.occurrence)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '0'));

    final result = await const PeriodEvaluationEngine().evaluate(
      PeriodEvaluationInput(
        periodKey: period,
        effectiveRuleVersion: 'v1',
        periodStartEpochMillis: 0,
        periodEndExclusiveEpochMillis: 1000,
        evaluationInstantEpochMillis: 500,
        excused: false,
        target: PeriodTarget.minimum('1'),
        qualifyingTotal: agg.total(),
        dataAvailability: PeriodDataAvailability.complete,
        schedule: PeriodSchedule(
            kind: PeriodScheduleKind.daily, frequencyCount: 1),
      ),
    );
    expect(result.state, PeriodState.met);
  });

  test('occurrence duplicates do not meet a target of 2', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final agg = PeriodAggregator(period, MeasurementKind.occurrence)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '0'))
      ..add(
          QualifyingRecord(recordId: 'r1', periodKey: period, value: '0')); // dup

    final result = await const PeriodEvaluationEngine().evaluate(
      PeriodEvaluationInput(
        periodKey: period,
        effectiveRuleVersion: 'v1',
        periodStartEpochMillis: 0,
        periodEndExclusiveEpochMillis: 1000,
        evaluationInstantEpochMillis: 500,
        excused: false,
        target: PeriodTarget.minimum('2'),
        qualifyingTotal: agg.total(),
        dataAvailability: PeriodDataAvailability.complete,
        schedule: PeriodSchedule(
            kind: PeriodScheduleKind.daily, frequencyCount: 1),
      ),
    );
    expect(result.state, PeriodState.open);
  });

  // ── Shared / guard tests ────────────────────────────────────────────────────

  test('record from different period is rejected', () {
    final agg = PeriodAggregator(period, MeasurementKind.value);
    expect(
      () => agg.add(
        QualifyingRecord(recordId: 'r1', periodKey: '2026-12-29', value: '1'),
      ),
      throwsArgumentError,
    );
  });

  test('negative record value is rejected', () {
    expect(
      () => QualifyingRecord(recordId: 'r1', periodKey: period, value: '-1'),
      throwsArgumentError,
    );
  });

  test('closed period with correct aggregation is Met at close', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final agg = PeriodAggregator(period, MeasurementKind.value)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '5'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '5'));
    final result = await const PeriodEvaluationEngine().evaluate(
      _input(total: agg.total(), evaluationInstant: 1000),
    );
    expect(result.state, PeriodState.met);
    expect(result.reason, PeriodEvaluationReason.targetReached);
  });
}

PeriodEvaluationInput _input({
  required String total,
  int evaluationInstant = 500,
}) =>
    PeriodEvaluationInput(
      periodKey: '2026-12-30',
      effectiveRuleVersion: 'v1',
      periodStartEpochMillis: 0,
      periodEndExclusiveEpochMillis: 1000,
      evaluationInstantEpochMillis: evaluationInstant,
      excused: false,
      target: PeriodTarget.minimum('10'),
      qualifyingTotal: total,
      dataAvailability: PeriodDataAvailability.complete,
      schedule: PeriodSchedule(kind: PeriodScheduleKind.daily, frequencyCount: 1),
    );
