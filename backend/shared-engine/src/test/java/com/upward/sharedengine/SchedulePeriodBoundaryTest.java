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
 * <p>All tests use UTC or a fixed-offset zone so the expected epoch-millisecond
 * values are easy to verify by hand.
 */
class SchedulePeriodBoundaryTest {

    private static final ZoneId UTC = ZoneId.of("UTC");
    private static final ZoneId IST = ZoneId.of("Asia/Kolkata"); // UTC+5:30

    // -------------------------------------------------------------------------
    // DAILY
    // -------------------------------------------------------------------------

    @Test
    void daily_sameLocalDayIsOneDay() {
        // 2026-12-31 14:00 UTC  → still 2026-12-31 in UTC
        Instant instant = Instant.parse("2026-12-31T14:00:00Z");
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), UTC);

        PeriodBoundary b = p.periodFor(instant);

        assertNotNull(b);
        assertEquals("2026-12-31", b.periodKey());
        // midnight UTC on 2026-12-31
        assertEquals(
                LocalDate.of(2026, 12, 31).atStartOfDay(UTC).toInstant().toEpochMilli(),
                b.startEpochMillis()
        );
        // midnight UTC on 2027-01-01
        assertEquals(
                LocalDate.of(2027, 1, 1).atStartOfDay(UTC).toInstant().toEpochMilli(),
                b.endExclusiveEpochMillis()
        );
        assertEquals(PeriodEvaluationEngine.ScheduleKind.DAILY, b.schedule().kind());
        assertEquals(1, b.schedule().frequencyCount());
    }

    @Test
    void daily_crossesMidnightInIst() {
        // 2026-12-31 20:00 UTC = 2027-01-01 01:30 IST → next day in IST
        Instant instant = Instant.parse("2026-12-31T20:00:00Z");
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.daily(), IST);

        PeriodBoundary b = p.periodFor(instant);

        assertNotNull(b);
        assertEquals("2027-01-01", b.periodKey());
        long expectedStart = LocalDate.of(2027, 1, 1).atStartOfDay(IST).toInstant().toEpochMilli();
        long expectedEnd   = LocalDate.of(2027, 1, 2).atStartOfDay(IST).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
    }

    @Test
    void daily_startOfDayIsIncluded() {
        // Exactly midnight UTC: should belong to that day, not the previous one.
        Instant midnight = LocalDate.of(2026, 12, 31).atStartOfDay(UTC).toInstant();
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.daily(), UTC).periodFor(midnight);
        assertEquals("2026-12-31", b.periodKey());
    }

    @Test
    void daily_lastMillisOfDayIsIncluded() {
        // 23:59:59.999 UTC
        Instant lastMs = LocalDate.of(2026, 12, 31).atStartOfDay(UTC)
                .plusDays(1).minusNanos(1_000_000).toInstant();
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.daily(), UTC).periodFor(lastMs);
        assertEquals("2026-12-31", b.periodKey());
    }

    // -------------------------------------------------------------------------
    // TIMES_PER_WEEK — Monday week start
    // -------------------------------------------------------------------------

    @Test
    void timesPerWeek_mondayInsideWeek() {
        // 2026-W53: Mon 2026-12-28 … Sun 2027-01-03 (ISO week)
        // evaluation on Wednesday 2026-12-30
        Instant instant = Instant.parse("2026-12-30T10:00:00Z");
        ScheduleRule rule = ScheduleRule.timesPerWeek(5, ScheduleRule.DayOfWeek.MONDAY);
        SchedulePeriodizer p = new SchedulePeriodizer(rule, UTC);

        PeriodBoundary b = p.periodFor(instant);

        assertNotNull(b);
        // Week starts 2026-12-28 (Monday)
        long expectedStart = LocalDate.of(2026, 12, 28).atStartOfDay(UTC).toInstant().toEpochMilli();
        long expectedEnd   = LocalDate.of(2027, 1, 4).atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
        assertEquals(5, b.schedule().frequencyCount());
        assertTrue(b.periodKey().contains("W"), "key should contain W: " + b.periodKey());
        assertTrue(b.periodKey().endsWith("-mon"), "key should end with -mon: " + b.periodKey());
    }

    @Test
    void timesPerWeek_sundayWeekStart() {
        // Sunday week start: week containing 2026-12-30 (Wed) starts on 2026-12-27 (Sun)
        Instant instant = Instant.parse("2026-12-30T10:00:00Z");
        ScheduleRule rule = ScheduleRule.timesPerWeek(3, ScheduleRule.DayOfWeek.SUNDAY);
        SchedulePeriodizer p = new SchedulePeriodizer(rule, UTC);

        PeriodBoundary b = p.periodFor(instant);

        assertNotNull(b);
        long expectedStart = LocalDate.of(2026, 12, 27).atStartOfDay(UTC).toInstant().toEpochMilli();
        long expectedEnd   = LocalDate.of(2027, 1, 3).atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
        assertTrue(b.periodKey().endsWith("-sun"), "key should end with -sun: " + b.periodKey());
    }

    @Test
    void timesPerWeek_onWeekStartDay() {
        // Evaluation exactly on the week-start (Monday)
        Instant instant = Instant.parse("2026-12-28T00:00:00Z"); // Mon 2026-12-28 UTC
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
        // Mon/Wed/Fri; evaluate on Wednesday 2026-12-30
        ScheduleRule rule = ScheduleRule.selectedWeekdays(
                List.of(ScheduleRule.DayOfWeek.MONDAY,
                        ScheduleRule.DayOfWeek.WEDNESDAY,
                        ScheduleRule.DayOfWeek.FRIDAY),
                ScheduleRule.DayOfWeek.MONDAY);
        SchedulePeriodizer p = new SchedulePeriodizer(rule, UTC);

        Instant wednesday = Instant.parse("2026-12-30T10:00:00Z");
        PeriodBoundary b = p.periodFor(wednesday);

        assertNotNull(b, "active day must return a boundary");
        assertEquals("2026-12-30", b.periodKey());
    }

    @Test
    void selectedWeekdays_restDayReturnsNull() {
        // Mon/Wed/Fri; evaluate on Tuesday 2026-12-29
        ScheduleRule rule = ScheduleRule.selectedWeekdays(
                List.of(ScheduleRule.DayOfWeek.MONDAY,
                        ScheduleRule.DayOfWeek.WEDNESDAY,
                        ScheduleRule.DayOfWeek.FRIDAY),
                ScheduleRule.DayOfWeek.MONDAY);
        SchedulePeriodizer p = new SchedulePeriodizer(rule, UTC);

        Instant tuesday = Instant.parse("2026-12-29T10:00:00Z");
        PeriodBoundary b = p.periodFor(tuesday);

        assertNull(b, "rest day must return null");
    }

    // -------------------------------------------------------------------------
    // MONTHLY_PERIODIC
    // -------------------------------------------------------------------------

    @Test
    void monthly_containsWholeCalendarMonth() {
        Instant instant = Instant.parse("2026-12-15T12:00:00Z");
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), UTC);

        PeriodBoundary b = p.periodFor(instant);

        assertNotNull(b);
        assertEquals("2026-12", b.periodKey());
        long expectedStart = LocalDate.of(2026, 12, 1).atStartOfDay(UTC).toInstant().toEpochMilli();
        long expectedEnd   = LocalDate.of(2027, 1, 1).atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
    }

    @Test
    void monthly_firstAndLastDayBelongToSameMonth() {
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), UTC);

        PeriodBoundary firstDay = p.periodFor(LocalDate.of(2026, 12, 1).atStartOfDay(UTC).toInstant());
        PeriodBoundary lastDay  = p.periodFor(LocalDate.of(2026, 12, 31)
                .atStartOfDay(UTC).plusDays(1).minusNanos(1_000_000).toInstant());

        assertEquals("2026-12", firstDay.periodKey());
        assertEquals("2026-12", lastDay.periodKey());
    }

    @Test
    void monthly_firstMomentOfNextMonthStartsNewPeriod() {
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), UTC);

        Instant firstOfJan = LocalDate.of(2027, 1, 1).atStartOfDay(UTC).toInstant();
        PeriodBoundary b = p.periodFor(firstOfJan);

        assertEquals("2027-01", b.periodKey());
    }

    @Test
    void monthly_tzBoundaryIsRespected() {
        // 2026-12-31 20:00 UTC = 2027-01-01 01:30 IST → January in IST
        Instant instant = Instant.parse("2026-12-31T20:00:00Z");
        SchedulePeriodizer p = new SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), IST);

        PeriodBoundary b = p.periodFor(instant);

        assertEquals("2027-01", b.periodKey());
    }

    // -------------------------------------------------------------------------
    // CUSTOM_INTERVAL
    // -------------------------------------------------------------------------

    @Test
    void customInterval_twoDay_containsAnchorDay() {
        // Anchor = 2026-12-29 (epoch day X). interval = 2. 
        // Period 0: Dec 29–30; Period 1: Dec 31–Jan 01; etc.
        LocalDate anchor = LocalDate.of(2026, 12, 29);
        ScheduleRule rule = ScheduleRule.customInterval(2, anchor.toEpochDay());
        SchedulePeriodizer p = new SchedulePeriodizer(rule, UTC);

        // Evaluate on anchor day
        PeriodBoundary b = p.periodFor(anchor.atStartOfDay(UTC).toInstant());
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
        SchedulePeriodizer p = new SchedulePeriodizer(rule, UTC);

        // 2026-12-31 → period 1: Dec 31 – Jan 02
        Instant instant = LocalDate.of(2026, 12, 31).atStartOfDay(UTC).toInstant();
        PeriodBoundary b = p.periodFor(instant);

        long expectedStart = LocalDate.of(2026, 12, 31).atStartOfDay(UTC).toInstant().toEpochMilli();
        long expectedEnd   = LocalDate.of(2027, 1, 2).atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
        assertEquals(expectedEnd,   b.endExclusiveEpochMillis());
    }

    @Test
    void customInterval_dateBeforeAnchorUsesFirstPeriod() {
        LocalDate anchor = LocalDate.of(2026, 12, 29);
        ScheduleRule rule = ScheduleRule.customInterval(2, anchor.toEpochDay());
        SchedulePeriodizer p = new SchedulePeriodizer(rule, UTC);

        // Date before anchor: should still return the anchor-based first period.
        Instant before = LocalDate.of(2026, 12, 20).atStartOfDay(UTC).toInstant();
        PeriodBoundary b = p.periodFor(before);

        assertNotNull(b);
        // Start must be the anchor day, not Dec 20
        long expectedStart = anchor.atStartOfDay(UTC).toInstant().toEpochMilli();
        assertEquals(expectedStart, b.startEpochMillis());
    }

    @Test
    void customInterval_oneDayEqualsDaily() {
        LocalDate anchor = LocalDate.of(2026, 1, 1);
        ScheduleRule rule = ScheduleRule.customInterval(1, anchor.toEpochDay());
        ScheduleRule daily = ScheduleRule.daily();

        Instant instant = Instant.parse("2026-12-31T10:00:00Z");
        PeriodBoundary ci = new SchedulePeriodizer(rule, UTC).periodFor(instant);
        PeriodBoundary d  = new SchedulePeriodizer(daily, UTC).periodFor(instant);

        assertEquals(d.startEpochMillis(), ci.startEpochMillis());
        assertEquals(d.endExclusiveEpochMillis(), ci.endExclusiveEpochMillis());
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
        PeriodBoundary b = new SchedulePeriodizer(ScheduleRule.monthlyPeriodic(), UTC).periodFor(instant);
        assertEquals(expectedKey, b.periodKey());
    }
}
