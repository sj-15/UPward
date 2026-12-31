package com.upward.sharedengine;

import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class PeriodAggregatorTest {

    private static final String PERIOD = "2026-12-30";

    @Test
    void emptyAggregatorTotalsZero() {
        assertEquals(BigDecimal.ZERO, new PeriodAggregator(PERIOD).total());
    }

    @Test
    void twoRecordsAreAddedTogether() {
        var agg = new PeriodAggregator(PERIOD)
                .add(record("r1", "4"))
                .add(record("r2", "6"));
        assertEquals(new BigDecimal("10"), agg.total());
        assertEquals(2, agg.distinctCount());
    }

    @Test
    void duplicateRecordIdIsCountedOnce() {
        var agg = new PeriodAggregator(PERIOD)
                .add(record("r1", "4"))
                .add(record("r1", "4")); // exact duplicate
        assertEquals(new BigDecimal("4"), agg.total());
        assertEquals(1, agg.distinctCount());
    }

    @Test
    void duplicateWithDifferentValueIsCountedOnce() {
        // Same id, different value -- first seen wins.
        var agg = new PeriodAggregator(PERIOD)
                .add(record("r1", "4"))
                .add(record("r1", "9"));
        assertEquals(new BigDecimal("4"), agg.total());
        assertEquals(1, agg.distinctCount());
    }

    @Test
    void multipleRecordsBelowTargetRemainOpen() {
        // 3 records summing to 9 < target 10 -- caller feeds total to engine.
        var agg = new PeriodAggregator(PERIOD)
                .add(record("r1", "3"))
                .add(record("r2", "3"))
                .add(record("r3", "3"));

        var result = evaluate(agg.total(), 500);
        assertEquals(PeriodEvaluationEngine.State.OPEN, result.state());
        assertEquals(PeriodEvaluationEngine.Reason.PERIOD_OPEN, result.reason());
    }

    @Test
    void twoRecordsReachingTargetMeetPeriod() {
        // 4 + 6 = 10 == target 10.
        var agg = new PeriodAggregator(PERIOD)
                .add(record("r1", "4"))
                .add(record("r2", "6"));

        var result = evaluate(agg.total(), 500);
        assertEquals(PeriodEvaluationEngine.State.MET, result.state());
        assertEquals(PeriodEvaluationEngine.Reason.TARGET_REACHED, result.reason());
    }

    @Test
    void duplicateRecordsDoNotExceedTarget() {
        // Without dedup, 4 + 4 = 8 (still open); with dup, still 4 (also open).
        var agg = new PeriodAggregator(PERIOD)
                .add(record("r1", "4"))
                .add(record("r1", "4")); // duplicate

        var result = evaluate(agg.total(), 500);
        assertEquals(PeriodEvaluationEngine.State.OPEN, result.state());
    }

    @Test
    void addAllDelegatesInOrder() {
        var records = List.of(record("a", "2"), record("b", "3"), record("a", "9"));
        var agg = new PeriodAggregator(PERIOD).addAll(records);
        // 'a' counted once (value 2), 'b' counted once (value 3).
        assertEquals(new BigDecimal("5"), agg.total());
        assertEquals(2, agg.distinctCount());
    }

    @Test
    void recordFromDifferentPeriodIsRejected() {
        var agg = new PeriodAggregator(PERIOD);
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
                PeriodEvaluationEngine.DataAvailability.COMPLETE
        ));
    }
}
