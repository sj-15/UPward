import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:upward_mobile/shared_engine/period_evaluation_engine.dart';
import 'package:upward_mobile/shared_engine/period_outcome.dart';
import 'package:upward_mobile/shared_engine/periodization_context.dart';
import 'package:upward_mobile/shared_engine/schedule_periodizer.dart';
import 'package:upward_mobile/shared_engine/schedule_rule.dart';

void main() {
  // ---------------------------------------------------------------------------
  // DAILY
  // ---------------------------------------------------------------------------

  group('DAILY', () {
    final p = SchedulePeriodizer(ScheduleRule.daily(), 'UTC');

    test('mid-day maps to that calendar date', () {
      const ms = 1798718400000; // 2026-12-31 12:00 UTC
      final b = p.periodFor(ms)!;
      expect(b.periodKey, '2026-12-31');
      expect(b.startEpochMillis, 1798675200000);
      expect(b.endExclusiveEpochMillis, 1798761600000);
      expect(b.schedule.kind, PeriodScheduleKind.daily);
      expect(b.schedule.frequencyCount, 1);
      expect(b.isPartial, false);
    });

    test('exactly midnight belongs to that date', () {
      expect(p.periodFor(1798675200000)!.periodKey, '2026-12-31');
    });

    test('last millisecond before midnight belongs to that date', () {
      expect(p.periodFor(1798761600000 - 1)!.periodKey, '2026-12-31');
    });

    test('IST boundary: 2026-12-31T20:00Z = 2027-01-01T01:30 IST', () {
      final pIst = SchedulePeriodizer(ScheduleRule.daily(), 'Asia/Kolkata');
      final b = pIst.periodFor(1798747200000)!;
      expect(b.periodKey, '2027-01-01');
      expect(b.startEpochMillis, 1798741800000);
      expect(b.endExclusiveEpochMillis, 1798828200000);
    });
  });

  // ---------------------------------------------------------------------------
  // Historical local-date path (B2)
  // ---------------------------------------------------------------------------

  group('B2 historical local-date', () {
    test('same stored date returns same key regardless of timezone', () {
      // storedDate = 2026-12-31 local; the UTC and IST periodizers both use
      // it directly, so both return periodKey "2026-12-31".
      // epochDay for 2026-12-31 = 20818
      const storedEpochDay = 20818;
      final utc = SchedulePeriodizer(ScheduleRule.daily(), 'UTC');
      final ist = SchedulePeriodizer(ScheduleRule.daily(), 'Asia/Kolkata');

      expect(utc.periodForLocalDate(storedEpochDay)!.periodKey, '2026-12-31');
      expect(ist.periodForLocalDate(storedEpochDay)!.periodKey, '2026-12-31');
      // But UTC instants differ (midnight occurs at different UTC times).
      expect(
        utc.periodForLocalDate(storedEpochDay)!.startEpochMillis,
        isNot(ist.periodForLocalDate(storedEpochDay)!.startEpochMillis),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // TIMES_PER_WEEK
  // ---------------------------------------------------------------------------

  group('TIMES_PER_WEEK', () {
    test('Monday week start: Wednesday maps to Mon–Mon week', () {
      final rule = ScheduleRule.timesPerWeek(5);
      final p = SchedulePeriodizer(rule, 'UTC');
      const ms = 1798624800000; // Wed 2026-12-30 10:00 UTC
      final b = p.periodFor(ms)!;
      expect(b.periodKey, '2026-W53-mon');
      expect(b.startEpochMillis, 1798416000000);
      expect(b.endExclusiveEpochMillis, 1799020800000);
      expect(b.schedule.frequencyCount, 5);
      expect(b.schedule.kind, PeriodScheduleKind.timesPerWeek);
    });

    test('B1: Sunday week start uses Thursday rule → W53 not W52', () {
      final rule =
          ScheduleRule.timesPerWeek(3, weekStart: ScheduleWeekday.sunday);
      final p = SchedulePeriodizer(rule, 'UTC');
      const ms = 1798624800000; // Wed 2026-12-30 10:00 UTC
      final b = p.periodFor(ms)!;
      // Thursday in this sun-week = Sun 2026-12-27 + 4 = Thu 2026-12-31 = ISO W53
      expect(b.periodKey, '2026-W53-sun',
          reason: 'Thursday rule: Thu 2026-12-31 is ISO W53');
      expect(b.startEpochMillis, 1798329600000); // Sun 2026-12-27
      expect(b.endExclusiveEpochMillis, 1798934400000); // Sun 2027-01-03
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
      final b = p.periodFor(1798624800000); // Wed
      expect(b, isNotNull);
      expect(b!.periodKey, '2026-12-30');
    });

    test('rest day returns null', () {
      expect(p.periodFor(1798502400000), isNull); // Tue 2026-12-29
    });
  });

  // ---------------------------------------------------------------------------
  // SKIP / PAUSE (B4)
  // ---------------------------------------------------------------------------

  group('B4 skip/pause', () {
    final p = SchedulePeriodizer(ScheduleRule.daily(), 'UTC');

    test('one-off skip returns null', () {
      // skip epochDay for 2026-12-31 = 20818
      final b = p.periodFor(1798718400000, SkipContext.skip(20818));
      expect(b, isNull);
    });

    test('skip on different day has no effect', () {
      final b = p.periodFor(1798624800000, SkipContext.skip(20818)); // Dec 30
      expect(b, isNotNull);
      expect(b!.periodKey, '2026-12-30');
    });

    test('pause covering the date returns null', () {
      // pause 20816..20820 = 2026-12-29..2027-01-02
      final b =
          p.periodFor(1798718400000, SkipContext.pause(20816, 20820));
      expect(b, isNull);
    });

    test('pause after the date has no effect', () {
      // pause starts 2027-01-01 (20819)
      final b =
          p.periodFor(1798718400000, SkipContext.pause(20819, 20820));
      expect(b, isNotNull);
      expect(b!.periodKey, '2026-12-31');
    });
  });

  // ---------------------------------------------------------------------------
  // PARTIAL PERIODS (B3 / B5)
  // ---------------------------------------------------------------------------

  group('B3/B5 partial periods', () {
    test('habit starts mid-week → isPartial true', () {
      // effectiveStart = Wed 2026-12-30 (epochDay 20817)
      // week starts Mon 2026-12-28 (epochDay 20815)
      final rule = ScheduleRule.timesPerWeek(5,
          effectiveStartEpochDay: 20817);
      final b =
          SchedulePeriodizer(rule, 'UTC').periodFor(1798624800000)!;
      expect(b.isPartial, true);
    });

    test('habit starts on week-start day → not partial', () {
      // effectiveStart = Mon 2026-12-28 = period first day
      final rule = ScheduleRule.timesPerWeek(5,
          effectiveStartEpochDay: 20815);
      final b =
          SchedulePeriodizer(rule, 'UTC').periodFor(1798624800000)!;
      expect(b.isPartial, false);
    });

    test('habit resumed mid-month → isPartial true', () {
      // January 2027, resumed on 2027-01-15 (epochDay 20833)
      final rule =
          ScheduleRule.monthlyPeriodic(effectiveStartEpochDay: 20833);
      // evaluate on 2027-01-20 = 1799116800000 UTC
      final b = SchedulePeriodizer(rule, 'UTC').periodFor(1799116800000)!;
      expect(b.isPartial, true);
      expect(b.periodKey, '2027-01');
    });

    test('no effectiveStart → never partial', () {
      final rule = ScheduleRule.timesPerWeek(5);
      final b =
          SchedulePeriodizer(rule, 'UTC').periodFor(1798624800000)!;
      expect(b.isPartial, false);
    });
  });

  // ---------------------------------------------------------------------------
  // MONTHLY_PERIODIC
  // ---------------------------------------------------------------------------

  group('MONTHLY_PERIODIC', () {
    final p = SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), 'UTC');

    test('mid-December maps to 2026-12', () {
      final b = p.periodFor(1797336000000)!;
      expect(b.periodKey, '2026-12');
      expect(b.startEpochMillis, 1796083200000);
      expect(b.endExclusiveEpochMillis, 1798761600000);
    });

    test('first instant of January starts a new period', () {
      expect(p.periodFor(1798761600000)!.periodKey, '2027-01');
    });

    test('IST boundary', () {
      final pIst =
          SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), 'Asia/Kolkata');
      expect(pIst.periodFor(1798747200000)!.periodKey, '2027-01');
    });
  });

  // ---------------------------------------------------------------------------
  // CUSTOM_INTERVAL
  // ---------------------------------------------------------------------------

  group('CUSTOM_INTERVAL', () {
    const anchor = 20816; // 2026-12-29

    test('anchor day is first period', () {
      final rule = ScheduleRule.customInterval(2, anchor);
      final b =
          SchedulePeriodizer(rule, 'UTC').periodFor(1798502400000)!;
      expect(b.startEpochMillis, 1798502400000);
      expect(b.endExclusiveEpochMillis, 1798675200000);
      expect(b.periodKey, '2026-12-29+2026-12-29/2');
    });

    test('next 2-day interval', () {
      final rule = ScheduleRule.customInterval(2, anchor);
      final b =
          SchedulePeriodizer(rule, 'UTC').periodFor(1798675200000)!;
      expect(b.startEpochMillis, 1798675200000);
      expect(b.endExclusiveEpochMillis, 1798848000000);
    });

    test('interval=1 matches DAILY boundaries', () {
      final ruleD = ScheduleRule.daily();
      final ruleCi = ScheduleRule.customInterval(1, 0);
      const ms = 1798718400000;
      final bD = SchedulePeriodizer(ruleD, 'UTC').periodFor(ms)!;
      final bC = SchedulePeriodizer(ruleCi, 'UTC').periodFor(ms)!;
      expect(bC.startEpochMillis, bD.startEpochMillis);
      expect(bC.endExclusiveEpochMillis, bD.endExclusiveEpochMillis);
    });
  });

  // ---------------------------------------------------------------------------
  // ScheduleRule validation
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
    final vectorsFile =
        File('../shared_engine/vectors/schedule_period_vectors.json');
    final vectors =
        jsonDecode(vectorsFile.readAsStringSync()) as List<Object?>;

    for (final entry in vectors) {
      final v = entry! as Map<String, Object?>;
      final id = v['id'] as String;

      final rule = _buildRule(v);
      final p = SchedulePeriodizer(rule, v['timeZone'] as String);
      final evaluationMs = v['evaluationInstantMs'] as int;

      // Build skip context
      final skipEpochDay = v['skipEpochDay'] as int?;
      final pauseStart = v['pauseStartEpochDay'] as int?;
      final SkipContext skipCtx;
      if (skipEpochDay != null) {
        skipCtx = SkipContext.skip(skipEpochDay);
      } else if (pauseStart != null) {
        // pauseEnd = pauseStart + 4 days for vectors (covers the evaluation date)
        skipCtx = SkipContext.pause(pauseStart, pauseStart + 4);
      } else {
        skipCtx = SkipContext.none;
      }

      final b = p.outcomeForInstant(evaluationMs, skipCtx);

      final isRestDay = v['expectedIsRestDay'] as bool;
      if (isRestDay) {
        // Check the specific outcome kind (REST_DAY, SKIPPED, PAUSED)
        final expectedKindStr = v['expectedOutcomeKind'] as String? ?? 'REST_DAY';
        final expectedKind = _parseOutcomeKind(expectedKindStr);
        expect(b.kind, expectedKind, reason: 'vector $id: outcomeKind');
        continue;
      }

      expect(b.kind, PeriodOutcomeKind.period, reason: 'vector $id: expected PERIOD');
      final boundary = b.boundary!;
      expect(boundary.periodKey, v['expectedPeriodKey'],
          reason: 'vector $id: periodKey');
      expect(boundary.startEpochMillis, v['expectedStartMs'],
          reason: 'vector $id: startMs');
      expect(boundary.endExclusiveEpochMillis, v['expectedEndExclusiveMs'],
          reason: 'vector $id: endMs');
      expect(boundary.schedule.kind,
          _parseScheduleKind(v['expectedScheduleKind'] as String?),
          reason: 'vector $id: schedule kind');
      expect(boundary.schedule.frequencyCount, v['expectedFrequencyCount'],
          reason: 'vector $id: frequency');
      expect(boundary.isPartial, v['expectedIsPartial'] as bool,
          reason: 'vector $id: isPartial');
    }
  });

  // Gap tests
  _gap1Tests();
  _gap2Tests();
  _gap3Tests();
  _gap4Tests();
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
  final effectiveStart = v['effectiveStartEpochDay'] as int?;

  return switch (kind) {
    'DAILY' => ScheduleRule.daily(effectiveStartEpochDay: effectiveStart),
    'TIMES_PER_WEEK' => ScheduleRule.timesPerWeek(frequencyCount,
        weekStart: weekStart, effectiveStartEpochDay: effectiveStart),
    'SELECTED_WEEKDAYS' => ScheduleRule.selectedWeekdays(
        activeDaysRaw!.map((d) => _parseWeekday(d as String)).toList(),
        weekStart: weekStart,
        effectiveStartEpochDay: effectiveStart),
    'WEEKLY_TOTAL' => ScheduleRule.weeklyTotal(frequencyCount,
        weekStart: weekStart, effectiveStartEpochDay: effectiveStart),
    'MONTHLY_PERIODIC' =>
      ScheduleRule.monthlyPeriodic(effectiveStartEpochDay: effectiveStart),
    'CUSTOM_INTERVAL' => ScheduleRule.customInterval(
        intervalDays, anchorEpochDay,
        effectiveStartEpochDay: effectiveStart),
    _ => throw StateError('Unknown scheduleKind: $kind'),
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

PeriodOutcomeKind _parseOutcomeKind(String s) => switch (s) {
      'REST_DAY' => PeriodOutcomeKind.restDay,
      'SKIPPED' => PeriodOutcomeKind.skipped,
      'PAUSED' => PeriodOutcomeKind.paused,
      'PERIOD' => PeriodOutcomeKind.period,
      _ => throw StateError('Unknown outcomeKind: $s'),
    };
}

// =============================================================================
// Gap 1 — PeriodizationContext: effective rule version and zone history
// =============================================================================

void _gap1Tests() {
  group('Gap 1: PeriodizationContext', () {
    test('historical zone isolation: stored local date unaffected by tz change',
        () {
      // Stored local date 2026-12-31 (epochDay 20818)
      const storedEpochDay = 20818;

      // Old context: UTC (was in force when records were ingested).
      final pOld = SchedulePeriodizer.withContext(
        ScheduleRule.daily(),
        const PeriodizationContext(
          effectiveRuleVersion: 'v1',
          effectiveFromEpochDay: 0,
          timeZoneId: 'UTC',
        ),
      );
      // New context: IST (user switched later).
      final pNew = SchedulePeriodizer.withContext(
        ScheduleRule.daily(),
        const PeriodizationContext(
          effectiveRuleVersion: 'v2',
          effectiveFromEpochDay: 20819, // effective from 2027-01-01
          timeZoneId: 'Asia/Kolkata',
        ),
      );

      final bOld = pOld.periodForLocalDate(storedEpochDay)!;
      final bNew = pNew.periodForLocalDate(storedEpochDay)!;

      // Both refer to the same date.
      expect(bOld.periodKey, '2026-12-31');
      expect(bNew.periodKey, '2026-12-31');
      // But UTC boundaries differ (midnight in different zones).
      expect(bOld.startEpochMillis, isNot(bNew.startEpochMillis));
    });

    test('schedule change: v1 DAILY → v2 TIMES_PER_WEEK, correct keys', () {
      // v1: DAILY, effective 2026-11-01.
      final pV1 = SchedulePeriodizer.withContext(
        ScheduleRule.daily(),
        const PeriodizationContext(
          effectiveRuleVersion: 'v1',
          effectiveFromEpochDay: 20423, // 2026-11-01
          timeZoneId: 'UTC',
        ),
      );
      // v2: TIMES_PER_WEEK(5,MON), effective 2026-12-28. First week is partial
      // (started mid-week if effective start > week start).
      final v2Rule = ScheduleRule.timesPerWeek(5,
          effectiveStartEpochDay: 20817); // 2026-12-30 (Wednesday)
      final pV2 = SchedulePeriodizer.withContext(
        v2Rule,
        const PeriodizationContext(
          effectiveRuleVersion: 'v2',
          effectiveFromEpochDay: 20817,
          timeZoneId: 'UTC',
        ),
      );

      // Old record (Dec 15 under v1) → daily key.
      final bV1 = pV1.periodForLocalDate(20802)!; // 2026-12-15
      expect(bV1.periodKey, '2026-12-15');

      // New record (Dec 30 under v2) → weekly key, partial.
      final bV2 = pV2.periodForLocalDate(20817)!; // 2026-12-30
      expect(bV2.periodKey, '2026-W53-mon');
      expect(bV2.isPartial, true,
          reason: 'effectiveStart Wed > period start Mon → partial');
    });

    test('resume after pause: new effectiveStart mid-week is partial', () {
      // Resume on Thursday 2026-12-31 (epochDay 20818).
      final rule = ScheduleRule.timesPerWeek(5,
          effectiveStartEpochDay: 20818); // Thu
      final p = SchedulePeriodizer(rule, 'UTC');
      final b = p.periodForLocalDate(20818)!;
      expect(b.periodKey, '2026-W53-mon');
      expect(b.isPartial, true);
    });
  });
}

// =============================================================================
// Gap 2 — Typed outcome: REST_DAY, SKIPPED, PAUSED are distinct
// =============================================================================

void _gap2Tests() {
  group('Gap 2: typed PeriodOutcome', () {
    test('selected-weekday rest, skip and pause are distinct kinds', () {
      final rule = ScheduleRule.selectedWeekdays([
        ScheduleWeekday.monday,
        ScheduleWeekday.wednesday,
        ScheduleWeekday.friday,
      ]);
      final p = SchedulePeriodizer(rule, 'UTC');

      // Tuesday (epochDay 20816 = 2026-12-29) → REST_DAY
      expect(p.outcomeFor(20816).kind, PeriodOutcomeKind.restDay);

      // Wednesday (epochDay 20817 = 2026-12-30) → PERIOD
      expect(p.outcomeFor(20817).kind, PeriodOutcomeKind.period);

      // Wednesday with skip → SKIPPED (not REST_DAY)
      expect(
        p.outcomeFor(20817, SkipContext.skip(20817)).kind,
        PeriodOutcomeKind.skipped,
      );

      // Wednesday with pause → PAUSED (not REST_DAY)
      expect(
        p.outcomeFor(20817, SkipContext.pause(20817, 20817)).kind,
        PeriodOutcomeKind.paused,
      );
    });

    test('PERIOD outcome has non-null boundary and isExcused=false', () {
      final o = SchedulePeriodizer(ScheduleRule.daily(), 'UTC')
          .outcomeFor(20818); // 2026-12-31
      expect(o.kind, PeriodOutcomeKind.period);
      expect(o.boundary, isNotNull);
      expect(o.isExcused, false);
    });

    test('non-period outcomes have null boundary and isExcused=true', () {
      for (final o in [
        PeriodOutcome.restDay,
        PeriodOutcome.skipped,
        PeriodOutcome.paused,
      ]) {
        expect(o.boundary, isNull, reason: '${o.kind} boundary must be null');
        expect(o.isExcused, true, reason: '${o.kind} must be excused');
      }
    });
  });
}

// =============================================================================
// Gap 3 — Schedule-change and resume-sequence
// =============================================================================

void _gap3Tests() {
  group('Gap 3: schedule-change and resume sequences', () {
    test('DAILY→SELECTED_WEEKDAYS: old records keep daily key', () {
      final dailyP = SchedulePeriodizer(ScheduleRule.daily(), 'UTC');
      final weekdayP = SchedulePeriodizer(
        ScheduleRule.selectedWeekdays([
          ScheduleWeekday.monday,
          ScheduleWeekday.wednesday,
          ScheduleWeekday.friday,
        ]),
        'UTC',
      );

      // Dec 10 (Thu) under old daily rule → PERIOD with daily key
      const dec10 = 20797; // 2026-12-10 epoch-day
      expect(dailyP.periodForLocalDate(dec10)!.periodKey, '2026-12-10');

      // Same date under new weekday rule → REST_DAY
      expect(weekdayP.outcomeFor(dec10).kind, PeriodOutcomeKind.restDay);
    });

    test('three-version resume sequence: active → paused → resumed', () {
      final vActive = ScheduleRule.daily();
      final vResumed = ScheduleRule.daily(
          effectiveStartEpochDay: 20815); // Mon 2026-12-28

      final pause = SkipContext.pause(20802, 20814); // Dec 15..Dec 27

      final pV1 = SchedulePeriodizer(vActive, 'UTC');
      final pV2 = SchedulePeriodizer(vResumed, 'UTC');

      // Dec 15 (active) → PERIOD, not partial
      final dec15 = pV1.outcomeFor(20802, pause);
      expect(dec15.kind, PeriodOutcomeKind.period);
      expect(dec15.boundary!.isPartial, false);

      // Dec 20 (paused) → PAUSED
      expect(pV1.outcomeFor(20807, pause).kind, PeriodOutcomeKind.paused);

      // Dec 28 (resumed, effectiveStart == period first day for DAILY) → PERIOD, not partial
      final dec28 = pV2.outcomeFor(20815);
      expect(dec28.kind, PeriodOutcomeKind.period);
      expect(dec28.boundary!.isPartial, false,
          reason:
              'effectiveStart == period first day for daily → not partial');
    });
  });
}

// =============================================================================
// Gap 4 — DST weekly/monthly boundaries and skipped local dates
// =============================================================================

void _gap4Tests() {
  group('Gap 4: DST weekly/monthly boundaries and skipped local dates', () {
    test('weekly boundary spans London spring-forward (23h week end)', () {
      // UK spring-forward: 2026-03-29 02:00 → 03:00.
      // Week (Mon) containing Mar 29: Mon 2026-03-23 … (Sun) ends Mon 2026-03-30.
      final rule = ScheduleRule.timesPerWeek(5);
      final p = SchedulePeriodizer(rule, 'Europe/London');
      // epochDay for 2026-03-29 = 20542
      final b = p.periodForLocalDate(20542)!;

      // Week starts Mon 2026-03-23.
      final zone = tz.getLocation('Europe/London');
      final expectedStart = tz.TZDateTime(zone, 2026, 3, 23).millisecondsSinceEpoch;
      final expectedEnd = tz.TZDateTime(zone, 2026, 3, 30).millisecondsSinceEpoch;
      expect(b.startEpochMillis, expectedStart);
      expect(b.endExclusiveEpochMillis, expectedEnd);
      // Span = 6 normal days + 1 short day (23h)
      const expectedSpan = 6 * 86400000 + 82800000;
      expect(b.endExclusiveEpochMillis - b.startEpochMillis, expectedSpan);
    });

    test('monthly boundary spans New York fall-back (November = 25h extra)', () {
      // US fall-back: 2026-11-01 02:00 → 01:00.
      final p = SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), 'America/New_York');
      // epochDay for 2026-11-15 = 20773
      final b = p.periodForLocalDate(20773)!;
      expect(b.periodKey, '2026-11');

      final zone = tz.getLocation('America/New_York');
      final expectedStart = tz.TZDateTime(zone, 2026, 11, 1).millisecondsSinceEpoch;
      final expectedEnd = tz.TZDateTime(zone, 2026, 12, 1).millisecondsSinceEpoch;
      expect(b.startEpochMillis, expectedStart);
      expect(b.endExclusiveEpochMillis, expectedEnd);
      // November 2026 = 30 days × 86400s + 1 extra hour
      const expectedSpan = 30 * 86400000 + 3600000;
      expect(b.endExclusiveEpochMillis - b.startEpochMillis, expectedSpan);
    });

    test('Samoa date-line jump: Dec 29 and Dec 31 map to distinct periods', () {
      // Samoa (Pacific/Apia) skipped 2026-12-30 when it crossed the date line
      // in 2011. We verify the periodizer handles instants correctly on either
      // side of any zone with a similar extreme UTC offset shift.
      // Dec 29 UTC 11:00 → Dec 29 in Pacific/Apia (UTC+13)
      // Dec 31 UTC 01:00 → Dec 31 in Pacific/Apia (UTC+13)
      final p = SchedulePeriodizer(ScheduleRule.daily(), 'Pacific/Apia');
      // 2026-12-29 11:00 UTC = 1798546800000 ms
      final b29 = p.periodFor(1798546800000)!;
      // 2026-12-31 01:00 UTC = 1798682400000 ms
      final b31 = p.periodFor(1798682400000)!;

      expect(b29.periodKey, isNot(b31.periodKey));
      expect(b29.endExclusiveEpochMillis, greaterThan(b29.startEpochMillis));
      expect(b31.endExclusiveEpochMillis, greaterThan(b31.startEpochMillis));
    });
  });
}

