package com.upward.sharedengine;

import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class LedgerBackdatingPolicyTest {
    private static final LocalDate TODAY = LocalDate.of(2026, 12, 20);

    @Test
    void todayIsQualifying() {
        assertEquals(
                LedgerBackdatingPolicy.QualifyingStatus.QUALIFYING,
                LedgerBackdatingPolicy.evaluate(TODAY, TODAY)
        );
    }

    @Test
    void exactlySevenDaysBackIsQualifying() {
        assertEquals(
                LedgerBackdatingPolicy.QualifyingStatus.QUALIFYING,
                LedgerBackdatingPolicy.evaluate(TODAY.minusDays(7), TODAY)
        );
    }

    @Test
    void olderThanSevenDaysIsNonQualifying() {
        assertEquals(
                LedgerBackdatingPolicy.QualifyingStatus.NON_QUALIFYING,
                LedgerBackdatingPolicy.evaluate(TODAY.minusDays(8), TODAY)
        );
    }

    @Test
    void futureDateIsRejected() {
        assertThrows(
                IllegalArgumentException.class,
                () -> LedgerBackdatingPolicy.evaluate(TODAY.plusDays(1), TODAY)
        );
    }
}
