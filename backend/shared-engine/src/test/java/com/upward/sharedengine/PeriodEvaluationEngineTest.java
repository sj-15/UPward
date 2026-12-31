package com.upward.sharedengine;

import org.junit.jupiter.api.Test;

import java.math.BigDecimal;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class PeriodEvaluationEngineTest {
    @Test
    void minimumBecomesMetAsSoonAsItsTargetIsReached() {
        var result = evaluate(
                PeriodEvaluationEngine.Target.minimum(new BigDecimal("10")),
                new BigDecimal("10"),
                PeriodEvaluationEngine.DataAvailability.AWAITING_DATA,
                false,
                500
        );

        assertEquals(PeriodEvaluationEngine.State.MET, result.state());
        assertEquals(PeriodEvaluationEngine.Reason.TARGET_REACHED, result.reason());
    }

    @Test
    void maximumIsNotJudgedUntilThePeriodCloses() {
        var result = evaluate(
                PeriodEvaluationEngine.Target.maximum(new BigDecimal("60")),
                new BigDecimal("45"),
                PeriodEvaluationEngine.DataAvailability.COMPLETE,
                false,
                999
        );

        assertEquals(PeriodEvaluationEngine.State.OPEN, result.state());
    }

    @Test
    void closedRangeUsesInclusiveBounds() {
        var result = evaluate(
                PeriodEvaluationEngine.Target.range(new BigDecimal("10"), new BigDecimal("20")),
                new BigDecimal("20"),
                PeriodEvaluationEngine.DataAvailability.COMPLETE,
                false,
                1000
        );

        assertEquals(PeriodEvaluationEngine.State.MET, result.state());
        assertEquals(PeriodEvaluationEngine.Reason.TARGET_MET_AT_CLOSE, result.reason());
    }

    @Test
    void unconfirmedAndAwaitingDataRemainProvisional() {
        assertEquals(
                PeriodEvaluationEngine.State.UNCONFIRMED,
                evaluate(
                        PeriodEvaluationEngine.Target.maximum(BigDecimal.ZERO),
                        BigDecimal.ZERO,
                        PeriodEvaluationEngine.DataAvailability.UNCONFIRMED,
                        false,
                        1000
                ).state()
        );
        assertEquals(
                PeriodEvaluationEngine.State.AWAITING_DATA,
                evaluate(
                        PeriodEvaluationEngine.Target.minimum(BigDecimal.ONE),
                        BigDecimal.ZERO,
                        PeriodEvaluationEngine.DataAvailability.AWAITING_DATA,
                        false,
                        1000
                ).state()
        );
    }

    @Test
    void invalidRangeAndNegativeTotalsAreRejected() {
        assertThrows(
                IllegalArgumentException.class,
                () -> PeriodEvaluationEngine.Target.range(new BigDecimal("11"), new BigDecimal("10"))
        );
        assertThrows(
                IllegalArgumentException.class,
                () -> new PeriodEvaluationEngine.Input(
                        "2026-12-30",
                        "v1",
                        0,
                        1000,
                        0,
                        false,
                        PeriodEvaluationEngine.Target.minimum(BigDecimal.ONE),
                        new BigDecimal("-1"),
                        PeriodEvaluationEngine.DataAvailability.COMPLETE,
                        new PeriodEvaluationEngine.Schedule(
                                PeriodEvaluationEngine.ScheduleKind.DAILY, 1)
                )
        );
    }

    private static PeriodEvaluationEngine.Result evaluate(
            PeriodEvaluationEngine.Target target,
            BigDecimal total,
            PeriodEvaluationEngine.DataAvailability availability,
            boolean excused,
            long evaluationInstant
    ) {
        return PeriodEvaluationEngine.evaluate(new PeriodEvaluationEngine.Input(
                "2026-12-30",
                "v1",
                0,
                1000,
                evaluationInstant,
                excused,
                target,
                total,
                availability,
                new PeriodEvaluationEngine.Schedule(
                        PeriodEvaluationEngine.ScheduleKind.DAILY, 1)
        ));
    }
}
