import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:upward_mobile/shared_engine/period_evaluation_engine.dart';
import 'package:upward_mobile/shared_engine/schedule_periodizer.dart';
import 'package:upward_mobile/shared_engine/schedule_rule.dart';

void main() {
  // ---------------------------------------------------------------------------
  // DAILY
  // ---------------------------------------------------------------------------

  group('DAILY', () {
    final p = SchedulePeriodizer(ScheduleRule.daily(), 'UTC');

    test('mid-day maps to that calendar date', () {
      // 2026-12-31 12:00:00 UTC
      const ms = 1798718400000;
      final b = p.periodFor(ms)!;
      expect(b.periodKey, '2026-12-31');
      expect(b.startEpochMillis, 1798675200000); // 2026-12-31 00:00 UTC
      expect(b.endExclusiveEpochMillis, 1798761600000); // 2027-01-01 00:00 UTC
      expect(b.schedule.kind, PeriodScheduleKind.daily);
      expect(b.schedule.frequencyCount, 1);
    });

    test('exactly midnight belongs to that date', () {
      const ms = 1798675200000; // 2026-12-31 00:00 UTC
      final b = p.periodFor(ms)!;
      expect(b.periodKey, '2026-12-31');
    });

    test('last millisecond before midnight belongs to that date', () {
      const ms = 1798761600000 - 1; // 2026-12-31 23:59:59.999 UTC
      final b = p.periodFor(ms)!;
      expect(b.periodKey, '2026-12-31');
    });

    test('IST boundary: 2026-12-31T20:00Z = 2027-01-01T01:30 IST → next day', () {
      final pIst = SchedulePeriodizer(ScheduleRule.daily(), 'Asia/Kolkata');
      const ms = 1798747200000; // 2026-12-31 20:00 UTC
      final b = pIst.periodFor(ms)!;
      expect(b.periodKey, '2027-01-01');
      // 2027-01-01 00:00 IST = 2026-12-31 18:30:00 UTC
      expect(b.startEpochMillis, 1798741800000);
      expect(b.endExclusiveEpochMillis, 1798828200000);
    });
  });

  // ---------------------------------------------------------------------------
  // TIMES_PER_WEEK
  // ---------------------------------------------------------------------------

  group('TIMES_PER_WEEK', () {
    test('Monday week start: Wednesday maps to Mon–Mon week', () {
      final rule = ScheduleRule.timesPerWeek(5);
      final p = SchedulePeriodizer(rule, 'UTC');
      // 2026-12-30 10:00 UTC (Wednesday)
      const ms = 1798624800000;
      final b = p.periodFor(ms)!;
      expect(b.periodKey, '2026-W52-mon');
      expect(b.startEpochMillis, 1798416000000); // Mon 2026-12-28 00:00 UTC
      expect(b.endExclusiveEpochMillis, 1799020800000); // Mon 2027-01-04 00:00 UTC
      expect(b.schedule.frequencyCount, 5);
      expect(b.schedule.kind, PeriodScheduleKind.timesPerWeek);
    });

    test('Sunday week start: Wednesday maps to Sun–Sun week', () {
      final rule = ScheduleRule.timesPerWeek(3,
          weekStart: ScheduleWeekday.sunday);
      final p = SchedulePeriodizer(rule, 'UTC');
      const ms = 1798624800000;
      final b = p.periodFor(ms)!;
      expect(b.periodKey, '2026-W52-sun');
      expect(b.startEpochMillis, 1798329600000); // Sun 2026-12-27 00:00 UTC
      expect(b.endExclusiveEpochMillis, 1798934400000); // Sun 2027-01-03 00:00 UTC
    });

    test('evaluation on the week-start day itself', () {
      final rule = ScheduleRule.timesPerWeek(1);
      final p = SchedulePeriodizer(rule, 'UTC');
      const ms = 1798416000000; // Mon 2026-12-28 00:00 UTC
      final b = p.periodFor(ms)!;
      expect(b.startEpochMillis, 1798416000000);
    });
  });

  // ---------------------------------------------------------------------------
  // SELECTED_WEEKDAYS
  // ---------------------------------------------------------------------------

  group('SELECTED_WEEKDAYS', () {
    final rule = ScheduleRule.selectedWeekdays([
      ScheduleWeekday.monday,
      ScheduleWeekday.wednesday,
      ScheduleWeekday.friday,
    ]);
    final p = SchedulePeriodizer(rule, 'UTC');

    test('active day returns a boundary', () {
      // Wednesday 2026-12-30 10:00 UTC
      const ms = 1798624800000;
      final b = p.periodFor(ms);
      expect(b, isNotNull);
      expect(b!.periodKey, '2026-12-30');
    });

    test('rest day returns null', () {
      // Tuesday 2026-12-29 00:00 UTC
      const ms = 1798502400000;
      final b = p.periodFor(ms);
      expect(b, isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // MONTHLY_PERIODIC
  // ---------------------------------------------------------------------------

  group('MONTHLY_PERIODIC', () {
    final p = SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), 'UTC');

    test('mid-December maps to 2026-12', () {
      const ms = 1797336000000; // 2026-12-15 12:00 UTC
      final b = p.periodFor(ms)!;
      expect(b.periodKey, '2026-12');
      expect(b.startEpochMillis, 1796083200000); // 2026-12-01 00:00 UTC
      expect(b.endExclusiveEpochMillis, 1798761600000); // 2027-01-01 00:00 UTC
    });

    test('first instant of January starts a new period', () {
      const ms = 1798761600000; // 2027-01-01 00:00 UTC
      final b = p.periodFor(ms)!;
      expect(b.periodKey, '2027-01');
    });

    test('IST boundary: 2026-12-31 20:00 UTC = 2027-01-01 01:30 IST', () {
      final pIst =
          SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), 'Asia/Kolkata');
      const ms = 1798747200000;
      final b = pIst.periodFor(ms)!;
      expect(b.periodKey, '2027-01');
    });

    test('schedule passthrough: TIMES_PER_WEEK(1)', () {
      const ms = 1797336000000;
      final b = p.periodFor(ms)!;
      expect(b.schedule.kind, PeriodScheduleKind.timesPerWeek);
      expect(b.schedule.frequencyCount, 1);
    });
  });

  // ---------------------------------------------------------------------------
  // CUSTOM_INTERVAL
  // ---------------------------------------------------------------------------

  group('CUSTOM_INTERVAL', () {
    // anchor = 2026-12-29, epochDay = 20816
    const anchor = 20816;

    test('anchor day itself is first period', () {
      final rule = ScheduleRule.customInterval(2, anchor);
      final p = SchedulePeriodizer(rule, 'UTC');
      const ms = 1798502400000; // 2026-12-29 00:00 UTC
      final b = p.periodFor(ms)!;
      expect(b.startEpochMillis, 1798502400000);
      expect(b.endExclusiveEpochMillis, 1798675200000); // +2 days = 2026-12-31
      expect(b.periodKey, '2026-12-29+2026-12-29/2');
    });

    test('next 2-day interval', () {
      final rule = ScheduleRule.customInterval(2, anchor);
      final p = SchedulePeriodizer(rule, 'UTC');
      const ms = 1798675200000; // 2026-12-31 00:00 UTC
      final b = p.periodFor(ms)!;
      expect(b.startEpochMillis, 1798675200000);
      expect(b.endExclusiveEpochMillis, 1798848000000); // 2027-01-02 00:00 UTC
      expect(b.periodKey, '2026-12-31+2026-12-29/2');
    });

    test('date before anchor clamps to first period', () {
      final rule = ScheduleRule.customInterval(2, anchor);
      final p = SchedulePeriodizer(rule, 'UTC');
      // 2026-12-20 is before anchor; should return anchor period
      const ms = 1797724800000; // 2026-12-20 00:00 UTC
      final b = p.periodFor(ms)!;
      expect(b.startEpochMillis, 1798502400000); // anchor day
    });

    test('interval=1 matches DAILY boundaries', () {
      // Any anchor gives 1-day periods, same as DAILY.
      final ruleDaily = ScheduleRule.daily();
      final ruleCi = ScheduleRule.customInterval(1, 0); // anchor epoch-day 0
      final pD = SchedulePeriodizer(ruleDaily, 'UTC');
      final pC = SchedulePeriodizer(ruleCi, 'UTC');
      const ms = 1798718400000; // 2026-12-31 12:00 UTC
      final bD = pD.periodFor(ms)!;
      final bC = pC.periodFor(ms)!;
      expect(bC.startEpochMillis, bD.startEpochMillis);
      expect(bC.endExclusiveEpochMillis, bD.endExclusiveEpochMillis);
    });
  });

  // ---------------------------------------------------------------------------
  // Validation
  // ---------------------------------------------------------------------------

  group('ScheduleRule validation', () {
    test('TIMES_PER_WEEK rejects 0 and 8', () {
      expect(() => ScheduleRule.timesPerWeek(0), throwsArgumentError);
      expect(() => ScheduleRule.timesPerWeek(8), throwsArgumentError);
    });

    test('SELECTED_WEEKDAYS requires at least one day', () {
      expect(() => ScheduleRule.selectedWeekdays([]), throwsArgumentError);
    });

    test('CUSTOM_INTERVAL rejects intervalDays < 1', () {
      expect(() => ScheduleRule.customInterval(0, 0), throwsArgumentError);
    });
  });

  // ---------------------------------------------------------------------------
  // Golden vectors
  // ---------------------------------------------------------------------------

  test('matches every schedule_period_vectors.json golden vector', () {
    final vectorsFile = File(
        '../shared_engine/vectors/schedule_period_vectors.json');
    final vectors =
        jsonDecode(vectorsFile.readAsStringSync()) as List<Object?>;

    for (final entry in vectors) {
      final v = entry! as Map<String, Object?>;
      final id = v['id'] as String;

      final rule = _buildRule(v);
      final p = SchedulePeriodizer(rule, v['timeZone'] as String);
      final evaluationMs = v['evaluationInstantMs'] as int;
      final b = p.periodFor(evaluationMs);

      final isRestDay = v['expectedIsRestDay'] as bool;
      if (isRestDay) {
        expect(b, isNull, reason: 'vector $id: expected rest day (null)');
        continue;
      }

      expect(b, isNotNull, reason: 'vector $id: expected non-null boundary');
      expect(b!.periodKey, v['expectedPeriodKey'],
          reason: 'vector $id: periodKey');
      expect(b.startEpochMillis, v['expectedStartMs'],
          reason: 'vector $id: startMs');
      expect(b.endExclusiveEpochMillis, v['expectedEndExclusiveMs'],
          reason: 'vector $id: endExclusiveMs');

      final expectedKind = _parseScheduleKind(v['expectedScheduleKind'] as String?);
      expect(b.schedule.kind, expectedKind,
          reason: 'vector $id: schedule kind');
      expect(b.schedule.frequencyCount, v['expectedFrequencyCount'],
          reason: 'vector $id: frequency count');
    }
  });
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

ScheduleRule _buildRule(Map<String, Object?> v) {
  final kind = v['scheduleKind'] as String;
  final weekStartStr = v['weekStart'] as String? ?? 'MONDAY';
  final weekStart = _parseWeekday(weekStartStr);
  final frequencyCount = v['frequencyCount'] as int? ?? 1;
  final activeDaysRaw = v['activeDays'] as List?;
  final intervalDays = v['intervalDays'] as int? ?? 1;
  final anchorEpochDay = v['anchorEpochDay'] as int? ?? 0;

  return switch (kind) {
    'DAILY' => ScheduleRule.daily(),
    'TIMES_PER_WEEK' =>
      ScheduleRule.timesPerWeek(frequencyCount, weekStart: weekStart),
    'SELECTED_WEEKDAYS' => ScheduleRule.selectedWeekdays(
        activeDaysRaw!
            .map((d) => _parseWeekday(d as String))
            .toList(),
        weekStart: weekStart),
    'WEEKLY_TOTAL' =>
      ScheduleRule.weeklyTotal(frequencyCount, weekStart: weekStart),
    'MONTHLY_PERIODIC' => ScheduleRule.monthlyPeriodic(),
    'CUSTOM_INTERVAL' =>
      ScheduleRule.customInterval(intervalDays, anchorEpochDay),
    _ => throw StateError('Unknown scheduleKind in vector: $kind'),
  };
}

ScheduleWeekday _parseWeekday(String s) => switch (s) {
      'MONDAY' => ScheduleWeekday.monday,
      'TUESDAY' => ScheduleWeekday.tuesday,
      'WEDNESDAY' => ScheduleWeekday.wednesday,
      'THURSDAY' => ScheduleWeekday.thursday,
      'FRIDAY' => ScheduleWeekday.friday,
      'SATURDAY' => ScheduleWeekday.saturday,
      'SUNDAY' => ScheduleWeekday.sunday,
      _ => throw StateError('Unknown weekday: $s'),
    };

PeriodScheduleKind? _parseScheduleKind(String? s) => switch (s) {
      'DAILY' => PeriodScheduleKind.daily,
      'TIMES_PER_WEEK' => PeriodScheduleKind.timesPerWeek,
      null => null,
      _ => throw StateError('Unknown scheduleKind: $s'),
    };
