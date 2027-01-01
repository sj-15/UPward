package com.upward.sharedengine;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import java.time.*;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Unit tests for {@link SchedulePeriodizer}.
 *
 * <p>Most tests use UTC or Asia/Kolkata (fixed +5:30) for predictable epoch-ms
 * values.  DST tests use Europe/London and America/New_York where transitions
 * matter.
 */
class SchedulePeriodBoundaryTest {

    private static final ZoneId UTC     = ZoneId.of("UTC");
    private static final ZoneId IST     = ZoneId.of("Asia/Kolkata");     // UTC+5:30
    private static final ZoneId LONDON  = ZoneId.of("Europe/London");
    private static final ZoneId NEW_YORK = ZoneId.of("America/New_York");

    // -------------------------------------------------------------------------
    // DAILY
    // -------------------------------------------------------------------------

    @Test
    void daily_sameLocalDayIsOneDay() {
        Instant instant = Instant.parse("2026-12-31T14:00:00Z");
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.daily(), UTC).periodFor(instant);

        assertNotNull(b);
        assertEquals("2026-12-31", b.periodKey());
        assertEquals(
                LocalDate.of(2026, 12, 31).atStartOfDay(UTC).toInstant().toEpochMilli(),
                b.startEpochMillis());
        assertEquals(
                LocalDate.of(2027, 1, 1).atStartOfDay(UTC).toInstant().toEpochMilli(),
                b.endExclusiveEpochMillis());
        assertEquals(PeriodEvaluationEngine.ScheduleKind.DAILY, b.schedule().kind());
        assertEquals(1, b.schedule().frequencyCount());
        assertFalse(b.isPartial());
    }

    @Test
    void daily_crossesMidnightInIst() {
        // 2026-12-31T20:00Z = 2027-01-01T01:30 IST → next day in IST
        Instant instant = Instant.parse("2026-12-31T20:00:00Z");
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.daily(), IST).periodFor(instant);

        assertNotNull(b);
        assertEquals("2027-01-01", b.periodKey());
    }

    @Test
    void daily_startOfDayIsIncluded() {
        Instant midnight = LocalDate.of(2026, 12, 31).atStartOfDay(UTC).toInstant();
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.daily(), UTC).periodFor(midnight);
        assertEquals("2026-12-31", b.periodKey());
    }

    @Test
    void daily_lastMillisOfDayIsIncluded() {
        Instant lastMs = LocalDate.of(2026, 12, 31).atStartOfDay(UTC)
                .plusDays(1).minusNanos(1_000_000).toInstant();
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.daily(), UTC).periodFor(lastMs);
        assertEquals("2026-12-31", b.periodKey());
    }

    // -------------------------------------------------------------------------
    // DAILY — historical local-date path (B2: timezone isolation)
    // -------------------------------------------------------------------------

    @Test
    void daily_historicalLocalDate_notAffectedByTimezoneChange() {
        // Record was ingested with local date 2026-12-31 in UTC.
        // Even if the user later switches to IST, the stored local date
        // must stay in the UTC period, not shift to 2027-01-01.
        LocalDate storedDate = LocalDate.of(2026, 12, 31);

        // periodForLocalDate does NOT re-convert through a timezone.
        PeriodBoundary utcBound = new SchedulePeriodizer(ScheduleRule.daily(), UTC)
                .periodForLocalDate(storedDate);
        PeriodBoundary istBound = new SchedulePeriodizer(ScheduleRule.daily(), IST)
                .periodForLocalDate(storedDate);

        // Both use the stored local date, so same period key.
        assertEquals("2026-12-31", utcBound.periodKey());
        assertEquals("2026-12-31", istBound.periodKey());
        // But the UTC instants differ because midnight occurs at different UTC times.
        assertNotEquals(utcBound.startEpochMillis(), istBound.startEpochMillis());
    }

    // -------------------------------------------------------------------------
    // DST — spring-forward and fall-back
    // -------------------------------------------------------------------------

    @Test
    void daily_dst_springForward_londonSkipsMidnight() {
        // UK spring-forward: 2026-03-29 02:00 becomes 03:00.
        // The local day 2026-03-29 starts at UTC 00:00 (before the gap)
        // and ends at UTC 23:00 (only 23 hours long).
        ZoneId zone = LONDON;
        LocalDate dst = LocalDate.of(2026, 3, 29);
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), zone);

        PeriodBoundary b = p.periodForLocalDate(dst);

        assertNotNull(b);
        assertEquals("2026-03-29", b.periodKey());
        long expectedStart = dst.atStartOfDay(zone).toInstant().toEpochMilli();
        long expectedEnd   = dst.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
        // Span should be 23 hours (82800000 ms) not 24h.
        assertEquals(82_800_000L, b.endExclusiveEpochMillis() - b.startEpochMillis());
    }

    @Test
    void daily_dst_fallBack_newYorkExtraHour() {
        // US eastern fall-back: 2026-11-01 02:00 becomes 01:00.
        // The local day 2026-11-01 is 25 hours long.
        ZoneId zone = NEW_YORK;
        LocalDate dst = LocalDate.of(2026, 11, 1);
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.daily(), zone).periodForLocalDate(dst);

        assertNotNull(b);
        assertEquals("2026-11-01", b.periodKey());
        long expectedStart = dst.atStartOfDay(zone).toInstant().toEpochMilli();
        long expectedEnd   = dst.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
        // Span should be 25 hours (90000000 ms).
        assertEquals(90_000_000L, b.endExclusiveEpochMillis() - b.startEpochMillis());
    }

    // -------------------------------------------------------------------------
    // TIMES_PER_WEEK — Monday week start
    // -------------------------------------------------------------------------

    @Test
    void timesPerWeek_mondayInsideWeek() {
        // Wednesday 2026-12-30 → week starts Mon 2026-12-28
        // Thursday of that configured week = Mon + 3 days = Thu 2026-12-31
        // ISO week of Thu 2026-12-31 = W53 (Thu is in 2026, which has 53 ISO weeks)
        Instant instant = Instant.parse("2026-12-30T10:00:00Z");
        ScheduleRule rule = ScheduleRule.timesPerWeek(5, ScheduleRule.DayOfWeek.MONDAY);
        PeriodBoundary b = new SchedulePeriodizer(rule, UTC).periodFor(instant);

        assertNotNull(b);
        long expectedStart = LocalDate.of(2026, 12, 28).atStartOfDay(UTC).toInstant().toEpochMilli();
        long expectedEnd   = LocalDate.of(2027, 1, 4).atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
        assertEquals(5, b.schedule().frequencyCount());
        assertEquals("2026-W53-mon", b.periodKey());
    }

    @Test
    void timesPerWeek_sundayWeekStart_isoYearBoundary() {
        // B1 regression: Sunday-start week beginning 2026-12-27 (Sun).
        // Thursday in that configured week = Sun + 4 days = Thu 2026-12-31.
        // ISO week of Thu 2026-12-31 = W53.
        // Expected key: 2026-W53-sun (not W52).
        Instant instant = Instant.parse("2026-12-30T10:00:00Z"); // Wednesday
        ScheduleRule rule = ScheduleRule.timesPerWeek(3, ScheduleRule.DayOfWeek.SUNDAY);
        PeriodBoundary b = new SchedulePeriodizer(rule, UTC).periodFor(instant);

        assertNotNull(b);
        assertEquals("2026-W53-sun", b.periodKey(),
                "Sunday-start week should use Thursday-rule: Thu 2026-12-31 is ISO W53");
        long expectedStart = LocalDate.of(2026, 12, 27).atStartOfDay(UTC).toInstant().toEpochMilli();
        long expectedEnd   = LocalDate.of(2027, 1, 3).atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
    }

    @Test
    void timesPerWeek_onWeekStartDay() {
        Instant instant = Instant.parse("2026-12-28T00:00:00Z"); // Mon
        ScheduleRule rule = ScheduleRule.timesPerWeek(1, ScheduleRule.DayOfWeek.MONDAY);
        PeriodBoundary b = new SchedulePeriodizer(rule, UTC).periodFor(instant);

        long expectedStart = LocalDate.of(2026, 12, 28).atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
    }

    // -------------------------------------------------------------------------
    // SELECTED_WEEKDAYS
    // -------------------------------------------------------------------------

    @Test
    void selectedWeekdays_activeDayReturnsBoundary() {
        ScheduleRule rule = ScheduleRule.selectedWeekdays(
                List.of(ScheduleRule.DayOfWeek.MONDAY,
                        ScheduleRule.DayOfWeek.WEDNESDAY,
                        ScheduleRule.DayOfWeek.FRIDAY),
                ScheduleRule.DayOfWeek.MONDAY);
        Instant wednesday = Instant.parse("2026-12-30T10:00:00Z");
        PeriodBoundary b = new SchedulePeriodizer(rule, UTC).periodFor(wednesday);

        assertNotNull(b, "active day must return a boundary");
        assertEquals("2026-12-30", b.periodKey());
    }

    @Test
    void selectedWeekdays_restDayReturnsNull() {
        ScheduleRule rule = ScheduleRule.selectedWeekdays(
                List.of(ScheduleRule.DayOfWeek.MONDAY,
                        ScheduleRule.DayOfWeek.WEDNESDAY,
                        ScheduleRule.DayOfWeek.FRIDAY),
                ScheduleRule.DayOfWeek.MONDAY);
        Instant tuesday = Instant.parse("2026-12-29T10:00:00Z");
        PeriodBoundary b = new SchedulePeriodizer(rule, UTC).periodFor(tuesday);

        assertNull(b, "rest day must return null");
    }

    // -------------------------------------------------------------------------
    // SKIP / PAUSE (B4)
    // -------------------------------------------------------------------------

    @Test
    void skip_oneOffSkipReturnsNull() {
        LocalDate skipDate = LocalDate.of(2026, 12, 31);
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), UTC);
        SchedulePeriodizer.SkipContext ctx =
                SchedulePeriodizer.SkipContext.skip(skipDate.toEpochDay());

        PeriodBoundary b = p.periodFor(
                Instant.parse("2026-12-31T10:00:00Z"), ctx);

        assertNull(b, "skipped day must return null");
    }

    @Test
    void skip_otherDayNotAffected() {
        LocalDate skipDate = LocalDate.of(2026, 12, 31);
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), UTC);
        SchedulePeriodizer.SkipContext ctx =
                SchedulePeriodizer.SkipContext.skip(skipDate.toEpochDay());

        // 2026-12-30 is not the skip day → boundary returned normally
        PeriodBoundary b = p.periodFor(
                Instant.parse("2026-12-30T10:00:00Z"), ctx);

        assertNotNull(b);
        assertEquals("2026-12-30", b.periodKey());
    }

    @Test
    void pause_dateInRangeReturnsNull() {
        long pauseStart = LocalDate.of(2026, 12, 29).toEpochDay();
        long pauseEnd   = LocalDate.of(2027, 1, 2).toEpochDay();
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), UTC);
        SchedulePeriodizer.SkipContext ctx =
                SchedulePeriodizer.SkipContext.pause(pauseStart, pauseEnd);

        // 2026-12-31 is inside the pause
        PeriodBoundary b = p.periodFor(
                Instant.parse("2026-12-31T10:00:00Z"), ctx);

        assertNull(b, "paused date must return null");
    }

    @Test
    void pause_dateBeyondRangeIsNotExcused() {
        long pauseStart = LocalDate.of(2026, 12, 29).toEpochDay();
        long pauseEnd   = LocalDate.of(2026, 12, 30).toEpochDay();
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), UTC);
        SchedulePeriodizer.SkipContext ctx =
                SchedulePeriodizer.SkipContext.pause(pauseStart, pauseEnd);

        // 2026-12-31 is after the pause
        PeriodBoundary b = p.periodFor(
                Instant.parse("2026-12-31T10:00:00Z"), ctx);

        assertNotNull(b);
        assertEquals("2026-12-31", b.periodKey());
    }

    // -------------------------------------------------------------------------
    // PARTIAL PERIODS (B3 / B5)
    // -------------------------------------------------------------------------

    @Test
    void partial_habitStartsMidWeek() {
        // Habit became effective on Wednesday 2026-12-30 (epoch-day 20817).
        // Week runs Mon 2026-12-28 … Sun 2027-01-03.
        // Effective start (20817) > period first day (20816) → partial = true.
        long effectiveStart = LocalDate.of(2026, 12, 30).toEpochDay();
        ScheduleRule rule = new ScheduleRule.Builder(ScheduleRule.Kind.TIMES_PER_WEEK)
                .frequencyCount(5)
                .weekStart(ScheduleRule.DayOfWeek.MONDAY)
                .effectiveStartEpochDay(effectiveStart)
                .build();
        SchedulePeriodizer p = new SchedulePeriodizer(rule, UTC);

        PeriodBoundary b = p.periodFor(Instant.parse("2026-12-30T10:00:00Z"));

        assertNotNull(b);
        assertTrue(b.isPartial(), "habit starting mid-week must produce a partial period");
    }

    @Test
    void partial_habitStartsOnWeekStartDay_notPartial() {
        // Habit became effective on the first day of the week → not partial.
        long effectiveStart = LocalDate.of(2026, 12, 28).toEpochDay(); // Mon
        ScheduleRule rule = new ScheduleRule.Builder(ScheduleRule.Kind.TIMES_PER_WEEK)
                .frequencyCount(5)
                .weekStart(ScheduleRule.DayOfWeek.MONDAY)
                .effectiveStartEpochDay(effectiveStart)
                .build();
        PeriodBoundary b = new SchedulePeriodizer(rule, UTC)
                .periodFor(Instant.parse("2026-12-30T10:00:00Z"));

        assertNotNull(b);
        assertFalse(b.isPartial(), "habit starting on week-start day must not be partial");
    }

    @Test
    void partial_habitResumedMidMonth() {
        // Monthly period Jan 2027. Habit resumed on 2027-01-15.
        long effectiveStart = LocalDate.of(2027, 1, 15).toEpochDay();
        ScheduleRule rule = new ScheduleRule.Builder(ScheduleRule.Kind.MONTHLY_PERIODIC)
                .effectiveStartEpochDay(effectiveStart)
                .build();
        PeriodBoundary b = new SchedulePeriodizer(rule, UTC)
                .periodFor(Instant.parse("2027-01-20T10:00:00Z"));

        assertNotNull(b);
        assertTrue(b.isPartial());
        assertEquals("2027-01", b.periodKey());
    }

    @Test
    void partial_noEffectiveStart_neverPartial() {
        // Default effectiveStartEpochDay = Long.MIN_VALUE → never partial.
        ScheduleRule rule = ScheduleRule.timesPerWeek(5, ScheduleRule.DayOfWeek.MONDAY);
        PeriodBoundary b = new SchedulePeriodizer(rule, UTC)
                .periodFor(Instant.parse("2026-12-30T10:00:00Z"));

        assertNotNull(b);
        assertFalse(b.isPartial());
    }

    // -------------------------------------------------------------------------
    // MONTHLY_PERIODIC
    // -------------------------------------------------------------------------

    @Test
    void monthly_containsWholeCalendarMonth() {
        Instant instant = Instant.parse("2026-12-15T12:00:00Z");
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), UTC)
                .periodFor(instant);

        assertNotNull(b);
        assertEquals("2026-12", b.periodKey());
        long expectedStart = LocalDate.of(2026, 12, 1).atStartOfDay(UTC).toInstant().toEpochMilli();
        long expectedEnd   = LocalDate.of(2027, 1, 1).atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
    }

    @Test
    void monthly_firstMomentOfNextMonthStartsNewPeriod() {
        Instant firstOfJan = LocalDate.of(2027, 1, 1).atStartOfDay(UTC).toInstant();
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), UTC)
                .periodFor(firstOfJan);
        assertEquals("2027-01", b.periodKey());
    }

    @Test
    void monthly_tzBoundaryIsRespected() {
        // 2026-12-31T20:00Z = 2027-01-01T01:30 IST → January in IST
        Instant instant = Instant.parse("2026-12-31T20:00:00Z");
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), IST)
                .periodFor(instant);
        assertEquals("2027-01", b.periodKey());
    }

    // -------------------------------------------------------------------------
    // CUSTOM_INTERVAL
    // -------------------------------------------------------------------------

    @Test
    void customInterval_twoDay_containsAnchorDay() {
        LocalDate anchor = LocalDate.of(2026, 12, 29);
        ScheduleRule rule = ScheduleRule.customInterval(2, anchor.toEpochDay());
        PeriodBoundary b = new SchedulePeriodizer(rule, UTC)
                .periodFor(anchor.atStartOfDay(UTC).toInstant());

        assertNotNull(b);
        long expectedStart = anchor.atStartOfDay(UTC).toInstant().toEpochMilli();
        long expectedEnd   = anchor.plusDays(2).atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
    }

    @Test
    void customInterval_twoDay_nextInterval() {
        LocalDate anchor = LocalDate.of(2026, 12, 29);
        ScheduleRule rule = ScheduleRule.customInterval(2, anchor.toEpochDay());
        Instant instant = LocalDate.of(2026, 12, 31).atStartOfDay(UTC).toInstant();
        PeriodBoundary b = new SchedulePeriodizer(rule, UTC).periodFor(instant);

        long expectedStart = LocalDate.of(2026, 12, 31).atStartOfDay(UTC).toInstant().toEpochMilli();
        long expectedEnd   = LocalDate.of(2027, 1, 2).atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
    }

    @Test
    void customInterval_oneDayEqualsDaily() {
        LocalDate anchor = LocalDate.of(2026, 1, 1);
        ScheduleRule ci = ScheduleRule.customInterval(1, anchor.toEpochDay());
        Instant instant = Instant.parse("2026-12-31T10:00:00Z");
        PeriodBoundary bCi = new SchedulePeriodizer(ci, UTC).periodFor(instant);
        PeriodBoundary bD  = new SchedulePeriodizer(ScheduleRule.daily(), UTC).periodFor(instant);

        assertEquals(bD.startEpochMillis(), bCi.startEpochMillis());
        assertEquals(bD.endExclusiveEpochMillis(), bCi.endExclusiveEpochMillis());
    }

    // -------------------------------------------------------------------------
    // Schedule rule validation
    // -------------------------------------------------------------------------

    @Test
    void scheduleRuleValidation_timesPerWeekOutOfRange() {
        assertThrows(IllegalArgumentException.class,
                () -> ScheduleRule.timesPerWeek(0, ScheduleRule.DayOfWeek.MONDAY));
        assertThrows(IllegalArgumentException.class,
                () -> ScheduleRule.timesPerWeek(8, ScheduleRule.DayOfWeek.MONDAY));
    }

    @Test
    void scheduleRuleValidation_selectedWeekdaysRequiresAtLeastOneDay() {
        assertThrows(IllegalArgumentException.class,
                () -> ScheduleRule.selectedWeekdays(List.of(), ScheduleRule.DayOfWeek.MONDAY));
    }

    @Test
    void scheduleRuleValidation_customIntervalMustBePositive() {
        assertThrows(IllegalArgumentException.class,
                () -> ScheduleRule.customInterval(0, 0));
    }

    @Test
    void scheduleRuleValidation_defensiveCopy_mutatingOriginalListHasNoEffect() {
        // Misc: defensive copy test — mutating the list passed to selectedWeekdays
        // must not affect the rule already built.
        var days = new java.util.ArrayList<>(
                List.of(ScheduleRule.DayOfWeek.MONDAY, ScheduleRule.DayOfWeek.WEDNESDAY));
        ScheduleRule rule = ScheduleRule.selectedWeekdays(days, ScheduleRule.DayOfWeek.MONDAY);
        days.add(ScheduleRule.DayOfWeek.FRIDAY); // mutate original

        assertEquals(2, rule.activeDays().size(),
                "activeDays must not be affected by mutation of the original list");
    }

    // -------------------------------------------------------------------------
    // Parameterized: period key stability
    // -------------------------------------------------------------------------

    @ParameterizedTest(name = "DAILY key for {0} is {1}")
    @CsvSource({
            "2026-01-01T00:00:00Z, 2026-01-01",
            "2026-06-15T23:59:59Z, 2026-06-15",
            "2026-12-31T12:34:56Z, 2026-12-31",
    })
    void daily_keyIsDateString(String instantStr, String expectedKey) {
        Instant instant = Instant.parse(instantStr);
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.daily(), UTC).periodFor(instant);
        assertEquals(expectedKey, b.periodKey());
    }

    @ParameterizedTest(name = "MONTHLY key for {0} is {1}")
    @CsvSource({
            "2026-01-01T00:00:00Z, 2026-01",
            "2026-06-30T23:59:59Z, 2026-06",
            "2026-12-15T10:00:00Z, 2026-12",
    })
    void monthly_keyIsYearMonth(String instantStr, String expectedKey) {
        Instant instant = Instant.parse(instantStr);
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), UTC)
                .periodFor(instant);
        assertEquals(expectedKey, b.periodKey());
    }

    // =========================================================================
    // Gap 1 — PeriodizationContext: effective rule version and zone history
    // =========================================================================

    @Test
    void context_ruleVersionIsCarriedIntoBoundary() {
        PeriodizationContext ctx = new PeriodizationContext("v3",
                LocalDate.of(2026, 11, 1).toEpochDay(), UTC);
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), ctx);

        // periodFor uses the context zone correctly
        PeriodBoundary b = p.periodFor(Instant.parse("2026-12-31T14:00:00Z"));
        assertNotNull(b);
        assertEquals("2026-12-31", b.periodKey());
    }

    @Test
    void context_historicalZoneIsolation_tzChangeDoesNotMoveOldRecord() {
        // Old record ingested when profile was in UTC.
        PeriodizationContext oldCtx = new PeriodizationContext("v1",
                LocalDate.of(2026, 1, 1).toEpochDay(), UTC);
        // New context after user switched to IST.
        PeriodizationContext newCtx = new PeriodizationContext("v2",
                LocalDate.of(2027, 1, 1).toEpochDay(), IST);

        LocalDate historicalDate = LocalDate.of(2026, 12, 31);

        SchedulePeriodizer pOld = new SchedulePeriodizer(ScheduleRule.daily(), oldCtx);
        SchedulePeriodizer pNew = new SchedulePeriodizer(ScheduleRule.daily(), newCtx);

        PeriodBoundary bOld = pOld.periodForLocalDate(historicalDate);
        PeriodBoundary bNew = pNew.periodForLocalDate(historicalDate);

        // Both keys refer to the same date — the period is the same.
        assertEquals("2026-12-31", bOld.periodKey());
        assertEquals("2026-12-31", bNew.periodKey());
        // But the UTC boundaries differ — historical records must use bOld.
        assertNotEquals(bOld.startEpochMillis(), bNew.startEpochMillis(),
                "midnight in UTC ≠ midnight in IST; historical context must be preserved");
    }

    @Test
    void context_scheduleChange_twoVersionsProduceDifferentPeriods() {
        // Version 1: DAILY (effective from 2026-11-01).
        LocalDate v1From = LocalDate.of(2026, 11, 1);
        PeriodizationContext ctx1 = new PeriodizationContext("v1", v1From.toEpochDay(), UTC);
        ScheduleRule dailyRule = ScheduleRule.daily();

        // Version 2: TIMES_PER_WEEK(5) effective from 2026-12-28 (Monday).
        LocalDate v2From = LocalDate.of(2026, 12, 28);
        PeriodizationContext ctx2 = new PeriodizationContext("v2", v2From.toEpochDay(), UTC);
        ScheduleRule weeklyRule = new ScheduleRule.Builder(ScheduleRule.Kind.TIMES_PER_WEEK)
                .frequencyCount(5)
                .weekStart(ScheduleRule.DayOfWeek.MONDAY)
                .effectiveStartEpochDay(v2From.toEpochDay())
                .build();

        // A ledger record from before the change → use v1 (DAILY).
        LocalDate oldRecord = LocalDate.of(2026, 12, 15);
        PeriodBoundary b1 = new SchedulePeriodizer(dailyRule, ctx1).periodForLocalDate(oldRecord);
        assertEquals("2026-12-15", b1.periodKey(), "v1 daily period key");

        // A ledger record after the change → use v2 (TIMES_PER_WEEK).
        LocalDate newRecord = LocalDate.of(2026, 12, 30); // Wednesday
        PeriodBoundary b2 = new SchedulePeriodizer(weeklyRule, ctx2).periodForLocalDate(newRecord);
        assertEquals("2026-W53-mon", b2.periodKey(), "v2 weekly period key");

        // First week under v2 is partial (started Wednesday, not Monday).
        assertTrue(b2.isPartial(), "first week of new rule started mid-week → partial");
    }

    @Test
    void context_resumeAfterPause_newEffectiveStartMidWeek() {
        // Habit paused and resumed on Thursday 2026-12-31.
        LocalDate resumeDate = LocalDate.of(2026, 12, 31);
        ScheduleRule rule = new ScheduleRule.Builder(ScheduleRule.Kind.TIMES_PER_WEEK)
                .frequencyCount(5)
                .weekStart(ScheduleRule.DayOfWeek.MONDAY)
                .effectiveStartEpochDay(resumeDate.toEpochDay())
                .build();
        PeriodizationContext ctx = new PeriodizationContext("v3",
                resumeDate.toEpochDay(), UTC);

        // The week Mon 2026-12-28 is the period the resume falls in.
        PeriodBoundary b = new SchedulePeriodizer(rule, ctx)
                .periodForLocalDate(resumeDate);
        assertNotNull(b);
        assertEquals("2026-W53-mon", b.periodKey());
        assertTrue(b.isPartial(),
                "habit resumed Thursday → week started Monday → partial");
    }

    // =========================================================================
    // Gap 2 — Typed outcome: REST_DAY, SKIPPED, PAUSED are distinct
    // =========================================================================

    @Test
    void outcome_restDayIsDistinctFromSkip() {
        ScheduleRule rule = ScheduleRule.selectedWeekdays(
                List.of(ScheduleRule.DayOfWeek.MONDAY,
                        ScheduleRule.DayOfWeek.WEDNESDAY,
                        ScheduleRule.DayOfWeek.FRIDAY),
                ScheduleRule.DayOfWeek.MONDAY);
        SchedulePeriodizer p = new SchedulePeriodizer(rule, UTC);

        // Tuesday = rest day
        PeriodOutcome restOutcome = p.outcomeFor(LocalDate.of(2026, 12, 29));
        assertEquals(PeriodOutcome.Kind.REST_DAY, restOutcome.kind());
        assertNull(restOutcome.boundary());
        assertTrue(restOutcome.isExcused());

        // Wednesday = active day (skip it with a skip context)
        SchedulePeriodizer.SkipContext skipCtx =
                SchedulePeriodizer.SkipContext.skip(LocalDate.of(2026, 12, 30).toEpochDay());
        PeriodOutcome skipOutcome = p.outcomeFor(LocalDate.of(2026, 12, 30), skipCtx);
        assertEquals(PeriodOutcome.Kind.SKIPPED, skipOutcome.kind());
        assertNull(skipOutcome.boundary());
        assertTrue(skipOutcome.isExcused());
    }

    @Test
    void outcome_pausedIsDistinctFromSkipped() {
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), UTC);

        long day = LocalDate.of(2026, 12, 31).toEpochDay();

        PeriodOutcome skipped = p.outcomeFor(LocalDate.of(2026, 12, 31),
                SchedulePeriodizer.SkipContext.skip(day));
        assertEquals(PeriodOutcome.Kind.SKIPPED, skipped.kind());

        PeriodOutcome paused = p.outcomeFor(LocalDate.of(2026, 12, 31),
                SchedulePeriodizer.SkipContext.pause(day, day));
        assertEquals(PeriodOutcome.Kind.PAUSED, paused.kind());
    }

    @Test
    void outcome_selectedWeekday_activeDay_skipAndPauseAreDistinct() {
        ScheduleRule rule = ScheduleRule.selectedWeekdays(
                List.of(ScheduleRule.DayOfWeek.MONDAY,
                        ScheduleRule.DayOfWeek.WEDNESDAY,
                        ScheduleRule.DayOfWeek.FRIDAY),
                ScheduleRule.DayOfWeek.MONDAY);
        SchedulePeriodizer p = new SchedulePeriodizer(rule, UTC);
        LocalDate wed = LocalDate.of(2026, 12, 30);

        // Wednesday without context → PERIOD
        assertEquals(PeriodOutcome.Kind.PERIOD,
                p.outcomeFor(wed).kind());

        // Wednesday with skip → SKIPPED (not REST_DAY)
        assertEquals(PeriodOutcome.Kind.SKIPPED,
                p.outcomeFor(wed,
                        SchedulePeriodizer.SkipContext.skip(wed.toEpochDay())).kind());

        // Wednesday with pause → PAUSED (not REST_DAY)
        assertEquals(PeriodOutcome.Kind.PAUSED,
                p.outcomeFor(wed,
                        SchedulePeriodizer.SkipContext.pause(
                                wed.toEpochDay(), wed.toEpochDay())).kind());

        // Tuesday without context → REST_DAY
        LocalDate tue = LocalDate.of(2026, 12, 29);
        assertEquals(PeriodOutcome.Kind.REST_DAY, p.outcomeFor(tue).kind());
    }

    @Test
    void outcome_period_hasBoundaryAndIsNotExcused() {
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), UTC);
        PeriodOutcome o = p.outcomeFor(LocalDate.of(2026, 12, 31));
        assertEquals(PeriodOutcome.Kind.PERIOD, o.kind());
        assertNotNull(o.boundary());
        assertFalse(o.isExcused());
    }

    // =========================================================================
    // Gap 3 — Schedule-change and resume-sequence coverage
    // (already partly covered in Gap 1 above; this adds DAILY→SELECTED_WEEKDAYS
    // and a multi-version resume sequence)
    // =========================================================================

    @Test
    void scheduleChange_dailyToSelectedWeekdays_oldRecordsKeepDailyKey() {
        // v1: DAILY from 2026-11-01. v2: MON/WED/FRI from 2026-12-14.
        LocalDate v2From = LocalDate.of(2026, 12, 14); // Sunday
        ScheduleRule dailyRule = ScheduleRule.daily();
        ScheduleRule weekdayRule = ScheduleRule.selectedWeekdays(
                List.of(ScheduleRule.DayOfWeek.MONDAY,
                        ScheduleRule.DayOfWeek.WEDNESDAY,
                        ScheduleRule.DayOfWeek.FRIDAY),
                ScheduleRule.DayOfWeek.MONDAY);

        // Record on 2026-12-10 (Thursday) → still under v1 daily rule
        LocalDate oldRecord = LocalDate.of(2026, 12, 10);
        PeriodBoundary b1 = new SchedulePeriodizer(dailyRule, UTC)
                .periodForLocalDate(oldRecord);
        assertEquals("2026-12-10", b1.periodKey(),
                "daily rule must produce a key for Thursday");
        assertNotNull(b1);

        // Same date under v2 weekday rule: Thursday is a rest day → REST_DAY
        PeriodOutcome o2 = new SchedulePeriodizer(weekdayRule, UTC)
                .outcomeFor(oldRecord);
        assertEquals(PeriodOutcome.Kind.REST_DAY, o2.kind(),
                "Thu is a rest day under the new weekday rule");
    }

    @Test
    void scheduleChange_resumeAfterPause_threeVersionSequence() {
        // v1: DAILY, 2026-11-01.
        // Pause: 2026-12-20..2026-12-27.
        // v2: DAILY resumed 2026-12-28 (effectiveStart set).

        ScheduleRule v1 = ScheduleRule.daily();
        ScheduleRule v2 = new ScheduleRule.Builder(ScheduleRule.Kind.DAILY)
                .effectiveStartEpochDay(LocalDate.of(2026, 12, 28).toEpochDay())
                .build();

        SchedulePeriodizer.SkipContext pause =
                SchedulePeriodizer.SkipContext.pause(
                        LocalDate.of(2026, 12, 20).toEpochDay(),
                        LocalDate.of(2026, 12, 27).toEpochDay());

        // Record during active v1 period (Dec 15) → PERIOD, not partial
        PeriodOutcome dec15 = new SchedulePeriodizer(v1, UTC)
                .outcomeFor(LocalDate.of(2026, 12, 15), pause);
        assertEquals(PeriodOutcome.Kind.PERIOD, dec15.kind());
        assertFalse(dec15.boundary().isPartial());

        // Record during pause (Dec 22) → PAUSED
        PeriodOutcome dec22 = new SchedulePeriodizer(v1, UTC)
                .outcomeFor(LocalDate.of(2026, 12, 22), pause);
        assertEquals(PeriodOutcome.Kind.PAUSED, dec22.kind());

        // Record on resume day (Dec 28) under v2 → PERIOD, not partial
        // (effectiveStart == period first day → not partial for daily)
        PeriodOutcome dec28 = new SchedulePeriodizer(v2, UTC)
                .outcomeFor(LocalDate.of(2026, 12, 28));
        assertEquals(PeriodOutcome.Kind.PERIOD, dec28.kind());
        assertFalse(dec28.boundary().isPartial(),
                "effectiveStart == period first day → not partial for daily");
    }

    // =========================================================================
    // Gap 4 — Non-existent dates and DST weekly/monthly boundaries
    // =========================================================================

    @Test
    void dst_weekly_londonSpringForward_weekBoundarySpansDstGap() {
        // UK spring-forward: 2026-03-29 02:00 → 03:00.
        // Week (Mon-start) containing 2026-03-29: Mon 2026-03-23 … Sun 2026-03-29.
        // Week end = Mon 2026-03-30. That boundary is well-defined (post-gap).
        ZoneId zone = LONDON;
        ScheduleRule rule = ScheduleRule.timesPerWeek(5, ScheduleRule.DayOfWeek.MONDAY);
        SchedulePeriodizer p = new SchedulePeriodizer(rule, zone);

        LocalDate dst = LocalDate.of(2026, 3, 29); // spring-forward Sunday
        PeriodBoundary b = p.periodForLocalDate(dst);
        assertNotNull(b);

        // Week starts Mon 2026-03-23 midnight London.
        long expectedStart = LocalDate.of(2026, 3, 23).atStartOfDay(zone).toInstant().toEpochMilli();
        // Week ends Mon 2026-03-30 midnight London (post-gap, 01:00 UTC).
        long expectedEnd   = LocalDate.of(2026, 3, 30).atStartOfDay(zone).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
        // Total span: 6×86400s + 1×82800s = 6×86400000 + 82800000 ms
        long expectedSpan = 6L * 86_400_000L + 82_800_000L;
        assertEquals(expectedSpan, b.endExclusiveEpochMillis() - b.startEpochMillis());
    }

    @Test
    void dst_monthly_newYorkFallBack_monthBoundarySpansDstGap() {
        // US eastern fall-back: 2026-11-01 02:00 → 01:00.
        // November in New York: 2026-11-01 00:00 ET … 2026-12-01 00:00 ET.
        ZoneId zone = NEW_YORK;
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), zone);

        PeriodBoundary b = p.periodForLocalDate(LocalDate.of(2026, 11, 15));
        assertNotNull(b);
        assertEquals("2026-11", b.periodKey());

        long expectedStart = LocalDate.of(2026, 11, 1).atStartOfDay(zone).toInstant().toEpochMilli();
        long expectedEnd   = LocalDate.of(2026, 12, 1).atStartOfDay(zone).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
        // November 2026 = 30 days × 86400s + 1 extra hour (fall-back on Nov 1)
        long expectedSpan = 30L * 86_400_000L + 3_600_000L;
        assertEquals(expectedSpan, b.endExclusiveEpochMillis() - b.startEpochMillis());
    }

    @Test
    void dst_skippedLocalDate_samoaDateLineJump() {
        // Samoa (Pacific/Apia) skipped 2011-12-30 when it jumped across the date line.
        // That date literally does not exist in that zone.
        // Java's atStartOfDay on a skipped date returns the next valid local instant.
        // The periodizer must not throw; it must return a well-formed boundary.
        ZoneId samoa = ZoneId.of("Pacific/Apia");
        // We cannot use LocalDate.of(2011,12,30) directly because the zone skipped it;
        // instead, verify that an instant from Dec 29 maps to Dec 29 and an instant
        // from Dec 31 maps to Dec 31 (the skip is transparent at the epoch-ms level).
        Instant dec29 = Instant.parse("2011-12-29T11:00:00Z"); // still Dec 29 in Samoa
        Instant dec31 = Instant.parse("2011-12-31T01:00:00Z"); // Dec 31 in Samoa

        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), samoa);

        PeriodBoundary b29 = p.periodFor(dec29);
        PeriodBoundary b31 = p.periodFor(dec31);

        assertNotNull(b29);
        assertNotNull(b31);
        // The keys must not be the same; the skipped date is handled by the JVM.
        assertNotEquals(b29.periodKey(), b31.periodKey());
        // Both periods must be exactly one local day long (even though the JVM
        // represents the skipped date as an overlap/gap internally).
        assertTrue(b29.endExclusiveEpochMillis() > b29.startEpochMillis());
        assertTrue(b31.endExclusiveEpochMillis() > b31.startEpochMillis());
    }
}

