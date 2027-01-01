/// CLI runner for schedule period parity testing.
///
/// Arguments (positional, 11):
///   scheduleKind  timeZone  weekStart  frequencyCount
///   activeDays(-) intervalDays  anchorEpochDay  effectiveStartEpochDay(-)
///   skipEpochDay(-)  pauseStartEpochDay(-)  evaluationInstantMs
///
/// Output: REST_DAY  or  [PARTIAL:]periodKey|startMs|endMs|scheduleKind|freq
library;

import 'dart:io';

import 'package:upward_mobile/shared_engine/period_evaluation_engine.dart';
import 'package:upward_mobile/shared_engine/period_outcome.dart';
import 'package:upward_mobile/shared_engine/schedule_periodizer.dart';
import 'package:upward_mobile/shared_engine/schedule_rule.dart';

void main(List<String> args) {
  if (args.length != 11) {
    throw ArgumentError(
        'Usage: dart run bin/run_schedule_period_vectors.dart '
        '<scheduleKind> <timeZone> <weekStart> <frequencyCount> '
        '<activeDays|-> <intervalDays> <anchorEpochDay> '
        '<effectiveStartEpochDay|-> <skipEpochDay|-> '
        '<pauseStartEpochDay|-> <evaluationInstantMs>');
  }

  final scheduleKind = args[0];
  final timeZone = args[1];
  final weekStart = _parseWeekday(args[2]);
  final frequencyCount = int.parse(args[3]);
  final activeDays = args[4] == '-'
      ? <ScheduleWeekday>[]
      : args[4].split(',').map((s) => _parseWeekday(s.trim())).toList();
  final intervalDays = int.parse(args[5]);
  final anchorEpochDay = int.parse(args[6]);
  final effectiveStart = args[7] == '-' ? null : int.parse(args[7]);
  final skipEpochDay = args[8] == '-' ? null : int.parse(args[8]);
  final pauseStart = args[9] == '-' ? null : int.parse(args[9]);
  final evaluationMs = int.parse(args[10]);

  final rule = switch (scheduleKind) {
    'DAILY' => ScheduleRule.daily(effectiveStartEpochDay: effectiveStart),
    'TIMES_PER_WEEK' => ScheduleRule.timesPerWeek(frequencyCount,
        weekStart: weekStart, effectiveStartEpochDay: effectiveStart),
    'SELECTED_WEEKDAYS' => ScheduleRule.selectedWeekdays(activeDays,
        weekStart: weekStart, effectiveStartEpochDay: effectiveStart),
    'WEEKLY_TOTAL' => ScheduleRule.weeklyTotal(frequencyCount,
        weekStart: weekStart, effectiveStartEpochDay: effectiveStart),
    'MONTHLY_PERIODIC' =>
      ScheduleRule.monthlyPeriodic(effectiveStartEpochDay: effectiveStart),
    'CUSTOM_INTERVAL' => ScheduleRule.customInterval(
        intervalDays, anchorEpochDay,
        effectiveStartEpochDay: effectiveStart),
    _ => throw ArgumentError.value(scheduleKind, 'scheduleKind'),
  };

  final SkipContext skipCtx;
  if (skipEpochDay != null) {
    skipCtx = SkipContext.skip(skipEpochDay);
  } else if (pauseStart != null) {
    skipCtx = SkipContext.pause(pauseStart, pauseStart);
  } else {
    skipCtx = SkipContext.none;
  }

  final p = SchedulePeriodizer(rule, timeZone);
  final outcome = p.outcomeForInstant(evaluationMs, skipCtx);

  if (outcome.kind != PeriodOutcomeKind.period) {
    // REST_DAY, SKIPPED or PAUSED — output the kind name
    stdout.write(outcome.kind.name.toUpperCase()
        .replaceAll('RESTDAY', 'REST_DAY'));
  } else {
    final b = outcome.boundary!;
    final kindStr = switch (b.schedule.kind) {
      PeriodScheduleKind.daily => 'DAILY',
      PeriodScheduleKind.timesPerWeek => 'TIMES_PER_WEEK',
    };
    final prefix = b.isPartial ? 'PARTIAL:' : '';
    stdout.write(
        '$prefix${b.periodKey}|${b.startEpochMillis}|${b.endExclusiveEpochMillis}|$kindStr|${b.schedule.frequencyCount}');
  }

ScheduleWeekday _parseWeekday(String s) => switch (s) {
      'MONDAY' => ScheduleWeekday.monday,
      'TUESDAY' => ScheduleWeekday.tuesday,
      'WEDNESDAY' => ScheduleWeekday.wednesday,
      'THURSDAY' => ScheduleWeekday.thursday,
      'FRIDAY' => ScheduleWeekday.friday,
      'SATURDAY' => ScheduleWeekday.saturday,
      'SUNDAY' => ScheduleWeekday.sunday,
      _ => throw ArgumentError.value(s, 'weekday'),
    };
