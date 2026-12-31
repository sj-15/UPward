/// CLI runner for schedule period parity testing.
///
/// Arguments (positional, 8):
///   scheduleKind  timeZone  weekStart  frequencyCount
///   activeDays(-) intervalDays  anchorEpochDay  evaluationInstantMs
///
/// Output: REST_DAY  or  periodKey|startMs|endMs|scheduleKind|frequencyCount
library;

import 'dart:io';

import 'package:upward_mobile/shared_engine/period_evaluation_engine.dart';
import 'package:upward_mobile/shared_engine/schedule_periodizer.dart';
import 'package:upward_mobile/shared_engine/schedule_rule.dart';

void main(List<String> args) {
  if (args.length != 8) {
    throw ArgumentError(
        'Usage: dart run bin/run_schedule_period_vectors.dart '
        '<scheduleKind> <timeZone> <weekStart> <frequencyCount> '
        '<activeDays|-> <intervalDays> <anchorEpochDay> <evaluationInstantMs>');
  }

  final scheduleKind  = args[0];
  final timeZone      = args[1];
  final weekStart     = _parseWeekday(args[2]);
  final frequencyCount = int.parse(args[3]);
  final activeDays    = args[4] == '-'
      ? <ScheduleWeekday>[]
      : args[4].split(',').map((s) => _parseWeekday(s.trim())).toList();
  final intervalDays  = int.parse(args[5]);
  final anchorEpochDay = int.parse(args[6]);
  final evaluationMs  = int.parse(args[7]);

  final rule = switch (scheduleKind) {
    'DAILY'             => ScheduleRule.daily(),
    'TIMES_PER_WEEK'    => ScheduleRule.timesPerWeek(frequencyCount, weekStart: weekStart),
    'SELECTED_WEEKDAYS' => ScheduleRule.selectedWeekdays(activeDays, weekStart: weekStart),
    'WEEKLY_TOTAL'      => ScheduleRule.weeklyTotal(frequencyCount, weekStart: weekStart),
    'MONTHLY_PERIODIC'  => ScheduleRule.monthlyPeriodic(),
    'CUSTOM_INTERVAL'   => ScheduleRule.customInterval(intervalDays, anchorEpochDay),
    _ => throw ArgumentError.value(scheduleKind, 'scheduleKind'),
  };

  final p = SchedulePeriodizer(rule, timeZone);
  final b = p.periodFor(evaluationMs);

  if (b == null) {
    stdout.write('REST_DAY');
  } else {
    final kindStr = switch (b.schedule.kind) {
      PeriodScheduleKind.daily        => 'DAILY',
      PeriodScheduleKind.timesPerWeek => 'TIMES_PER_WEEK',
    };
    stdout.write(
        '${b.periodKey}|${b.startEpochMillis}|${b.endExclusiveEpochMillis}|$kindStr|${b.schedule.frequencyCount}');
  }
}

ScheduleWeekday _parseWeekday(String s) => switch (s) {
      'MONDAY'    => ScheduleWeekday.monday,
      'TUESDAY'   => ScheduleWeekday.tuesday,
      'WEDNESDAY' => ScheduleWeekday.wednesday,
      'THURSDAY'  => ScheduleWeekday.thursday,
      'FRIDAY'    => ScheduleWeekday.friday,
      'SATURDAY'  => ScheduleWeekday.saturday,
      'SUNDAY'    => ScheduleWeekday.sunday,
      _ => throw ArgumentError.value(s, 'weekday'),
    };
