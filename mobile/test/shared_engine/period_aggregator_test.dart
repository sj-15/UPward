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

  test('empty aggregator totals zero', () {
    expect(PeriodAggregator(period).total(), '0');
  });

  test('two records are added together', () {
    final agg = PeriodAggregator(period)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '6'));
    expect(agg.total(), '10');
    expect(agg.distinctCount, 2);
  });

  test('4 + 6 pages reaches a minimum target of 10', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final agg = PeriodAggregator(period)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '6'));
    final result = await const PeriodEvaluationEngine().evaluate(
      _input(total: agg.total()),
    );
    expect(result.state, PeriodState.met);
    expect(result.reason, PeriodEvaluationReason.targetReached);
  });

  test('multiple records below target remain Open', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final agg = PeriodAggregator(period)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '3'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '3'))
      ..add(QualifyingRecord(recordId: 'r3', periodKey: period, value: '3'));
    expect(agg.total(), '9');
    final result = await const PeriodEvaluationEngine().evaluate(
      _input(total: agg.total(), evaluationInstant: 500),
    );
    expect(result.state, PeriodState.open);
  });

  test('duplicate record id is counted once -- exact duplicate', () {
    final agg = PeriodAggregator(period)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'))
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'));
    expect(agg.total(), '4');
    expect(agg.distinctCount, 1);
  });

  test('duplicate record id with different value -- first seen wins', () {
    final agg = PeriodAggregator(period)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'))
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '9'));
    expect(agg.total(), '4');
    expect(agg.distinctCount, 1);
  });

  test('duplicates do not make a period Met when total stays below target', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final agg = PeriodAggregator(period)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'))
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '4'));
    final result = await const PeriodEvaluationEngine().evaluate(
      _input(total: agg.total(), evaluationInstant: 500),
    );
    expect(result.state, PeriodState.open);
  });

  test('addAll respects insertion-order deduplication', () {
    final records = [
      QualifyingRecord(recordId: 'a', periodKey: period, value: '2'),
      QualifyingRecord(recordId: 'b', periodKey: period, value: '3'),
      QualifyingRecord(recordId: 'a', periodKey: period, value: '9'), // dup
    ];
    final agg = PeriodAggregator(period)..addAll(records);
    expect(agg.total(), '5');
    expect(agg.distinctCount, 2);
  });

  test('decimal totals remain exact', () {
    final agg = PeriodAggregator(period)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '0.1'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '0.2'));
    expect(agg.total(), '0.3');
  });

  test('record from different period is rejected', () {
    final agg = PeriodAggregator(period);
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
    final agg = PeriodAggregator(period)
      ..add(QualifyingRecord(recordId: 'r1', periodKey: period, value: '5'))
      ..add(QualifyingRecord(recordId: 'r2', periodKey: period, value: '5'));
    final result = await const PeriodEvaluationEngine().evaluate(
      _input(total: agg.total(), evaluationInstant: 1000), // at close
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
    );
