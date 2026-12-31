package com.upward.sharedengine;

import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class PeriodAggregatorTest {

    private static final String PERIOD = "2026-12-30";

    // ── VALUE mode (COUNT, DURATION, QUANTITY, CURRENCY) ─────────────────────

    @Test
    void emptyValueAggregatorTotalsZero() {
        assertEquals(BigDecimal.ZERO, valueAgg().total());
    }

    @Test
    void twoValueRecordsAreAddedTogether() {
        var agg = valueAgg()
                .add(record("r1", "4"))
                .add(record("r2", "6"));
        assertEquals(new BigDecimal("10"), agg.total());
        assertEquals(2, agg.distinctCount());
    }

    @Test
    void valueDuplicateIdIsCountedOnce() {
        var agg = valueAgg()
                .add(record("r1", "4"))
                .add(record("r1", "4")); // exact duplicate
        assertEquals(new BigDecimal("4"), agg.total());
        assertEquals(1, agg.distinctCount());
    }

    @Test
    void valueDuplicateWithDifferentValueFirstSeenWins() {
        var agg = valueAgg()
                .add(record("r1", "4"))
                .add(record("r1", "9"));
        assertEquals(new BigDecimal("4"), agg.total());
        assertEquals(1, agg.distinctCount());
    }

    @Test
    void valueMultipleRecordsBelowTargetRemainOpen() {
        var agg = valueAgg()
                .add(record("r1", "3"))
                .add(record("r2", "3"))
                .add(record("r3", "3"));

        var result = evaluate(agg.total(), 500);
        assertEquals(PeriodEvaluationEngine.State.OPEN, result.state());
        assertEquals(PeriodEvaluationEngine.Reason.PERIOD_OPEN, result.reason());
    }

    @Test
    void valueTwoRecordsReachingTargetMeetPeriod() {
        var agg = valueAgg()
                .add(record("r1", "4"))
                .add(record("r2", "6"));

        var result = evaluate(agg.total(), 500);
        assertEquals(PeriodEvaluationEngine.State.MET, result.state());
        assertEquals(PeriodEvaluationEngine.Reason.TARGET_REACHED, result.reason());
    }

    @Test
    void valueDuplicatesDoNotInflateTotal() {
        var agg = valueAgg()
                .add(record("r1", "4"))
                .add(record("r1", "4")); // duplicate

        var result = evaluate(agg.total(), 500);
        assertEquals(PeriodEvaluationEngine.State.OPEN, result.state());
    }

    @Test
    void valueAddAllDelegatesInOrder() {
        var records = List.of(record("a", "2"), record("b", "3"), record("a", "9"));
        var agg = valueAgg().addAll(records);
        // 'a' counted once (value 2), 'b' counted once (value 3).
        assertEquals(new BigDecimal("5"), agg.total());
        assertEquals(2, agg.distinctCount());
    }

    // ── OCCURRENCE mode (BOOLEAN) ─────────────────────────────────────────────

    @Test
    void emptyOccurrenceAggregatorTotalsZero() {
        assertEquals(BigDecimal.ZERO, occurrenceAgg().total());
    }

    @Test
    void occurrenceEachDistinctRecordContributesOne() {
        var agg = occurrenceAgg()
                .add(record("r1", "0"))  // value is irrelevant
                .add(record("r2", "0"));
        assertEquals(new BigDecimal("2"), agg.total());
        assertEquals(2, agg.distinctCount());
    }

    @Test
    void occurrenceDuplicateIdIsCountedOnce() {
        var agg = occurrenceAgg()
                .add(record("r1", "0"))
                .add(record("r1", "0")); // duplicate
        assertEquals(BigDecimal.ONE, agg.total());
        assertEquals(1, agg.distinctCount());
    }

    @Test
    void occurrenceHighStoredValueStillCountsAsOne() {
        // Even if the stored value is non-zero, OCCURRENCE counts it as 1.
        var agg = occurrenceAgg()
                .add(record("r1", "999"));
        assertEquals(BigDecimal.ONE, agg.total());
    }

    @Test
    void occurrenceMeetsMinimumTargetByCount() {
        // Target: at least 1 session. One BOOLEAN record -> Met.
        var agg = occurrenceAgg()
                .add(record("r1", "0"));

        var result = PeriodEvaluationEngine.evaluate(new PeriodEvaluationEngine.Input(
                PERIOD, "v1", 0, 1000, 500, false,
                PeriodEvaluationEngine.Target.minimum(BigDecimal.ONE),
                agg.total(),
                PeriodEvaluationEngine.DataAvailability.COMPLETE,
                new PeriodEvaluationEngine.Schedule(PeriodEvaluationEngine.ScheduleKind.DAILY, 1)
        ));
        assertEquals(PeriodEvaluationEngine.State.MET, result.state());
    }

    @Test
    void occurrenceDuplicatesDoNotMeetTarget() {
        // Two duplicate records should still count as only 1 occurrence.
        var agg = occurrenceAgg()
                .add(record("r1", "0"))
                .add(record("r1", "0")); // duplicate

        var result = PeriodEvaluationEngine.evaluate(new PeriodEvaluationEngine.Input(
                PERIOD, "v1", 0, 1000, 500, false,
                PeriodEvaluationEngine.Target.minimum(new BigDecimal("2")),
                agg.total(),
                PeriodEvaluationEngine.DataAvailability.COMPLETE,
                new PeriodEvaluationEngine.Schedule(PeriodEvaluationEngine.ScheduleKind.DAILY, 1)
        ));
        assertEquals(PeriodEvaluationEngine.State.OPEN, result.state());
    }

    // ── Shared / guard tests ──────────────────────────────────────────────────

    @Test
    void recordFromDifferentPeriodIsRejected() {
        var agg = valueAgg();
        var wrongPeriod = new QualifyingRecord("r1", "2026-12-29", new BigDecimal("1"));
        assertThrows(IllegalArgumentException.class, () -> agg.add(wrongPeriod));
    }

    @Test
    void negativeRecordValueIsRejected() {
        assertThrows(
                IllegalArgumentException.class,
                () -> new QualifyingRecord("r1", PERIOD, new BigDecimal("-1"))
        );
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    private static PeriodAggregator valueAgg() {
        return new PeriodAggregator(PERIOD, PeriodAggregator.MeasurementKind.VALUE);
    }

    private static PeriodAggregator occurrenceAgg() {
        return new PeriodAggregator(PERIOD, PeriodAggregator.MeasurementKind.OCCURRENCE);
    }

    private static QualifyingRecord record(String id, String value) {
        return new QualifyingRecord(id, PERIOD, new BigDecimal(value));
    }

    private static PeriodEvaluationEngine.Result evaluate(BigDecimal total, long instant) {
        return PeriodEvaluationEngine.evaluate(new PeriodEvaluationEngine.Input(
                PERIOD,
                "v1",
                0,
                1000,
                instant,
                false,
                PeriodEvaluationEngine.Target.minimum(new BigDecimal("10")),
                total,
                PeriodEvaluationEngine.DataAvailability.COMPLETE,
                new PeriodEvaluationEngine.Schedule(
                        PeriodEvaluationEngine.ScheduleKind.DAILY, 1)
        ));
    }
}
